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
        # The models folder comes from "paths" in config\app.json, relative to the app's folder
        $expectedModels = [IO.Path]::GetFullPath((Join-Path $StudioDir 'models'))
        Test-Check "$appName finds the models folder through config\app.json" ($models.dir -eq $expectedModels) "dir=$($models.dir)"

        # The config folder, as the pages get it: the port, and every number of limits.json
        $config = Invoke-AppApi $server '/api/config'
        $limitsFile = Join-Path $server.folder 'config\limits.json'
        $limits = [IO.File]::ReadAllText($limitsFile) | ConvertFrom-Json
        $same = $true
        foreach ($name in $limits.PSObject.Properties.Name) {
            if ($name -ne '_about' -and $config.limits.$name -ne $limits.$name) { $same = $false }
        }
        Test-Check "$appName /api/config: its port and the numbers of limits.json" ($config.port -eq $server.port -and $same) ($config | ConvertTo-Json -Compress -Depth 3)
        $explained = @($limits.PSObject.Properties.Name | Where-Object { $_ -ne '_about' -and -not $limits._about.$_ })
        Test-Check "$appName limits.json explains every number in ""_about""" ($explained.Count -eq 0) ($explained -join ', ')

        # A path that climbs out of the web folder ("..\" written as %5c) is refused
        # (403 or 404, whichever check stops it first)
        foreach ($climb in '/..%5cconfig%5capp.json', '/css/..%5c..%5cconfig%5csettings.json') {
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
