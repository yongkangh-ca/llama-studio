# =====================================================================
#  ModelFiles: the models on this computer  (loaded by Server.ps1)
#
#  Lists the .gguf files in the models folder. Llama Chat shows them in its
#  model picker; Llama Explore downloads into this folder and deletes from it.
# =====================================================================

# ---------- The models folder ----------

function Get-ModelsDir {
    $saved = (Read-Settings).modelsDir                 # Read-Settings is in Settings.ps1
    if ($saved) { return $saved }
    return (Join-Path $RootDir 'models')
}

function Save-ModelsDir($dir) {
    Save-Setting 'modelsDir' $dir
}

# ---------- The models in it ----------

# Lists .gguf files, skipping vision add-ons (mmproj), extra parts of split models,
# and helper files that cannot run alone
function Get-ModelList($dir) {
    if (-not (Test-Path $dir)) { return @() }
    $files = Get-ChildItem $dir -Recurse -Filter *.gguf -File | Where-Object {
        $isVisionAddon = $_.Name -match 'mmproj'
        $isExtraPart   = ($_.Name -match '-(\d+)-of-\d+') -and ([int]$Matches[1] -gt 1)
        $isHelper      = Test-HelperFile $_.Name
        -not $isVisionAddon -and -not $isExtraPart -and -not $isHelper
    }
    return @($files | ForEach-Object {
        # A split model's size is all its parts together
        $base  = $_.Name -replace '-\d{5}-of-\d{5}(?=\.gguf$)', ''
        $bytes = (Get-ChildItem -LiteralPath $_.DirectoryName -Filter *.gguf -File |
                  Where-Object { ($_.Name -replace '-\d{5}-of-\d{5}(?=\.gguf$)', '') -eq $base } |
                  Measure-Object Length -Sum).Sum
        @{
            path = $_.FullName
            name = $_.FullName.Substring($dir.Length).TrimStart('\')
            size = [math]::Round($bytes / 1GB, 2)
        }
    })
}

# Files that are not a model to chat with:
#   - small "draft" models that help a big one answer faster (MTP, dflash)
#   - "imatrix" files, used to make versions
#   - "engram" tables: extra parts some models can swap in (llama.cpp --ple). The
#     model files already contain one; alone they cannot run (no tokenizer, 1 tensor).
# Also used by Llama Explore, to leave them out of a model's versions.
function Test-HelperFile($path) {
    return $path -match '(?i)(^|/)(mtp|dflash|draft|engram)[^/]*(/|-|_|\.gguf$)|(^|/)imatrix[^/]*\.gguf$|-engram-(BF16|F16|F32|Q\d|IQ\d)'
}
