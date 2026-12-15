# =====================================================================
#  Gives an assignment to the model loaded in Llama Code (port 8081) and keeps
#  a log the user can read: one file per assignment in Llama Code\logs\
#  (<date>-<name>.md) with the task, the answer and, later, the review.
#  For AI helpers (the skill .claude\skills\local-model-helper). It never
#  loads, ejects or changes a model: the user loads one in Llama Code.
#
#  Run (from the Llama Studio folder):
#    powershell -NoProfile -ExecutionPolicy Bypass -File tools\give-assignment.ps1 -Check
#        is a model loaded? Prints its name and context length.
#    powershell -NoProfile -ExecutionPolicy Bypass -File tools\give-assignment.ps1 -Name format-size -TaskFile task.md
#        sends the task (a UTF-8 text file), prints the answer and writes the log.
#        Prints the log's name for the review.
#    powershell -NoProfile -ExecutionPolicy Bypass -File tools\give-assignment.ps1 -Log 2026-12-15-1710-format-size.md -ReviewFile review.md
#        adds your review to that log.
#  More: -Think (let the model think first: better, slower; small models may think
#  until -MaxTokens and write nothing), -MaxTokens 4096, -TimeoutMinutes 15.
#
#  Exit codes: 0 done, 2 no model loaded, 1 another error (also: no answer text).
# =====================================================================

param(
    [switch]$Check,
    [string]$Name,
    [string]$TaskFile,
    [string]$Log,
    [string]$ReviewFile,
    [switch]$Think,
    [int]$MaxTokens = 4096,
    [int]$TimeoutMinutes = 15
)

$ErrorActionPreference = 'Stop'
$Utf8 = New-Object System.Text.UTF8Encoding $false   # no BOM
$StudioDir = Split-Path -Parent $PSScriptRoot
# Llama Code's model port, from its config (not written into this script)
$codeApp = [IO.File]::ReadAllText((Join-Path $StudioDir 'Llama Code\config\app.json')) | ConvertFrom-Json
$BaseUrl = "http://127.0.0.1:$($codeApp.modelPort)"
# The logs. Tests use another folder (ASSIGNMENT_LOG_DIR), so they never mix with the real logs.
$LogDir = if ($env:ASSIGNMENT_LOG_DIR) { $env:ASSIGNMENT_LOG_DIR } else { Join-Path $StudioDir 'Llama Code\logs' }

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
    try { $response = $request.GetResponse() }
    catch [System.Net.WebException] {
        # A 400 or 500 answer: llama-server says why in the body, e.g. "the request exceeds
        # the available context". Without it the error says only "(400) Bad Request".
        if (-not $_.Exception.Response) { throw }
        $reader = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream(), $Utf8)
        throw "$($_.Exception.Message) $($reader.ReadToEnd())"
    }
    try {
        $reader = New-Object System.IO.StreamReader($response.GetResponseStream(), $Utf8)
        return ($reader.ReadToEnd() | ConvertFrom-Json)
    } finally { $response.Close() }
}

function Read-TextFile([string]$path) { return [IO.File]::ReadAllText((Resolve-Path $path).Path, $Utf8) }

# --- The review: add it to the end of the assignment's log
if ($ReviewFile) {
    $logPath = Join-Path $LogDir ([IO.Path]::GetFileName($Log))
    if (-not $Log -or -not (Test-Path $logPath)) { Write-Output "Give -Log: the log name the assignment printed (in $LogDir)."; exit 1 }
    $review = Read-TextFile $ReviewFile
    [IO.File]::AppendAllText($logPath, "`n## Review (by Claude)`n`n$($review.Trim())`n", $Utf8)
    Write-Output "Review added: $logPath"
    exit 0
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

# --- The assignment
if ($Name -notmatch '^[a-z0-9-]+$') { Write-Output 'Give -Name: small letters, digits and "-" only, e.g. format-size.'; exit 1 }
if (-not $TaskFile) { Write-Output 'Give -TaskFile: the assignment, a UTF-8 text file.'; exit 1 }
$task = Read-TextFile $TaskFile
# A rough size check: about 3 characters per token for code and English, but about one
# token per character for other scripts (Chinese, for example)
$otherChars = [regex]::Matches($task, '[^\x00-\x7F]').Count
$guessTokens = [int](($task.Length - $otherChars) / 3) + $otherChars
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
$logName = $started.ToString('yyyy-MM-dd-HHmm') + "-$Name.md"
$logPath = Join-Path $LogDir $logName
New-Item -ItemType Directory -Force $LogDir | Out-Null
$header = "# $Name`n`n- Given: $($started.ToString('yyyy-MM-dd HH:mm'))`n- Model: $modelName`n"

# The log is written in every case, so a failed assignment can be read too
function Write-Log([string]$result, [string]$answerText) {
    $text = "$header- Result: $result`n`n## Task`n`n$($task.Trim())`n`n## Answer`n`n$($answerText.Trim())`n"
    [IO.File]::WriteAllText($logPath, $text, $Utf8)
}

try {
    $answer = Send-ModelRequest '/v1/chat/completions' 'POST' $body ($TimeoutMinutes * 60000)
} catch {
    Write-Log 'failed' "(no answer: $($_.Exception.Message))"
    Write-Output "FAILED: $($_.Exception.Message)"
    Write-Output "Log: $logName"
    exit 1
}
$seconds = [math]::Round(((Get-Date) - $started).TotalSeconds, 1)
$text = [string]$answer.choices[0].message.content
$why = [string]$answer.choices[0].finish_reason
$written = [int]$answer.usage.completion_tokens
$numbers = "read $($answer.usage.prompt_tokens) tokens, wrote $written in $seconds s, stopped because: $why"

# No answer text: with -Think the model can spend every token on thinking.
# Say so instead of taking an empty answer as done.
if (-not $text.Trim()) {
    $thought = [string]$answer.choices[0].message.reasoning_content
    $problem = if ($thought) { "the model only thought ($written tokens). Try without -Think, or a bigger -MaxTokens." }
               else { "the model wrote nothing ($numbers)." }
    Write-Log "no answer ($numbers)" "(no answer: $problem)"
    Write-Output "NO ANSWER: $problem"
    Write-Output "Log: $logName"
    exit 1
}

Write-Log $numbers $text
Write-Output '--- Answer'
Write-Output $text
Write-Output '---'
Write-Output ($numbers.Substring(0, 1).ToUpper() + $numbers.Substring(1))
# "length" means the answer was cut off at -MaxTokens
if ($why -eq 'length') { Write-Output 'WARNING: the answer was cut off. Give a bigger -MaxTokens or a smaller task.' }
Write-Output "Log: $logName  (add the review: -Log $logName -ReviewFile review.md)"
exit 0
