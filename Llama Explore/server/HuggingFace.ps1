# =====================================================================
#  HuggingFace: finding models on Hugging Face  (loaded by Server.ps1)
#
#  Search, the versions of a model, its model card, and whether a version
#  fits this PC. Uses Hugging Face's public API: no account needed.
#  ("Hub" in the function names = the Hugging Face Hub, their model site.)
#  Downloading is in ModelDownloads.ps1.
# =====================================================================

$HubSite = 'https://huggingface.co'

$HardwareInfo = $null   # graphics card and computer memory, read once (they don't change)

# Asks Hugging Face's API. The app says honestly who it is.
function Invoke-HubApi($path) {
    $answer = Invoke-RestMethod "$HubSite/api/$path" -Headers @{ 'User-Agent' = $HonestAgent } -TimeoutSec 30
    # Windows PowerShell hands a JSON list on as one single object; "return" of a
    # variable passes the items on one by one, so filters like Where-Object see each item
    return $answer
}

# "unsloth/Qwen4-35B-A3B-GGUF" - only letters, digits, - _ . and one "/"
function Assert-RepoName($repo) {
    if ("$repo" -notmatch '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$' -or "$repo" -match '\.\.') { throw "Not a model name: $repo" }
}

# ---------- Your computer ----------

# How much graphics card memory (VRAM) and computer memory (RAM) there is,
# and how much room is left on the drive with the models
function Get-Hardware {
    if (-not $script:HardwareInfo) {
        $gpu = ''; $vram = 0
        try {
            # NVIDIA cards: e.g. "NVIDIA GeForce RTX 5070, 12227"
            $line = & nvidia-smi --query-gpu=name,memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1
            if ($line) { $gpu, $mib = $line -split ',\s*'; $vram = [double]$mib * 1MB }
        } catch {}
        $ram = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory
        $script:HardwareInfo = @{ gpu = $gpu; vram = $vram; ram = [double]$ram }
    }
    $free = 0
    try { $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot((Get-ModelsDir)))).AvailableFreeSpace } catch {}
    return @{ gpu = $HardwareInfo.gpu; vram = $HardwareInfo.vram; ram = $HardwareInfo.ram; freeDisk = [double]$free }
}

# Will a model of this size run well here?
#   gpu      fits completely in the graphics card: fast
#   partial  part of it runs from computer memory: works, but slower
#   toobig   bigger than graphics card and computer memory together
function Get-Fit($bytes) {
    $hardware = Get-Hardware
    $needed = $bytes + 1.5GB      # room for the conversation ("context") and the rest
    if ($hardware.vram -gt 0 -and $needed -le $hardware.vram) { return 'gpu' }
    if ($needed -le $hardware.vram + $hardware.ram * 0.75) { return 'partial' }
    return 'toobig'
}

# ---------- Searching ----------

# Extra facts Hugging Face sends with each model when asked ("gguf" holds the
# architecture, the context length and the chat template)
$HubFields = (@('downloads', 'likes', 'lastModified', 'gguf', 'tags', 'pipeline_tag', 'gated') |
              ForEach-Object { "expand[]=$_" }) -join '&'

# How the list can be sorted
$HubSortFields = @{ downloads = 'downloads'; trending = 'trendingScore'; likes = 'likes'; updated = 'lastModified' }

$HubPageSize = 40   # models per page; scrolling down the list asks for the next page

