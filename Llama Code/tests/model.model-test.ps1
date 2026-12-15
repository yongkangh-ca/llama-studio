# =====================================================================
#  Llama Code's model, through its control server: load, what the model is
#  doing (/api/status "activity": working, context used), the dashboard (the
#  answers read from the log, cache reuse), eject, and a model that fails to
#  start (the crash message and the log). The user's data\requests.json is
#  kept and put back.
#
#  Loads the smallest model once. Close Llama Code first (port 8789), and eject
#  any model.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Code\tests\model.model-test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

if (@(Get-LlamaServers).Count -gt 0) { throw 'A model is running. Eject it first.' }
$badModel = Join-Path $env:TEMP 'llama-code-test-not-a-model.gguf'
$code = $null
$request = $null
$keptRequests = Save-AppSettings 'Llama Code' 'data\requests.json'
try {
    Remove-Item (Join-Path (Get-AppInfo 'Llama Code').folder 'data\requests.json') -ErrorAction SilentlyContinue
    $code = Start-TestServer 'Llama Code'

    Write-Output '--- Load'
    Test-Check 'load answers ok' ((Invoke-AppApi $code '/api/load' (New-TestLoad (Find-TestModel))).ok)
    $status = Wait-ModelReady $code
    Test-Check 'activity: the context size is the one asked for' ($status.activity.contextSize -eq 8192) "$($status.activity | ConvertTo-Json -Compress)"
    Test-Check 'activity: not working yet' ($status.activity.working -eq $false)

    Write-Output '--- A request, as a coding agent would send it'
    # In the background, so the test can watch the model work
    $request = Start-Job -ArgumentList $code.modelPort -ScriptBlock {
        param($port)
        $body = @{ messages = @(@{ role = 'user'; content = 'Write the numbers from 1 to 150, separated by commas.' })
                   max_tokens = 600; chat_template_kwargs = @{ enable_thinking = $false } } | ConvertTo-Json -Depth 5
        Invoke-RestMethod "http://127.0.0.1:$port/v1/chat/completions" -Method Post -Body $body -ContentType 'application/json'
    }
    $sawWorking = $false
    $sawWriting = $false
    for ($i = 0; $i -lt 120 -and -not $sawWriting; $i++) {
        $activity = (Invoke-AppApi $code '/api/dashboard').activity
        if ($activity.working) { $sawWorking = $true }
        if ($activity.phase -eq 'writing' -and $activity.written -gt 0) { $sawWriting = $true }
        if (-not $sawWriting) { Start-Sleep -Milliseconds 250 }
    }
    Test-Check 'activity: working while it answers' $sawWorking
    Test-Check 'dashboard: the phase is "writing" while it writes the answer' $sawWriting
    $answer = Receive-Job $request -Wait
    Test-Check 'the model answered' ([bool]$answer.choices[0].message.content)
    $status = Invoke-AppApi $code '/api/status'
    Test-Check 'activity: not working after the answer' ($status.activity.working -eq $false)
    Test-Check 'activity: some context is used now' ($status.activity.contextUsed -gt 0) "contextUsed=$($status.activity.contextUsed)"

    Write-Output '--- The dashboard'
    # llama-server writes its log lines a moment after the answer: wait for them
    function Wait-DashboardAnswers([int]$count) {
        for ($i = 0; $i -lt 20; $i++) {
            $info = Invoke-AppApi $code '/api/dashboard'
            if (@($info.requests).Count -ge $count) { break }
            Start-Sleep -Milliseconds 250
        }
        return $info
    }
    $dashboard = Wait-DashboardAnswers 1
    $requests = @($dashboard.requests)
    Test-Check 'dashboard: the answer is in the history' ($requests.Count -eq 1) "count=$($requests.Count)"
    $first = $requests[-1]
    Test-Check 'dashboard: written tokens match what the model said' ($first.writtenTokens -eq $answer.usage.completion_tokens) "log=$($first.writtenTokens) usage=$($answer.usage.completion_tokens)"
    Test-Check 'dashboard: read tokens match what the model said' ($first.readTokens -eq $answer.usage.prompt_tokens) "log=$($first.readTokens) usage=$($answer.usage.prompt_tokens)"
    Test-Check 'dashboard: speeds and seconds are known' ($first.writePerSecond -gt 0 -and $first.readPerSecond -gt 0 -and $first.seconds -gt 0) ($first | ConvertTo-Json -Compress)
    Test-Check 'dashboard: computer memory and llama-server memory' ($dashboard.computer.totalMemory -gt 0 -and $dashboard.modelMemory -gt 0) "modelMemory=$($dashboard.modelMemory)"

    # The same request again: most of it comes from the cache
    $body = @{ messages = @(@{ role = 'user'; content = 'Write the numbers from 1 to 150, separated by commas.' })
               max_tokens = 20; chat_template_kwargs = @{ enable_thinking = $false } } | ConvertTo-Json -Depth 5
    $again = Invoke-RestMethod "http://127.0.0.1:$($code.modelPort)/v1/chat/completions" -Method Post -Body $body -ContentType 'application/json'
    $second = @((Wait-DashboardAnswers 2).requests)[-1]
    $cachedByModel = [int]$again.usage.prompt_tokens_details.cached_tokens
    # As the Connection part says: any key and any model name work (llama-server checks neither)
    $otherTool = @{ model = 'openai/some-other-name'; max_tokens = 5; messages = @(@{ role = 'user'; content = 'Say OK.' })
                    chat_template_kwargs = @{ enable_thinking = $false } } | ConvertTo-Json -Depth 5
    $toolAnswer = Invoke-RestMethod "http://127.0.0.1:$($code.modelPort)/v1/chat/completions" -Method Post -Body $otherTool `
        -ContentType 'application/json' -Headers @{ Authorization = 'Bearer local' }
    Test-Check 'connection: any key and model name are answered' ([bool]$toolAnswer.choices[0].message)
    Test-Check 'dashboard: the second answer came from the cache (to one token)' ($second.cachedTokens -gt 0 -and [Math]::Abs($second.cachedTokens - $cachedByModel) -le 1) "log=$($second.cachedTokens) usage=$cachedByModel"

    Write-Output '--- Eject'
    Invoke-AppApi $code '/api/unload' | Out-Null
    $status = Invoke-AppApi $code '/api/status'
    Test-Check 'no model after the eject' (-not $status.running -and -not $status.ready)
    $dashboard = Invoke-AppApi $code '/api/dashboard'
    Test-Check 'dashboard: the history stays after the eject' (@($dashboard.requests).Count -eq 3 -and $null -eq $dashboard.activity)
    Start-Sleep 1
    Test-Check 'no llama-server left' (@(Get-LlamaServers).Count -eq 0)

    Write-Output '--- A file that is not a model: the crash message'
    [IO.File]::WriteAllText($badModel, 'this is not a model')
    Invoke-AppApi $code '/api/load' @{ model = $badModel; ctx = 8192; ngl = ''; flashAttn = $true; draft = '' } | Out-Null
    $crashed = $false
    for ($i = 0; $i -lt 30 -and -not $crashed; $i++) { Start-Sleep 1; $crashed = [bool](Invoke-AppApi $code '/api/status').crashed }
    Test-Check 'status says crashed' $crashed
    $log = (Invoke-AppApi $code '/api/log').log
    Test-Check 'the log says why' ($log -match '(?i)error|fail|invalid') ($log.Substring(0, [Math]::Min(200, $log.Length)))
    Invoke-AppApi $code '/api/unload' | Out-Null
    Test-Check 'after the eject, not crashed any more' (-not (Invoke-AppApi $code '/api/status').crashed)
} finally {
    if ($request) { Remove-Job $request -Force }
    Stop-TestServer $code
    Remove-Item $badModel -ErrorAction SilentlyContinue
    Restore-AppSettings $keptRequests
}
Start-Sleep 1
Test-Check 'clean at the end: no llama-server, no note' (@(Get-LlamaServers).Count -eq 0 -and $null -eq (Read-ModelOwnerFile))

Complete-Test
