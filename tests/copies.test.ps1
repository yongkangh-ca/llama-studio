# =====================================================================
#  The files copied into several apps are the same everywhere, and no
#  Chinese text is in the code or the docs (vendor libraries left out).
#  Fast: no server is started.
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\copies.test.ps1
# =====================================================================

. (Join-Path $PSScriptRoot 'TestHelpers.ps1')

$compare = Join-Path $StudioDir '.claude\skills\how-to-write-code\compare-copies.ps1'
$result = & powershell -NoProfile -ExecutionPolicy Bypass -File $compare
Test-Check 'copied files are the same in every app' ($LASTEXITCODE -eq 0) ($result -join '; ')

# git grep finds text files with Chinese, Japanese or Korean characters (-I: no binary files)
Push-Location $StudioDir
try {
    $pattern = '[\x{3000}-\x{303F}\x{3400}-\x{9FFF}\x{FF00}-\x{FFEF}\x{2E80}-\x{2FDF}\x{AC00}-\x{D7AF}]'
    $found = & git grep -n -I -P $pattern -- . ':!*/web/vendor'
    Test-Check 'no Chinese in the files Git keeps' ($LASTEXITCODE -eq 1) ($found -join '; ')
} finally { Pop-Location }

Complete-Test
