# =====================================================================
#  One model on the computer, with the real servers of Llama Chat and
#  Llama Code: whoever loads first has the model; the other app is refused
#  (with a message that names the app) until it is ejected. Each app's model
#  runs on its own port (Chat 8080, Code 8081).
#
#  Loads the smallest model twice: takes a minute or two. Close Llama Chat and
#  Llama Code first (ports 8787, 8789), and eject any model.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Code\tests\chat-and-code.model-test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

if (@(Get-LlamaServers).Count -gt 0) { throw 'A model is running. Eject it first.' }
$load = New-TestLoad (Find-TestModel)
$chat = $null
$code = $null
try {
    $chat = Start-TestServer 'Llama Chat'
    $code = Start-TestServer 'Llama Code'

    Write-Output '--- Llama Chat loads first'
    Test-Check 'Chat loads' ((Invoke-AppApi $chat '/api/load' $load).ok)
    Wait-ModelReady $chat | Out-Null
    $codeStatus = Invoke-AppApi $code '/api/status'
    Test-Check "Code's status names Chat's model before you press Load" ($codeStatus.otherModel.app -eq 'Llama Chat') "$($codeStatus.otherModel | ConvertTo-Json -Compress)"
    $answer = Invoke-AppApi $code '/api/load' $load
    Test-Check 'Code is refused while Chat has the model' ($answer.error -match 'loaded in Llama Chat') "$($answer | ConvertTo-Json -Compress)"
    Test-Check "Code's refusal did not stop Chat's model" ((Invoke-AppApi $chat '/api/status').ready)
    Test-Check 'the model runs on 8080' ((Get-LlamaServers).port -contains 8080)

    Write-Output '--- Chat ejects; Llama Code loads'
    Invoke-AppApi $chat '/api/unload' | Out-Null
    Test-Check 'Code loads after the eject' ((Invoke-AppApi $code '/api/load' $load).ok)
    $status = Wait-ModelReady $code
    Test-Check 'the model runs on 8081' ((Get-LlamaServers).port -contains 8081)
    Test-Check 'only one llama-server runs' (@(Get-LlamaServers).Count -eq 1)
    Test-Check 'the note says Llama Code has it' ((Read-ModelOwnerFile).app -eq 'Llama Code')
    $health = Invoke-WebRequest 'http://127.0.0.1:8081/health' -UseBasicParsing
    Test-Check 'A coding agent could talk to it: /health on 8081' ($health.StatusCode -eq 200)
    $metrics = Invoke-WebRequest 'http://127.0.0.1:8081/metrics' -UseBasicParsing
    Test-Check '/metrics answers (for the dashboard)' ($metrics.StatusCode -eq 200)

    $answer = Invoke-AppApi $chat '/api/load' $load
    Test-Check 'Chat is refused while Code has the model' ($answer.error -match 'loaded in Llama Code') "$($answer | ConvertTo-Json -Compress)"

    Write-Output '--- Closing Llama Code ejects its model'
    Stop-TestServer $code
    $code = $null
    Start-Sleep 2
    Test-Check 'no llama-server left' (@(Get-LlamaServers).Count -eq 0)
    Test-Check 'the note is gone' ($null -eq (Read-ModelOwnerFile))
} finally {
    Stop-TestServer $chat
    Stop-TestServer $code
}

Complete-Test
