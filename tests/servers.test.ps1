# =====================================================================
#  Every app's control server starts, serves its page with the security
#  rules, refuses /api/ calls that do not come from its page, and stops.
#  No model is loaded. Close the apps first.
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\servers.test.ps1
# =====================================================================

. (Join-Path $PSScriptRoot 'TestHelpers.ps1')

foreach ($appName in 'Llama Chat', 'Llama Explore', 'Llama Code') {
    Write-Output "--- $appName"
    $server = Start-TestServer $appName
    try {
        $page = Invoke-WebRequest "http://127.0.0.1:$($server.port)/" -UseBasicParsing
        Test-Check "$appName serves its page" ($page.StatusCode -eq 200)
        $policy = [string]$page.Headers['Content-Security-Policy']
        Test-Check "$appName sends a Content-Security-Policy" ($policy -match "default-src")

        # Without the X-Llama-Studio header (as a link or picture would ask): refused
        $refused = $false
        try { Invoke-WebRequest "http://127.0.0.1:$($server.port)/api/models" -Method Post -UseBasicParsing | Out-Null }
        catch { $refused = ($_.Exception.Response.StatusCode.value__ -eq 403) }
        Test-Check "$appName refuses /api/ without the header" $refused

        $models = Invoke-AppApi $server '/api/models'
        Test-Check "$appName lists the models folder" ([bool]$models.dir) "$($models.error)"

        # A path that climbs out of the web folder ("..\" written as %5c) is refused
        # (403 or 404, whichever check stops it first)
        foreach ($climb in '/..%5capp.json', '/css/..%5c..%5capp.json') {
            $refusedCode = 0
            try { Invoke-WebRequest "http://127.0.0.1:$($server.port)$climb" -UseBasicParsing | Out-Null }
            catch { $refusedCode = [int]$_.Exception.Response.StatusCode.value__ }
            Test-Check "$appName refuses $climb" ($refusedCode -in 400, 403, 404) "answer: $refusedCode"
        }
    } finally {
        Stop-TestServer $server
    }
    Test-Check "$appName's server stopped" (-not (Test-PortListening $server.port))
}

Complete-Test
