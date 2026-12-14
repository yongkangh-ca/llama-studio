# =====================================================================
#  A made-up Cline folder for the tests of the Cline part (not a test itself).
#  Load it after TestHelpers.ps1:   . (Join-Path $PSScriptRoot 'FakeCline.ps1')
#
#  Makes, in TEMP, a Cline folder shaped like the real one of Cline 4.1.28 as it
#  was after the trial (set to Llama Chat's 8080, one telemetry switch still on,
#  two tasks), and a VS Code extensions folder with Cline in it. A test points
#  the app to them with $env:CLINE_DIR = $fakeCline and
#  $env:VSCODE_EXTENSIONS = $fakeExtensions, and removes $fakeRoot at the end.
#
#  Get-RealClineHash: the files of the user's real Cline folder that "Set up
#  Cline" could write. A test compares it before and after: it must not change.
# =====================================================================

# The setup button also sets this environment variable for the user if it is missing.
# The test must not change the user's environment: it needs it set already.
if ([Environment]::GetEnvironmentVariable('CLINE_TELEMETRY_DISABLED', 'User') -ne '1') {
    throw 'Set CLINE_TELEMETRY_DISABLED=1 for your user first (the Set up Cline button does it), then run this test.'
}

$fakeRoot = Join-Path $env:TEMP "llama-code-cline-test-$PID"
$fakeCline = Join-Path $fakeRoot '.cline'
$fakeData = Join-Path $fakeCline 'data'
$fakeExtensions = Join-Path $fakeRoot 'extensions'
$fakeKey = 'test-key-not-real-1234'
$fakeSecret = 'test-secret-not-real-5678'

function Write-FakeFile([string]$path, [string]$json) {
    New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
    [IO.File]::WriteAllText($path, $json, (New-Object Text.UTF8Encoding $false))
}
function Get-FolderHash([string]$folder) {
    if (-not (Test-Path $folder)) { return '' }
    return (Get-ChildItem $folder -Recurse -File | Sort-Object FullName | ForEach-Object {
        $_.FullName + '=' + (Get-FileHash $_.FullName -Algorithm SHA256).Hash }) -join "`n"
}

# Cline as it was after the trial: set to Llama Chat's 8080, one telemetry switch still on
Write-FakeFile "$fakeData\globalState.json" @'
{"telemetrySetting":"disabled","clineVersion":"4.1.28","remoteRulesToggles":{},
 "dismissedBanners":{"bannerId":"some-banner","dismissedAt":1797203264576},
 "planModeApiProvider":"openai","actModeApiProvider":"openai","openAiBaseUrl":"http://127.0.0.1:8080/v1",
 "planModeOpenAiModelId":"Old-Model","actModeOpenAiModelId":"Old-Model",
 "planModeOpenAiModelInfo":{"maxTokens":32768,"contextWindow":131072,"supportsImages":false,"description":"old"},
 "actModeOpenAiModelInfo":{"maxTokens":32768,"contextWindow":131072,"supportsImages":false,"description":"old"},
 "mode":"act"}
'@
Write-FakeFile "$fakeData\settings\providers.json" ('{"version":1,"modes":{},"providers":{' +
    '"cline":{"settings":{"provider":"cline","model":"some/cloud-model"},"updatedAt":"2026-12-13T23:02:51.486Z"},' +
    '"openai-compatible":{"settings":{"provider":"openai-compatible","apiKey":"' + $fakeKey + '","model":"Old-Model","baseUrl":"http://127.0.0.1:8080/v1"},"updatedAt":"2026-12-13T23:06:30.430Z"}}}')
Write-FakeFile "$fakeData\settings\models.json" '{"version":1,"providers":{"openai-compatible":{"models":{"Old-Model":{"maxTokens":32768,"contextWindow":131072}}}}}'
Write-FakeFile "$fakeData\settings\global-settings.json" '{"autoUpdateEnabled":true,"telemetryOptOut":false}'
Write-FakeFile "$fakeData\secrets.json" ('{"openAiApiKey":"' + $fakeSecret + '"}')
# Two tasks: an older one, and the newest with steps (two file changes, one read)
Write-FakeFile "$fakeData\sessions\1797200000000_aaaaa\1797200000000_aaaaa.json" @'
{"session_id":"1797200000000_aaaaa","status":"completed","started_at":"2026-12-13T20:00:00.000Z","model":"Old-Model","cwd":"C:\\work",
 "prompt":"Older task","metadata":{"title":"Older task","tokensIn":100,"tokensOut":20,"cacheReads":0}}
'@
Write-FakeFile "$fakeData\sessions\1797203398268_bbbbb\1797203398268_bbbbb.json" @'
{"session_id":"1797203398268_bbbbb","status":"running","started_at":"2026-12-13T23:09:58.341Z","model":"Old-Model","cwd":"C:\\work",
 "prompt":"Fix the bug","metadata":{"title":"Fix the bug","tokensIn":16502,"tokensOut":4263,"cacheReads":91531}}
'@
Write-FakeFile "$fakeData\sessions\1797203398268_bbbbb\1797203398268_bbbbb.messages.json" @'
{"version":1,"messages":[
 {"role":"user","content":[{"type":"text","text":"Fix the bug"}],"ts":1797203398300},
 {"role":"assistant","content":[{"type":"text","text":"Reading."},{"type":"tool_use","id":"1","name":"read_files","input":{"files":["C:\\work\\app.js"]}}],"ts":1797203399000},
 {"role":"user","content":[{"type":"tool_result","tool_use_id":"1","name":"read_files","content":"..."}],"ts":1797203399100},
 {"role":"assistant","content":[{"type":"tool_use","id":"2","name":"editor","input":{"path":"C:\\work\\app.js","old_text":"a","new_text":"b"}}],"ts":1797203400000},
 {"role":"assistant","content":[{"type":"tool_use","id":"3","name":"editor","input":{"path":"C:\\work\\index.html","old_text":"a","new_text":"b"}},
                                {"type":"tool_use","id":"4","name":"editor","input":{"path":"C:\\work\\app.js","old_text":"b","new_text":"c"}}],"ts":1797203401000}
]}
'@
Write-FakeFile "$fakeExtensions\extensions.json" '[{"identifier":{"id":"some.other-extension"},"version":"1.0.0"},{"identifier":{"id":"saoudrizwan.claude-dev"},"version":"4.1.28"}]'

# The real Cline folder: only the files Set up could write (Cline itself writes its logs
# and database there while VS Code is open)
$realCline = Join-Path $env:USERPROFILE '.cline\data'
function Get-RealClineHash {
    $files = 'globalState.json', 'secrets.json', 'settings\providers.json', 'settings\models.json', 'settings\global-settings.json'
    $backups = @(Get-ChildItem $realCline -Directory -Filter 'backup-*' -ErrorAction SilentlyContinue).Count
    $hashes = ($files | ForEach-Object { $path = Join-Path $realCline $_
        if (Test-Path $path) { (Get-FileHash $path -Algorithm SHA256).Hash } else { '-' } }) -join ','
    return "$hashes|backups=$backups"
}
