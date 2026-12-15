# =====================================================================
#  tools\give-assignment.ps1: says "no model" when none is loaded; then, with
#  the smallest model loaded in Llama Code's control server: -Check, an
#  assignment from a file with a non-English letter (UTF-8 both ways), its log
#  (task, answer, numbers), a review added to the log, "NO ANSWER" when thinking
#  uses every token, and a task too big for the context.
#  Logs go to a temporary folder (ASSIGNMENT_LOG_DIR), never Llama Code\logs.
#
#  Loads the smallest model once. Close Llama Code first (port 8789), and eject
#  any model.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\give-assignment.model-test.ps1
# =====================================================================

. (Join-Path $PSScriptRoot 'TestHelpers.ps1')

if (@(Get-LlamaServers).Count -gt 0) { throw 'A model is running. Eject it first.' }
$tool = Join-Path $StudioDir 'tools\give-assignment.ps1'
$work = Join-Path $env:TEMP 'give-assignment-test'
$env:ASSIGNMENT_LOG_DIR = Join-Path $work 'logs'
$utf8 = New-Object System.Text.UTF8Encoding $false
$code = $null
$keptRequests = Save-AppSettings 'Llama Code' 'data\requests.json'

function Invoke-Tool { return (& powershell -NoProfile -ExecutionPolicy Bypass -File $tool @args) }

try {
    New-Item -ItemType Directory -Force $work | Out-Null

    Write-Output '--- No model loaded'
    $output = Invoke-Tool -Check
    Test-Check 'exit code 2' ($LASTEXITCODE -eq 2) "exit $LASTEXITCODE"
    Test-Check 'says NO MODEL' (($output -join ' ') -like '*NO MODEL*') ($output -join ' ')

    Write-Output '--- A model loaded in Llama Code'
    $code = Start-TestServer 'Llama Code'
    Test-Check 'load answers ok' ((Invoke-AppApi $code '/api/load' (New-TestLoad (Find-TestModel))).ok)
    $null = Wait-ModelReady $code
    $output = Invoke-Tool -Check
    Test-Check '-Check: names the model and its context' ($LASTEXITCODE -eq 0 -and ($output -join ' ') -match 'Model: .+\.gguf, context 8192 tokens') ($output -join ' ')

    Write-Output '--- An assignment'
    # "cafe" with an e-acute, made here so this file stays plain ASCII
    $word = 'caf' + [char]0x00E9
    $taskFile = Join-Path $work 'task.md'
    [IO.File]::WriteAllText($taskFile, "Reply with only this one word, nothing else: $word", $utf8)
    $output = Invoke-Tool -Name 'say-word' -TaskFile $taskFile -MaxTokens 50
    $text = $output -join "`n"
    Test-Check 'exit code 0' ($LASTEXITCODE -eq 0) $text
    Test-Check 'the answer is printed, letter for letter (UTF-8 both ways)' ($text -match "--- Answer\s+$word") $text
    $logName = if ($text -match 'Log: (\S+\.md)') { $Matches[1] } else { '' }
    $logPath = Join-Path $env:ASSIGNMENT_LOG_DIR $logName
    Test-Check 'the log is named <date>-<name>.md' ($logName -match '^\d{4}-\d{2}-\d{2}-\d{4}-say-word\.md$') $logName
    $log = if ($logName -and (Test-Path $logPath)) { [IO.File]::ReadAllText($logPath, $utf8) } else { '' }
    Test-Check 'the log has the model, the task and the answer' ($log -match 'Model: .+\.gguf' -and $log -match "## Task\s+Reply with only" -and $log -match "## Answer\s+$word") $log
    Test-Check 'the log has the numbers' ($log -match 'Result: read \d+ tokens, wrote \d+ in') $log

    Write-Output '--- The review'
    $reviewFile = Join-Path $work 'review.md'
    [IO.File]::WriteAllText($reviewFile, 'Correct.', $utf8)
    $output = Invoke-Tool -Log $logName -ReviewFile $reviewFile
    Test-Check 'review: exit code 0' ($LASTEXITCODE -eq 0) ($output -join ' ')
    $log = if (Test-Path $logPath) { [IO.File]::ReadAllText($logPath, $utf8) } else { '' }
    Test-Check 'the review is at the end of the log' ($log -match '## Review \(by Claude\)\s+Correct\.\s*$') $log

    Write-Output '--- Thinking that uses every token'
    [IO.File]::WriteAllText($taskFile, 'Explain how a hash map works.', $utf8)
    $output = Invoke-Tool -Name 'think' -TaskFile $taskFile -Think -MaxTokens 20
    Test-Check 'no answer text: exit code 1 and "NO ANSWER"' ($LASTEXITCODE -eq 1 -and ($output -join ' ') -like '*NO ANSWER*') ($output -join ' ')
    Test-Check 'a log is written for it too' (@(Get-ChildItem $env:ASSIGNMENT_LOG_DIR -Filter '*-think.md').Count -eq 1)

    Write-Output '--- Too big for the context'
    [IO.File]::WriteAllText($taskFile, ('word ' * 8000), $utf8)
    $output = Invoke-Tool -Name 'too-big' -TaskFile $taskFile -MaxTokens 100
    Test-Check 'a task bigger than the context is refused before sending' ($LASTEXITCODE -eq 1 -and ($output -join ' ') -like '*TOO BIG*') ($output -join ' ')
} finally {
    if ($code) { Stop-TestServer $code }
    Restore-AppSettings $keptRequests
    Remove-Item Env:\ASSIGNMENT_LOG_DIR
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
Complete-Test
