# =====================================================================
#  Llama Studio - the app windows
#
#  Llama Studio is two apps that share one control server:
#    -App chat      Llama Chat:    load a model and chat   (Llama Chat\web\chat.html)
#    -App explore   Llama Explore: find, download and delete models,
#                                  install llama.cpp       (Llama Explore\web\explore.html)
#  "Llama Chat\Llama Chat.bat" and "Llama Explore\Llama Explore.bat" start this script.
#
#  It starts the control server if it is not running yet, then shows the app's
#  page in a plain window. It uses WebView2, the web page engine that comes with
#  Windows 11. This is not the Edge browser: no tabs, no translate pop-ups, no
#  shopping or wallet extras, and its data folder stays small.
#
#  The three files in "webview2" come from Microsoft's WebView2 SDK
#  (NuGet package Microsoft.Web.WebView2). They let PowerShell use it.
#
#  Links to web sites open in your normal browser, not in this window.
#  The control server stops by itself when both apps are closed.
# =====================================================================

param(
    [ValidateSet('chat', 'explore')]
    [string]$App = 'chat'
)

$ErrorActionPreference = 'Stop'

$StudioDir  = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)   # ...\llama\Llama Studio
$LibDir     = Join-Path $PSScriptRoot 'webview2'
$DataDir    = Join-Path $StudioDir 'data'
$ServerUrl  = 'http://127.0.0.1:8787/'

# What makes the two apps different
$AppInfo = @{
    chat    = @{ title = 'Llama Chat';    page = 'chat/chat.html';       id = 'LlamaStudio.Chat';    icon = 'Llama Chat\llama.ico' }
    explore = @{ title = 'Llama Explore'; page = 'explore/explore.html'; id = 'LlamaStudio.Explore'; icon = 'Llama Explore\explore.ico' }   # the llama with a magnifying glass
}[$App]
$PageUrl    = $ServerUrl + $AppInfo.page
$WindowFile = Join-Path $DataDir "window-$App.json"    # remembers the window's size and place

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Path (Join-Path $LibDir 'Microsoft.Web.WebView2.Core.dll')
Add-Type -Path (Join-Path $LibDir 'Microsoft.Web.WebView2.WinForms.dll')
[Microsoft.Web.WebView2.Core.CoreWebView2Environment]::SetLoaderDllFolderPath($LibDir)

# A few Windows functions that PowerShell has no command for
Add-Type -Namespace LlamaStudio -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int how);
[DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string id);
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);
[DllImport("user32.dll")] static extern bool EnumWindows(EnumWindowsProc callback, IntPtr data);
[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr window, System.Text.StringBuilder text, int size);
delegate bool EnumWindowsProc(IntPtr window, IntPtr data);

// The app window with this title. Only windows of PowerShell count: the page
// engine (WebView2) has hidden windows of its own named after the page.
public static IntPtr FindAppWindow(string title) {
    IntPtr found = IntPtr.Zero;
    EnumWindows(delegate (IntPtr window, IntPtr data) {
        var text = new System.Text.StringBuilder(256);
        GetWindowText(window, text, 256);
        if (text.ToString() != title) return true;
        uint processId;
        GetWindowThreadProcessId(window, out processId);
        try {
            if (System.Diagnostics.Process.GetProcessById((int)processId).ProcessName == "powershell") { found = window; return false; }
        } catch (ArgumentException) { }
        return true;
    }, IntPtr.Zero);
    return found;
}
'@

# ---------- Only one window per app ----------
# If this app is already open, bring that window to the front instead.

$createdNew = $false
$oneWindowLock = New-Object Threading.Mutex($true, "LlamaStudioWindow-$App", [ref]$createdNew)
if (-not $createdNew) {
    $existing = [LlamaStudio.Native]::FindAppWindow($AppInfo.title)
    if ($existing -ne [IntPtr]::Zero) {
        [LlamaStudio.Native]::ShowWindow($existing, 5) | Out-Null    # 5 = show, also if it was hidden
        [LlamaStudio.Native]::ShowWindow($existing, 9) | Out-Null    # 9 = restore if minimized
        [LlamaStudio.Native]::SetForegroundWindow($existing) | Out-Null
    }
    exit
}

