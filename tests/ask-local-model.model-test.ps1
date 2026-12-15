# =====================================================================
#  tools\ask-local-model.ps1: says "no model" when none is loaded, then, with
#  the smallest model loaded in Llama Code's control server: -Check, a task
#  from a file with a non-English letter (UTF-8 both ways), and an answer
#  written to a file.
#
#  Loads the smallest model once. Close Llama Code first (port 8789), and eject
#  any model.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\ask-local-model.model-test.ps1
# =====================================================================

. (Join-Path $PSScriptRoot 'TestHelpers.ps1')

if (@(Get-LlamaServers).Count -gt 0) { throw 'A model is running. Eject it first.' }
$tool = Join-Path $StudioDir 'tools\ask-local-model.ps1'
$work = Join-Path $env:TEMP 'ask-local-model-test'
$utf8 = New-Object System.Text.UTF8Encoding $false
$code = $null
$keptRequests = Save-AppSettings 'Llama Code' 'data\requests.json'
try {
    New-Item -ItemType Directory -Force $work | Out-Null

    Write-Output '--- No model loaded'
    $output = & powershell -NoProfile -ExecutionPolicy Bypass -File $tool -Check
    Test-Check 'exit code 2' ($LASTEXITCODE -eq 2) "exit $LASTEXITCODE"
    Test-Check 'says NO MODEL' (($output -join ' ') -like '*NO MODEL*') ($output -join ' ')

    Write-Output '--- A model loaded in Llama Code'
    $code = Start-TestServer 'Llama Code'
    Test-Check 'load answers ok' ((Invoke-AppApi $code '/api/load' (New-TestLoad (Find-TestModel))).ok)
    $null = Wait-ModelReady $code

    $output = & powershell -NoProfile -ExecutionPolicy Bypass -File $tool -Check
    Test-Check '-Check: exit code 0' ($LASTEXITCODE -eq 0) "exit $LASTEXITCODE"
    Test-Check '-Check: names the model and its context' (($output -join ' ') -match 'Model: .+\.gguf, context 8192 tokens') ($output -join ' ')

    # "cafe" with an e-acute, made here so this file stays plain ASCII
    $word = 'caf' + [char]0x00E9
    $taskFile = Join-Path $work 'task.md'
    $answerFile = Join-Path $work 'answer.md'
    [IO.File]::WriteAllText($taskFile, "Reply with only this one word, nothing else: $word", $utf8)
    Remove-Item $answerFile -ErrorAction SilentlyContinue
    $output = & powershell -NoProfile -ExecutionPolicy Bypass -File $tool -TaskFile $taskFile -OutFile $answerFile -MaxTokens 50
    Test-Check 'task: exit code 0' ($LASTEXITCODE -eq 0) ($output -join ' ')
    Test-Check 'task: the answer file is there' (Test-Path $answerFile)
    $answer = if (Test-Path $answerFile) { [IO.File]::ReadAllText($answerFile, $utf8) } else { '' }
    Test-Check 'task: the word came back, letter for letter (UTF-8 both ways)' ($answer -match $word) $answer
    Test-Check 'task: says how many tokens and seconds' (($output -join ' ') -match 'wrote \d+ in [\d.]+ s') ($output -join ' ')

    Write-Output '--- Too big for the context'
    # In a file: a command line this long is refused by Windows
    $bigFile = Join-Path $work 'big.md'
    [IO.File]::WriteAllText($bigFile, ('word ' * 8000), $utf8)
    $output = & powershell -NoProfile -ExecutionPolicy Bypass -File $tool -TaskFile $bigFile -MaxTokens 100
    Test-Check 'a task bigger than the context is refused before sending' ($LASTEXITCODE -eq 1 -and ($output -join ' ') -like '*TOO BIG*') ($output -join ' ')
} finally {
    if ($code) { Stop-TestServer $code }
    Restore-AppSettings $keptRequests
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
Complete-Test
