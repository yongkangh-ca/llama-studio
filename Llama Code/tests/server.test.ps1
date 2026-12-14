# =====================================================================
#  Llama Code's control server: its own ports, its page, its settings.
#  No model is loaded. Close Llama Code first (port 8789).
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Code\tests\server.test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

$server = Start-TestServer 'Llama Code'
try {
    $status = Invoke-AppApi $server '/api/status'
    Test-Check 'status answers, with model port 8081' ($status.modelPort -eq 8081) "modelPort=$($status.modelPort)"
    Test-Check 'no model loaded at start (no default model)' (-not $status.running)
    Test-Check 'no activity without a model' ($null -eq $status.activity)
    $othersRunning = @(Get-LlamaServers).Count -gt 0
    Test-Check "otherModel says if another app's model runs" ([bool]$status.otherModel -eq $othersRunning)

    $computer = Invoke-AppApi $server '/api/computer'
    Test-Check 'computer: memory is known' ($computer.totalMemory -gt 0 -and $computer.freeMemory -gt 0)
    Test-Check 'computer: graphics card name and size go together' ([bool]$computer.gpuName -eq ($computer.gpuTotal -gt 0))

    $page = Invoke-WebRequest "http://127.0.0.1:$($server.port)/" -UseBasicParsing
    Test-Check 'the page is code.html' ($page.Content -match '<title>Llama Code</title>')
    $policy = [string]$page.Headers['Content-Security-Policy']
    Test-Check "the page may not talk to Llama Chat's model (8080)" ($policy -notmatch '8080') $policy

    $settings = Invoke-AppApi $server '/api/pagesettings'
    Test-Check 'page settings can be read' ($null -ne $settings.settings) "$($settings.error)"

    $log = Invoke-AppApi $server '/api/log'
    Test-Check 'the log address answers' ($null -eq $log.error)
} finally {
    Stop-TestServer $server
}

Complete-Test
