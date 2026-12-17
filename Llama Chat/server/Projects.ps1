# =====================================================================
#  Projects: a folder of files that a group of chats shares   (loaded by Server.ps1)
#
#    Llama Chat\Projects\<project name>\    the project's files (not in Git)
#
#  A chat belongs to a project when its chat file says "project": "<name>"
#  (data\chats, Chats.ps1). The model may read only the files of the chat's
#  own project (Files.ps1). Files get into a project folder in two ways:
#  the user adds them to a message in a project chat (Save-ProjectFile), or
#  puts them there in File Explorer. The model never writes here.
# =====================================================================

$ProjectsDir = Join-Path $AppDir 'Projects'
New-Item -ItemType Directory -Force $ProjectsDir | Out-Null

$MaxUploadSize = 30MB   # the same as the biggest file the model may read (Files.ps1)

# Makes a name safe as a folder or file name: no \ / : * ? " < > |, no dots or spaces at the end
function ConvertTo-SafeName([string]$name, [int]$maxLength) {
    $safe = ($name -replace '[\\/:*?"<>|\x00-\x1f]', '-')
    $safe = ($safe -replace '\s+', ' ').Trim().TrimEnd('.', ' ')
    if ($safe.Length -gt $maxLength) { $safe = $safe.Substring(0, $maxLength).Trim() }
    return $safe
}

# The full path of a project's folder. Throws if there is no such project.
function Get-ProjectPath([string]$name) {
    $safe = ConvertTo-SafeName $name 60
    if (-not $safe -or $safe -ne $name) { throw "Not a project name: $name" }
    $path = Join-Path $ProjectsDir $safe
    if (-not (Test-Path -LiteralPath $path -PathType Container)) { throw "There is no project named ""$name"" (Llama Chat\Projects)." }
    return $path
}

# Every project: its name, folder and how many files it has (folders inside count their files too)
function Get-Projects {
    return @(Get-ChildItem -LiteralPath $ProjectsDir -Directory | Sort-Object Name | ForEach-Object {
        $fileCount = @(Get-ChildItem -LiteralPath $_.FullName -File -Recurse -ErrorAction SilentlyContinue).Count
        @{ name = $_.Name; folder = $_.FullName; files = $fileCount }
    })
}

# Makes a project folder and returns the name it got (made safe for a folder)
function New-Project([string]$name) {
    $safe = ConvertTo-SafeName $name 60
    if (-not $safe) { throw 'Please give the project a name.' }
    $path = Join-Path $ProjectsDir $safe
    if (Test-Path -LiteralPath $path) { throw "A project named ""$safe"" already exists." }
    New-Item -ItemType Directory $path | Out-Null
    return $safe
}

# Moves a project's folder, with its files, to the Recycle Bin (its chats are removed by the page)
function Remove-Project([string]$name) {
    $path = Get-ProjectPath $name
    Add-Type -AssemblyName Microsoft.VisualBasic
    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($path, 'OnlyErrorDialogs', 'SendToRecycleBin')
}

# Saves a file the user added to a message into the project folder, and returns its name there.
# A file with the same name is never replaced: the new one becomes "name (2).pdf".
function Save-ProjectFile([string]$project, [string]$fileName, [string]$base64) {
    $folder = Get-ProjectPath $project
    $bytes = [Convert]::FromBase64String($base64)
    if ($bytes.Length -gt $MaxUploadSize) { throw "Too big for a project: $fileName is $([Math]::Round($bytes.Length / 1MB)) MB (at most 30 MB)." }

    $safe = ConvertTo-SafeName ([IO.Path]::GetFileName($fileName)) 120
    if (-not $safe) { $safe = 'file' }
    $stem = [IO.Path]::GetFileNameWithoutExtension($safe)
    $extension = [IO.Path]::GetExtension($safe)
    $name = $safe
    $number = 2
    while (Test-Path -LiteralPath (Join-Path $folder $name)) { $name = "$stem ($number)$extension"; $number++ }

    [IO.File]::WriteAllBytes((Join-Path $folder $name), $bytes)
    return $name
}
