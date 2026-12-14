# =====================================================================
#  Llama Explore sees the model that another app runs (Get-RunningModel in
#  ModelFiles.ps1), on Llama Code's port 8081 too, so it never deletes the
#  llama.cpp build in use. Llama Code loads the smallest model for it.
#
#  Close Llama Explore and Llama Code first (ports 8788, 8789), and eject any model.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Explore\tests\model-in-use.model-test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

if (@(Get-LlamaServers).Count -gt 0) { throw 'A model is running. Eject it first.' }
$code = $null
$explore = $null
try {
    $explore = Start-TestServer 'Llama Explore'
    Test-Check 'no model in use at first' ($null -eq (Invoke-AppApi $explore '/api/engine').modelUses)

    $code = Start-TestServer 'Llama Code'
    Invoke-AppApi $code '/api/load' (New-TestLoad (Find-TestModel)) | Out-Null
    Wait-ModelReady $code | Out-Null
    $engine = Invoke-AppApi $explore '/api/engine'
    Test-Check "Explore sees the build Llama Code's model uses" ($engine.modelUses -eq $engine.current.build) "modelUses=$($engine.modelUses)"

    Invoke-AppApi $code '/api/unload' | Out-Null
    Start-Sleep 2
    Test-Check 'after the eject, no model in use' ($null -eq (Invoke-AppApi $explore '/api/engine').modelUses)
} finally {
    Stop-TestServer $code
    Stop-TestServer $explore
}

Complete-Test
