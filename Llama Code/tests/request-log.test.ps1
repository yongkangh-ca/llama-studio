# =====================================================================
#  RequestLog.ps1: reading the answers from llama-server's log.
#  No server and no model: it reads made-up log lines (copied from a real
#  log) in a temporary folder. Never touches the app's data folder.
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Code\tests\request-log.test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

# What RequestLog.ps1 needs from Server.ps1 and ModelRunner.ps1, in a temporary folder
$DataDir = Join-Path $env:TEMP "llama-studio-request-log-$PID"
New-Item -ItemType Directory -Force $DataDir | Out-Null
$LogFile = Join-Path $DataDir 'server.log'
# Any running process will do as "llama-server": only its Id and StartTime are used
$Model = @{ Process = (Get-Process -Id $PID); Name = 'Test-Model-Q4.gguf' }
# Get-Limit as Server.ps1 has it, from Llama Code's real config\limits.json
$Limits = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\config\limits.json')) | ConvertFrom-Json
function Get-Limit([string]$name) { return $Limits.$name }
. (Join-Path $PSScriptRoot '..\server\RequestLog.ps1')

# Lines as llama-server writes them (two answers; the second mostly from the cache)
$firstPart = @'
0.09.124.576 I srv    load_model: initializing, n_slots = 4, n_ctx_slot = 8192, kv_unified = 'true'
0.09.716.300 I slot       select: id  0 | task -1 | selected slot by LRU, n_tokens = 0, t_last = -1
0.09.716.349 I slot launch_slot_: id  0 | task 1 | processing task, is_child = 0
0.12.183.455 I slot print_timing: id  0 | task 1 | prompt eval time =    2312.16 ms /  1236 tokens (    1.87 ms per token,   534.56 tokens per second)
0.12.183.461 I slot print_timing: id  0 | task 1 |        eval time =     154.91 ms /     7 tokens (   25.82 ms per token,    38.73 tokens per second)
0.12.183.461 I slot print_timing: id  0 | task 1 |       total time =    2467.07 ms /  1243 tokens
0.12.183.498 I slot      release: id  0 | task 1 | stop processing: n_tokens = 1242, truncated = 0
0.12.190.835 I slot       select: id  0 | task -1 | selected slot by LCP similarity, f_sim_best = 1.000 (> 0.100 thold), f_keep = 0.995
0.12.191.000 I slot launch_slot_: id  0 | task 12 | processing task, is_child = 0
0.12.434.543 I slot print_timing: id  0 | task 12 | prompt eval time =      81.19 ms /     4 tokens (   20.30 ms per token,    49.27 tokens per second)
0.12.434.548 I slot print_timing: id  0 | task 12 |        eval time =     162.24 ms /     7 tokens (   23.18 ms per token,    43.15 tokens per second)
0.12.434.549 I slot print_timing: id  0 | task 12 |       total time =     243.43 ms /    11 tokens
0.12.434.5
'@
# The rest of the last line comes in a second read: a line cut in half must not be lost
$secondPart = @'
82 I slot      release: id  0 | task 12 | stop processing: n_tokens = 1243, truncated = 0
1.05.000.000 I slot launch_slot_: id  0 | task 30 | processing task, is_child = 0
'@

try {
    [IO.File]::WriteAllText($LogFile, $firstPart.Replace("`r`n", "`n"))
    Update-RequestLog
    $requests = @(Get-RequestHistory)
    Test-Check 'the first answer is read; the second is not finished yet' ($requests.Count -eq 1) "count=$($requests.Count)"

    [IO.File]::AppendAllText($LogFile, $secondPart.Replace("`r`n", "`n"))
    Update-RequestLog
    $requests = @(Get-RequestHistory)
    Test-Check 'the second answer is read after the rest of its line came' ($requests.Count -eq 2) "count=$($requests.Count)"

    $first = $requests[0]
    Test-Check 'first answer: tokens read and written' ($first.readTokens -eq 1236 -and $first.writtenTokens -eq 7) "read=$($first.readTokens) written=$($first.writtenTokens)"
    Test-Check 'first answer: the speeds llama-server gives' ($first.readPerSecond -eq 534.6 -and $first.writePerSecond -eq 38.7) "read/s=$($first.readPerSecond) write/s=$($first.writePerSecond)"
    Test-Check 'first answer: nothing from the cache' ($first.cachedTokens -eq 0) "cached=$($first.cachedTokens)"
    Test-Check 'first answer: seconds and model name' ($first.seconds -eq 2.47 -and $first.model -eq 'Test-Model-Q4.gguf') "seconds=$($first.seconds)"
    $expectedTime = $Model.Process.StartTime.AddSeconds(12.183).ToString('yyyy-MM-dd HH:mm:ss')
    Test-Check 'first answer: the time is the start time plus the log time' ($first.at -eq $expectedTime) "at=$($first.at) expected=$expectedTime"

    $second = $requests[1]
    Test-Check 'second answer: most of it from the cache (1232, to one token)' ($second.cachedTokens -in 1232, 1233 -and $second.readTokens -eq 4) "cached=$($second.cachedTokens) read=$($second.readTokens)"
    Test-Check 'second answer: context after it' ($second.contextTokens -eq 1243)

    # Nothing new in the log: nothing is added again
    Update-RequestLog
    Test-Check 'reading again adds nothing' (@(Get-RequestHistory).Count -eq 2)

    # Only the last $KeepRequests are kept ("keepRequests" in config\limits.json)
    $more = $KeepRequests + 10
    $many = @()
    foreach ($i in 1..$more) { $many += [ordered]@{ at = "2026-01-01 00:00:$i"; readTokens = $i } }
    Add-Requests $many
    $kept = @(Get-RequestHistory)
    Test-Check 'only the last keepRequests answers are kept' ($kept.Count -eq $KeepRequests -and $kept[-1].readTokens -eq $more) "count=$($kept.Count)"

    # A new llama-server: its log starts again from the beginning
    $Model.Process = Get-Process -Id ((Get-CimInstance Win32_Process -Filter "ProcessId=$PID").ParentProcessId)
    [IO.File]::WriteAllText($LogFile, $firstPart.Replace("`r`n", "`n"))
    Update-RequestLog
    Test-Check 'a new model: its log is read from the start' (@(Get-RequestHistory).Count -eq $KeepRequests -and @(Get-RequestHistory)[-1].readTokens -eq 1236)
} finally {
    Remove-Item -Recurse -Force $DataDir
}

Complete-Test
