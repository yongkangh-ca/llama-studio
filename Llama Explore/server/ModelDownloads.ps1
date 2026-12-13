# =====================================================================
#  ModelDownloads: downloading models, and deleting them  (loaded by Server.ps1)
#
#  Each download runs in its own background process (jobs\DownloadModel.ps1,
#  using Windows' built-in curl), so the app keeps working while it downloads.
#  Downloads are remembered in data\downloads, and continue where they
#  stopped if they are paused, interrupted, or the app is closed.
#  Finding models is in HuggingFace.ps1.
# =====================================================================

$DownloadsDir = Join-Path $DataDir 'downloads'
New-Item -ItemType Directory -Force $DownloadsDir | Out-Null

$Downloads = @{
    Running  = @{}   # download id -> its background process
    Progress = @{}   # download id -> last measured bytes and time (for the speed)
}

# ---------- Downloading ----------

# Starts downloading one version of a model (all its parts, plus the vision file if there is one),
# or one helper file (into the author's helper folder, without the vision file)
function Start-HubDownload($repo, $versionName, [string[]]$paths) {
    Assert-RepoName $repo
    foreach ($path in $paths) {
        if ($path -notlike '*.gguf' -or $path -match '\.\.|^/|:|\\') { throw "Not a model file: $path" }
    }
    $helperCount = @($paths | Where-Object { Test-HelperFile $_ }).Count
    if ($helperCount -gt 0 -and $helperCount -ne $paths.Count) { throw 'A model and a helper file cannot be downloaded together.' }
    $isHelper = $helperCount -gt 0

    # Ask Hugging Face for the real sizes (never trust sizes sent by the page)
    $allFiles = @(Invoke-HubApi "models/$repo/tree/main?recursive=true" | Where-Object { $_.type -eq 'file' })
    $wanted = @($allFiles | Where-Object { $paths -contains $_.path })
    if ($wanted.Count -ne $paths.Count) { throw 'Some files of this version were not found on Hugging Face.' }

    if ($isHelper) {
        $folder = Get-HelperFolder $repo
    } else {
        $folder = Get-ModelFolder $repo
        $vision = Select-VisionFile ($allFiles | Where-Object { $_.path -like '*.gguf' })
        $haveVision = (Test-Path $folder) -and @(Get-ChildItem $folder -Filter '*mmproj*.gguf' -File).Count -gt 0
        if ($vision -and -not $haveVision) { $wanted += $vision }
    }

    # One download at a time per model folder and version
    foreach ($other in Get-Downloads) {
        if ($other.repo -eq $repo -and $other.version -eq $versionName -and $other.state -ne 'done') { throw 'This version is already in the download list.' }
    }

    # Enough room on the drive?
    $total = ($wanted | Measure-Object size -Sum).Sum
    $free = (Get-Hardware).freeDisk
    if ($free -and $total -gt $free) {
        throw ('Not enough room on the drive: needs {0:N1} GB, {1:N1} GB free.' -f ($total / 1GB), ($free / 1GB))
    }

    $id = (Get-Date).ToString('yyyyMMdd-HHmmss-fff')
    $job = @{
        id      = $id
        repo    = $repo
        version = $versionName
        folder  = $folder
        files   = @($wanted | ForEach-Object {
            # Each part of the address is encoded, e.g. spaces become %20
            $address = ($_.path -split '/' | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
            @{ url = "$HubSite/$repo/resolve/main/$address"; path = (Join-Path $folder (Split-Path $_.path -Leaf)); size = [double]$_.size }
        })
    }
    [IO.File]::WriteAllText((Join-Path $DownloadsDir "$id.json"), ($job | ConvertTo-Json -Depth 5), $Utf8)
    Resume-HubDownload $id
}

# Starts (or continues) a download in its own background process
function Resume-HubDownload($id) {
    $jobFile = Get-DownloadFile $id
    if ($Downloads.Running[$id] -and -not $Downloads.Running[$id].HasExited) { return }
    Set-DownloadState $id 'downloading' ''
    $Downloads.Running[$id] = Start-Process powershell -WindowStyle Hidden -PassThru -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass',
        '-File', "`"$(Join-Path $PSScriptRoot 'jobs\DownloadModel.ps1')`"", '-JobFile', "`"$jobFile`"", '-UserAgent', "`"$HonestAgent`"")
}

# Stops a download; what was downloaded so far is kept, so it can continue later
function Suspend-HubDownload($id) {
    $process = $Downloads.Running[$id]
    if ($process -and -not $process.HasExited) {
        & taskkill.exe /F /T /PID $process.Id 2>&1 | Out-Null   # /T also stops its curl
        $process.WaitForExit(5000) | Out-Null
    }
    $Downloads.Running.Remove($id)
    $state = Read-DownloadState $id
    if ($state.state -eq 'downloading') { Set-DownloadState $id 'paused' '' }
}

# Stops a download and deletes its files (unfinished ones, and the parts of an unfinished version)
function Stop-HubDownload($id) {
    Suspend-HubDownload $id
    $job = Read-DownloadJob $id
    $state = Read-DownloadState $id
    if ($state.state -ne 'done') {
        foreach ($file in $job.files) {
            foreach ($path in "$($file.path).part", $file.path) {
                # curl may need a moment to let go of the file after being stopped
                for ($try = 0; $try -lt 15 -and (Test-Path -LiteralPath $path); $try++) {
                    try { Remove-Item -LiteralPath $path -Force -ErrorAction Stop } catch { Start-Sleep -Milliseconds 200 }
                }
            }
        }
        # Remove the model's folder (and the author's folder) if this left them empty
        foreach ($folder in $job.folder, (Split-Path $job.folder -Parent)) {
            if ((Test-Path -LiteralPath $folder) -and -not (Get-ChildItem -LiteralPath $folder -Force)) { Remove-Item -LiteralPath $folder }
        }
    }
    Remove-DownloadEntry $id
}

