# =====================================================================
#  Engine: which llama.cpp runs the models  (loaded by Server.ps1; the same in every app)
#
#  llama.cpp lives in Llama Studio\bin, in a folder such as
#  "llama-b13171-bin-win-cuda-13.5-x64": 13171 is the build number and
#  "win-cuda-13.5-x64" is the kind (here: for NVIDIA graphics cards).
#  The folder with the highest build number is used.
#
#  Llama Chat and Llama Code run models with it (ModelRunner.ps1). Llama Explore installs
#  and updates it (EngineUpdates.ps1). The others only look at the folders.
# =====================================================================

# Every llama.cpp folder in Llama Studio\bin, newest build first
function Get-EngineFolders {
    $found = foreach ($folder in Get-ChildItem $EngineDir -Directory) {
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
