# =====================================================================
#  Files: lets the model look into folders and read files   (loaded by Server.ps1)
#
#  Only inside the folders the user listed in Settings ("readableFolders"),
#  and only reading: nothing here can change, move or delete a file.
#  Every path is checked here, whatever the page or the model asks for.
# =====================================================================

$MaxReadSize = 30MB   # bigger files are refused
$MaxListed   = 300    # at most this many items are listed per folder

# File types sent as pictures, so the page knows what they are
$PictureTypes = @{
    '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.jpeg' = 'image/jpeg'
    '.gif' = 'image/gif'; '.webp' = 'image/webp'; '.bmp' = 'image/bmp'
}

# The folders from Settings, as full paths without a "\" at the end
function Get-ReadableFolders {
    $lines = ([string](Read-Settings).page.readableFolders) -split "`r?`n"
    $folders = foreach ($line in $lines) {
        $folder = $line.Trim().Trim('"')
        if ($folder -and [IO.Path]::IsPathRooted($folder)) { [IO.Path]::GetFullPath($folder).TrimEnd('\') }
    }
    return @($folders)
}

# Checks that a path is inside one of the readable folders and returns its full form.
# Throws a message the model can understand if it is not.
function Resolve-ReadablePath($path) {
    $folders = Get-ReadableFolders
    if ($folders.Count -eq 0) { throw 'No readable folders are set. The user can add some in Settings.' }

    $path = ([string]$path).Trim().Trim('"')
    if (-not [IO.Path]::IsPathRooted($path)) { throw "Please give a full path, starting from one of these folders: $($folders -join '; ')" }
    $full = [IO.Path]::GetFullPath($path).TrimEnd('\')   # also resolves tricks like "folder\..\..\Windows"

    foreach ($folder in $folders) {
        $isInside = $full.Equals($folder, [StringComparison]::OrdinalIgnoreCase) -or
                    $full.StartsWith($folder + '\', [StringComparison]::OrdinalIgnoreCase)
        if (-not $isInside) { continue }

        # A shortcut-like folder link ("junction" or "symbolic link") inside a readable folder
        # could point anywhere on the computer, so links are not followed
        $step = $full
        while ($step.Length -gt $folder.Length) {
            $item = Get-Item -LiteralPath $step -Force -ErrorAction SilentlyContinue
            if ($item -and $item.LinkType) { throw "Not allowed: $step is a link to another place." }
            $step = Split-Path $step -Parent
        }
        if ($full.EndsWith(':')) { $full += '\' }   # "C:" alone would mean "the current folder on C:"
        return $full
    }
    throw "Not allowed: $full is outside the folders the user allows ($($folders -join '; '))."
}

# What is inside a folder. Without a path: the readable folders themselves.
function Get-FolderListing($path) {
    if (-not $path) {
        $entries = @(Get-ReadableFolders | ForEach-Object { @{ name = $_; folder = $true } })
        return @{ folder = $null; entries = $entries; more = $false }
    }

    $full = Resolve-ReadablePath $path
    if (-not (Test-Path -LiteralPath $full -PathType Container)) { throw "Not a folder (or it does not exist): $full" }

    # Folders first, then files, by name; hidden and system items are left out
    $items = @(Get-ChildItem -LiteralPath $full -Force -ErrorAction SilentlyContinue |
               Where-Object { -not ($_.Attributes -band [IO.FileAttributes]'Hidden, System') } |
               Sort-Object @{ Expression = { -not $_.PSIsContainer } }, Name)
    $entries = @($items | Select-Object -First $MaxListed | ForEach-Object {
        if ($_.PSIsContainer) { @{ name = $_.Name; folder = $true } }
        else { @{ name = $_.Name; folder = $false; size = $_.Length; modified = $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm') } }
    })
    return @{ folder = $full; entries = $entries; more = ($items.Count -gt $MaxListed) }
}

# A file's bytes and type, for the page to read (it turns PDF and Word into text)
function Read-AllowedFile($path) {
    $full = Resolve-ReadablePath $path
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Not a file (or it does not exist): $full" }

    $file = Get-Item -LiteralPath $full -Force
    if ($file.Length -gt $MaxReadSize) { throw "Too big to read: $full is $([Math]::Round($file.Length / 1MB)) MB." }

    $type = $PictureTypes[$file.Extension.ToLower()]
    if (-not $type) { $type = 'application/octet-stream' }
    return @{ bytes = [IO.File]::ReadAllBytes($full); type = $type }
}
