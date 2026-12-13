# =====================================================================
#  ModelRunner: running a model in Llama Chat  (loaded by Server.ps1)
#
#  Starts llama-server.exe with the chosen model (port 8080), tells whether
#  it is ready, and stops it. One model at a time: loading another stops the
#  one before. The list of models is in ModelFiles.ps1.
#
#  Speed-up (speculative decoding): a small helper file (from
#  models\<author>\helper\<model>, downloaded in Llama Explore) guesses the next few words, and the big model
#  checks them all at once. Same answers, but faster when the guesses are right.
# =====================================================================

# Which llama.cpp runs the models is decided in Engine.ps1, each time a model
# is loaded (so a new build is used as soon as it is installed). On a new
# computer there is none until it is installed in Llama Explore.

$ModelPort   = 8080                                  # llama-server.exe listens here (web/js/api.js uses it too)
$LogFile     = Join-Path $DataDir 'server.log'       # llama-server's messages (shown if loading fails)
$OutFile      = Join-Path $DataDir 'server.out.log'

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
    $engine = Get-Engine   # with none installed: a message that says where to install it
    $specType = $null
    if ($draftPath) { $specType = Get-SpeedupType $draftPath }   # checks the file first
    Stop-Model
    $arguments = @(
        '-m', "`"$modelPath`"",
        '-c', [string][int]$contextSize,
        '--host', '127.0.0.1',
        '--port', [string]$ModelPort,
        '--jinja',          # use the model's own chat template (needed for tools)
        '--no-webui'        # we have our own page
    )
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
