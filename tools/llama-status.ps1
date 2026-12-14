# =====================================================================
#  What runs now: which apps are open, which model runs (and for which app),
#  graphics memory and free memory. Only looks, never changes anything.
#  Use it before a test ("are the apps closed?") and after ("is anything left?").
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tools\llama-status.ps1
# =====================================================================

$ErrorActionPreference = 'Stop'
$StudioDir = Split-Path -Parent $PSScriptRoot

Write-Output '--- Apps (control servers)'
$appFiles = Get-ChildItem $StudioDir -Directory -Filter 'Llama *' | ForEach-Object { Get-Item (Join-Path $_.FullName 'config\app.json') -ErrorAction SilentlyContinue }
foreach ($appFile in $appFiles) {
    $app = [IO.File]::ReadAllText($appFile.FullName) | ConvertFrom-Json
    $listening = Get-NetTCPConnection -LocalPort ([int]$app.port) -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    $state = if ($listening) { 'OPEN' } else { 'closed' }
    $modelPort = if ($app.modelPort) { ", model port $($app.modelPort)" } else { '' }
    Write-Output ("{0,-14} port {1}{2}: {3}" -f $app.title, $app.port, $modelPort, $state)
}

Write-Output ''
Write-Output '--- Models (llama-server.exe)'
# CIM, not Get-Process: no process object is kept (see Llama Chat\ARCHITECTURE.md, Testing)
$servers = @(Get-CimInstance Win32_Process -Filter "Name = 'llama-server.exe'" -ErrorAction SilentlyContinue)
if ($servers.Count -eq 0) { Write-Output 'none' }
foreach ($server in $servers) {
    $commandLine = [string]$server.CommandLine
    if (-not $commandLine) { Write-Output "process $($server.ProcessId): stopping"; continue }
    $model = if ($commandLine -match '-m\s+"([^"]+)"') { Split-Path $Matches[1] -Leaf } else { '?' }
    $port  = if ($commandLine -match '--port\s+(\d+)') { $Matches[1] } else { '?' }
    $context = if ($commandLine -match '-c\s+(\d+)') { $Matches[1] } else { '?' }
    $memoryGB = [math]::Round($server.WorkingSetSize / 1GB, 1)
    Write-Output "process $($server.ProcessId), port $port, context $context, $memoryGB GB in memory: $model"
}

$noteFile = Join-Path $StudioDir 'bin\running-model.json'
if (Test-Path $noteFile) {
    $note = [IO.File]::ReadAllText($noteFile) | ConvertFrom-Json
    $appOpen = [bool](Get-Process -Id ([int]$note.appPid) -ErrorAction SilentlyContinue)
    $appState = if ($appOpen) { 'its app is open' } else { 'its app is CLOSED: left behind' }
    Write-Output "note (bin\running-model.json): $($note.app) started process $($note.pid) on port $($note.port); $appState"
} else {
    Write-Output 'note (bin\running-model.json): none'
}

Write-Output ''
Write-Output '--- This computer'
try {
    $line = & nvidia-smi --query-gpu=name,memory.used,memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    if ($line) {
        $name, $usedMB, $totalMB = $line -split ',\s*'
        Write-Output ("graphics: {0}, {1:N1} of {2:N1} GB used" -f $name, ($usedMB / 1024), ($totalMB / 1024))
    }
} catch { Write-Output 'graphics: nvidia-smi not found' }
$system = Get-CimInstance Win32_OperatingSystem
Write-Output ("memory: {0:N1} GB free of {1:N1} GB" -f ($system.FreePhysicalMemory / 1MB), ($system.TotalVisibleMemorySize / 1MB))
