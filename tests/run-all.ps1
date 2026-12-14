# =====================================================================
#  Runs every test: tests\*.test.ps1 and each app's tests\*.test.ps1.
#  With -WithModel also the *.model-test.ps1 files: they load the smallest
#  model, so they take minutes and use the graphics card.
#
#  Close Llama Chat, Llama Explore and Llama Code first.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-all.ps1 [-WithModel]
#  Exit code 0: all passed. 1: something failed (see FAIL lines).
# =====================================================================

param([switch]$WithModel)

$StudioDir = Split-Path -Parent $PSScriptRoot
$folders = @($PSScriptRoot) + @(Get-ChildItem $StudioDir -Directory -Filter 'Llama *' |
    ForEach-Object { Join-Path $_.FullName 'tests' } | Where-Object { Test-Path $_ })

$tests = foreach ($folder in $folders) {
    Get-ChildItem $folder -Filter '*.test.ps1' -File
    if ($WithModel) { Get-ChildItem $folder -Filter '*.model-test.ps1' -File }
}

$failedTests = @()
foreach ($test in $tests) {
    $shortName = $test.FullName.Substring($StudioDir.Length + 1)
    Write-Output "=== $shortName"
    & powershell -NoProfile -ExecutionPolicy Bypass -File $test.FullName
    if ($LASTEXITCODE -ne 0) { $failedTests += $shortName }
    Write-Output ''
}

if ($failedTests.Count -eq 0) { Write-Output "All $(@($tests).Count) test files passed."; exit 0 }
Write-Output "Failed: $($failedTests -join ', ')"
exit 1
