# =====================================================================
#  Llama Studio - the control server   (start here)
#
#  A small web server on http://127.0.0.1:8787/ that runs in the background.
#  It serves the app's pages (the "web" folder) and does everything a page
#  can't do itself. Each part lives in its own file:
#
#    Http.ps1            reading requests, sending replies, security rules
#    Storage.ps1         chats and settings, as files in data\
#    ModelRunner.ps1     the models on disk; starting and stopping llama-server.exe
#    Engine.ps1          which llama.cpp build runs the models; updating it
#    HuggingFace.ps1     searching Hugging Face: models, versions, model cards
#    ModelDownloads.ps1  downloading models in the background; deleting models
#    WebPages.ps1        downloading web pages for the model's web tools
#    Files.ps1           reading files in the folders you allow (read only)
#    jobs\               scripts that run as their own background process:
#                        DownloadModel.ps1, UpdateEngine.ps1
#
#  "Routes" at the bottom lists every address the pages use, and which
#  function answers it.
#
#  Two apps use this one server: Llama Chat (web\chat.html) and Llama Explore
#  (web\explore.html). Whichever opens first starts it. It keeps running while
#  either is open, and shuts itself down when both are closed.
# =====================================================================

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Web   # for reading addresses with Chinese text in them

# ---------- Folders, ports, names ----------

$AppDir  = Split-Path -Parent $PSScriptRoot      # ...\llama\Llama Studio
$RootDir = Split-Path -Parent $AppDir            # ...\llama  (models and llama.cpp live here)
$WebDir  = Join-Path $AppDir 'web'               # the pages
$DataDir = Join-Path $AppDir 'data'              # chats, settings, logs, downloads in progress
New-Item -ItemType Directory -Force $DataDir | Out-Null

$ControlPort = 8787   # this server
$ModelPort   = 8080   # llama-server.exe

# How the app introduces itself to Hugging Face, GitHub and Wikipedia: honestly
$HonestAgent = 'LlamaStudio/1.0 (local desktop chat app; personal use)'

# Older Windows PowerShell may not use modern encryption by default
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13

# ---------- The parts ----------

foreach ($part in 'Http', 'Storage', 'Engine', 'ModelRunner', 'HuggingFace', 'ModelDownloads', 'WebPages', 'Files') {
    . (Join-Path $PSScriptRoot "$part.ps1")
}

# ---------- Start listening ----------

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$ControlPort/")
try { $listener.Start() } catch { Write-Host "Port $ControlPort is in use (already running?)"; exit 1 }
Write-Host "Llama Studio running: http://127.0.0.1:$ControlPort/"

