# =====================================================================
#  Installs llama.cpp in the background: a newer build, or the first one
#  on a new computer   (started by Engine.ps1)
#
#    1. downloading  the zip file(s) from GitHub, with curl. Each is saved as
#                    "<name>.part" first, so a stopped download continues
#                    where it ended. GitHub's checksum must match.
#    2. installing   unpacked into "<new folder>.partial", next to the old build
#    3. checking     the new llama-server.exe must start, report the expected
#                    build, and see the same graphics cards as the old one
#                    (first install: at least one card, unless it is the
#                    processor-only build)
#    4. done         ".partial" is removed from the folder name, so the new
#                    build is used the next time a model is loaded
#
#  If anything goes wrong, the old build stays in use and nothing changes.
#  Progress is not reported from here: the control server looks at how big
#  the files are. This script only writes its state.
# =====================================================================

param([string]$JobFile, [string]$UserAgent)

$ErrorActionPreference = 'Stop'
$StateFile = $JobFile -replace '\.json$', '.state.json'
$Utf8 = New-Object Text.UTF8Encoding($false)
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Set-State($state, $message) {
    [IO.File]::WriteAllText($StateFile, (@{ state = $state; message = $message } | ConvertTo-Json), $Utf8)
}

# Runs a program and returns everything it printed (llama.cpp prints to the error stream)
function Get-ProgramOutput($exe, $arguments) {
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $exe
    $info.Arguments = $arguments
    $info.WorkingDirectory = Split-Path $exe
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($info)
    $errors = $process.StandardError.ReadToEndAsync()
    $output = $process.StandardOutput.ReadToEnd()
    if (-not $process.WaitForExit(60000)) { $process.Kill(); throw "$(Split-Path $exe -Leaf) did not finish." }
    return $output + "`n" + $errors.Result
}

# Lines like "  CUDA0: NVIDIA GeForce RTX 5070 (12199 MiB, ...)"
function Get-Devices($folder) {
    $text = Get-ProgramOutput (Join-Path $folder 'llama-server.exe') '--list-devices'
    return @($text -split "`n" | Where-Object { $_ -match '^\s+[A-Za-z]+\d+:' } | ForEach-Object { ($_ -split ':')[0].Trim() })
}

$partial = $null
try {
    $job = [IO.File]::ReadAllText($JobFile) | ConvertFrom-Json
    $partial = "$($job.target).partial"

    # ---------- 1. Download ----------
    foreach ($file in $job.files) {
        if ((Test-Path -LiteralPath $file.path) -and (Get-Item -LiteralPath $file.path).Length -eq $file.size) { continue }   # already here
        $part = "$($file.path).part"
        $partSize = if (Test-Path -LiteralPath $part) { (Get-Item -LiteralPath $part).Length } else { 0 }
        if ($partSize -lt $file.size) {
            $errors = $JobFile -replace '\.json$', '.curl.log'
            $curl = Start-Process curl.exe -Wait -PassThru -WindowStyle Hidden -RedirectStandardError $errors -ArgumentList @(
                '--location',               # follow GitHub's redirect to its download servers
                '--fail', '--silent', '--show-error',
                '--continue-at', '-',       # continue from the end of the .part file
                '--retry', '5', '--retry-delay', '5',
                '--user-agent', "`"$UserAgent`"",
                '--output', "`"$part`"",
                "`"$($file.url)`"")
            $problem = if (Test-Path $errors) { ([IO.File]::ReadAllText($errors)).Trim() } else { '' }
            Remove-Item $errors -ErrorAction SilentlyContinue
            if ($curl.ExitCode -ne 0) { throw "Download failed (curl error $($curl.ExitCode)): $problem" }
        }
        if ((Get-Item -LiteralPath $part).Length -ne $file.size) {
            Remove-Item -LiteralPath $part
            throw "$(Split-Path $file.path -Leaf) does not have the expected size. Try again."
        }
        if ($file.sha256) {
            $hash = (Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash
            if ($hash -ne $file.sha256) {
                Remove-Item -LiteralPath $part
                throw "$(Split-Path $file.path -Leaf) is damaged (its checksum does not match GitHub's). Try again."
            }
        }
        Move-Item -LiteralPath $part -Destination $file.path -Force
    }

    # ---------- 2. Unpack ----------
    Set-State 'installing' ''
    if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Recurse -Force }
    New-Item -ItemType Directory $partial | Out-Null
    $index = 0
    foreach ($file in $job.files) {
        $unpacked = Join-Path $partial "_zip$index"; $index++
        [IO.Compression.ZipFile]::ExtractToDirectory($file.path, $unpacked)
        # The files may sit in one folder inside the zip: use that folder's contents
        $inside = @(Get-ChildItem -LiteralPath $unpacked -Force)
        $source = if ($inside.Count -eq 1 -and $inside[0].PSIsContainer) { $inside[0].FullName } else { $unpacked }
        Get-ChildItem -LiteralPath $source -Force | Move-Item -Destination $partial -Force
        Remove-Item -LiteralPath $unpacked -Recurse -Force
    }
    if (-not (Test-Path (Join-Path $partial 'llama-server.exe'))) { throw 'The download has no llama-server.exe in it.' }

    # NVIDIA's CUDA files, from the current build (same CUDA version)
    if ($job.copyFrom) {
        foreach ($dll in Get-ChildItem -LiteralPath $job.copyFrom -File | Where-Object { $_.Name -match '^(cudart|cublas|cublasLt)64_\d+\.dll$' }) {
            if (-not (Test-Path (Join-Path $partial $dll.Name))) { Copy-Item -LiteralPath $dll.FullName -Destination $partial }
        }
    }

    # ---------- 3. Check that it works ----------
    Set-State 'checking' ''
    $version = Get-ProgramOutput (Join-Path $partial 'llama-server.exe') '--version'
    if ($version -notmatch "build $($job.build)\b") { throw "The new llama-server.exe did not start properly: $($version.Trim())" }

    $newDevices = Get-Devices $partial
    if ($job.checkWith) {
        $oldDevices = Get-Devices $job.checkWith
        $missing = @($oldDevices | Where-Object { $newDevices -notcontains $_ })
        if ($missing.Count -gt 0) {
            throw "The new build cannot use $($missing -join ', ') (your graphics driver may be too old for it). The current build stays in use."
        }
    } elseif ($job.needsCard -and $newDevices.Count -eq 0) {
        throw 'llama.cpp cannot find your graphics card. Update the graphics driver and try again.'
    }

    # ---------- 4. Use it ----------
    Move-Item -LiteralPath $partial -Destination $job.target
    foreach ($file in $job.files) { Remove-Item -LiteralPath $file.path -Force -ErrorAction SilentlyContinue }
    Set-State 'done' ''
} catch {
    if ($partial -and (Test-Path -LiteralPath $partial)) { Remove-Item -LiteralPath $partial -Recurse -Force -ErrorAction SilentlyContinue }
    Set-State 'failed' $_.Exception.Message
    exit 1
}
