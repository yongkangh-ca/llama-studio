# =====================================================================
#  ModelRunner: running a model  (loaded by Server.ps1)
#
#  Starts llama-server.exe with the chosen model, tells whether it is ready,
#  and stops it. The port is the app's "modelPort" in config\app.json (Llama Chat
#  8080, Llama Code 8081). The list of models is in ModelFiles.ps1.
#
#  One model at a time on the whole computer: the graphics card and memory
#  hold only one. Loading another model in this app stops the one before.
#  If another app has a model loaded, loading is refused (Assert-NoOtherModel):
#  no app ever stops a model it did not start. The app that started the model
#  says so in bin\running-model.json.
#
#  Speed-up (speculative decoding): a small helper file (from
#  models\<author>\helper\<model>, downloaded in Llama Explore) guesses the next few words, and the big model
#  checks them all at once. Same answers, but faster when the guesses are right.
# =====================================================================

# Which llama.cpp runs the models is decided in Engine.ps1, each time a model
# is loaded (so a new build is used as soon as it is installed). On a new
# computer there is none until it is installed in Llama Explore.

$ModelPort = [int]$App.modelPort                     # llama-server.exe listens here (Llama Chat's web/js/model-api.js uses it too)
$LogFile   = Join-Path $DataDir 'server.log'         # llama-server's messages (shown if loading fails)
$OutFile   = Join-Path $DataDir 'server.out.log'
$OwnerFile = Join-Path $EngineDir 'running-model.json'   # which app started the model that runs now
if (-not $ModelPort) { throw 'config\app.json has no "modelPort".' }

# Everything about the model that is running now
$Model = @{
    Process = $null    # the running llama-server.exe
    Name    = $null    # file name of the loaded model
    Vision  = $false   # can it see images?
    Draft   = $null    # file name of the speed-up helper file, if one is used
    Ready   = $false   # has it finished loading?
    Engine  = $null    # the llama.cpp folder it runs from
}

# ---------- Starting and stopping ----------

