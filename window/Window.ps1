# =====================================================================
#  Llama Studio - the app window
#
#  Shows the chat page (http://127.0.0.1:8787/) in a plain window.
#  It uses WebView2, the web page engine that comes with Windows 11.
#  This is not the Edge browser: no tabs, no translate pop-ups, no
#  shopping or wallet extras, and its data folder stays small.
#
#  The three files in "webview2" come from Microsoft's WebView2 SDK
#  (NuGet package Microsoft.Web.WebView2). They let PowerShell use it.
#
#  Links to web sites open in your normal browser, not in this window.
#  Closing the window stops the control server (and with it the model).
# =====================================================================

$ErrorActionPreference = 'Stop'

$AppDir     = Split-Path -Parent $PSScriptRoot
$LibDir     = Join-Path $PSScriptRoot 'webview2'
$DataDir    = Join-Path $AppDir 'data'
$PageUrl    = 'http://127.0.0.1:8787/'
$WindowFile = Join-Path $DataDir 'window.json'    # remembers the window's size and place

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Path (Join-Path $LibDir 'Microsoft.Web.WebView2.Core.dll')
Add-Type -Path (Join-Path $LibDir 'Microsoft.Web.WebView2.WinForms.dll')
[Microsoft.Web.WebView2.Core.CoreWebView2Environment]::SetLoaderDllFolderPath($LibDir)

# A few Windows functions that PowerShell has no command for
Add-Type -Namespace LlamaStudio -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int how);
[DllImport("user32.dll")] public static extern IntPtr FindWindow(string className, string title);
[DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string id);
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);
'@

# ---------- Only one window ----------
# If Llama Studio is already open, bring that window to the front instead.

$createdNew = $false
$oneWindowLock = New-Object Threading.Mutex($true, 'LlamaStudioWindow', [ref]$createdNew)
if (-not $createdNew) {
    $existing = [LlamaStudio.Native]::FindWindow($null, 'Llama Studio')
    if ($existing -ne [IntPtr]::Zero) {
        [LlamaStudio.Native]::ShowWindow($existing, 9) | Out-Null    # 9 = restore if minimized
        [LlamaStudio.Native]::SetForegroundWindow($existing) | Out-Null
    }
    exit
}

# Sharp text on high-resolution screens, and our own taskbar button (not PowerShell's)
[LlamaStudio.Native]::SetProcessDPIAware() | Out-Null
[LlamaStudio.Native]::SetCurrentProcessExplicitAppUserModelID('LlamaStudio.App') | Out-Null
[Windows.Forms.Application]::EnableVisualStyles()

# Does Windows use dark mode for apps?
$theme = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction SilentlyContinue
$darkMode = $theme -and $theme.AppsUseLightTheme -eq 0
# Same background color as the page, so there is no white flash while it loads
$background = if ($darkMode) { [Drawing.Color]::FromArgb(0x17, 0x17, 0x1b) } else { [Drawing.Color]::White }

# ---------- The window ----------

$form = New-Object Windows.Forms.Form
$form.Text = 'Llama Studio'
$form.Icon = New-Object Drawing.Icon (Join-Path $AppDir 'llama.ico')
$form.BackColor = $background
$form.StartPosition = 'Manual'

# Size and place: as last time, or 1280 x 820 (scaled for the screen) in the middle
$scale = $form.DeviceDpi / 96
$form.MinimumSize = New-Object Drawing.Size([int](640 * $scale), [int](480 * $scale))
$saved = $null
if (Test-Path $WindowFile) { try { $saved = [IO.File]::ReadAllText($WindowFile) | ConvertFrom-Json } catch {} }
$savedBounds = if ($saved) { New-Object Drawing.Rectangle($saved.x, $saved.y, $saved.width, $saved.height) }
$onScreen = $savedBounds -and [Windows.Forms.Screen]::AllScreens.Where({ $_.WorkingArea.IntersectsWith($savedBounds) }).Count -gt 0
if ($onScreen) {
    $form.Bounds = $savedBounds
    if ($saved.maximized) { $form.WindowState = 'Maximized' }
} else {
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $width  = [Math]::Min([int](1280 * $scale), $area.Width)
    $height = [Math]::Min([int](820 * $scale), $area.Height)
    $left = [int]($area.X + ($area.Width - $width) / 2)
    $top  = [int]($area.Y + ($area.Height - $height) / 2)
    $form.Bounds = New-Object Drawing.Rectangle($left, $top, $width, $height)
}

$form.add_HandleCreated({ Set-DarkTitleBar $form })

# ---------- The page inside it ----------

# Opens a web address in the normal browser. Only http and https, nothing else.
function Open-InBrowser($address) {
    if ($address -match '^https?://') { Start-Process $address }
}

