# =====================================================================
#  The control server   (start here)
#
#  A small web server that runs in the background, one for each app:
#  Llama Chat on http://127.0.0.1:8787/, Llama Explore on 8788, Llama Code on 8789.
#  It serves the app's pages (its "web" folder, then shared\web) and does
#  everything a page can't do itself. shared\window\Window.ps1 starts it;
#  it stops when the app's window closes.
#
#  Run:  powershell -File shared\server\Server.ps1 -AppDir "<Llama Studio>\Llama Chat"
#
#  Every app runs this one file. What is different for each app is in its
#  config folder:
#    config\app.json      who the app is:
#      port             where this server listens
#      startPage        the page shown at "/"
#      pageMayConnectTo other addresses the pages may talk to (Llama Chat: the model)
#      serverParts      the files to load, in this order: from the app's own
#                       server folder, or else from shared\server
#      whenClosing      what to do when the app closes, e.g. "Stop-Model"
#      paths            the folders it uses, relative to the app's folder
#    config\limits.json   numbers that tune how the app works (Get-Limit; the pages
#                         get them from /api/config)
#    config\settings.json the user's choices (Settings.ps1; not in Git)
#
#  Each part lives in its own file; Routes.ps1 lists the app's addresses
#  (/api/...) and the function that answers each.
# =====================================================================

