# =====================================================================
#  The control server   (start here)
#
#  A small web server that runs in the background, one for each app:
#  Llama Chat on http://127.0.0.1:8787/, Llama Explore on http://127.0.0.1:8788/.
#  It serves the app's pages (its "web" folder) and does everything a page
#  can't do itself. window\Window.ps1 starts it; it stops when the app's
#  window closes.
#
#  This file is the same in both apps (a copy). What is different for each
#  app is in its app.json:
#    port             where this server listens
#    startPage        the page shown at "/"
#    pageMayConnectTo other addresses the pages may talk to (Llama Chat: the model)
#    serverParts      the files in this folder to load, in this order
#    whenClosing      what to do when the app closes, e.g. "Stop-Model"
#
#  Each part lives in its own file; Routes.ps1 lists the app's addresses
#  (/api/...) and the function that answers each.
# =====================================================================

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Web   # for reading addresses with Chinese text in them

# ---------- Folders, ports, names ----------

$AppDir    = Split-Path -Parent $PSScriptRoot     # e.g. ...\llama\Llama Studio\Llama Chat
$StudioDir = Split-Path -Parent $AppDir           # ...\llama\Llama Studio
$ModelsDir = Join-Path $StudioDir 'models'        # the models (.gguf), used by both apps
$EngineDir = Join-Path $StudioDir 'bin'           # llama.cpp builds, e.g. bin\llama-b13171-bin-win-cuda-13.5-x64
$WebDir    = Join-Path $AppDir 'web'              # the pages
$DataDir   = Join-Path $AppDir 'data'             # this app's settings, logs, work in progress
New-Item -ItemType Directory -Force $DataDir, $EngineDir | Out-Null

$App = [IO.File]::ReadAllText((Join-Path $AppDir 'app.json')) | ConvertFrom-Json
$ControlPort      = [int]$App.port
$StartPage        = [string]$App.startPage
$PageMayConnectTo = @($App.pageMayConnectTo)

# How the app introduces itself to Hugging Face, GitHub and Wikipedia: honestly
$HonestAgent = 'LlamaStudio/1.0 (local desktop chat app; personal use)'

# Older Windows PowerShell may not use modern encryption by default
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13

# ---------- The parts ----------

foreach ($part in $App.serverParts) {
    . (Join-Path $PSScriptRoot $part)
}

# ---------- Start listening ----------

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$ControlPort/")
try { $listener.Start() } catch { Write-Host "Port $ControlPort is in use (already running?)"; exit 1 }
Write-Host "$($App.title) running: http://127.0.0.1:$ControlPort/"

# ---------- Is the app still open? ----------
# The page says "hello" every 5 seconds (web/js/app-alive.js). When it has not
# said hello for 30 seconds, the app is closed. When its window closes it says
# so; it then counts as closed 4 seconds later, unless it says hello again
# (that was only a page reload).

$GoneAfter = 30        # seconds without hello
$lastHello = $null     # last time the page said hello ($null: not yet)

function Test-AppOpen {
    return -not $lastHello -or ((Get-Date) - $lastHello).TotalSeconds -le $GoneAfter
}

# ---------- Addresses ----------
# The ones every app has. The app's own are in Routes.ps1 ($AppRoutes).

$Routes = [ordered]@{
    '/api/hello'   = { $script:lastHello = Get-Date; Send-Json $context @{ ok = $true } }
    '/api/closing' = { if ($lastHello) { $script:lastHello = (Get-Date).AddSeconds(4 - $GoneAfter) }; Send-Json $context @{ ok = $true } }
    '/api/quit'    = { Send-Json $context @{ ok = $true }; $script:keepRunning = $false }   # stops at once (used by tests)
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