# ---------- The control server ----------
# Started by whichever app opens first. Wait until it answers (at most about 15 seconds).

function Test-ServerAnswers {
    try { Invoke-WebRequest "$($ServerUrl)shared/css/base.css" -UseBasicParsing -TimeoutSec 2 | Out-Null; return $true }
    catch { return $false }
}

if (-not (Test-ServerAnswers)) {
    Start-Process powershell -WindowStyle Hidden -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $StudioDir 'Shared\server\Server.ps1')`"")
    for ($try = 0; $try -lt 30 -and -not (Test-ServerAnswers); $try++) { Start-Sleep -Milliseconds 500 }
}

# Sharp text on high-resolution screens, and the app's own taskbar button (not PowerShell's)
[LlamaStudio.Native]::SetProcessDPIAware() | Out-Null
[LlamaStudio.Native]::SetCurrentProcessExplicitAppUserModelID($AppInfo.id) | Out-Null
[Windows.Forms.Application]::EnableVisualStyles()

# Does Windows use dark mode for apps?
$theme = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction SilentlyContinue
$darkMode = $theme -and $theme.AppsUseLightTheme -eq 0
# Same background color as the page, so there is no white flash while it loads
$background = if ($darkMode) { [Drawing.Color]::FromArgb(0x17, 0x17, 0x1b) } else { [Drawing.Color]::White }

# ---------- The window ----------

$form = New-Object Windows.Forms.Form
$form.Text = $AppInfo.title
$form.Icon = New-Object Drawing.Icon (Join-Path $StudioDir $AppInfo.icon)
$form.BackColor = $background
$form.StartPosition = 'Manual'

# Size and place: as last time, or 1280 x 820 (scaled for the screen) in the middle.
# Llama Explore starts a little lower and to the right, so both windows can be seen.
# (Before the split there was one window.json: Llama Chat starts from it.)
$oldWindowFile = Join-Path $DataDir 'window.json'
if ($App -eq 'chat' -and -not (Test-Path $WindowFile) -and (Test-Path $oldWindowFile)) { $WindowFile = $oldWindowFile }
$scale = $form.DeviceDpi / 96
$form.MinimumSize = New-Object Drawing.Size([int](640 * $scale), [int](480 * $scale))
$saved = $null
if (Test-Path $WindowFile) { try { $saved = [IO.File]::ReadAllText($WindowFile) | ConvertFrom-Json } catch {} }
$WindowFile = Join-Path $DataDir "window-$App.json"    # always save to the app's own file
$savedBounds = if ($saved) { New-Object Drawing.Rectangle($saved.x, $saved.y, $saved.width, $saved.height) }
$onScreen = $savedBounds -and [Windows.Forms.Screen]::AllScreens.Where({ $_.WorkingArea.IntersectsWith($savedBounds) }).Count -gt 0
if ($onScreen) {
    $form.Bounds = $savedBounds
    if ($saved.maximized) { $form.WindowState = 'Maximized' }
} else {
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $shift = if ($App -eq 'explore') { [int](32 * $scale) } else { 0 }
    $width  = [Math]::Min([int](1280 * $scale), $area.Width - $shift)
    $height = [Math]::Min([int](820 * $scale), $area.Height - $shift)
    $left = [int]($area.X + ($area.Width - $width) / 2) + $shift
    $top  = [int]($area.Y + ($area.Height - $height) / 2) + $shift
    $form.Bounds = New-Object Drawing.Rectangle($left, $top, $width, $height)
}

# Dark title bar to match dark mode (attribute 20 = "use dark mode")
$form.add_HandleCreated({
    $on = [int]$darkMode
    [LlamaStudio.Native]::DwmSetWindowAttribute($form.Handle, 20, [ref]$on, 4) | Out-Null
})

# ---------- The page inside it ----------

# Opens a web address in the normal browser. Only http and https, nothing else.
function Open-InBrowser($address) {
    if ($address -match '^https?://') { Start-Process $address }
}

# Opens the other app (this script again, with the other -App). If it is open
# already, that copy only brings its window to the front.
# Not "Start-Process -WindowStyle Hidden": Windows would apply that to the first
# window the new process shows, so the app window itself would stay invisible.
# PowerShell's own "-WindowStyle Hidden" hides only its console.
function Open-OtherApp($otherApp) {
    Start-Process powershell -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"", '-App', $otherApp)
}

$view = New-Object Microsoft.Web.WebView2.WinForms.WebView2
$view.Dock = 'Fill'
$view.DefaultBackgroundColor = $background
$view.CreationProperties = New-Object Microsoft.Web.WebView2.WinForms.CoreWebView2CreationProperties
# The page engine's own working files live next to the engine (Shared\window\webview-data),
# so the app's "data" folder holds only your chats and settings. Both apps use
# the same folder and the same options, so they share one page engine.
$view.CreationProperties.UserDataFolder = Join-Path $PSScriptRoot 'webview-data'

# Keep that folder small. Chats and settings are saved by the control server,
# so the page engine doesn't need to keep anything on disk:
#   - private mode: cache and history stay in memory and are gone when the window closes
#   - no component downloads: ad-block lists, speech recognition and the like are not
#     needed, because this window only shows our own pages (links open in your browser)
#   - no saved graphics (GPU) caches
$view.CreationProperties.IsInPrivateModeEnabled = $true
$view.CreationProperties.AdditionalBrowserArguments = '--disable-component-update --disable-gpu-shader-disk-cache'

$view.add_CoreWebView2InitializationCompleted({
    param($sender, $result)
    if (-not $result.IsSuccess) {
        [Windows.Forms.MessageBox]::Show("The page engine (WebView2) could not start:`n`n$($result.InitializationException.Message)", $AppInfo.title) | Out-Null
        $form.Close()
        return
    }
    $engine = $sender.CoreWebView2

    # Behave like an app, not a browser
    $engine.Settings.IsStatusBarEnabled        = $false   # no address pop-up in the corner
    $engine.Settings.IsGeneralAutofillEnabled  = $false   # no form suggestions
    $engine.Settings.IsPasswordAutosaveEnabled = $false
    $engine.Settings.IsSwipeNavigationEnabled  = $false

    # New windows: a page of the other app opens that app (Llama Chat's Explore
    # button); everything else (links to web sites) opens in the normal browser
    $engine.add_NewWindowRequested({
        param($sender, $request)
        $request.Handled = $true
        if ($request.Uri -eq "$($ServerUrl)explore/explore.html") { Open-OtherApp 'explore' }
        elseif ($request.Uri -eq "$($ServerUrl)chat/chat.html") { Open-OtherApp 'chat' }
        else { Open-InBrowser $request.Uri }
    })
    # The page asks to close its window
    $engine.add_WindowCloseRequested({ $form.Close() })
    # Links that would leave our pages: same, and the page stays
    $engine.add_NavigationStarting({
        param($sender, $navigation)
        if (-not $navigation.Uri.StartsWith($ServerUrl)) {
            $navigation.Cancel = $true
            Open-InBrowser $navigation.Uri
        }
    })
})
$view.Source = [Uri]$PageUrl
$form.Controls.Add($view)

# ---------- Closing ----------

$form.add_FormClosing({
    # Remember size and place for next time
    $bounds = if ($form.WindowState -eq 'Normal') { $form.Bounds } else { $form.RestoreBounds }
    $place = @{ x = $bounds.X; y = $bounds.Y; width = $bounds.Width; height = $bounds.Height; maximized = ($form.WindowState -eq 'Maximized') }
    try { [IO.File]::WriteAllText($WindowFile, ($place | ConvertTo-Json)) } catch {}

    # Tell the control server this app is closed. It stops when both apps are
    # closed (closing Llama Chat also ejects the model).
    try {
        Invoke-WebRequest "$($ServerUrl)api/closing" -Method Post -Headers @{ 'X-Llama-Studio' = '1' } `
            -Body (@{ app = $App } | ConvertTo-Json -Compress) -UseBasicParsing -TimeoutSec 3 | Out-Null
    } catch {}
})

[Windows.Forms.Application]::Run($form)
$view.Dispose()
$oneWindowLock.ReleaseMutex()