param(
    # The app's folder, e.g. ...\llama\Llama Studio\Llama Chat (Window.ps1 passes it)
    [Parameter(Mandatory)][string]$AppDir
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Web   # for reading addresses with Chinese text in them

# ---------- Folders, ports, names ----------

$AppDir    = [IO.Path]::GetFullPath($AppDir).TrimEnd('\')
$StudioDir = Split-Path -Parent $AppDir           # ...\llama\Llama Studio
$SharedDir = Split-Path -Parent $PSScriptRoot     # ...\llama\Llama Studio\shared
$ConfigDir = Join-Path $AppDir 'config'           # app.json, limits.json, settings.json
$App = [IO.File]::ReadAllText((Join-Path $ConfigDir 'app.json')) | ConvertFrom-Json

# A path from app.json "paths", relative to the app's folder, as a full path
function Resolve-AppPath([string]$name) {
    $relative = [string]$App.paths.$name
    if (-not $relative) { throw "config\app.json has no ""paths"": ""$name""." }
    return [IO.Path]::GetFullPath((Join-Path $AppDir $relative))
}
$ModelsDir = Resolve-AppPath 'models'             # the models (.gguf), used by every app
$EngineDir = Resolve-AppPath 'engine'             # llama.cpp builds, e.g. bin\llama-b13171-bin-win-cuda-13.5-x64
$DataDir   = Resolve-AppPath 'data'               # this app's logs, chats, downloads, work in progress
$WebDir    = Join-Path $AppDir 'web'              # the app's own pages
$SharedWebDir = Join-Path $SharedDir 'web'        # files every app's pages use (base.css, api.js, libraries)
New-Item -ItemType Directory -Force $DataDir, $EngineDir | Out-Null

# The numbers that tune the app (config\limits.json). Get-Limit 'keepRequests' -> 50.
# A name that is not there stops the app at once: a typo must not pass unseen.
$LimitsFile = Join-Path $ConfigDir 'limits.json'
$Limits = $(if (Test-Path $LimitsFile) { [IO.File]::ReadAllText($LimitsFile) | ConvertFrom-Json } else { New-Object PSObject })
function Get-Limit([string]$name) {
    if (-not $Limits.PSObject.Properties[$name]) { throw "config\limits.json has no ""$name""." }
    return $Limits.$name
}

$ControlPort      = [int]$App.port
$StartPage        = [string]$App.startPage
$PageMayConnectTo = @($App.pageMayConnectTo)

# How the app introduces itself to Hugging Face, GitHub and Wikipedia: honestly
$HonestAgent = 'LlamaStudio/1.0 (local desktop chat app; personal use)'

# Older Windows PowerShell may not use modern encryption by default
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13

# ---------- The parts ----------

# A part is the app's own (e.g. Llama Chat\server\Chats.ps1) or shared by the
# apps (shared\server\Http.ps1). The app's own wins, so an app could replace a shared part.
function Find-ServerPart([string]$fileName) {
    foreach ($folder in (Join-Path $AppDir 'server'), $PSScriptRoot) {
        $path = Join-Path $folder $fileName
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    }
    throw "config\app.json lists the server part $fileName, but it is neither in the app's server folder nor in shared\server."
}

foreach ($part in $App.serverParts) {
    . (Find-ServerPart $part)
}

# ---------- Start listening ----------

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$ControlPort/")
try { $listener.Start() } catch { Write-Host "Port $ControlPort is in use (already running?)"; exit 1 }
Write-Host "$($App.title) running: http://127.0.0.1:$ControlPort/"

# ---------- Is the app still open? ----------
# The app window says "hello" every 5 seconds (shared\window\Window.ps1). When it
# has not said hello for 30 seconds, the app is closed. When the window closes it
# says so; the app then counts as closed 4 seconds later, also when it closed
# before its first hello (otherwise this server would keep running for ever).

$GoneAfter    = 30     # seconds without hello
$ClosingAfter = 4      # seconds after the window said it closes
$lastHello = $null     # last time the page said hello ($null: not yet)

function Test-AppOpen {
    return -not $lastHello -or ((Get-Date) - $lastHello).TotalSeconds -le $GoneAfter
}

# ---------- Addresses ----------
# The ones every app has. The app's own are in Routes.ps1 ($AppRoutes).

$Routes = [ordered]@{
    '/api/hello'   = { $script:lastHello = Get-Date; Send-Json $context @{ ok = $true } }
    '/api/closing' = { $script:lastHello = (Get-Date).AddSeconds($ClosingAfter - $GoneAfter); Send-Json $context @{ ok = $true } }
    '/api/quit'    = { Send-Json $context @{ ok = $true }; $script:keepRunning = $false }   # stops at once (used by tests)
    # What the pages need from config\: the ports and limits.json (web/js/config.js)
    '/api/config'  = { Send-Json $context @{ title = $App.title; port = $ControlPort; modelPort = $App.modelPort; limits = $Limits } }
}
foreach ($address in $AppRoutes.Keys) {
    if ($Routes.Contains($address)) { throw "The address $address is listed twice" }
    $Routes[$address] = $AppRoutes[$address]
}

# ---------- The request loop ----------

$keepRunning = $true
while ($keepRunning) {

    # Wait for the next request, checking once a second whether we should quit
    $nextRequest = $listener.GetContextAsync()
    while (-not $nextRequest.Wait(1000)) {
        if (-not (Test-AppOpen)) { $keepRunning = $false; break }
    }
    if (-not $keepRunning) { break }

    $context = $nextRequest.Result
    try {
        $path  = $context.Request.Url.AbsolutePath
        $query = [Web.HttpUtility]::ParseQueryString($context.Request.Url.Query)   # the part after "?", read as UTF-8
        $text  = Read-BodyText $context
        # Chats are stored exactly as sent, so only other requests are read as JSON
        $body  = if ($text -and $path -ne '/api/chats/save') { $text | ConvertFrom-Json } else { $null }

        # Only the app's own pages may use /api/ (see Test-FromApp in Http.ps1)
        if ($path.StartsWith('/api/') -and -not (Test-FromApp $context.Request)) {
            Send-Json $context @{ error = 'Not allowed' } 403
        } elseif ($Routes.Contains($path)) {
            & $Routes[$path]
        } else {
            Send-WebFile $context $path    # a file from the "web" folder (Http.ps1)
        }
    } catch {
        try { Send-Json $context @{ error = $_.Exception.Message } 500 } catch {}
    } finally {
        try { $context.Response.Close() } catch {}
    }
    # Also check here: while the page asks often, the wait above may never time out
    if (-not (Test-AppOpen)) { $keepRunning = $false }
}

# The app is closed: e.g. stop the model, or pause downloads (they continue next time)
foreach ($command in $App.whenClosing) {
    try { & $command } catch {}
}
$listener.Stop()
