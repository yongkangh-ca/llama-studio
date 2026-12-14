# =====================================================================
#  Llama Explore's control server, without the internet: the llama.cpp in
#  use, this computer's hardware, the downloads list. Nothing is downloaded,
#  started or deleted. Close Llama Explore first (port 8788).
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Explore\tests\server.test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

$server = Start-TestServer 'Llama Explore'
try {
    $engine = Invoke-AppApi $server '/api/engine'
    $hasBuild = Test-Path (Join-Path $StudioDir 'bin\llama-b*')
    Test-Check 'the llama.cpp in bin is found' ([bool]$engine.current -eq $hasBuild) "current=$($engine.current | ConvertTo-Json -Compress)"

    $hardware = Invoke-AppApi $server '/api/hub/hardware'
    Test-Check 'hardware: memory size is known' ($hardware.ram -gt 0)
    Test-Check 'hardware: free space on the models drive is known' ($hardware.freeDisk -gt 0)

    $downloads = Invoke-AppApi $server '/api/downloads'
    Test-Check 'the downloads list answers' ($null -eq $downloads.error)

    $models = Invoke-AppApi $server '/api/models'
    Test-Check 'the models list answers' ($null -eq $models.error) "$($models.error)"
} finally {
    Stop-TestServer $server
}

Complete-Test
