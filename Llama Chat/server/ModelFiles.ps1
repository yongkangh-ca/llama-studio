# =====================================================================
#  ModelFiles: the models on this computer  (loaded by Server.ps1;
#  the same in every app)
#
#  Lists the .gguf files in the models folder. Llama Chat shows them in its
#  model picker; Llama Explore downloads into this folder and deletes from it.
# =====================================================================

# ---------- The models folder ----------

# Always "models" inside Llama Studio (e.g. C:\Applications\llama\Llama Studio\models), so
# every app looks in the same place without having to agree on a setting
function Get-ModelsDir {
    return $ModelsDir
}

# ---------- The models in it ----------

# Helper files (see Test-HelperFile) are downloaded into the author's folder, in
# models\<author>\helper\<model>: next to that author's models, never mixed with them.
# <model> is the model's folder, so each helper file stays with its own model.
$HelperFolderName = 'helper'

# Where the helper files of a model folder go, e.g. models\unsloth\helper\Qwen4-35B-A3B-GGUF
function Get-HelperFolderOf($dir, $author, $model) {
    return (Join-Path (Join-Path (Join-Path $dir $author) $HelperFolderName) $model)
}

# $true for a file in a helper folder: models\<author>\helper\<model>\...
function Test-InHelperFolder($fullPath, $dir) {
    $inside = $fullPath.Substring($dir.TrimEnd('\').Length).TrimStart('\') -split '\\'
    return $inside.Count -ge 4 -and $inside[1] -eq $HelperFolderName
}

# Lists .gguf files, skipping vision add-ons (mmproj), extra parts of split models,
# and helper files that cannot run alone (also everything in the helper folders)
function Get-ModelList($dir) {
    if (-not (Test-Path $dir)) { return @() }
    $files = Get-ChildItem $dir -Recurse -Filter *.gguf -File | Where-Object {
        $isVisionAddon = $_.Name -match 'mmproj'
        $isHelper      = (Test-HelperFile $_.Name) -or (Test-InHelperFolder $_.FullName $dir)
        -not $isVisionAddon -and -not (Test-ExtraPart $_.Name) -and -not $isHelper
    }
    return @(Get-FileSizes $files $dir)
}

# The files in the helper folders, listed like models, with the author and model
# folder they belong to (Llama Explore lists them; Llama Chat offers the speed-up ones)
function Get-HelperList($dir) {
    if (-not (Test-Path $dir)) { return @() }
    $files = Get-ChildItem $dir -Recurse -Filter *.gguf -File |
             Where-Object { (Test-InHelperFolder $_.FullName $dir) -and -not (Test-ExtraPart $_.Name) }
    return @(Get-FileSizes $files $dir | ForEach-Object {
        $parts = $_.name -split '\\'   # <author>\helper\<model>\<file>
        $_.author = $parts[0]
        $_.model  = $parts[2]
        $_.kind   = Get-HelperKind $_.name
        $_
    })
}

# "-00002-of-00003": the second part of a model split into several files
function Test-ExtraPart($fileName) {
    return ($fileName -match '-(\d+)-of-\d+') -and ([int]$Matches[1] -gt 1)
}

# Path, name (inside $dir) and size of each file; a split file counts all its parts
function Get-FileSizes($files, $dir) {
    # No files: return an empty list. In PowerShell 5.1, $null | ForEach-Object
    # still runs once (with $_ empty), which would fail below.
    if (-not $files) { return @() }
    return @($files | ForEach-Object {
        # A split model's size is all its parts together
        $base  = $_.Name -replace '-\d{5}-of-\d{5}(?=\.gguf$)', ''
        $bytes = (Get-ChildItem -LiteralPath $_.DirectoryName -Filter *.gguf -File |
                  Where-Object { ($_.Name -replace '-\d{5}-of-\d{5}(?=\.gguf$)', '') -eq $base } |
                  Measure-Object Length -Sum).Sum
        @{
            path = $_.FullName
            name = $_.FullName.Substring($dir.Length).TrimStart('\')
            size = [math]::Round($bytes / 1GB, 2)   # in GB
            bytes = [double]$bytes
        }
    })
}

# The model llama-server.exe is running now, found by looking at the running
# programs (so Llama Explore knows it without asking the app that runs it). $null if none.
# One that is stopping has no command line any more: it does not count.
# Returns @{ path = the model file; engineFolder = the llama.cpp folder it runs from }
function Get-RunningModel {
    $server = Get-CimInstance Win32_Process -Filter "Name = 'llama-server.exe'" -ErrorAction SilentlyContinue |
              Where-Object { $_.CommandLine } | Select-Object -First 1
    if (-not $server) { return $null }
    $modelPath = if ($server.CommandLine -match '-m\s+"([^"]+)"') { $Matches[1] } else { $null }
    return @{ path = $modelPath; engineFolder = (Split-Path -Parent $server.ExecutablePath) }
}

# Files that are not a model to chat with:
#   - small "draft" models that help a big one answer faster (MTP, dflash)
#   - "imatrix" files, used to make versions
#   - "engram" tables: extra parts some models can swap in (llama.cpp --ple). The
#     model files already contain one; alone they cannot run (no tokenizer, 1 tensor).
# Llama Explore lists them apart from a model's versions, and downloads them
# into the helper folder (see above).
function Test-HelperFile($path) {
    return $path -match '(?i)(^|/|\\)(mtp|dflash|draft|engram)[^/\\]*(/|\\|-|_|\.gguf$)|(^|/|\\)imatrix[^/\\]*\.gguf$|-engram-(BF16|F16|F32|Q\d|IQ\d)'
}

# What kind of helper file it is: "speedup" (a small model that helps a big one
# answer faster), "engram" or "imatrix" (see above)
function Get-HelperKind($path) {
    if ($path -match '(?i)imatrix') { return 'imatrix' }
    if ($path -match '(?i)engram')  { return 'engram' }
    return 'speedup'
}
