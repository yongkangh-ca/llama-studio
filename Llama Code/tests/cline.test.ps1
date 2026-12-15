# =====================================================================
#  The Cline part, through the control server: the checks of Cline's settings,
#  read only (Llama Code never writes them). No model is loaded.
#
#  Uses a made-up Cline folder in TEMP (CLINE_DIR) and a made-up VS Code
#  extensions folder (VSCODE_EXTENSIONS), shaped like the real ones of
#  Cline 4.1.28. The real Cline folder is only compared before and after:
#  it must not change. The page settings (config\settings.json) are kept and
#  put back. Close Llama Code first (port 8789).
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Code\tests\cline.test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

. (Join-Path $PSScriptRoot 'FakeCline.ps1')   # the made-up Cline folder: $fakeData, $fakeKey...

$realBefore = Get-RealClineHash
$fakeBefore = Get-FolderHash $fakeData
$userSettings = Save-AppSettings 'Llama Code'
$server = $null
try {
    # The page picked a model in two parts, with context 65,536
    Write-FakeFile $userSettings.file '{"page":{"model":"C:\\models\\someone\\Test-Model-Q4-00001-of-00002.gguf","contextSize":"65536"}}'
    $env:CLINE_DIR = $fakeCline
    $env:VSCODE_EXTENSIONS = $fakeExtensions
    $env:VSCODIUM_EXTENSIONS = $fakeCodiumExtensions
    $server = Start-TestServer 'Llama Code'

    Write-Output '--- The checks, before'
    $reply = Invoke-AppApi $server '/api/cline'
    $replyText = $reply | ConvertTo-Json -Depth 10
    $checks = @{}
    foreach ($check in $reply.checks) { $checks[$check.name] = $check }
    Test-Check 'the version comes from VS Code''s extension list' ($reply.version -eq '4.1.28') $reply.version
    Test-Check 'it says where Cline is: VS Code only' ($checks.Cline.text -eq 'Cline 4.1.28 is installed in VS Code') $checks.Cline.text
    Test-Check 'the model to check against is the one picked, without .gguf and the part number' ($reply.target.name -eq 'Test-Model-Q4' -and $reply.target.contextSize -eq 65536) ($reply.target | ConvertTo-Json -Compress)
    Test-Check 'address 8080 is wrong' ($checks.Address.level -eq 'bad')
    Test-Check 'another model name: a warning' ($checks.Model.level -eq 'warn')
    Test-Check 'a context window bigger than the model''s is wrong' ($checks.Context.level -eq 'bad') $checks.Context.text
    Test-Check 'telemetry: Cline''s setting and the variable are off: OK' ($checks.Privacy.level -eq 'ok') $checks.Privacy.text
    Test-Check 'a key is there' ($checks.Key.level -eq 'ok')
    Test-Check 'no key and no secret is ever sent to the page' ($replyText -notmatch $fakeKey -and $replyText -notmatch $fakeSecret)
    Test-Check 'not set up, not connected' (-not $reply.setUp -and -not $reply.connected)
    Test-Check 'no model loaded: a warning, never OK' ($checks.Loaded.level -eq 'warn' -and $checks.Loaded.text -like 'No model is loaded*') $checks.Loaded.text

    Write-Output '--- Read only: nothing in Cline''s folder changes'
    $status = try { (Invoke-WebRequest "http://127.0.0.1:$($server.port)/api/cline/setup" -Method Post -UseBasicParsing -Headers @{ 'X-Llama-Studio' = '1' } -Body '{"confirm":true}').StatusCode } catch { [int]$_.Exception.Response.StatusCode }
    Test-Check 'no address to set Cline up any more (404)' ($status -eq 404) "status=$status"
    Test-Check 'Cline''s folder did not change' ((Get-FolderHash $fakeData) -eq $fakeBefore)

    Write-Output '--- After the user set Cline up by hand'
    $state = [IO.File]::ReadAllText("$fakeData\globalState.json").Replace('http://127.0.0.1:8080/v1', 'http://127.0.0.1:8081/v1').Replace('Old-Model', 'Test-Model-Q4').Replace('"contextWindow":131072', '"contextWindow":65536')
    Write-FakeFile "$fakeData\globalState.json" $state
    $after = Invoke-AppApi $server '/api/cline'
    $bad = @($after.checks | Where-Object { $_.level -ne 'ok' -and $_.name -ne 'Loaded' } | ForEach-Object { $_.text })
    Test-Check 'every setting check is OK: set up' ($after.setUp -and $bad.Count -eq 0) ($bad -join ' | ')
    Test-Check 'but not connected: no model is loaded' (-not $after.connected -and -not $after.modelReady)

    Write-Output '--- Cline in VSCodium too, then only in VSCodium'
    Write-FakeFile "$fakeCodiumExtensions\extensions.json" '[{"identifier":{"id":"saoudrizwan.claude-dev"},"version":"4.1.28"}]'
    $line = @((Invoke-AppApi $server '/api/cline').checks | Where-Object { $_.name -eq 'Cline' })[0]
    Test-Check 'in both: named both' ($line.text -eq 'Cline 4.1.28 is installed in VS Code and VSCodium') $line.text
    Remove-Item "$fakeCodiumExtensions\extensions.json", "$fakeExtensions\extensions.json"
    New-Item -ItemType Directory "$fakeCodiumExtensions\saoudrizwan.claude-dev-4.1.28-universal" | Out-Null
    $reply = Invoke-AppApi $server '/api/cline'
    $line = @($reply.checks | Where-Object { $_.name -eq 'Cline' })[0]
    Test-Check 'only in VSCodium, no list: the version from its folder name, without "-universal"' (
        $line.level -eq 'ok' -and $line.text -eq 'Cline 4.1.28 is installed in VSCodium' -and $reply.version -eq '4.1.28') $line.text
    Remove-Item "$fakeCodiumExtensions\saoudrizwan.claude-dev-4.1.28-universal"
    $line = @((Invoke-AppApi $server '/api/cline').checks | Where-Object { $_.name -eq 'Cline' })[0]
    Test-Check 'in neither: wrong, and both are named' ($line.level -eq 'bad' -and $line.text -like '*VS Code or VSCodium*') $line.text

    Write-Output '--- Telemetry on in Cline''s settings'
    Write-FakeFile "$fakeData\globalState.json" $state.Replace('"telemetrySetting":"disabled"', '"telemetrySetting":"enabled"')
    $privacy = @((Invoke-AppApi $server '/api/cline').checks | Where-Object { $_.name -eq 'Privacy' })[0]
    Test-Check 'only the variable set: a warning' ($privacy.level -eq 'warn') $privacy.text
} finally {
    Stop-TestServer $server
    Remove-Item Env:\CLINE_DIR, Env:\VSCODE_EXTENSIONS, Env:\VSCODIUM_EXTENSIONS -ErrorAction SilentlyContinue
    Restore-AppSettings $userSettings
    Remove-Item -Recurse -Force $fakeRoot -ErrorAction SilentlyContinue
}
Test-Check 'the real Cline folder did not change' ((Get-RealClineHash) -eq $realBefore)

Complete-Test
