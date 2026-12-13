# =====================================================================
#  Engine: which llama.cpp runs the models, and keeping it up to date
#  (loaded by Server.ps1, before ModelRunner.ps1)
#
#  llama.cpp lives next to the app, in a folder such as
#  "llama-b13171-bin-win-cuda-13.5-x64": 13171 is the build number and
#  "win-cuda-13.5-x64" is the kind (here: for NVIDIA graphics cards).
#  The folder with the highest build number is used.
#
#  Updating: llama.cpp publishes new builds on GitHub, often several a day.
#  We look for the newest build of the same kind, download it in the
#  background (jobs\UpdateEngine.ps1), check that it works, and put it next to the
#  old one. It is used from the next time a model is loaded. The build
#  before it is kept (to go back, delete the newest folder); older ones
#  are deleted.
#
#  First install: on a new computer there is no build yet. Then the kind is
#  chosen from the graphics card (Get-FirstEngineKind) and installed the same
#  way, from the llama.cpp tab in Llama Explore. Until then Llama Chat runs,
#  but cannot load models.
#
#  Both apps ask "/api/engine/due" when they start and every hour after that
#  (Update-EngineWhenDue): GitHub is asked at most once a day.
# =====================================================================

$EngineReleases  = 'https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=30'
$EngineWorkDir   = Join-Path $DataDir 'engine'            # downloads in progress
$EngineJobFile   = Join-Path $EngineWorkDir 'update.json'
$EngineStateFile = Join-Path $EngineWorkDir 'update.state.json'
New-Item -ItemType Directory -Force $EngineWorkDir | Out-Null
$null = Get-ChildItem $RootDir -Directory -Filter 'llama-b*.partial' | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue   # left by an update stopped halfway

$Engine = @{
    Process = $null   # jobs\UpdateEngine.ps1, while it runs
    Error   = ''      # why the last check failed
}

# ---------- The installed builds ----------

# Every llama.cpp folder next to the app, newest build first
function Get-EngineFolders {
    $found = foreach ($folder in Get-ChildItem $RootDir -Directory) {
        $unfinished = $folder.Name -like '*.partial'   # an update still unpacking or checking
        if (-not $unfinished -and $folder.Name -match '^llama-b(\d+)-bin-(win-.+)$' -and (Test-Path (Join-Path $folder.FullName 'llama-server.exe'))) {
            @{ build = [int]$Matches[1]; kind = $Matches[2]; folder = $folder.FullName }
        }
    }
    return @($found | Sort-Object { $_.build } -Descending)   # by number: b9999 is older than b13171
}

# The build that runs models: the newest one ($null if none is installed yet)
function Find-Engine {
    return Get-EngineFolders | Select-Object -First 1
}

# Same, for places that cannot go on without it
function Get-Engine {
    $engine = Find-Engine
    if (-not $engine) { throw 'llama.cpp is not installed yet. Install it in Llama Explore, on the llama.cpp tab.' }
    return $engine
}

# The kind to install on a computer that has no build yet:
#   NVIDIA card   the newest CUDA version its driver supports (fastest)
#   AMD or Arc    Vulkan
#   otherwise     the processor-only build (built-in Intel graphics are rarely
#                 faster than the processor)
function Get-FirstEngineKind {
    $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
    $cuda = $null
    try {
        # The first lines say e.g. "CUDA Version: 12.4" (newer drivers: "CUDA UMD Version: 13.5")
        $header = (& nvidia-smi 2>$null | Select-Object -First 5) -join ' '
        if ($header -match 'CUDA (UMD )?Version:\s*(\d+\.\d+)') { $cuda = [version]$Matches[2] }
    } catch {}
    if ($cuda) { return @{ pattern = "^win-cuda-[\d.]+-$arch$"; maxCuda = $cuda; needsCard = $true } }

    $cards = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue |
               Where-Object { $_.Name -match 'AMD|Radeon|Intel.*Arc' })
    if ($cards.Count -gt 0) { return @{ pattern = "^win-vulkan-$arch$"; maxCuda = $null; needsCard = $true } }
    return @{ pattern = "^win-cpu-$arch$"; maxCuda = $null; needsCard = $false }
}

# Keeps the newest two builds and deletes the others (never one a model is running from)
function Remove-OldEngines {
    $inUse = if ($Model.Process -and -not $Model.Process.HasExited) { $Model.Engine } else { $null }
    foreach ($old in (Get-EngineFolders | Select-Object -Skip 2)) {
        if ($old.folder -eq $inUse) { continue }
        try { Remove-Item -LiteralPath $old.folder -Recurse -Force -ErrorAction Stop } catch {}
    }
}

# ---------- Is there a newer build? ----------

