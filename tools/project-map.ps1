# =====================================================================
#  Prints the project's folders and files as a tree, with the first line of
#  each file's header comment next to it: a quick map for a person or an AI
#  helper new to the project. Big or private folders are left out (models,
#  bin, data, vendor libraries, WebView2 files, .git).
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tools\project-map.ps1 [-Folder 'Llama Chat'] [-NoNotes]
# =====================================================================

param(
    [string]$Folder = '',     # a folder inside Llama Studio; empty: all of it
    [switch]$NoNotes          # only the names, without the header lines
)

$ErrorActionPreference = 'Stop'
$StudioDir = Split-Path -Parent $PSScriptRoot
$SkipFolders = @('.git', 'models', 'bin', 'data', 'vendor', 'webview2', 'webview-data', 'node_modules', 'draft', 'logs')   # not code: libraries, the user's files, screenshots
$NoteWidth = 70   # longer header lines are cut

# The first line of a file's header comment, without the comment marks.
# The line of "=" signs that starts many headers is skipped.
function Get-HeaderNote($file) {
    if ($file.Extension -notin '.ps1', '.js', '.css', '.html', '.bat', '.md') { return '' }
    $lines = Get-Content -LiteralPath $file.FullName -TotalCount 8 -Encoding UTF8
    foreach ($line in $lines) {
        $text = $line -replace '^\s*(#|//|/\*|<!--|rem|\*)\s?', '' -replace '\s*(-->|\*/)\s*$', ''
        $text = $text.Trim()
        if ($text -match '^[=\-#*]*$' -or $text -match '^(@echo|<!DOCTYPE)') { continue }
        if ($text.Length -gt $NoteWidth) { $text = $text.Substring(0, $NoteWidth - 1) + '...' }
        return $text
    }
    return ''
}

function Show-Folder($path, $indent) {
    $children = Get-ChildItem -LiteralPath $path -Force |
        Where-Object { -not ($_.PSIsContainer -and $SkipFolders -contains $_.Name) } |
        Sort-Object @{ Expression = { -not $_.PSIsContainer } }, Name
    foreach ($child in $children) {
        if ($child.PSIsContainer) {
            Write-Output "$indent$($child.Name)/"
            Show-Folder $child.FullName "$indent    "
        } else {
            $note = if ($NoNotes) { '' } else { Get-HeaderNote $child }
            $name = "$indent$($child.Name)"
            if ($note) { Write-Output ($name.PadRight(44) + "  $note") } else { Write-Output $name }
        }
    }
}

$start = if ($Folder) { Join-Path $StudioDir $Folder } else { $StudioDir }
Write-Output "$(Split-Path $start -Leaf)/   (left out: $($SkipFolders -join ', '))"
Show-Folder $start '    '
