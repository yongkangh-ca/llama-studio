# =====================================================================
#  Storage: chats and settings, kept as plain files in the "data" folder
#  (loaded by Server.ps1)
#
#    data\chats\<date> <title>.json   one file per chat
#    data\settings.json               models folder + the page's settings
#
#  To delete a chat by hand, delete its file while the app is closed.
# =====================================================================

$ChatsDir     = Join-Path $DataDir 'chats'
$SettingsFile = Join-Path $DataDir 'settings.json'
New-Item -ItemType Directory -Force $ChatsDir | Out-Null

$Utf8 = New-Object Text.UTF8Encoding($false)   # UTF-8 without the invisible "BOM" mark

# ---------- Settings ----------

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

# ---------- Chats ----------

# Turns a file name sent by the page into a full path inside data\chats.
# Anything else (other folders, other file types) is refused.
function Get-ChatPath($fileName) {
    $fileName = [string]$fileName
    $isPlainName = $fileName -and $fileName.EndsWith('.json') -and
                   $fileName.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -lt 0
    if (-not $isPlainName) { throw "Not a chat file name: $fileName" }
    return (Join-Path $ChatsDir $fileName)
}

# Makes a title safe to use as a file name, e.g. 'What is 1/2?' -> 'What is 1-2'
function ConvertTo-FileName($name) {
    $safe = ([string]$name) -replace '[\\/:*?"<>|\x00-\x1f]', '-'
    $safe = ($safe -replace '\s+', ' ').Trim().TrimEnd('.')
    if ($safe.Length -gt 80) { $safe = $safe.Substring(0, 80).Trim() }
    if (-not $safe) { $safe = 'Chat' }
    return $safe
}

# Names of all chat files
function Get-ChatFiles {
    return Get-ChildItem $ChatsDir -Filter *.json -File | Select-Object -ExpandProperty Name
}

# Writes a chat to its file and returns the file name.
#   $name    the name the chat should have now, e.g. "2026-12-11 Trip ideas"
#   $oldFile the file the chat was saved in before (empty for a new chat)
# When the title changed, the file is renamed to match.
function Save-ChatFile($name, $oldFile, $chatText) {
    $base = ConvertTo-FileName $name
    $oldBase = if ($oldFile) { [IO.Path]::GetFileNameWithoutExtension((Get-ChatPath $oldFile)) } else { '' }

    # Keep the old file when its name still fits (also "Title (2)" for "Title")
    $nameStillFits = $oldBase -and ($oldBase -eq $base -or $oldBase -match ('^' + [regex]::Escape($base) + ' \(\d+\)$'))
    if ($nameStillFits) {
        $file = $oldFile
    } else {
        # Pick a name no other chat uses: "Title", "Title (2)", "Title (3)" ...
        $file = "$base.json"
        $number = 2
        while (Test-Path (Join-Path $ChatsDir $file)) { $file = "$base ($number).json"; $number++ }
    }

    # Write to a temporary file first, then swap it in, so a crash never leaves half a chat
    $path = Join-Path $ChatsDir $file
    $temporary = "$path.tmp"
    [IO.File]::WriteAllText($temporary, $chatText, $Utf8)
    if (Test-Path $path) { [IO.File]::Replace($temporary, $path, [NullString]::Value) } else { [IO.File]::Move($temporary, $path) }

    if ($oldFile -and $file -ne $oldFile) { Remove-ChatFile $oldFile }
    return $file
}

# Moves a chat file to the Recycle Bin, so a mistake can still be undone
function Remove-ChatFile($fileName) {
    $path = Get-ChatPath $fileName
    if (-not (Test-Path $path)) { return }
    Add-Type -AssemblyName Microsoft.VisualBasic
    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path, 'OnlyErrorDialogs', 'SendToRecycleBin')
}
