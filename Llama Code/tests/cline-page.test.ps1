# =====================================================================
#  The Cline part of Llama Code's real window: the checks show what is
#  wrong, the steps to set Cline up open by themselves and hold the values to
#  type in, and the checks turn OK when Cline's settings are right. Nothing
#  in Cline's folder is written by the app. No model is loaded.
#
#  Uses the made-up Cline folder of FakeCline.ps1; the real one must not
#  change. Keeps the user's config\settings.json and puts it back.
#  Close Llama Code (and any app window started with DevTools) first.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Code\tests\cline-page.test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')
. (Join-Path $PSScriptRoot 'FakeCline.ps1')

$realBefore = Get-RealClineHash
$fakeBefore = Get-FolderHash $fakeData
$userSettings = Save-AppSettings 'Llama Code'
$window = $null

$readBadges = "(() => [...document.querySelectorAll('#clineChecks .check-badge')].map((b) => b.textContent).join(','))()"
function Read-Text([string]$id) { Invoke-PageScript $window "(() => document.getElementById('$id').textContent)()" }

try {
    Write-FakeFile $userSettings.file '{"page":{"model":"C:\\models\\someone\\Test-Model-Q4-00001-of-00002.gguf","contextSize":"65536"}}'
    $env:CLINE_DIR = $fakeCline
    $env:VSCODE_EXTENSIONS = $fakeExtensions
    $env:VSCODIUM_EXTENSIONS = $fakeCodiumExtensions
    $window = Start-TestWindow 'Llama Code'   # the window and its server get the two variables

    Write-Output '--- The checks'
    $badges = Wait-PageValue $window $readBadges { param($v) $v -like '*Wrong*' } 15
    Test-Check 'the checks show what is wrong' ($badges -like 'OK,*' -and $badges -like '*Wrong*') $badges
    $addressLine = Invoke-PageScript $window "(() => [...document.querySelectorAll('#clineChecks li.bad')].map((l) => l.textContent).join(' | '))()"
    Test-Check 'the wrong address is named' ($addressLine -like '*8080*') $addressLine
    Test-Check 'the summary says: not connected' ((Read-Text 'clineSummary') -like 'Cline is not set up*')

    Write-Output '--- The steps'
    Test-Check 'they open by themselves when Cline is not set up' ((Invoke-PageScript $window "(() => document.getElementById('clineHowTo').open)()") -eq 'True')
    Test-Check 'the address to type in' ((Read-Text 'clineStepAddress') -eq 'http://127.0.0.1:8081/v1')
    Test-Check 'the key' ((Read-Text 'clineStepKey') -eq 'local')
    Test-Check 'the model picked, as Cline names it' ((Read-Text 'clineStepModel') -eq 'Test-Model-Q4')
    Test-Check 'the context window' ((Read-Text 'clineStepContext') -eq '65536')
    Test-Check 'no Set up button: the app does not change Cline' ((Invoke-PageScript $window "(() => document.querySelectorAll('.cline-part button.primary').length)()") -eq '0')

    Write-Output '--- The user sets Cline up by hand'
    $state = [IO.File]::ReadAllText("$fakeData\globalState.json").Replace('http://127.0.0.1:8080/v1', 'http://127.0.0.1:8081/v1').Replace('Old-Model', 'Test-Model-Q4').Replace('"contextWindow":131072', '"contextWindow":65536')
    Write-FakeFile "$fakeData\globalState.json" $state
    # Every check OK but the last one: no model is loaded (Check)
    $badges = Wait-PageValue $window $readBadges { param($v) $v -notlike '*Wrong*' } 15
    Test-Check 'the setting checks turn OK by themselves; "loaded" stays Check' ($badges -match '^(OK,)+Check$') $badges
    Test-Check 'the summary says: set up, load the model (yellow)' (
        (Invoke-PageScript $window "(() => document.getElementById('clineSummary').className + '|' + document.getElementById('clineSummary').textContent)()") -eq
        'cline-summary warn|Cline is set up for this model. Load the model to use it.')
    Test-Check 'the app wrote nothing in Cline''s folder (no new file, no backup)' (
        @(Get-ChildItem $fakeData -Recurse -File).Count -eq @($fakeBefore -split "`n").Count -and
        @(Get-ChildItem $fakeData -Directory -Filter 'backup-*').Count -eq 0)
} finally {
    Stop-TestWindow $window
    Remove-Item Env:\CLINE_DIR, Env:\VSCODE_EXTENSIONS, Env:\VSCODIUM_EXTENSIONS -ErrorAction SilentlyContinue
    Restore-AppSettings $userSettings
    Remove-Item -Recurse -Force $fakeRoot -ErrorAction SilentlyContinue
}
Test-Check 'the real Cline folder did not change' ((Get-RealClineHash) -eq $realBefore)

Complete-Test
