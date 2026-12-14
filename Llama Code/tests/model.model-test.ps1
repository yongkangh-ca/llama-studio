# =====================================================================
#  Llama Code's model, through its control server: load, what the model is
#  doing (/api/status "activity": working, context used), eject, and a model
#  that fails to start (the crash message and the log).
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
try {
    $code = Start-TestServer 'Llama Code'

    Write-Output '--- Load'
    Test-Check 'load answers ok' ((Invoke-AppApi $code '/api/load' (New-TestLoad (Find-TestModel))).ok)
    $status = Wait-ModelReady $code
    Test-Check 'activity: the context size is the one asked for' ($status.activity.contextSize -eq 8192) "$($status.activity | ConvertTo-Json -Compress)"
    Test-Check 'activity: not working yet' ($status.activity.working -eq $false)

    Write-Output '--- A request, as Cline would send it'
    # In the background, so the test can watch the model work
    $request = Start-Job -ArgumentList $code.modelPort -ScriptBlock {
        param($port)
        $body = @{ messages = @(@{ role = 'user'; content = 'Write the numbers from 1 to 150, separated by commas.' })
                   max_tokens = 600; chat_template_kwargs = @{ enable_thinking = $false } } | ConvertTo-Json -Depth 5
        Invoke-RestMethod "http://127.0.0.1:$port/v1/chat/completions" -Method Post -Body $body -ContentType 'application/json'
    }
    $sawWorking = $false
    for ($i = 0; $i -lt 60 -and -not $sawWorking; $i++) {
        $sawWorking = [bool](Invoke-AppApi $code '/api/status').activity.working
        if (-not $sawWorking) { Start-Sleep -Milliseconds 500 }
    }
    Test-Check 'activity: working while it answers' $sawWorking
    $answer = Receive-Job $request -Wait
    Test-Check 'the model answered' ([bool]$answer.choices[0].message.content)
    $status = Invoke-AppApi $code '/api/status'
    Test-Check 'activity: not working after the answer' ($status.activity.working -eq $false)
    Test-Check 'activity: some context is used now' ($status.activity.contextUsed -gt 0) "contextUsed=$($status.activity.contextUsed)"

    Write-Output '--- Eject'
    Invoke-AppApi $code '/api/unload' | Out-Null
    $status = Invoke-AppApi $code '/api/status'
    Test-Check 'no model after the eject' (-not $status.running -and -not $status.ready)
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
}
Start-Sleep 1
Test-Check 'clean at the end: no llama-server, no note' (@(Get-LlamaServers).Count -eq 0 -and $null -eq (Read-ModelOwnerFile))

Complete-Test
