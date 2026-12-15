# =====================================================================
#  tools\give-assignment.ps1: says "no model" when none is loaded; then, with the
#  smallest model loaded in Llama Code's control server, gives a tiny assignment
#  through OpenCode in the sandbox: the folder, task.md and answer.md are there,
#  the session is listed in the homework folder, a review is saved, and each
#  step is a commit. Uses a folder ~/projects/homework-test-<number> (HOMEWORK_FOLDER),
#  never the real homework, and removes it and its sessions at the end.
#
#  Needs the sandbox agent-sandbox with OpenCode. Loads the smallest model once.
#  Close Llama Code first (port 8789), and eject any model.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\give-assignment.model-test.ps1
# =====================================================================

. (Join-Path $PSScriptRoot 'TestHelpers.ps1')

if (@(Get-LlamaServers).Count -gt 0) { throw 'A model is running. Eject it first.' }
$tool = Join-Path $StudioDir 'tools\give-assignment.ps1'
# A new name each run: OpenCode remembers a folder path as the project it was first
# (see mistake_note.md), so a rebuilt folder at the same path would list no sessions
$testName = "homework-test-$(Get-Random -Maximum 1000000)"
$env:HOMEWORK_FOLDER = $testName
$testUnc = "\\wsl.localhost\agent-sandbox\home\agent\projects\$testName"
$work = Join-Path $env:TEMP 'give-assignment-test'
$utf8 = New-Object System.Text.UTF8Encoding $false
$code = $null

# A command in the sandbox, in the test folder (fixed text only, no user input)
function Invoke-TestSandbox([string]$command) {
    $env:WSL_UTF8 = '1'
    return (& wsl.exe -d agent-sandbox -- bash -l -c "cd ~/projects/$testName 2>/dev/null && $command < /dev/null 2>&1")
}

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
    Test-Check '-Check: names the model' ($LASTEXITCODE -eq 0 -and ($output -join ' ') -match 'Model: .+\.gguf') ($output -join ' ')

    Write-Output '--- An assignment'
    $taskFile = Join-Path $work 'task.md'
    [IO.File]::WriteAllText($taskFile, "Write the word ok into the answer file. Nothing else.", $utf8)
    $output = & powershell -NoProfile -ExecutionPolicy Bypass -File $tool -Name 'say-ok' -TaskFile $taskFile -TimeoutMinutes 10
    $text = $output -join "`n"
    Test-Check 'exit code 0' ($LASTEXITCODE -eq 0) $text
    $folder = if ($text -match 'Folder: ([a-z0-9-]+)') { $Matches[1] } else { '' }
    Test-Check 'prints the folder name' ($folder -like '*-say-ok') $text
    Test-Check 'task.md is in the folder' (Test-Path (Join-Path $testUnc "$folder\task.md"))
    Test-Check 'answer.md is in the folder' (Test-Path (Join-Path $testUnc "$folder\answer.md"))
    Test-Check 'the answer is printed' ($text -match '(?i)--- answer\.md[\s\S]*ok') $text
    $sessions = (Invoke-TestSandbox 'opencode session list') -join ' '
    Test-Check 'the session is listed in the homework folder, with its name' ($sessions -match 'say-ok') $sessions

    Write-Output '--- The review'
    $reviewFile = Join-Path $work 'review.md'
    [IO.File]::WriteAllText($reviewFile, 'Correct.', $utf8)
    $output = & powershell -NoProfile -ExecutionPolicy Bypass -File $tool -Folder $folder -ReviewFile $reviewFile
    Test-Check 'review: exit code 0' ($LASTEXITCODE -eq 0) ($output -join ' ')
    Test-Check 'review.md is in the folder' (Test-Path (Join-Path $testUnc "$folder\review.md"))
    $history = (Invoke-TestSandbox 'git log --format=%s') -join '|'
    Test-Check 'a commit for each step: start, task, answer, review' ($history -eq "$folder`: review|$folder`: answer|$folder`: task|start") $history
} finally {
    if ($code) { Stop-TestServer $code }
    Restore-AppSettings $keptRequests
    # Remove the test sessions, then the test folder
    foreach ($line in @(Invoke-TestSandbox 'opencode session list')) {
        if ($line -match '^(ses_\S+)') { $null = Invoke-TestSandbox "opencode session delete $($Matches[1])" }
    }
    $env:WSL_UTF8 = '1'
    $null = & wsl.exe -d agent-sandbox -- bash -c "rm -rf ~/projects/$testName"
    Remove-Item Env:\HOMEWORK_FOLDER
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
Complete-Test
