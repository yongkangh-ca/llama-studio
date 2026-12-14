# =====================================================================
#  The Cline part of Llama Code's real window, clicked as a user would:
#  the checks show what is wrong, "Set up Cline…" asks first, Cancel writes
#  nothing, Yes sets Cline up, and the tasks show. No model is loaded.
#
#  Uses the made-up Cline folder of FakeCline.ps1; the real one must not
#  change. Keeps the user's config\settings.json and puts it back.
#  Close Llama Code (and any app window started with DevTools) first.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Code\tests\cline-page.test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')
. (Join-Path $PSScriptRoot 'FakeCline.ps1')

$realBefore = Get-RealClineHash
$userSettings = Save-AppSettings 'Llama Code'
$window = $null

$readBadges = "(() => [...document.querySelectorAll('#clineChecks .check-badge')].map((b) => b.textContent).join(','))()"
$readHidden = { param($id) "(() => document.getElementById('$id').hidden)()" }
function Get-Backups { @(Get-ChildItem $fakeData -Directory -Filter 'backup-*').Count }

try {
    Write-FakeFile $userSettings.file '{"page":{"model":"C:\\models\\someone\\Test-Model-Q4-00001-of-00002.gguf","contextSize":"65536"}}'
    $env:CLINE_DIR = $fakeCline
    $env:VSCODE_EXTENSIONS = $fakeExtensions
    $window = Start-TestWindow 'Llama Code'   # the window and its server get the two variables

    Write-Output '--- The checks'
    $badges = Wait-PageValue $window $readBadges { param($v) $v -like '*Wrong*' } 15
    Test-Check 'the checks show what is wrong' ($badges -like 'OK,*' -and $badges -like '*Wrong*') $badges
    $addressLine = Invoke-PageScript $window "(() => [...document.querySelectorAll('#clineChecks li.bad')].map((l) => l.textContent).join(' | '))()"
    Test-Check 'the wrong address is named' ($addressLine -like '*8080*') $addressLine

    Write-Output '--- The tasks'
    Test-Check 'the newest task with its title' ((Invoke-PageScript $window "(() => document.getElementById('clineTaskTitle').textContent)()") -eq 'Fix the bug')
    Test-Check 'its status in words' ((Invoke-PageScript $window "(() => document.getElementById('clineTaskStatus').textContent)()") -eq 'Working')
    Test-Check 'the files it changed' ((Invoke-PageScript $window "(() => document.querySelectorAll('#clineTaskFiles li').length)()") -eq '2')
    Test-Check 'the older task in the table' ((Invoke-PageScript $window "(() => document.querySelectorAll('#clineTasks tr').length)()") -eq '1')
    Test-Check 'the state "idle" in words' ((Invoke-PageScript $window "(() => document.querySelector('#clineTasks tr td:nth-child(3)').textContent)()") -eq 'Waiting for you')

    Write-Output '--- Set up: asks first; Cancel writes nothing'
    Invoke-PageScript $window "(() => { document.getElementById('clineSetupButton').click(); return 1; })()" | Out-Null
    $asked = Wait-PageValue $window (& $readHidden 'clineConfirm') { param($v) $v -eq 'False' } 10
    Test-Check 'the question shows' ($asked -eq 'False')
    $changes = Invoke-PageScript $window "(() => document.getElementById('clineChanges').textContent)()"
    Test-Check 'it lists the changes' ($changes -like '*8081*' -and $changes -like '*Test-Model-Q4*') $changes
    Invoke-PageScript $window "(() => { document.getElementById('clineConfirmNo').click(); return 1; })()" | Out-Null
    Test-Check 'Cancel closes it' ((Invoke-PageScript $window (& $readHidden 'clineConfirm')) -eq 'True')
    Test-Check 'Cancel wrote nothing' ((Get-Backups) -eq 0 -and ([IO.File]::ReadAllText("$fakeData\globalState.json") -match '8080'))

    Write-Output '--- Set up: Yes'
    Invoke-PageScript $window "(() => { document.getElementById('clineSetupButton').click(); return 1; })()" | Out-Null
    Wait-PageValue $window (& $readHidden 'clineConfirm') { param($v) $v -eq 'False' } 10 | Out-Null
    Invoke-PageScript $window "(() => { document.getElementById('clineConfirmYes').click(); return 1; })()" | Out-Null
    $result = Wait-PageValue $window "(() => document.getElementById('clineResult').textContent)()" { param($v) $v -like 'Done*' -or $v -like 'Not*' } 10
    Test-Check 'it says done, where the backup is, and to reload VS Code' ($result -like 'Done*backup-before-llama-code-*Reload Window*') $result
    Test-Check 'one backup made' ((Get-Backups) -eq 1)
    $badges = Wait-PageValue $window $readBadges { param($v) $v -notlike '*Wrong*' -and $v -notlike '*Check*' } 10
    Test-Check 'every check is OK now' ($badges -notlike '*Wrong*' -and $badges -notlike '*Check*') $badges
} finally {
    Stop-TestWindow $window
    Remove-Item Env:\CLINE_DIR, Env:\VSCODE_EXTENSIONS -ErrorAction SilentlyContinue
    Restore-AppSettings $userSettings
    Remove-Item -Recurse -Force $fakeRoot -ErrorAction SilentlyContinue
}
Test-Check 'the real Cline folder did not change' ((Get-RealClineHash) -eq $realBefore)

Complete-Test