# $draftPath: a speed-up helper file in a helper folder, or empty for none
function Start-Model($modelPath, $contextSize, $gpuLayers, $flashAttention, $draftPath) {
    Assert-InModelsFolder $modelPath                               # only a model from models\
    $engine = Get-Engine   # with none installed: a message that says where to install it
    $specType = $null
    if ($draftPath) { $specType = Get-SpeedupType $draftPath }   # checks the file first
    Assert-NoOtherModel                                            # another app's model: refuse
    Stop-Model
    $arguments = @(
        '-m', "`"$modelPath`"",
        '-c', [string][int]$contextSize,
        '--host', '127.0.0.1',
        '--port', [string]$ModelPort,
        '--jinja',          # use the model's own chat template (needed for tools)
        '--no-webui',       # we have our own page
        '--metrics',        # numbers for a dashboard at /metrics (without it: error 501)
        # The prompt cache keeps old conversations in normal memory (default 8 GB). It
        # grows with every new conversation and is never given back: about 0.9 GB per
        # coding task (measured 2026-12-15). promptCacheMiB in config\limits.json.
        '--cache-ram', [string][int](Get-Limit 'promptCacheMiB')
    )
    # No "-ot" (--override-tensor) on purpose. Some models (Qwen4) have a big n-gram
    # ("engram") table, per_layer_token_embd. llama.cpp already keeps it in normal memory
    # and reads it from disk when needed (--lazy-mode auto). Any "-ot" turns off
    # llama.cpp's own sharing of the model between video card and normal memory ("fit"):
    # then it tries to put the whole model on the card. Checked 2026-12-19 with
    # llama-fit-params (b13171).
    if ("$gpuLayers" -match '^\d+$') { $arguments += @('-ngl', [string]$gpuLayers) }
    if ($flashAttention)            { $arguments += @('-fa', 'on') }

    # Image support: models that can see images come with an extra "mmproj" file
    # in the same folder. If there is one, load it too (the smallest, if several).
    $visionFile = Get-ChildItem (Split-Path $modelPath) -Filter '*mmproj*.gguf' -File |
                  Sort-Object Length | Select-Object -First 1
    if ($visionFile) { $arguments += @('--mmproj', "`"$($visionFile.FullName)`"") }

    # Speed-up helper file: -md is the file, --spec-type the kind of helper it is.
    # --spec-draft-n-max 1: the helper guesses only 1 word at a time (the default is 3).
    # When part of the model is in normal memory, checking many guesses is slow,
    # and for Chinese text most guesses are wrong. With 3 guesses Chinese answers
    # were 23% slower than with no speed-up; with 1 guess they are 6% faster.
    if ($specType) {
        $arguments += @('-md', "`"$draftPath`"", '--spec-type', $specType, '--spec-draft-n-max', '1')
    }

    $Model.Process = Start-Process -FilePath (Join-Path $engine.folder 'llama-server.exe') -ArgumentList $arguments `
        -WorkingDirectory $engine.folder -WindowStyle Hidden -PassThru `
        -RedirectStandardError $LogFile -RedirectStandardOutput $OutFile
    $Model.Engine = $engine.folder
    $Model.Name   = Split-Path $modelPath -Leaf
    $Model.Vision = [bool]$visionFile
    $Model.Draft  = $(if ($specType) { Split-Path $draftPath -Leaf } else { $null })
    $Model.Ready  = $false

    # Tell the other apps who started this model ($PID: this control server)
    $owner = @{ app = $App.title; appPid = $PID; pid = $Model.Process.Id; port = $ModelPort; model = $Model.Name }
    [IO.File]::WriteAllText($OwnerFile, ($owner | ConvertTo-Json))
}

# ---------- One model on the computer ----------

# Throws if a model that this app did not start is running. A model left
# behind by an app that is no longer open (it crashed, or was stopped by
# force) is stopped instead, so it does not block loading forever.
function Assert-NoOtherModel {
    foreach ($other in Find-OtherModels) {
        if ($other.leftBehind) {
            try { Stop-Process -Id $other.processId -Force -ErrorAction Stop } catch {}
            Wait-ProcessGone $other.processId
            Remove-Item -LiteralPath $OwnerFile -ErrorAction SilentlyContinue
            continue
        }
        throw "$($other.model) is loaded in $($other.app). This computer runs one model at a time: " +
              "eject it in $($other.app) first."
    }
}

# The running llama-servers this app did not start, each with who started it:
# @{ processId; app; model; leftBehind }. Only looks: stops nothing, so a page
# may ask it often ("Llama Chat has a model: Load is not possible now").
function Find-OtherModels {
    $servers = @(Get-CimInstance Win32_Process -Filter "Name = 'llama-server.exe'" -ErrorAction SilentlyContinue)
    foreach ($server in $servers) {
        $isOurs = $Model.Process -and -not $Model.Process.HasExited -and $server.ProcessId -eq $Model.Process.Id
        if ($isOurs) { continue }   # Stop-Model stops it

        # A llama-server that is stopping, or has stopped while some program still
        # holds a handle to it, stays in the process list for a while, with no
        # command line. It has given back its memory, so it does not count.
        if (-not $server.CommandLine) { continue }

        $owner = Get-ModelOwner $server
        $owner.processId = $server.ProcessId
        $owner
    }
}

# Waits up to 15 seconds until a stopped process has given back its memory.
# It asks Windows by number (CIM) instead of Wait-Process, because a process
# object kept here would keep the stopped process in the list.
function Wait-ProcessGone($processId) {
    for ($i = 0; $i -lt 30; $i++) {
        $process = Get-CimInstance Win32_Process -Filter "ProcessId = $processId" -ErrorAction SilentlyContinue
        if (-not $process -or -not $process.CommandLine) { return }
        Start-Sleep -Milliseconds 500
    }
}

# Who started a running llama-server: from bin\running-model.json, or else from
# its port. leftBehind: the app that started it is closed.
function Get-ModelOwner($server) {
    $commandLine = [string]$server.CommandLine
    $model = if ($commandLine -match '-m\s+"([^"]+)"') { Split-Path $Matches[1] -Leaf } else { 'A model' }
    $port  = if ($commandLine -match '--port\s+(\d+)') { [int]$Matches[1] } else { 0 }

    $file = $null
    try { $file = [IO.File]::ReadAllText($OwnerFile) | ConvertFrom-Json } catch {}
    if ($file -and [int]$file.pid -eq $server.ProcessId) {
        $appOpen = [bool](Get-Process -Id ([int]$file.appPid) -ErrorAction SilentlyContinue)
        return @{ app = [string]$file.app; model = $model; leftBehind = -not $appOpen }
    }
    # No note about it: maybe an older app, or llama-server started by hand. Never stop it.
    $app = switch ($port) { 8080 { 'Llama Chat' } 8081 { 'Llama Code' } default { 'another program' } }
    return @{ app = $app; model = $model; leftBehind = $false }
}

# Throws unless the path is a .gguf file inside the models folder. The page only
# offers models from there, so anything else is a mistake or a trick, and
# llama-server should not be handed a file from elsewhere on the computer.
function Assert-InModelsFolder($modelPath) {
    $modelsDir = [IO.Path]::GetFullPath((Get-ModelsDir)).TrimEnd('\')
    $full = [IO.Path]::GetFullPath([string]$modelPath)
    $inModels = $full.StartsWith($modelsDir + '\', [StringComparison]::OrdinalIgnoreCase)
    if (-not $inModels -or $full -notlike '*.gguf' -or -not (Test-Path -LiteralPath $full -PathType Leaf)) {
        throw "Only a model file (.gguf) in the models folder can be loaded: $modelsDir"
    }
}

# The kind of speed-up helper, from its file name, as llama-server's --spec-type
# calls it. Refuses files that are not in a helper folder (models\<author>\helper\<model>).
function Get-SpeedupType($draftPath) {
    $modelsDir = [IO.Path]::GetFullPath((Get-ModelsDir)).TrimEnd('\')
    $full = [IO.Path]::GetFullPath([string]$draftPath)
    $inModels = $full.StartsWith($modelsDir + '\', [StringComparison]::OrdinalIgnoreCase)
    if (-not $inModels -or -not (Test-InHelperFolder $full $modelsDir) -or $full -notlike '*.gguf' -or -not (Test-Path -LiteralPath $full)) {
        throw 'The speed-up file must be a helper file in a helper folder: models\<author>\helper\<model>.'
    }
    $name = Split-Path $full -Leaf
    if ($name -match '(?i)dflash2') { return 'draft-dflash2' }
    if ($name -match '(?i)dflash')  { return 'draft-dflash' }
    if ($name -match '(?i)mtp')     { return 'draft-mtp' }
    if ($name -match '(?i)draft')   { return 'draft-simple' }
    throw "$name is not a speed-up helper file."
}

function Stop-Model {
    if ($Model.Process -and -not $Model.Process.HasExited) {
        try {
            $Model.Process.Kill()
            $Model.Process.WaitForExit(5000) | Out-Null
        } catch {}
    }
    # Remove the note about who started the model, if it is about ours
    if ($Model.Process) {
        try {
            $file = [IO.File]::ReadAllText($OwnerFile) | ConvertFrom-Json
            if ([int]$file.pid -eq $Model.Process.Id) { Remove-Item -LiteralPath $OwnerFile -ErrorAction SilentlyContinue }
        } catch {}
    }
    $Model.Process = $null
    $Model.Engine  = $null
    $Model.Name    = $null
    $Model.Vision  = $false
    $Model.Draft   = $null
    $Model.Ready   = $false
}

# ---------- Status ----------

function Get-ModelStatus {
    $running = [bool]($Model.Process -and -not $Model.Process.HasExited)
    $crashed = [bool]($Model.Process -and $Model.Process.HasExited)

    # Ask llama-server if it has finished loading. Once it has, it stays ready,
    # so after that we don't need to ask again.
    if ($running -and -not $Model.Ready) { $Model.Ready = Test-ModelReady }

    return @{
        running = $running
        ready   = $running -and $Model.Ready
        crashed = $crashed
        model   = $Model.Name
        vision  = $Model.Vision
        draft   = $Model.Draft      # the speed-up helper file in use, or null
        noEngine = -not (Find-Engine)   # llama.cpp not installed yet (new computer)
    }
}

# Returns $true when llama-server answers "OK" on /health
function Test-ModelReady {
    try {
        $request = [System.Net.HttpWebRequest]::Create("http://127.0.0.1:$ModelPort/health")
        $request.Timeout = 600
        $response = $request.GetResponse()
        $ok = ($response.StatusCode -eq 200)
        $response.Close()
        return $ok
    } catch { return $false }
}

# Last 60 lines of llama-server's log (shown when loading fails)
function Get-LogTail {
    if (-not (Test-Path $LogFile)) { return '' }
    try {
        # Open with sharing, because llama-server may still be writing to it
        $stream = [IO.File]::Open($LogFile, 'Open', 'Read', 'ReadWrite')
        $reader = New-Object IO.StreamReader($stream)
        $text = $reader.ReadToEnd()
        $reader.Close()
    } catch { return '' }
    $lines = $text -split "`n"
    if ($lines.Count -gt 60) { $lines = $lines[-60..-1] }
    return ($lines -join "`n")
}