# Models with GGUF files (the format llama.cpp runs). With no words: the most popular ones.
# Only GGUF: other formats (original weights, LoRA patches) cannot run in llama.cpp.
#
# Results come one page at a time. $cursor is Hugging Face's bookmark for the next
# page (from the answer before, $null for the first page). The answer has
# "next": the bookmark for the page after this one, or $null when there is no more.
function Search-Hub($query, $sort, $cursor) {
    $field = $HubSortFields["$sort"]
    if (-not $field) { $field = 'downloads' }
    $words = ([string]$query).Trim()
    $search = if ($words) { 'search=' + [Uri]::EscapeDataString($words) + '&' } else { '' }
    $page = ''
    if ($cursor) {
        # The bookmark is Hugging Face's own text, already made safe for a web address
        if ("$cursor" -notmatch '^[A-Za-z0-9%_.=-]+$') { throw 'Not a valid page bookmark.' }
        $page = "&cursor=$cursor"
    }
    $url = "$HubSite/api/models?$($search)filter=gguf&sort=$field&direction=-1&limit=$HubPageSize&$HubFields$page"

    # Invoke-WebRequest (not Invoke-RestMethod) because the bookmark comes in the "Link" header:
    #   <https://huggingface.co/api/models?...&cursor=eyJ...>; rel="next"
    $response = Invoke-WebRequest $url -Headers @{ 'User-Agent' = $HonestAgent } -TimeoutSec 30 -UseBasicParsing
    $json = [Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray())
    $found = ConvertFrom-Json $json
    $results = @($found | ForEach-Object { $_ } | ForEach-Object { ConvertTo-ModelSummary $_ })

    $next = $null
    if ("$($response.Headers['Link'])" -match '[?&]cursor=([^&>]+)>;\s*rel="next"') { $next = $Matches[1] }
    return @{ results = $results; next = $next }
}

# What the page shows about a model, from what Hugging Face sent
function ConvertTo-ModelSummary($model) {
    $author, $name = $model.id -split '/', 2
    $tags = @($model.tags)
    $template = "$($model.gguf.chat_template)"
    $license = "$($tags | Where-Object { $_ -like 'license:*' } | Select-Object -First 1)" -replace '^license:', ''
    $base = "$($tags | Where-Object { $_ -like 'base_model:quantized:*' } | Select-Object -First 1)" -replace '^base_model:quantized:', ''
    return @{
        repo      = $model.id
        author    = $author
        name      = $name
        downloads = [long]$model.downloads
        likes     = [long]$model.likes
        updated   = "$($model.lastModified)"
        params    = Get-ParameterText $model.id $model.gguf.total
        arch      = "$($model.gguf.architecture)"
        context   = [long]$model.gguf.context_length
        vision    = ($model.pipeline_tag -eq 'image-text-to-text') -or ($tags -contains 'image-text-to-text')
        tools     = $template -match '\btools\b'                              # its chat template knows about tools
        thinking  = $template -match '<think>|enable_thinking|reasoning'      # ...and about thinking first
        license   = $license
        baseModel = $base
        gated     = [bool]($model.gated -and "$($model.gated)" -ne 'False')
    }
}

# "Qwen4-35B-A3B-GGUF" -> "35B (3B active)". The name is more reliable than the
# count in the file, which may include extras such as the vision part.
function Get-ParameterText($repo, $count) {
    $name = ($repo -split '/')[-1]
    if ($name -match '(?i)(?<![\w.])(\d+x)?(\d+(?:\.\d+)?)([BM])(?![a-z0-9])') {
        $text = "$($Matches[1])$($Matches[2])$($Matches[3].ToUpper())"
        if ($name -match '(?i)-A(\d+(?:\.\d+)?)B(?![a-z0-9])') { $text += " ($($Matches[1])B active)" }
        return $text
    }
    if ($count -gt 0) {
        if ($count -ge 1e9) { return ('{0:0.#}B' -f ($count / 1e9)) }
        return ('{0:0}M' -f ($count / 1e6))
    }
    return ''
}

# The model card (README) that its makers wrote, as Markdown
function Get-HubCard($repo) {
    Assert-RepoName $repo
    try {
        $answer = Invoke-WebRequest "$HubSite/$repo/raw/main/README.md" -Headers @{ 'User-Agent' = $HonestAgent } -UseBasicParsing -TimeoutSec 30
    } catch { return @{ text = '' } }
    $reader = New-Object IO.StreamReader($answer.RawContentStream, [Text.Encoding]::UTF8)
    $text = $reader.ReadToEnd()
    $text = $text -replace '(?s)^\s*---\r?\n.*?\r?\n---\r?\n', ''   # the settings block at the top
    if ($text.Length -gt 150000) { $text = $text.Substring(0, 150000) }
    return @{ text = $text }
}

