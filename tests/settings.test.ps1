# =====================================================================
#  Settings.ps1 (the same in every app): the user's choices are in
#  config\settings.json, and an old data\settings.json (before 2026-12-13)
#  is moved there once, never over a newer file.
#  Uses made-up folders in TEMP: the apps' real files are not touched.
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\settings.test.ps1
# =====================================================================

. (Join-Path $PSScriptRoot 'TestHelpers.ps1')

$settingsCode = Join-Path $StudioDir 'Llama Code\server\Settings.ps1'   # every app has this copy
$root = Join-Path $env:TEMP "llama-studio-settings-test-$PID"

# The folders Settings.ps1 uses, for a made-up app folder. Then ". $settingsCode" loads it
# as Server.ps1 does (at the top of the script, so its functions stay usable here).
function Use-AppFolder([string]$appFolder) {
    $script:ConfigDir = Join-Path $appFolder 'config'
    $script:DataDir = Join-Path $appFolder 'data'
    New-Item -ItemType Directory -Force $script:ConfigDir, $script:DataDir | Out-Null
}

try {
    Write-Output '--- An old data\settings.json is moved to config\'
    $app = Join-Path $root 'old'
    New-Item -ItemType Directory -Force "$app\data" | Out-Null
    [IO.File]::WriteAllText("$app\data\settings.json", '{"page":{"model":"old choice"}}')
    Use-AppFolder $app; . $settingsCode
    Test-Check 'moved to config\settings.json' ((Test-Path "$app\config\settings.json") -and -not (Test-Path "$app\data\settings.json"))
    Test-Check 'the choices are all there' ((Read-Settings).page.model -eq 'old choice')

    Write-Output '--- Both there: the newer one in config\ is kept'
    $app = Join-Path $root 'both'
    New-Item -ItemType Directory -Force "$app\data", "$app\config" | Out-Null
    [IO.File]::WriteAllText("$app\data\settings.json", '{"page":{"model":"old choice"}}')
    [IO.File]::WriteAllText("$app\config\settings.json", '{"page":{"model":"new choice"}}')
    Use-AppFolder $app; . $settingsCode
    Test-Check 'config\settings.json not overwritten' ((Read-Settings).page.model -eq 'new choice')
    Test-Check 'the old file is left alone' (Test-Path "$app\data\settings.json")

    Write-Output '--- Saving'
    $app = Join-Path $root 'new'
    Use-AppFolder $app; . $settingsCode
    Save-Setting 'page' @{ model = 'saved' }
    Test-Check 'saved in config\settings.json' ((Test-Path "$app\config\settings.json") -and (Read-Settings).page.model -eq 'saved')
} finally {
    Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
}

Complete-Test
