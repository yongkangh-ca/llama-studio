# =====================================================================
#  Llama Studio - the control server   (start here)
#
#  A small web server on http://127.0.0.1:8787/ that runs in the background.
#  It serves the apps' pages and does everything a page can't do itself.
#
#  Llama Studio is two apps that share this one server: Llama Chat and
#  Llama Explore. Whichever opens first starts it (Shared\window\Window.ps1).
#  It keeps running while either is open, and stops when both are closed.
#
#  Its parts, each in its own file:
#
#    Shared\server\         used by both apps
#      Http.ps1             reading requests, sending replies, security rules
#      Settings.ps1         data\settings.json
#      ModelFiles.ps1       the models on this computer (the models folder)
#      Engine.ps1           which llama.cpp build is installed and used
#    Llama Chat\server\
#      Chats.ps1            chats, one file each in data\chats
#      ModelRunner.ps1      starting and stopping llama-server.exe
#      WebPages.ps1         downloading web pages for the model's web tools
#      Files.ps1            reading files in the folders you allow (read only)
#      Routes.ps1           Llama Chat's addresses (/api/...)
#    Llama Explore\server\
#      HuggingFace.ps1      searching Hugging Face: models, versions, model cards
#      ModelDownloads.ps1   downloading models in the background; deleting models
#      EngineUpdates.ps1    installing and updating llama.cpp
#      jobs\                scripts that run as their own background process:
#                           DownloadModel.ps1, UpdateEngine.ps1
#      Routes.ps1           Llama Explore's addresses (/api/...)
#
#  The addresses both apps use are in "Shared addresses" below.
# =====================================================================

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Web   # for reading addresses with Chinese text in them

# ---------- Folders, ports, names ----------

$StudioDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)   # ...\llama\Llama Studio
$RootDir   = Split-Path -Parent $StudioDir         # ...\llama  (models and llama.cpp live here)
$DataDir   = Join-Path $StudioDir 'data'           # chats, settings, logs, downloads in progress
New-Item -ItemType Directory -Force $DataDir | Out-Null

# The pages: an address's first part says which folder it comes from (Send-WebFile in Http.ps1)
#   /chat/chat.html        -> Llama Chat\web\chat.html
#   /explore/explore.html  -> Llama Explore\web\explore.html
#   /shared/js/api.js      -> Shared\web\js\api.js
$WebFolders = @{
    chat    = Join-Path $StudioDir 'Llama Chat\web'
    explore = Join-Path $StudioDir 'Llama Explore\web'
    shared  = Join-Path $StudioDir 'Shared\web'
}

$ControlPort = 8787   # this server
$ModelPort   = 8080   # llama-server.exe

# How the app introduces itself to Hugging Face, GitHub and Wikipedia: honestly
$HonestAgent = 'LlamaStudio/1.0 (local desktop chat app; personal use)'

# Older Windows PowerShell may not use modern encryption by default
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13

# ---------- The parts ----------

$Parts = @(
    'Shared\server\Http.ps1', 'Shared\server\Settings.ps1', 'Shared\server\ModelFiles.ps1', 'Shared\server\Engine.ps1',
    'Llama Chat\server\Chats.ps1', 'Llama Chat\server\ModelRunner.ps1', 'Llama Chat\server\WebPages.ps1',
    'Llama Chat\server\Files.ps1', 'Llama Chat\server\Routes.ps1',
    'Llama Explore\server\HuggingFace.ps1', 'Llama Explore\server\ModelDownloads.ps1',
    'Llama Explore\server\EngineUpdates.ps1', 'Llama Explore\server\Routes.ps1'
)
foreach ($part in $Parts) {
    . (Join-Path $StudioDir $part)
}
# ---------- Start listening ----------

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$ControlPort/")
try { $listener.Start() } catch { Write-Host "Port $ControlPort is in use (already running?)"; exit 1 }
Write-Host "Llama Studio running: http://127.0.0.1:$ControlPort/"