# Asks GitHub for the newest build of the same kind (or, with none installed,
# of the kind that suits this computer) and remembers it in settings.json
function Find-EngineUpdate {
    $current = Find-Engine
    $Engine.Error = ''
    try {
        $releases = Invoke-RestMethod $EngineReleases -TimeoutSec 30 -Headers @{
            'User-Agent' = $HonestAgent
            'Accept'     = 'application/vnd.github+json'
        }
        if ($current) {
            # "win-cuda-13.5-x64" -> any version number: ^win-cuda-[\d.]+-x64$
            $sameKind = '^' + ([regex]::Escape($current.kind) -replace '\d+(\\\.\d+)+', '[\d.]+') + '$'
            $latest = Select-EngineBuild $releases $sameKind $current.kind $null
        } else {
            $first = Get-FirstEngineKind
            $latest = Select-EngineBuild $releases $first.pattern $null $first.maxCuda
            # An NVIDIA driver too old for every CUDA build: Vulkan runs on it too
            if (-not $latest -and $first.maxCuda) { $latest = Select-EngineBuild $releases ($first.pattern -replace 'cuda-\[\\d\.\]\+', 'vulkan') $null $null }
        }
        Save-Setting 'engine' @{ latest = $latest; checkedAt = (Get-Date).ToString('o') }
    } catch {
        $Engine.Error = "Could not ask GitHub: $($_.Exception.Message)"
    }
    return Get-EngineStatus
}

# ---------- Looking by itself ----------

# The two choices in the llama.cpp tab. Earlier versions kept them with the
# chat page's settings (engineAutoCheck, engineAutoInstall): those are used
# until the choices are changed for the first time.
function Get-EngineOptions {
    $settings = Read-Settings
    $options = @{ autoCheck = $true; autoInstall = $false }
    $older = $settings.page
    if ($older -and $null -ne $older.engineAutoCheck)   { $options.autoCheck   = [bool]$older.engineAutoCheck }
    if ($older -and $null -ne $older.engineAutoInstall) { $options.autoInstall = [bool]$older.engineAutoInstall }
    $saved = $settings.engineOptions
    if ($saved -and $null -ne $saved.autoCheck)   { $options.autoCheck   = [bool]$saved.autoCheck }
    if ($saved -and $null -ne $saved.autoInstall) { $options.autoInstall = [bool]$saved.autoInstall }
    return $options
}

function Save-EngineOptions($choices) {
    $options = Get-EngineOptions
    if ($null -ne $choices.autoCheck)   { $options.autoCheck   = [bool]$choices.autoCheck }
    if ($null -ne $choices.autoInstall) { $options.autoInstall = [bool]$choices.autoInstall }
    Save-Setting 'engineOptions' $options
}

# Asks GitHub if the last look was more than a day ago (always, when nothing is
# installed yet), and starts installing when "install by itself" is on.
function Update-EngineWhenDue {
    $options = Get-EngineOptions
    $status  = Get-EngineStatus
    if (-not $status.current) {
        if (-not $status.update -and -not $status.latest) { $status = Find-EngineUpdate }
    } elseif ($options.autoCheck) {
        $lastLook = if ($status.checkedAt) { [datetime]$status.checkedAt } else { [datetime]::MinValue }
        if (((Get-Date) - $lastLook).TotalHours -gt 24) { $status = Find-EngineUpdate }
    }

    # A new version not started yet, or one stopped halfway (e.g. the apps were closed)
    $update  = $status.update
    $waiting = $status.newer -and -not $update
    $stopped = $update -and $update.state -eq 'paused'
    if ($status.current -and $options.autoInstall -and ($waiting -or $stopped)) {
        try { Start-EngineUpdate; $status = Get-EngineStatus } catch {}
    }
    return $status
}

# ---------- Choosing a build ----------

