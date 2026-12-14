# =====================================================================
#  Llama Chat's side of "one model on the computer" (ModelRunner.ps1):
#  the note in bin\running-model.json, reloading, ejecting, a model left
#  behind by a Chat that was stopped by force, and a model with no note.
#  The "other app" is ModelRunner.ps1 loaded in another PowerShell with
#  Llama Code's port, so only one model is ever loaded.
#
#  Loads the smallest model 4 times: takes a few minutes. Close Llama Chat first.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Chat\tests\one-model.model-test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

if (@(Get-LlamaServers).Count -gt 0) { throw 'A model is running. Eject it first.' }
$load = New-TestLoad (Find-TestModel)
$runnerFile = Join-Path $StudioDir 'Llama Chat\server\ModelRunner.ps1'
$engineDir = Join-Path $StudioDir 'bin'

# Would another app (port 8081) be allowed to load now? 'ALLOWED' or 'REFUSED: <message>'
function Test-OtherAppMayLoad {
    $script = @"
`$App = @{ title = 'Llama Code'; modelPort = 8081 }
`$DataDir = `$env:TEMP; `$EngineDir = '$engineDir'
. '$runnerFile'
try { Assert-NoOtherModel; 'ALLOWED' } catch { 'REFUSED: ' + `$_.Exception.Message }
"@
    return (& powershell -NoProfile -ExecutionPolicy Bypass -Command $script)
}

$chat = $null
try {
    Write-Output '--- Chat loads a model'
    $chat = Start-TestServer 'Llama Chat'
    Test-Check 'load answers ok' ((Invoke-AppApi $chat '/api/load' $load).ok)
    Wait-ModelReady $chat | Out-Null
    $note = Read-ModelOwnerFile
    Test-Check 'the note names Llama Chat and its server' ($note.app -eq 'Llama Chat' -and $note.appPid -eq $chat.process.Id)
    Test-Check 'the note has port 8080' ($note.port -eq 8080)
    Test-Check '/metrics answers' ((Invoke-WebRequest 'http://127.0.0.1:8080/metrics' -UseBasicParsing).StatusCode -eq 200)
    Test-Check 'another app is refused' ((Test-OtherAppMayLoad) -match '^REFUSED: .* is loaded in Llama Chat')

    Write-Output '--- Chat loads again: its own model is replaced'
    Test-Check 'reload answers ok' ((Invoke-AppApi $chat '/api/load' $load).ok)
    Wait-ModelReady $chat | Out-Null
    Test-Check 'still one llama-server' (@(Get-LlamaServers).Count -eq 1)

    Write-Output '--- Chat ejects'
    Invoke-AppApi $chat '/api/unload' | Out-Null
    Start-Sleep 1
    Test-Check 'the note is gone' ($null -eq (Read-ModelOwnerFile))
    Test-Check 'no llama-server left' (@(Get-LlamaServers).Count -eq 0)
    Test-Check 'another app may load now' ((Test-OtherAppMayLoad) -eq 'ALLOWED')

    Write-Output '--- Chat is stopped by force with a model loaded; a new Chat loads'
    Invoke-AppApi $chat '/api/load' $load | Out-Null
    Wait-ModelReady $chat | Out-Null
    $leftBehind = (Read-ModelOwnerFile).pid
    Stop-Process -Id $chat.process.Id -Force
    Start-Sleep 1
    Test-Check 'the model is left behind' ((Get-LlamaServers).pid -contains $leftBehind)
    $chat = Start-TestServer 'Llama Chat'
    Test-Check 'the new Chat loads' ((Invoke-AppApi $chat '/api/load' $load).ok)
    Wait-ModelReady $chat | Out-Null
    Test-Check 'the left-behind model was stopped' (-not ((Get-LlamaServers).pid -contains $leftBehind))
    Test-Check 'one llama-server' (@(Get-LlamaServers).Count -eq 1)

    Write-Output '--- With no note (an older app, or started by hand): never stopped'
    $noteFile = Join-Path $engineDir 'running-model.json'
    $noteText = [IO.File]::ReadAllText($noteFile)
    Remove-Item $noteFile
    try {
        Test-Check 'another app is refused, and guesses Llama Chat from port 8080' ((Test-OtherAppMayLoad) -match 'is loaded in Llama Chat')
        Test-Check 'the model still runs' (@(Get-LlamaServers).Count -eq 1)
    } finally {
        [IO.File]::WriteAllText($noteFile, $noteText)
    }
} finally {
    Stop-TestServer $chat
}
Start-Sleep 1
Test-Check 'clean at the end: no llama-server, no note' (@(Get-LlamaServers).Count -eq 0 -and $null -eq (Read-ModelOwnerFile))

Complete-Test
