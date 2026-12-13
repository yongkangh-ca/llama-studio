# =====================================================================
#  ModelFiles: the models on this computer  (loaded by Server.ps1;
#  the same in both apps)
#
#  Lists the .gguf files in the models folder. Llama Chat shows them in its
#  model picker; Llama Explore downloads into this folder and deletes from it.
# =====================================================================

# ---------- The models folder ----------

# Always "models" next to Llama Studio (e.g. C:\Applications\llama\models), so
# both apps look in the same place without having to agree on a setting
function Get-ModelsDir {
    return (Join-Path $RootDir 'models')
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
# Also used by Llama Explore, to leave them out of a model's versions.
function Test-HelperFile($path) {
    return $path -match '(?i)(^|/)(mtp|dflash|draft|engram)[^/]*(/|-|_|\.gguf$)|(^|/)imatrix[^/]*\.gguf$|-engram-(BF16|F16|F32|Q\d|IQ\d)'
}