# The newest build whose kind matches $pattern. If llama.cpp has moved on to a newer
# CUDA version (cuda-13.5 -> cuda-13.6), that counts as the same kind too:
# UpdateEngine.ps1 checks that the graphics card still works with it before using it.
#   $exactKind   prefer exactly this kind when the build has it
#   $maxCuda     no CUDA version above this (what the graphics driver supports)
function Select-EngineBuild($releases, $pattern, $exactKind, $maxCuda) {
    # "win-cuda-13.5-x64" -> 13.5.0; kinds without a version number -> 0.0
    $versionOf = { param($kind) $m = [regex]::Match($kind, '\d+(\.\d+)+'); if ($m.Success) { [version]($m.Value + '.0') } else { [version]'0.0' } }

    $builds = @($releases | Where-Object { $_.tag_name -match '^b\d+$' } |
                Sort-Object { [int]$_.tag_name.Substring(1) } -Descending)
    foreach ($release in $builds) {
        $build = [int]$release.tag_name.Substring(1)
        $choices = @($release.assets | Where-Object {
            $_.name -match "^llama-b$build-bin-(.+)\.zip$" -and $Matches[1] -match $pattern
        } | Where-Object {
            -not $maxCuda -or (& $versionOf ($_.name -replace "^llama-b$build-bin-", '')) -le [version]"$maxCuda.0"
        })
        if ($choices.Count -eq 0) { continue }

        # The same kind exactly if there is one, otherwise the newest CUDA (or other) version
        $zip = $null
        if ($exactKind) { $zip = $choices | Where-Object { $_.name -eq "llama-b$build-bin-$exactKind.zip" } | Select-Object -First 1 }
        if (-not $zip) { $zip = $choices | Sort-Object { & $versionOf ($_.name -replace "^llama-b$build-bin-", '') } -Descending | Select-Object -First 1 }
        $newKind = $zip.name -replace "^llama-b$build-bin-", '' -replace '\.zip$', ''

        # Builds for NVIDIA cards need NVIDIA's CUDA files, which come in a separate download
        $runtime = $release.assets | Where-Object { $_.name -eq "cudart-llama-bin-$newKind.zip" } | Select-Object -First 1

        return @{
            build     = $build
            kind      = $newKind
            page      = $release.html_url
            published = $release.published_at
            zip       = (ConvertTo-EngineFile $zip)
            runtime   = $(if ($runtime) { ConvertTo-EngineFile $runtime } else { $null })
        }
    }
    return $null
}

function ConvertTo-EngineFile($asset) {
    return @{
        name   = $asset.name
        url    = $asset.browser_download_url
        size   = [double]$asset.size
        sha256 = ("$($asset.digest)" -replace '^sha256:', '')   # GitHub's checksum, to check the download
    }
}

# Everything the llama.cpp tab in Llama Explore shows
#   current = $null: none installed yet; "newer" is then true once GitHub was asked
function Get-EngineStatus {
    $current = Find-Engine
    $saved   = (Read-Settings).engine
    $latest  = if ($saved) { $saved.latest } else { $null }
    $running = $Model.Process -and -not $Model.Process.HasExited
    $needsRuntime = $latest -and $latest.runtime -and (-not $current -or $latest.kind -ne $current.kind)
    return @{
        current   = $(if ($current) { @{ build = $current.build; kind = $current.kind } } else { $null })
        latest    = $(if ($latest) { @{ build = $latest.build; kind = $latest.kind; page = $latest.page; published = $latest.published
                                        size = [double]$latest.zip.size + $(if ($needsRuntime) { [double]$latest.runtime.size } else { 0 }) } } else { $null })
        newer     = [bool]($latest -and (-not $current -or [int]$latest.build -gt $current.build))
        checkedAt = $(if ($saved) { $saved.checkedAt } else { $null })
        error     = $Engine.Error
        modelUses = $(if ($running -and $Model.Engine) { [int]((Split-Path $Model.Engine -Leaf) -replace '^llama-b(\d+)-.*$', '$1') } else { $null })
        update    = Get-EngineUpdateProgress
        options   = Get-EngineOptions
    }
}

# ---------- Installing a newer build ----------

# Starts the update in the background, or continues one that was stopped
function Start-EngineUpdate {
    if ($Engine.Process -and -not $Engine.Process.HasExited) { return }

    $unfinished = (Test-Path $EngineJobFile) -and (Read-EngineState).state -ne 'done'
    if (-not $unfinished) { New-EngineJob }

    Set-EngineState 'downloading' ''
    $Engine.Process = Start-Process powershell -WindowStyle Hidden -PassThru -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass',
        '-File', "`"$(Join-Path $PSScriptRoot 'jobs\UpdateEngine.ps1')`"", '-JobFile', "`"$EngineJobFile`"", '-UserAgent', "`"$HonestAgent`"")
}

