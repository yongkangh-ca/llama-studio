# =====================================================================
#  Computer: this computer's memory and graphics card, as they are now
#  (loaded by Server.ps1)
#
#  The model part of the page compares them with the size of a model before
#  it is loaded; the dashboard (later) shows them while it runs. Only looks.
# =====================================================================

# Memory and graphics memory, in bytes:
#   @{ freeMemory; totalMemory; gpuName; gpuTotal; gpuUsed }
# gpuName is '' (and the gpu numbers 0) without an NVIDIA card.
function Get-ComputerMemory {
    $system = Get-CimInstance Win32_OperatingSystem
    $info = @{
        freeMemory  = [double]$system.FreePhysicalMemory * 1KB      # Windows counts in KB here
        totalMemory = [double]$system.TotalVisibleMemorySize * 1KB
        gpuName     = ''
        gpuTotal    = 0
        gpuUsed     = 0
    }
    try {
        # e.g. "NVIDIA GeForce RTX 5070, 12227, 1034" (MB)
        $line = & nvidia-smi --query-gpu=name,memory.total,memory.used --format=csv,noheader,nounits 2>$null |
                Select-Object -First 1
        if ($line) {
            $name, $totalMB, $usedMB = $line -split ',\s*'
            $info.gpuName  = $name
            $info.gpuTotal = [double]$totalMB * 1MB
            $info.gpuUsed  = [double]$usedMB * 1MB
        }
    } catch {}   # no nvidia-smi: no NVIDIA card
    return $info
}
