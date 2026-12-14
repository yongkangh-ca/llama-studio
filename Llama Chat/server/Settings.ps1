# =====================================================================
#  Settings: the app's config\settings.json  (loaded by Server.ps1; the same in every app)
#
#  The user's choices: Llama Chat keeps its Settings window and toggles there
#  ("page"); Llama Explore keeps llama.cpp's update state and choices; Llama
#  Code keeps the page's model, context length... ("page"). Not in Git.
# =====================================================================

$SettingsFile = Join-Path $ConfigDir 'settings.json'

# Before 2026-12-13 the file was data\settings.json: move it once, so nothing is lost
$OldSettingsFile = Join-Path $DataDir 'settings.json'
if ((Test-Path $OldSettingsFile) -and -not (Test-Path $SettingsFile)) {
    Move-Item -LiteralPath $OldSettingsFile -Destination $SettingsFile
}

$Utf8 = New-Object Text.UTF8Encoding($false)   # UTF-8 without the invisible "BOM" mark

# Returns everything in settings.json (an empty object if there is no file yet)
function Read-Settings {
    if (Test-Path $SettingsFile) {
        try { return ([IO.File]::ReadAllText($SettingsFile) | ConvertFrom-Json) } catch {}
    }
    return New-Object PSObject
}

# Changes one setting and keeps all the others
function Save-Setting($name, $value) {
    $settings = Read-Settings
    $settings | Add-Member -NotePropertyName $name -NotePropertyValue $value -Force
    [IO.File]::WriteAllText($SettingsFile, ($settings | ConvertTo-Json -Depth 6), $Utf8)
}
