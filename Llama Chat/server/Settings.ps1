# =====================================================================
#  Settings: the app's data\settings.json  (loaded by Server.ps1; the same in both apps)
#
#  Llama Chat keeps its Settings window and toggles there ("page");
#  Llama Explore keeps llama.cpp's update state and choices.
# =====================================================================

$SettingsFile = Join-Path $DataDir 'settings.json'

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
