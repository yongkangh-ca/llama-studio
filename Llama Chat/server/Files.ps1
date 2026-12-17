# =====================================================================
#  Files: lets the model look into a project's folder and read its files   (loaded by Server.ps1)
#
#  Only inside the folder of the chat's own project (Llama Chat\Projects\<name>,
#  see Projects.ps1), and only reading: nothing here can change, move or delete
#  a file. Every path is checked here, whatever the page or the model asks for.
#  The page says which project the chat belongs to; the model can't choose it.
# =====================================================================

$MaxReadSize = 30MB   # bigger files are refused
$MaxListed   = 300    # at most this many items are listed per folder

# File types sent as pictures, so the page knows what they are
$PictureTypes = @{
    '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.jpeg' = 'image/jpeg'
    '.gif' = 'image/gif'; '.webp' = 'image/webp'; '.bmp' = 'image/bmp'
}

# Checks that a path is inside the project's folder and returns its full form.
# A path that does not start with a drive (e.g. "notes\week 1.pdf") is taken from the project folder.
# Throws a message the model can understand if it is not allowed.
function Resolve-ReadablePath($path, $project) {
    $folder = Get-ProjectPath $project   # throws if there is no such project (Projects.ps1)
    if ((Get-Item -LiteralPath $folder -Force).LinkType) { throw "Not allowed: the project folder $folder is a link to another place." }

    $path = ([string]$path).Trim().Trim('"')
    if (-not [IO.Path]::IsPathRooted($path)) { $path = Join-Path $folder $path }
    $full = [IO.Path]::GetFullPath($path).TrimEnd('\')   # also resolves tricks like "folder\..\..\Windows"

    $isInside = $full.Equals($folder, [StringComparison]::OrdinalIgnoreCase) -or
                $full.StartsWith($folder + '\', [StringComparison]::OrdinalIgnoreCase)
    if (-not $isInside) { throw "Not allowed: $full is outside the project folder ($folder)." }

    # A shortcut-like folder link ("junction" or "symbolic link") inside the project folder
    # could point anywhere on the computer, so links are not followed
    $step = $full
    while ($step.Length -gt $folder.Length) {
        $item = Get-Item -LiteralPath $step -Force -ErrorAction SilentlyContinue
        if ($item -and $item.LinkType) { throw "Not allowed: $step is a link to another place." }
        $step = Split-Path $step -Parent
    }
    return $full
}
# What is inside a folder of the project. Without a path: the project folder itself.
function Get-FolderListing($path, $project) {
    $full = Resolve-ReadablePath $path $project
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
function Read-AllowedFile($path, $project) {
    $full = Resolve-ReadablePath $path $project
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Not a file (or it does not exist): $full" }

    $file = Get-Item -LiteralPath $full -Force
    if ($file.Length -gt $MaxReadSize) { throw "Too big to read: $full is $([Math]::Round($file.Length / 1MB)) MB." }

    $type = $PictureTypes[$file.Extension.ToLower()]
    if (-not $type) { $type = 'application/octet-stream' }
    return @{ bytes = [IO.File]::ReadAllBytes($full); type = $type }
}
