# =====================================================================
#  The Cline part, through the control server: the checks, the tasks, and
#  the "Set up Cline" button. No model is loaded.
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
$secretsBefore = Get-FileHash "$fakeData\secrets.json"
$tasksBefore = Get-FolderHash "$fakeData\sessions"
$userSettings = Save-AppSettings 'Llama Code'
$server = $null
try {
    # The page picked a model in two parts, with context 65,536
    Write-FakeFile $userSettings.file '{"page":{"model":"C:\\models\\someone\\Test-Model-Q4-00001-of-00002.gguf","contextSize":"65536"}}'
    $env:CLINE_DIR = $fakeCline
    $env:VSCODE_EXTENSIONS = $fakeExtensions
    $server = Start-TestServer 'Llama Code'

    Write-Output '--- The checks, before'
    $reply = Invoke-AppApi $server '/api/cline'
    $replyText = $reply | ConvertTo-Json -Depth 10
    $checks = @{}
    foreach ($check in $reply.setup.checks) { $checks[$check.name] = $check }
    Test-Check 'the version comes from VS Code''s extension list' ($reply.setup.version -eq '4.1.28') $reply.setup.version
    Test-Check 'the model to set up is the one picked, without .gguf and the part number' ($reply.setup.target.name -eq 'Test-Model-Q4' -and $reply.setup.target.contextSize -eq 65536) ($reply.setup.target | ConvertTo-Json -Compress)
    Test-Check 'address 8080 is wrong' ($checks.Address.level -eq 'bad')
    Test-Check 'another model name: a warning' ($checks.Model.level -eq 'warn')
    Test-Check 'a context window bigger than the model''s is wrong' ($checks.Context.level -eq 'bad') $checks.Context.text
    Test-Check 'telemetry: off in 2 of 3 places is wrong' ($checks.Privacy.level -eq 'bad' -and $checks.Privacy.text -like '*2 of 3*') $checks.Privacy.text
    Test-Check 'a key is there' ($checks.Key.level -eq 'ok')
    Test-Check 'no key and no secret is ever sent to the page' ($replyText -notmatch $fakeKey -and $replyText -notmatch $fakeSecret)
    Test-Check 'not ready' (-not $reply.setup.ready)

    Write-Output '--- The tasks'
    $tasks = @($reply.tasks)
    Test-Check 'two tasks, the newest first' ($tasks.Count -eq 2 -and $tasks[0].title -eq 'Fix the bug' -and $tasks[1].title -eq 'Older task')
    Test-Check 'the newest: status and tokens' ($tasks[0].status -eq 'running' -and $tasks[0].tokensIn -eq 16502 -and $tasks[0].cacheReads -eq 91531)
    $steps = $tasks[0].steps
    Test-Check 'the newest: 3 steps (answers)' ($steps.answers -eq 3) "answers=$($steps.answers)"
    $editor = @($steps.tools) | Where-Object { $_.name -eq 'editor' }
    Test-Check 'the newest: tools used, counted' ($editor.count -eq 3 -and @($steps.tools).Count -eq 2) ($steps.tools | ConvertTo-Json -Compress)
    Test-Check 'the newest: files changed, each once (not the file only read)' (@($steps.files).Count -eq 2 -and @($steps.files)[0] -eq 'C:\work\app.js') (@($steps.files) -join ', ')

    Write-Output '--- Set up, refused without a yes'
    $refused = Invoke-AppApi $server '/api/cline/setup' @{ confirm = $false }
    Test-Check 'refused without confirm' ($refused.error -eq 'Not confirmed')
    Test-Check 'nothing written' ((Get-ChildItem $fakeData -Directory -Filter 'backup-*').Count -eq 0 -and
        ([IO.File]::ReadAllText("$fakeData\globalState.json") -match '8080'))
    $plan = Invoke-AppApi $server '/api/cline/plan'
    Test-Check 'the plan says what will change' (@($plan.changes).Count -ge 3 -and (@($plan.changes) -join ' ') -match '8081') (@($plan.changes) -join ' | ')

    Write-Output '--- Set up, with a yes'
    $originals = @{}
    foreach ($file in 'globalState.json', 'settings\providers.json', 'settings\models.json', 'settings\global-settings.json') {
        $originals[(Split-Path $file -Leaf)] = (Get-FileHash "$fakeData\$file").Hash
    }
    $done = Invoke-AppApi $server '/api/cline/setup' @{ confirm = $true }
    Test-Check 'set up answers with the backup folder' ($done.backup -and (Test-Path $done.backup)) ($done | ConvertTo-Json -Compress)
    $backupOk = $true
    foreach ($name in $originals.Keys) {
        $copy = Join-Path $done.backup $name
        if (-not (Test-Path $copy) -or (Get-FileHash $copy).Hash -ne $originals[$name]) { $backupOk = $false }
    }
    Test-Check 'the backup has the 4 files as they were' $backupOk

    $state = [IO.File]::ReadAllText("$fakeData\globalState.json") | ConvertFrom-Json
    Test-Check 'globalState: address 8081, model and context' ($state.openAiBaseUrl -eq 'http://127.0.0.1:8081/v1' -and
        $state.actModeOpenAiModelId -eq 'Test-Model-Q4' -and $state.planModeOpenAiModelId -eq 'Test-Model-Q4' -and
        $state.actModeOpenAiModelInfo.contextWindow -eq 65536 -and $state.planModeOpenAiModelInfo.contextWindow -eq 65536)
    Test-Check 'globalState: the longest answer kept (32,768)' ($state.actModeOpenAiModelInfo.maxTokens -eq 32768)
    Test-Check 'globalState: everything else kept' ($state.dismissedBanners.bannerId -eq 'some-banner' -and $state.mode -eq 'act' -and $state.clineVersion -eq '4.1.28')
    $providers = [IO.File]::ReadAllText("$fakeData\settings\providers.json") | ConvertFrom-Json
    $local = $providers.providers.'openai-compatible'.settings
    Test-Check 'providers: address and model; the key and the other provider kept' ($local.baseUrl -eq 'http://127.0.0.1:8081/v1' -and
        $local.model -eq 'Test-Model-Q4' -and $local.apiKey -eq $fakeKey -and $providers.providers.cline.settings.model -eq 'some/cloud-model')
    $models = [IO.File]::ReadAllText("$fakeData\settings\models.json") | ConvertFrom-Json
    Test-Check 'models: the new model with its context' ($models.providers.'openai-compatible'.models.'Test-Model-Q4'.contextWindow -eq 65536)
    $global = [IO.File]::ReadAllText("$fakeData\settings\global-settings.json") | ConvertFrom-Json
    Test-Check 'global-settings: telemetry off, the rest kept' ($global.telemetryOptOut -eq $true -and $global.autoUpdateEnabled -eq $true)
    Test-Check 'secrets.json not touched' ((Get-FileHash "$fakeData\secrets.json").Hash -eq $secretsBefore.Hash)
    Test-Check 'the tasks not touched' ((Get-FolderHash "$fakeData\sessions") -eq $tasksBefore)

    $after = Invoke-AppApi $server '/api/cline'
    $bad = @($after.setup.checks | Where-Object { $_.level -ne 'ok' } | ForEach-Object { $_.text })
    Test-Check 'after set up: every check is OK' ($after.setup.ready -and $bad.Count -eq 0) ($bad -join ' | ')
} finally {
    Stop-TestServer $server
    Remove-Item Env:\CLINE_DIR, Env:\VSCODE_EXTENSIONS -ErrorAction SilentlyContinue
    Restore-AppSettings $userSettings
    Remove-Item -Recurse -Force $fakeRoot -ErrorAction SilentlyContinue
}
Test-Check 'the real Cline folder did not change' ((Get-RealClineHash) -eq $realBefore)

Complete-Test