# Writes data\engine\update.json: what to download and where to put it
function New-EngineJob {
    $current = Find-Engine   # $null: first install
    $saved   = (Read-Settings).engine
    $latest  = if ($saved) { $saved.latest } else { $null }
    if (-not $latest) { throw 'Check for llama.cpp first.' }
    if ($current -and [int]$latest.build -le $current.build) { throw 'There is no newer llama.cpp. Check again first.' }

    $target = Join-Path $RootDir "llama-b$($latest.build)-bin-$($latest.kind)"
    if (Test-Path -LiteralPath $target) { throw "This build is already there: $target" }

    # NVIDIA's CUDA files: copy them from the current build if it is the same CUDA
    # version (saves about 400 MB), otherwise download them too
    $files    = New-Object Collections.ArrayList
    [void]$files.Add($latest.zip)
    $copyFrom = $null
    if ($latest.kind -match 'cuda') {
        $haveCuda = $current -and @(Get-ChildItem $current.folder -Filter 'cudart64_*.dll' -File).Count -gt 0
        if ($haveCuda -and $latest.kind -eq $current.kind) { $copyFrom = $current.folder }
        elseif ($latest.runtime) { [void]$files.Add($latest.runtime) }
        else { throw "GitHub has no CUDA files for $($latest.kind). Update llama.cpp by hand." }
    }

    # Room for the downloads plus the unpacked files
    $needed = ($files | Measure-Object size -Sum).Sum * 3.5
    $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($RootDir))).AvailableFreeSpace
    if ($needed -gt $free) { throw ('Not enough room on the drive: needs about {0:N1} GB, {1:N1} GB free.' -f ($needed / 1GB), ($free / 1GB)) }

    $job = @{
        build     = [int]$latest.build
        target    = $target
        copyFrom  = $copyFrom
        # Update: the new build must see the same graphics cards as the current one.
        # First install: a CUDA or Vulkan build must see at least one graphics card.
        checkWith = $(if ($current) { $current.folder } else { $null })
        needsCard = [bool](-not $current -and $latest.kind -notmatch '-cpu-')
        files     = @($files | ForEach-Object { @{ url = $_.url; size = [double]$_.size; sha256 = $_.sha256; path = (Join-Path $EngineWorkDir $_.name) } })
    }
    [IO.File]::WriteAllText($EngineJobFile, ($job | ConvertTo-Json -Depth 5), $Utf8)
}

# Stops the background update. What was downloaded is kept, so it can continue.
function Suspend-EngineUpdate {
    $process = $Engine.Process
    if ($process -and -not $process.HasExited) {
        & taskkill.exe /F /T /PID $process.Id 2>&1 | Out-Null   # /T also stops its curl
        $process.WaitForExit(5000) | Out-Null
    }
    $Engine.Process = $null
}

# Stops the update and deletes everything it downloaded or unpacked
function Stop-EngineUpdate {
    Suspend-EngineUpdate
    Remove-UnfinishedEngines
    Clear-EngineUpdate
}

# Deletes "<build>.partial" folders left by an update that was stopped while
# unpacking or checking. The new llama-server.exe may need a moment to let go.
function Remove-UnfinishedEngines {
    if ($Engine.Process -and -not $Engine.Process.HasExited) { return }
    foreach ($folder in Get-ChildItem $RootDir -Directory -Filter 'llama-b*.partial') {
        for ($try = 0; $try -lt 25 -and (Test-Path -LiteralPath $folder.FullName); $try++) {
            try { Remove-Item -LiteralPath $folder.FullName -Recurse -Force -ErrorAction Stop } catch { Start-Sleep -Milliseconds 200 }
        }
    }
}

# Forgets a finished or stopped update and deletes its downloads
function Clear-EngineUpdate {
    if ($Engine.Process -and -not $Engine.Process.HasExited) { return }
    # curl may need a moment to let go of its file after being stopped
    for ($try = 0; $try -lt 15; $try++) {
        $left = @(Get-ChildItem $EngineWorkDir -File)
        if ($left.Count -eq 0) { break }
        $left | Remove-Item -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 200
    }
    Remove-OldEngines
}

# How far the update is: downloading, installing, checking, done, failed or paused
function Get-EngineUpdateProgress {
    if (-not (Test-Path $EngineJobFile)) { return $null }
    $job   = [IO.File]::ReadAllText($EngineJobFile) | ConvertFrom-Json
    $state = Read-EngineState
    $alive = $Engine.Process -and -not $Engine.Process.HasExited
    $status = $state.state
    if ($status -notin 'done', 'failed' -and -not $alive) { $status = 'paused' }   # e.g. the app was closed

    $total = 0; $done = 0
    foreach ($file in $job.files) {
        $total += $file.size
        if (Test-Path -LiteralPath $file.path) { $done += $file.size }
        elseif (Test-Path -LiteralPath "$($file.path).part") { $done += (Get-Item -LiteralPath "$($file.path).part").Length }
    }
    if ($status -eq 'done') { $done = $total }   # the downloads are deleted once installed
    return @{ build = $job.build; state = $status; message = $state.message; done = [double]$done; total = [double]$total }
}

function Read-EngineState {
    try { return [IO.File]::ReadAllText($EngineStateFile) | ConvertFrom-Json } catch { return @{ state = 'paused'; message = '' } }
}
function Set-EngineState($state, $message) {
    [IO.File]::WriteAllText($EngineStateFile, (@{ state = $state; message = $message } | ConvertTo-Json), $Utf8)
}
