# =====================================================================
#  A made-up Cline folder for the tests of the Cline part (not a test itself).
#  Load it after TestHelpers.ps1:   . (Join-Path $PSScriptRoot 'FakeCline.ps1')
#
#  Makes, in TEMP, a Cline folder shaped like the real one of Cline 4.1.28 as it
#  was after the trial (set to Llama Chat's 8080, one telemetry switch still on),
#  and a VS Code extensions folder with Cline in it. A test points
#  the app to them with $env:CLINE_DIR = $fakeCline, $env:VSCODE_EXTENSIONS =
#  $fakeExtensions and $env:VSCODIUM_EXTENSIONS = $fakeCodiumExtensions (an empty
#  VSCodium extensions folder), and removes $fakeRoot at the end.
#
#  Get-RealClineHash: the settings files of the user's real Cline folder. A test
#  compares it before and after: it must not change.
# =====================================================================

# The Privacy check reads this environment variable of the user. The test must not change
# the user's environment, and expects it set (step "Privacy" on the page says how).
if ([Environment]::GetEnvironmentVariable('CLINE_TELEMETRY_DISABLED', 'User') -ne '1') {
    throw 'Set CLINE_TELEMETRY_DISABLED=1 for your user first (in a Command Prompt: setx CLINE_TELEMETRY_DISABLED 1), then run this test.'
}

$fakeRoot = Join-Path $env:TEMP "llama-code-cline-test-$PID"
$fakeCline = Join-Path $fakeRoot '.cline'
$fakeData = Join-Path $fakeCline 'data'
$fakeExtensions = Join-Path $fakeRoot 'extensions'               # VS Code's (Cline is in it)
$fakeCodiumExtensions = Join-Path $fakeRoot 'codium-extensions'  # VSCodium's (empty at first)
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
New-Item -ItemType Directory -Force $fakeCodiumExtensions | Out-Null
Write-FakeFile "$fakeExtensions\extensions.json" '[{"identifier":{"id":"some.other-extension"},"version":"1.0.0"},{"identifier":{"id":"saoudrizwan.claude-dev"},"version":"4.1.28"}]'

# The real Cline folder: only its settings files (Cline itself writes its logs
# and database there while VS Code is open)
$realCline = Join-Path $env:USERPROFILE '.cline\data'
function Get-RealClineHash {
    $files = 'globalState.json', 'secrets.json', 'settings\providers.json', 'settings\models.json', 'settings\global-settings.json'
    $backups = @(Get-ChildItem $realCline -Directory -Filter 'backup-*' -ErrorAction SilentlyContinue).Count
    $hashes = ($files | ForEach-Object { $path = Join-Path $realCline $_
        if (Test-Path $path) { (Get-FileHash $path -Algorithm SHA256).Hash } else { '-' } }) -join ','
    return "$hashes|backups=$backups"
}