# ---------- Which apps are open ----------
# Each app's page says "hello" every 5 seconds (web/js/shared/app-alive.js).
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

        # ---------- Routes: what each address does ----------
        switch ($path) {
            'refused' { Send-Json $context @{ error = 'Not allowed' } 403 }

            # The model: list, load, eject, status (ModelRunner.ps1)
            '/api/status' { Send-Json $context (Get-ModelStatus) }
            '/api/models' {
                $dir = Get-ModelsDir
                Send-Json $context @{ dir = $dir; exists = (Test-Path $dir); models = (Get-ModelList $dir) }
            }
            '/api/modelsdir' { Save-ModelsDir ([string]$body.dir); Send-Json $context @{ ok = $true } }
            '/api/load' {
                $modelPath = [string]$body.model
                if (-not (Test-Path $modelPath)) { Send-Json $context @{ error = 'Model file not found' } 400; break }
                Start-Model $modelPath $body.ctx $body.ngl $body.flashAttn
                Send-Json $context @{ ok = $true }
            }
            '/api/unload' { Stop-Model; Send-Json $context @{ ok = $true } }
            '/api/log'    { Send-Json $context @{ log = (Get-LogTail) } }

            # Chats: one file each in data\chats (Storage.ps1)
            '/api/chats'        { $files = @(Get-ChatFiles); Send-Json $context @{ files = $files } }   # @() keeps it a list, even with 0 or 1 files
            '/api/chats/read'   { Send-JsonText $context ([IO.File]::ReadAllText((Get-ChatPath $query['file']))) }
            '/api/chats/save'   { Send-Json $context @{ file = (Save-ChatFile $query['name'] $query['old'] $text) } }
            '/api/chats/delete' { Remove-ChatFile $body.file; Send-Json $context @{ ok = $true } }
            '/api/chats/folder' { Start-Process explorer.exe $ChatsDir; Send-Json $context @{ ok = $true } }

            # The chat page's settings (Settings window and toggles). With a body: save them. (Storage.ps1)
            '/api/pagesettings' {
                if ($body) { Save-Setting 'page' $body }
                $saved = (Read-Settings).page
                Send-Json $context @{ settings = $(if ($saved) { $saved } else { @{} }) }
            }

            # The model's tools: web pages (WebPages.ps1) and files (Files.ps1)
            '/api/fetch'      { Send-Json $context (Get-WebPageSafely ([string]$body.url) $body.form) }
            '/api/files/list' { Send-Json $context (Get-FolderListing ([string]$body.path)) }
            '/api/files/read' { $file = Read-AllowedFile ([string]$body.path); Send-Bytes $context $file.bytes $file.type }

            # Llama Explore: Hugging Face (HuggingFace.ps1), downloads and deleting (ModelDownloads.ps1)
            '/api/hub/search'       { Send-Json $context (Search-Hub $body.query $body.sort $body.next) }
            '/api/hub/versions'     { Send-Json $context (Get-HubVersions ([string]$body.repo)) }
            '/api/hub/card'         { Send-Json $context (Get-HubCard ([string]$body.repo)) }
            '/api/hub/hardware'     { Send-Json $context (Get-Hardware) }
            '/api/downloads'        { $list = @(Get-Downloads); Send-Json $context @{ downloads = $list } }
            '/api/downloads/start'  { Start-HubDownload ([string]$body.repo) ([string]$body.version) @($body.files); Send-Json $context @{ ok = $true } }
            '/api/downloads/pause'  { Suspend-HubDownload ([string]$body.id); Send-Json $context @{ ok = $true } }
            '/api/downloads/resume' { Resume-HubDownload ([string]$body.id); Send-Json $context @{ ok = $true } }
            '/api/downloads/cancel' { Stop-HubDownload ([string]$body.id); Send-Json $context @{ ok = $true } }
            '/api/downloads/clear'  { Remove-DownloadEntry ([string]$body.id); Send-Json $context @{ ok = $true } }
            '/api/models/delete'    { Remove-LocalModel ([string]$body.path); Send-Json $context @{ ok = $true } }

            # llama.cpp: which build, is there a newer one, installing it (Engine.ps1)
            '/api/engine'        { Send-Json $context (Get-EngineStatus) }
            '/api/engine/check'  { Send-Json $context (Find-EngineUpdate) }
            '/api/engine/due'    { Send-Json $context (Update-EngineWhenDue) }
            '/api/engine/options' { Save-EngineOptions $body; Send-Json $context (Get-EngineStatus) }
            '/api/engine/update' { Start-EngineUpdate; Send-Json $context @{ ok = $true } }
            '/api/engine/cancel' { Stop-EngineUpdate;  Send-Json $context @{ ok = $true } }
            '/api/engine/clear'  { Clear-EngineUpdate; Send-Json $context @{ ok = $true } }

            # Which apps are open (see "Which apps are open" above)
            '/api/hello'   { Set-AppSeen ([string]$body.app); Send-Json $context @{ ok = $true } }
            '/api/closing' { Set-AppClosing ([string]$body.app); Send-Json $context @{ ok = $true } }
            '/api/quit'    { Send-Json $context @{ ok = $true }; $keepRunning = $false }   # stops at once (used by tests)

            # Anything else: a file from the "web" folder (Http.ps1)
            default        { Send-WebFile $context $path }
        }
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