# ---------- Which apps are open ----------
# Each app's page says "hello" every 5 seconds (Shared/web/js/app-alive.js).
# An app that has not said hello for 30 seconds is closed. When its window
# closes it says so; it then counts as closed 4 seconds later, unless it says
# hello again (that was only a page reload).

$AppNames   = 'chat', 'explore'
$GoneAfter  = 30          # seconds without hello
$openApps   = @{}         # app name -> last time it said hello

function Set-AppSeen($appName) {
    if ($AppNames -contains $appName) {
        $openApps[$appName] = Get-Date
        $script:anyAppWasOpen = $true
    }
}

function Set-AppClosing($appName) {
    if ($openApps.ContainsKey($appName)) { $openApps[$appName] = (Get-Date).AddSeconds(4 - $GoneAfter) }
}

# Forgets apps that are gone. Returns $false when the server should stop:
# an app was open before, and now none is.
function Test-AnyAppOpen {
    foreach ($appName in @($openApps.Keys)) {
        if (((Get-Date) - $openApps[$appName]).TotalSeconds -le $GoneAfter) { continue }
        $openApps.Remove($appName)
        # Llama Chat is closed: nobody can chat with the model, so free the graphics card
        if ($appName -eq 'chat') { Stop-Model }
    }
    return $openApps.Count -gt 0 -or -not $anyAppWasOpen
}

# ---------- Shared addresses ----------
# The addresses both apps use. Each app's own addresses are in its Routes.ps1.

$SharedRoutes = [ordered]@{
    # The models on this computer (ModelFiles.ps1)
    '/api/models' = {
        $dir = Get-ModelsDir
        Send-Json $context @{ dir = $dir; exists = (Test-Path $dir); models = (Get-ModelList $dir) }
    }
    '/api/modelsdir' = { Save-ModelsDir ([string]$body.dir); Send-Json $context @{ ok = $true } }

    # Which apps are open (see "Which apps are open" above)
    '/api/hello'   = { Set-AppSeen ([string]$body.app); Send-Json $context @{ ok = $true } }
    '/api/closing' = { Set-AppClosing ([string]$body.app); Send-Json $context @{ ok = $true } }
    '/api/quit'    = { Send-Json $context @{ ok = $true }; $script:keepRunning = $false }   # stops at once (used by tests)
}

# All addresses in one table. An address may be listed only once.
$Routes = @{}
foreach ($table in $SharedRoutes, $ChatRoutes, $ExploreRoutes) {
    foreach ($address in $table.Keys) {
        if ($Routes.ContainsKey($address)) { throw "The address $address is listed twice" }
        $Routes[$address] = $table[$address]
    }
}

$anyAppWasOpen = $false
$keepRunning = $true
while ($keepRunning) {

    # Wait for the next request, checking once a second whether we should quit
    $nextRequest = $listener.GetContextAsync()
    while (-not $nextRequest.Wait(1000)) {
        if (-not (Test-AnyAppOpen)) { $keepRunning = $false; break }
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
        if ($path.StartsWith('/api/') -and -not (Test-FromApp $context.Request)) { $path = 'refused' }

        # Answer it: an address from the tables above, or else a page file (Http.ps1)
        if ($path -eq 'refused') { Send-Json $context @{ error = 'Not allowed' } 403 }
        elseif ($Routes.ContainsKey($path)) { & $Routes[$path] }
        else { Send-WebFile $context $path }
    } catch {
        try { Send-Json $context @{ error = $_.Exception.Message } 500 } catch {}
    } finally {
        try { $context.Response.Close() } catch {}
    }
    # Also check here: while pages ask often, the wait above may never time out
    if (-not (Test-AnyAppOpen)) { $keepRunning = $false }
}

Stop-Model
Suspend-AllDownloads   # downloads continue where they stopped next time
Suspend-EngineUpdate   # so does a llama.cpp update
$listener.Stop()
