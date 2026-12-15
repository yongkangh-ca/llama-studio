# =====================================================================
#  Gives one task to the model loaded in Llama Code (port 8081) and saves its answer.
#  For AI helpers that hand simple work to the local model (see the skill
#  .claude\skills\local-model-helper). It never loads, ejects or changes a model:
#  the user loads one in Llama Code.
#
#  Run (from the Llama Studio folder):
#    powershell -NoProfile -ExecutionPolicy Bypass -File tools\ask-local-model.ps1 -Check
#        is a model loaded? Prints its name and context length.
#    powershell -NoProfile -ExecutionPolicy Bypass -File tools\ask-local-model.ps1 -TaskFile task.md -OutFile answer.md
#        sends the task (a UTF-8 text file) and writes the answer to answer.md
#  More: -Prompt "..." (a short task instead of a file), -Think (let the model think
#  first: better, slower), -MaxTokens 4096, -TimeoutMinutes 15.
#
#  Exit codes: 0 answered, 2 no model loaded, 1 another error.
# =====================================================================

param(
    [switch]$Check,
    [string]$TaskFile,
    [string]$Prompt,
    [string]$OutFile,
    [switch]$Think,
    [int]$MaxTokens = 4096,
    [int]$TimeoutMinutes = 15
)

$ErrorActionPreference = 'Stop'
$Utf8 = New-Object System.Text.UTF8Encoding $false   # no BOM
# Llama Code's model port, from its config (not written into this script)
$StudioDir = Split-Path -Parent $PSScriptRoot
$codeApp = [IO.File]::ReadAllText((Join-Path $StudioDir 'Llama Code\config\app.json')) | ConvertFrom-Json
$BaseUrl = "http://127.0.0.1:$($codeApp.modelPort)"

# One HTTP request. PowerShell 5.1's Invoke-RestMethod can read UTF-8 answers wrong,
# so the bytes are sent and read as UTF-8 here. Returns the answer as an object.
function Send-ModelRequest([string]$path, [string]$method = 'GET', [string]$json = $null, [int]$timeoutMs = 5000) {
    $request = [System.Net.HttpWebRequest]::Create("$BaseUrl$path")
    $request.Method = $method
    $request.Timeout = $timeoutMs
    $request.ReadWriteTimeout = $timeoutMs
    if ($json) {
        $bytes = $Utf8.GetBytes($json)
        $request.ContentType = 'application/json'
        $request.ContentLength = $bytes.Length
        $stream = $request.GetRequestStream()
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Close()
    }
    $response = $request.GetResponse()
    try {
        $reader = New-Object System.IO.StreamReader($response.GetResponseStream(), $Utf8)
        return ($reader.ReadToEnd() | ConvertFrom-Json)
    } finally { $response.Close() }
}

# --- Is a model loaded and ready? (/health answers 200 only when it is)
try {
    $null = Send-ModelRequest '/health'
    $props = Send-ModelRequest '/props'
} catch {
    Write-Output "NO MODEL: nothing answers on $BaseUrl. Ask the user to load a model in Llama Code."
    exit 2
}
$modelName = Split-Path ([string]$props.model_path) -Leaf
$contextSize = [int]$props.default_generation_settings.n_ctx
Write-Output "Model: $modelName, context $contextSize tokens"
if ($Check) { exit 0 }

# --- The task
if ($TaskFile) { $task = [IO.File]::ReadAllText((Resolve-Path $TaskFile).Path, $Utf8) }
elseif ($Prompt) { $task = $Prompt }
else { Write-Output 'Give -TaskFile or -Prompt.'; exit 1 }
# A rough size check: about 3 characters per token for code and English
$guessTokens = [int]($task.Length / 3)
if ($guessTokens + $MaxTokens -gt $contextSize) {
    Write-Output "TOO BIG: the task is about $guessTokens tokens, plus $MaxTokens for the answer, but the context is $contextSize. Make the task smaller."
    exit 1
}

$body = @{
    messages    = @(@{ role = 'user'; content = $task })
    max_tokens  = $MaxTokens
    temperature = 0.2      # low: the same task should get much the same answer
    chat_template_kwargs = @{ enable_thinking = [bool]$Think }
} | ConvertTo-Json -Depth 6

$started = Get-Date
try {
    $answer = Send-ModelRequest '/v1/chat/completions' 'POST' $body ($TimeoutMinutes * 60000)
} catch {
    Write-Output "FAILED: $($_.Exception.Message)"
    exit 1
}
$seconds = [math]::Round(((Get-Date) - $started).TotalSeconds, 1)
$text = [string]$answer.choices[0].message.content
$why = [string]$answer.choices[0].finish_reason
$written = [int]$answer.usage.completion_tokens

if ($OutFile) {
    # PowerShell's folder, not .NET's: they can differ for a relative path
    $outPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
    [IO.File]::WriteAllText($outPath, $text, $Utf8)
    Write-Output "Answer written to $OutFile"
} else {
    Write-Output '--- Answer'
    Write-Output $text
    Write-Output '---'
}
Write-Output "Read $($answer.usage.prompt_tokens) tokens, wrote $written in $seconds s. Stopped because: $why"
# "length" means the answer was cut off at -MaxTokens
if ($why -eq 'length') { Write-Output 'WARNING: the answer was cut off. Give a bigger -MaxTokens or a smaller task.' }
exit 0