# Takes a finished or failed download off the list (the model files stay)
function Remove-DownloadEntry($id) {
    $jobFile = Get-DownloadFile $id
    Remove-Item -LiteralPath $jobFile, ($jobFile -replace '\.json$', '.state.json'), ($jobFile -replace '\.json$', '.curl.log') -Force -ErrorAction SilentlyContinue
    $Downloads.Progress.Remove($id)
}

# When the app closes: pause every download (they continue next time)
function Suspend-AllDownloads {
    foreach ($id in @($Downloads.Running.Keys)) { Suspend-HubDownload $id }
}

# Every download with its progress and speed
function Get-Downloads {
    $list = foreach ($jobFile in Get-ChildItem $DownloadsDir -Filter '*.json' -File | Where-Object { $_.Name -match '^[\d-]+\.json$' }) {
        $id = $jobFile.BaseName
        $job = Read-DownloadJob $id
        $state = Read-DownloadState $id
        $running = $Downloads.Running[$id] -and -not $Downloads.Running[$id].HasExited
        $status = $state.state
        if ($status -eq 'downloading' -and -not $running) { $status = 'paused' }   # e.g. the app was closed

        # A finished download whose model was deleted since (in the app or by hand):
        # take it off the list. The vision file (mmproj) alone does not count as the model.
        if ($status -eq 'done') {
            $modelFiles = @($job.files | Where-Object { $_.path -notmatch 'mmproj' })
            $modelStillThere = @($modelFiles | Where-Object { Test-Path -LiteralPath $_.path }).Count -gt 0
            if (-not $modelStillThere) { Remove-DownloadEntry $id; continue }
        }

        # Bytes so far: finished files count fully, unfinished ones by their ".part" file
        $total = 0; $done = 0
        foreach ($file in $job.files) {
            $total += $file.size
            if (Test-Path -LiteralPath $file.path) { $done += $file.size }
            elseif (Test-Path -LiteralPath "$($file.path).part") { $done += (Get-Item -LiteralPath "$($file.path).part").Length }
        }

        # Speed: bytes since the last check, divided by the time in between
        $speed = 0
        $now = Get-Date
        $last = $Downloads.Progress[$id]
        if ($last -and $running) {
            $seconds = ($now - $last.time).TotalSeconds
            if ($seconds -gt 0.5) { $speed = [Math]::Max(0, ($done - $last.bytes) / $seconds) } else { $speed = $last.speed }
        }
        if (-not $last -or ($now - $last.time).TotalSeconds -gt 0.5) { $Downloads.Progress[$id] = @{ bytes = $done; time = $now; speed = $speed } }

        @{ id = $id; repo = $job.repo; version = $job.version; state = $status; message = $state.message
           done = [double]$done; total = [double]$total; speed = [double]$speed }
    }
    return @($list | Sort-Object { $_.id })
}

function Get-DownloadFile($id) {
    if ("$id" -notmatch '^[\d-]+$') { throw "Not a download: $id" }
    return (Join-Path $DownloadsDir "$id.json")
}
function Read-DownloadJob($id) { return [IO.File]::ReadAllText((Get-DownloadFile $id)) | ConvertFrom-Json }
function Read-DownloadState($id) {
    $stateFile = (Get-DownloadFile $id) -replace '\.json$', '.state.json'
    try { return [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json } catch { return @{ state = 'paused'; message = '' } }
}
function Set-DownloadState($id, $state, $message) {
    $stateFile = (Get-DownloadFile $id) -replace '\.json$', '.state.json'
    [IO.File]::WriteAllText($stateFile, (@{ state = $state; message = $message } | ConvertTo-Json), $Utf8)
}

# ---------- Deleting ----------

# Deletes a model for good: all its parts. If nothing else is left in its folder
# except the vision file and small extras, the whole folder goes.
function Remove-LocalModel($modelPath) {
    $modelsDir = [IO.Path]::GetFullPath((Get-ModelsDir)).TrimEnd('\')
    $full = [IO.Path]::GetFullPath([string]$modelPath)
    if (-not $full.StartsWith($modelsDir + '\', [StringComparison]::OrdinalIgnoreCase) -or $full -notlike '*.gguf') {
        throw 'Only models inside the models folder can be deleted.'
    }
    if (-not (Test-Path -LiteralPath $full)) { throw 'This model is not there any more.' }
    $running = Get-RunningModel   # ModelFiles.ps1
    if ($running -and $running.path -and [IO.Path]::GetFullPath($running.path) -eq $full) { throw 'This model is loaded in Llama Chat. Eject it there first.' }

    $folder = Split-Path $full -Parent
    $base = (Split-Path $full -Leaf) -replace '-\d{5}-of-\d{5}(?=\.gguf$)', ''
    $parts = @(Get-ChildItem -LiteralPath $folder -Filter '*.gguf' -File |
               Where-Object { ($_.Name -replace '-\d{5}-of-\d{5}(?=\.gguf$)', '') -eq $base })
    $parts | Remove-Item -Force

    $otherModels = @(Get-ChildItem -LiteralPath $folder -Filter '*.gguf' -File | Where-Object { $_.Name -notmatch 'mmproj' })
    if ($otherModels.Count -eq 0 -and $folder -ne $modelsDir) {
        Remove-Item -LiteralPath $folder -Recurse -Force
        $author = Split-Path $folder -Parent
        if ($author -ne $modelsDir -and -not (Get-ChildItem -LiteralPath $author -Force)) { Remove-Item -LiteralPath $author }
    }
}
