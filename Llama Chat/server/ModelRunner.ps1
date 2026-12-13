# =====================================================================
#  ModelRunner: running a model in Llama Chat  (loaded by Server.ps1)
#
#  Starts llama-server.exe with the chosen model (port 8080), tells whether
#  it is ready, and stops it. One model at a time: loading another stops the
#  one before. The list of models is in ModelFiles.ps1.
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
    Ready   = $false   # has it finished loading?
    Engine  = $null    # the llama.cpp folder it runs from
}

# ---------- Starting and stopping ----------

function Start-Model($modelPath, $contextSize, $gpuLayers, $flashAttention) {
    $engine = Get-Engine   # with none installed: a message that says where to install it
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

    $Model.Process = Start-Process -FilePath (Join-Path $engine.folder 'llama-server.exe') -ArgumentList $arguments `
        -WorkingDirectory $engine.folder -WindowStyle Hidden -PassThru `
        -RedirectStandardError $LogFile -RedirectStandardOutput $OutFile
    $Model.Engine = $engine.folder
    $Model.Name   = Split-Path $modelPath -Leaf
    $Model.Vision = [bool]$visionFile
    $Model.Ready  = $false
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