# The versions ("quantizations") of one model, e.g. Q4_K_M, Q8_0, with their size and fit.
# Big versions are split into parts (-00001-of-00002); they count as one version.
function Get-HubVersions($repo) {
    Assert-RepoName $repo
    $files  = @(Invoke-HubApi "models/$repo/tree/main?recursive=true" | Where-Object { $_.type -eq 'file' -and $_.path -like '*.gguf' })
    $folder = Get-ModelFolder $repo

    $versions = @($files | Where-Object { $_.path -notmatch 'mmproj' -and -not (Test-HelperFile $_.path) } |
        Group-Object { $_.path -replace '-\d{5}-of-\d{5}(?=\.gguf$)', '' } |
        ForEach-Object {
            $size  = ($_.Group | Measure-Object size -Sum).Sum
            $paths = @($_.Group | Sort-Object path | ForEach-Object { $_.path })
            $have  = @($paths | Where-Object { Test-Path (Join-Path $folder (Split-Path $_ -Leaf)) }).Count -eq $paths.Count
            @{
                name       = [IO.Path]::GetFileNameWithoutExtension((Split-Path $_.Name -Leaf))
                files      = $paths
                size       = [double]$size
                fit        = Get-Fit $size
                downloaded = $have
            }
        } | Sort-Object { $_.size })

    # Helper files: shown apart, and downloaded into the helpers folder (see Test-HelperFile)
    $helperFolder = Get-HelperFolder $repo
    $helpers = @($files | Where-Object { $_.path -notmatch 'mmproj' -and (Test-HelperFile $_.path) } |
        Group-Object { $_.path -replace '-\d{5}-of-\d{5}(?=\.gguf$)', '' } |
        ForEach-Object {
            $paths = @($_.Group | Sort-Object path | ForEach-Object { $_.path })
            @{
                name       = [IO.Path]::GetFileNameWithoutExtension((Split-Path $_.Name -Leaf))
                files      = $paths
                size       = [double](($_.Group | Measure-Object size -Sum).Sum)
                kind       = Get-HelperKind $_.Name
                downloaded = @($paths | Where-Object { Test-Path (Join-Path $helperFolder (Split-Path $_ -Leaf)) }).Count -eq $paths.Count
            }
        } | Sort-Object { $_.size })

    $vision = Select-VisionFile $files
    $info = ConvertTo-ModelSummary (Invoke-HubApi "models/$($repo)?$HubFields")
    return @{ repo = $repo; info = $info; versions = $versions; helpers = $helpers
              vision = $(if ($vision) { $vision.path } else { $null }) }
}

# Models that can see pictures have a separate "mmproj" file. Pick F16 (good and small).
function Select-VisionFile($files) {
    $vision = @($files | Where-Object { $_.path -match 'mmproj' })
    if ($vision.Count -eq 0) { return $null }
    $preferred = $vision | Where-Object { $_.path -match '(?i)f16' -and $_.path -notmatch '(?i)bf16' } | Select-Object -First 1
    if (-not $preferred) { $preferred = $vision | Sort-Object size | Select-Object -First 1 }
    return $preferred
}

# Where a model's files go: <models folder>\<author>\<model>, like LM Studio does
function Get-ModelFolder($repo) {
    $author, $name = $repo -split '/'
    return (Join-Path (Join-Path (Get-ModelsDir) $author) $name)
}

# Where a model's helper files go: <models folder>\<author>\helper\<model> (ModelFiles.ps1)
function Get-HelperFolder($repo) {
    $author, $name = $repo -split '/'
    return (Get-HelperFolderOf (Get-ModelsDir) $author $name)
}

