# =====================================================================
#  ModelFiles: the models on this computer  (loaded by Server.ps1;
#  the same in both apps)
#
#  Lists the .gguf files in the models folder. Llama Chat shows them in its
#  model picker; Llama Explore downloads into this folder and deletes from it.
# =====================================================================

# ---------- The models folder ----------

# Always "models" inside Llama Studio (e.g. C:\Applications\llama\Llama Studio\models), so
# both apps look in the same place without having to agree on a setting
function Get-ModelsDir {
    return $ModelsDir
}

# ---------- The models in it ----------

# Helper files (see Test-HelperFile) are downloaded into their own folder,
# models\helpers\<author>\<model>, so they never mix with the models
function Get-HelpersDir($dir = (Get-ModelsDir)) {
    return (Join-Path $dir 'helpers')
}

# Lists .gguf files, skipping vision add-ons (mmproj), extra parts of split models,
# and helper files that cannot run alone (also everything in the helpers folder)
function Get-ModelList($dir) {
    if (-not (Test-Path $dir)) { return @() }
    $helpersDir = (Get-HelpersDir $dir) + '\'
    $files = Get-ChildItem $dir -Recurse -Filter *.gguf -File | Where-Object {
        $isVisionAddon = $_.Name -match 'mmproj'
        $isHelper      = (Test-HelperFile $_.Name) -or $_.FullName.StartsWith($helpersDir, [StringComparison]::OrdinalIgnoreCase)
        -not $isVisionAddon -and -not (Test-ExtraPart $_.Name) -and -not $isHelper
    }
    return @(Get-FileSizes $files $dir)
}

# The helper files in the helpers folder, listed like models (Llama Explore shows them)
function Get-HelperList($dir) {
    $helpersDir = Get-HelpersDir $dir
    if (-not (Test-Path $helpersDir)) { return @() }
    $files = Get-ChildItem $helpersDir -Recurse -Filter *.gguf -File | Where-Object { -not (Test-ExtraPart $_.Name) }
    return @(Get-FileSizes $files $helpersDir | ForEach-Object { $_.kind = Get-HelperKind $_.name; $_ })
}

# "-00002-of-00003": the second part of a model split into several files
function Test-ExtraPart($fileName) {
    return ($fileName -match '-(\d+)-of-\d+') -and ([int]$Matches[1] -gt 1)
}

# Path, name (inside $dir) and size of each file; a split file counts all its parts
function Get-FileSizes($files, $dir) {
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
# programs (so Llama Explore knows it without asking Llama Chat). $null if none.
# Returns @{ path = the model file; engineFolder = the llama.cpp folder it runs from }
function Get-RunningModel {
    $server = Get-CimInstance Win32_Process -Filter "Name = 'llama-server.exe'" -ErrorAction SilentlyContinue |
              Select-Object -First 1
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
# into the helpers folder.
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