# A page view showing one of our pages. The chat window and the Models window
# each have one; they share the same page engine (same settings and folder).
function New-PageView($address) {
    $pageView = New-Object Microsoft.Web.WebView2.WinForms.WebView2
    $pageView.Dock = 'Fill'
    $pageView.DefaultBackgroundColor = $background
    $pageView.CreationProperties = New-Object Microsoft.Web.WebView2.WinForms.CoreWebView2CreationProperties
    # The page engine's own working files live next to the engine (window\webview-data),
    # so the app's "data" folder holds only your chats and settings
    $pageView.CreationProperties.UserDataFolder = Join-Path $PSScriptRoot 'webview-data'

    # Keep that folder small. Chats and settings are saved by the control server,
    # so the page engine doesn't need to keep anything on disk:
    #   - private mode: cache and history stay in memory and are gone when the window closes
    #   - no component downloads: ad-block lists, speech recognition and the like are not
    #     needed, because this window only shows our own pages (links open in your browser)
    #   - no saved graphics (GPU) caches
    $pageView.CreationProperties.IsInPrivateModeEnabled = $true
    $pageView.CreationProperties.AdditionalBrowserArguments = '--disable-component-update --disable-gpu-shader-disk-cache'

    $pageView.add_CoreWebView2InitializationCompleted({
        param($sender, $result)
        if (-not $result.IsSuccess) {
            [Windows.Forms.MessageBox]::Show("The page engine (WebView2) could not start:`n`n$($result.InitializationException.Message)", 'Llama Studio') | Out-Null
            $sender.FindForm().Close()
            return
        }
        $engine = $sender.CoreWebView2

        # Behave like an app, not a browser
        $engine.Settings.IsStatusBarEnabled        = $false   # no address pop-up in the corner
        $engine.Settings.IsGeneralAutofillEnabled  = $false   # no form suggestions
        $engine.Settings.IsPasswordAutosaveEnabled = $false
        $engine.Settings.IsSwipeNavigationEnabled  = $false

        # New windows: the Models page gets its own app window, everything else
        # (links to web sites) opens in the normal browser
        $engine.add_NewWindowRequested({
            param($sender, $request)
            $request.Handled = $true
            if ($request.Uri -eq "$($PageUrl)models.html") { Open-ModelsWindow }
            else { Open-InBrowser $request.Uri }
        })
        # The page asks to close its window (the Models window does on Esc)
        $ownWindow = $sender.FindForm()
        $engine.add_WindowCloseRequested({ $ownWindow.Close() }.GetNewClosure())
        # Links that would leave our pages: same, and the page stays
        $engine.add_NavigationStarting({
            param($sender, $navigation)
            if (-not $navigation.Uri.StartsWith($PageUrl)) {
                $navigation.Cancel = $true
                Open-InBrowser $navigation.Uri
            }
        })
    })
    $pageView.Source = [Uri]$address
    return $pageView
}

# Dark title bar to match dark mode (attribute 20 = "use dark mode")
function Set-DarkTitleBar($window) {
    $on = [int]$darkMode
    [LlamaStudio.Native]::DwmSetWindowAttribute($window.Handle, 20, [ref]$on, 4) | Out-Null
}

$view = New-PageView $PageUrl
$form.Controls.Add($view)

# ---------- The Models window ----------
# Finding and downloading models gets a window of its own, as big as the chat
# window, so you can keep chatting while you look. Only one at a time.

$script:modelsWindow = $null
function Open-ModelsWindow {
    $window = $script:modelsWindow
    if ($window -and -not $window.IsDisposed) {
        if ($window.WindowState -eq 'Minimized') { $window.WindowState = 'Normal' }
        $window.Activate()
        return
    }
    $window = New-Object Windows.Forms.Form
    $window.Text = 'Models - Llama Studio'
    $window.Icon = $form.Icon
    $window.BackColor = $background
    $window.MinimumSize = $form.MinimumSize
    $window.StartPosition = 'Manual'
    # Same size as the chat window, a little lower and to the right so both can be seen
    $bounds = if ($form.WindowState -eq 'Normal') { $form.Bounds } else { $form.RestoreBounds }
    $shift = [int](32 * $scale)
    $window.Bounds = New-Object Drawing.Rectangle(($bounds.X + $shift), ($bounds.Y + $shift), $bounds.Width, $bounds.Height)
    if ($form.WindowState -eq 'Maximized') { $window.WindowState = 'Maximized' }
    $window.add_HandleCreated({ param($sender) Set-DarkTitleBar $sender })
    $window.Controls.Add((New-PageView "$($PageUrl)models.html"))
    $script:modelsWindow = $window
    $window.Show()
}

# ---------- Closing ----------

$form.add_FormClosing({
    # Remember size and place for next time
    $bounds = if ($form.WindowState -eq 'Normal') { $form.Bounds } else { $form.RestoreBounds }
    $place = @{ x = $bounds.X; y = $bounds.Y; width = $bounds.Width; height = $bounds.Height; maximized = ($form.WindowState -eq 'Maximized') }
    try { [IO.File]::WriteAllText($WindowFile, ($place | ConvertTo-Json)) } catch {}

    # Stop the control server, which also stops the model
    try { Invoke-WebRequest "$($PageUrl)api/quit" -Method Post -Headers @{ 'X-Llama-Studio' = '1' } -UseBasicParsing -TimeoutSec 3 | Out-Null } catch {}
})

[Windows.Forms.Application]::Run($form)
$view.Dispose()
$oneWindowLock.ReleaseMutex()
