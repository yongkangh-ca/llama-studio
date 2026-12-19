# =====================================================================
#  The app window   (shared by every app)
#
#  The app's .bat file (or desktop shortcut) starts this with the app's folder:
#    Window.ps1 -AppDir "<Llama Studio>\Llama Chat"
#  It starts the app's control server (shared\server\Server.ps1, with the
#  same folder) if it is not running yet, then shows the app's page
#  in a plain window. What is different for each app (name, icon, port,
#  page) is in its config\app.json.
#
#  It uses WebView2, the web page engine that comes with Windows 11. This
#  is not the Edge browser: no tabs, no translate pop-ups, no shopping or
#  wallet extras, and its data folder stays small. The three files in
#  "webview2" come from Microsoft's WebView2 SDK (NuGet package
#  Microsoft.Web.WebView2). They let PowerShell use it.
#
#  Links to web sites open in your normal browser, not in this window.
#  A page can open another app of Llama Studio with window.open('/open-app/<name>'):
#  "otherApps" in config\app.json says where that app's folder is.
# =====================================================================

param(
    # The app's folder, e.g. ...\Llama Studio\Llama Chat
    [Parameter(Mandatory)][string]$AppDir
)

$ErrorActionPreference = 'Stop'

$AppDir     = [IO.Path]::GetFullPath($AppDir).TrimEnd('\')
$ServerFile = Join-Path (Split-Path -Parent $PSScriptRoot) 'server\Server.ps1'   # shared\server\Server.ps1
$LibDir     = Join-Path $PSScriptRoot 'webview2'
$App        = [IO.File]::ReadAllText((Join-Path $AppDir 'config\app.json')) | ConvertFrom-Json
$DataDir    = [IO.Path]::GetFullPath((Join-Path $AppDir $App.paths.data))   # as Server.ps1 finds it
New-Item -ItemType Directory -Force $DataDir | Out-Null

$ServerUrl  = "http://127.0.0.1:$($App.port)/"
$PageUrl    = $ServerUrl + $App.startPage
$WindowFile = Join-Path $DataDir 'window.json'    # remembers the window's size and place
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Path (Join-Path $LibDir 'Microsoft.Web.WebView2.Core.dll')
Add-Type -Path (Join-Path $LibDir 'Microsoft.Web.WebView2.WinForms.dll')
[Microsoft.Web.WebView2.Core.CoreWebView2Environment]::SetLoaderDllFolderPath($LibDir)

# A few Windows functions that PowerShell has no command for
Add-Type -Namespace LlamaStudio -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
[DllImport("user32.dll")] public static extern bool AllowSetForegroundWindow(int processId);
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
$oneWindowLock = New-Object Threading.Mutex($true, "LlamaStudioWindow-$($App.windowId)", [ref]$createdNew)
if (-not $createdNew) {
    $existing = [LlamaStudio.Native]::FindAppWindow($App.title)
    if ($existing -ne [IntPtr]::Zero) {
        [LlamaStudio.Native]::ShowWindow($existing, 5) | Out-Null    # 5 = show, also if it was hidden
        [LlamaStudio.Native]::ShowWindow($existing, 9) | Out-Null    # 9 = restore if minimized
        [LlamaStudio.Native]::SetForegroundWindow($existing) | Out-Null
    }
    exit
}

# ---------- The control server ----------
# Start it if it is not running yet, and wait until it answers (at most about 15 seconds).

function Test-ServerAnswers {
    try { Invoke-WebRequest "$($ServerUrl)css/base.css" -UseBasicParsing -TimeoutSec 2 | Out-Null; return $true }
    catch { return $false }
}

if (-not (Test-ServerAnswers)) {
    Start-Process powershell -WindowStyle Hidden -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$ServerFile`"", '-AppDir', "`"$AppDir`"")
    for ($try = 0; $try -lt 30 -and -not (Test-ServerAnswers); $try++) { Start-Sleep -Milliseconds 500 }
}

# Sharp text on high-resolution screens, and the app's own taskbar button (not PowerShell's)
[LlamaStudio.Native]::SetProcessDPIAware() | Out-Null
[LlamaStudio.Native]::SetCurrentProcessExplicitAppUserModelID($App.windowId) | Out-Null
[Windows.Forms.Application]::EnableVisualStyles()

# Does Windows use dark mode for apps?
$theme = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction SilentlyContinue
$darkMode = $theme -and $theme.AppsUseLightTheme -eq 0
# Same background color as the page, so there is no white flash while it loads
$background = if ($darkMode) { [Drawing.Color]::FromArgb(0x17, 0x17, 0x1b) } else { [Drawing.Color]::White }

# ---------- The window ----------

$form = New-Object Windows.Forms.Form
$form.Text = $App.title
$form.Icon = New-Object Drawing.Icon (Join-Path $AppDir $App.icon)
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

# Opens another app of Llama Studio: this same Window.ps1 for the folder that
# "otherApps" in config\app.json names. If it is open already, the new window only
# brings its own window to the front.
# Started through "conhost --headless" (see the app's .bat file): PowerShell then
# gets no console window at all, so no terminal flashes up. Not
# "Start-Process -WindowStyle Hidden": Windows would apply that to the first
# window the new process shows, so the app window itself would stay invisible.
function Open-OtherApp($name) {
    $folder = $App.otherApps.$name
    $otherAppDir = if ($folder) { [IO.Path]::GetFullPath((Join-Path $AppDir $folder)).TrimEnd('\') }
    if (-not $otherAppDir -or -not (Test-Path (Join-Path $otherAppDir 'config\app.json'))) {
        [Windows.Forms.MessageBox]::Show("Could not find the app ""$name"" next to $($App.title).", $App.title) | Out-Null
        return
    }
    # The new window may come to the front (Windows only lets the window in front,
    # here this one, pass that on; -1 = to any process)
    [LlamaStudio.Native]::AllowSetForegroundWindow(-1) | Out-Null
    Start-Process conhost.exe -ArgumentList @('--headless', 'powershell.exe',
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-AppDir', "`"$otherAppDir`"")
}

$view = New-Object Microsoft.Web.WebView2.WinForms.WebView2
$view.Dock = 'Fill'
$view.DefaultBackgroundColor = $background
$view.CreationProperties = New-Object Microsoft.Web.WebView2.WinForms.CoreWebView2CreationProperties
# The page engine's own working files: one folder for each app (<App>\window\webview-data,
# not in Git), so the app's "data" folder holds only what the app itself saves.
$view.CreationProperties.UserDataFolder = Join-Path $AppDir 'window\webview-data'

# Keep that folder small. Everything worth keeping is saved by the control server,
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
        [Windows.Forms.MessageBox]::Show("The page engine (WebView2) could not start:`n`n$($result.InitializationException.Message)", $App.title) | Out-Null
        $form.Close()
        return
    }
    $engine = $sender.CoreWebView2

    # Behave like an app, not a browser
    $engine.Settings.IsStatusBarEnabled        = $false   # no address pop-up in the corner
    $engine.Settings.IsGeneralAutofillEnabled  = $false   # no form suggestions
    $engine.Settings.IsPasswordAutosaveEnabled = $false
    $engine.Settings.IsSwipeNavigationEnabled  = $false

    # New windows: "/open-app/<name>" opens another app (Llama Chat's Explore
    # button); everything else (links to web sites) opens in the normal browser
    $engine.add_NewWindowRequested({
        param($sender, $request)
        $request.Handled = $true
        if ($request.Uri -match ('^' + [regex]::Escape($ServerUrl) + 'open-app/(\w+)$')) { Open-OtherApp $Matches[1] }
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

# ---------- Saying "the app is open" ----------
# The control server stops when nobody has said hello for 30 seconds (see
# server\Server.ps1). The window says it every 5 seconds, not the page: in a
# minimized window the page's timers are slowed down so much that it went
# quiet for over 30 seconds, and the model was ejected.

$helloClient = New-Object Net.WebClient
$helloTimer = New-Object Windows.Forms.Timer
$helloTimer.Interval = 5000
$helloTimer.add_Tick({
    if ($helloClient.IsBusy) { return }   # the last hello is still on its way
    $helloClient.Headers['X-Llama-Studio'] = '1'
    $helloClient.Headers['Content-Type'] = 'application/json'
    try { $helloClient.UploadStringAsync([Uri]"$($ServerUrl)api/hello", 'POST', '{}') } catch {}
})
$helloTimer.Start()

# ---------- Closing ----------

$form.add_FormClosing({
    $helloTimer.Stop()

    # Remember size and place for next time
    $bounds = if ($form.WindowState -eq 'Normal') { $form.Bounds } else { $form.RestoreBounds }
    $place = @{ x = $bounds.X; y = $bounds.Y; width = $bounds.Width; height = $bounds.Height; maximized = ($form.WindowState -eq 'Maximized') }
    try { [IO.File]::WriteAllText($WindowFile, ($place | ConvertTo-Json)) } catch {}

    # Tell the control server the app is closed: it then stops (Llama Chat's also
    # ejects the model)
    try {
        Invoke-WebRequest "$($ServerUrl)api/closing" -Method Post -Headers @{ 'X-Llama-Studio' = '1' } `
            -UseBasicParsing -TimeoutSec 3 | Out-Null
    } catch {}
})

# Come to the front when the window first shows: started without a console
# window, Windows does not do that by itself
$form.Add_Shown({ $form.Activate() })

[Windows.Forms.Application]::Run($form)
$view.Dispose()
$oneWindowLock.ReleaseMutex()
