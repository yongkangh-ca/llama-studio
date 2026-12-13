# =====================================================================
#  Llama Explore's addresses: what each /api/... address does  (loaded by Server.ps1)
#
#  Each entry is an address and the code that answers it. The code can use
#  what Server.ps1 read from the request: $context (to reply), $body (the JSON
#  the page sent), $query (the part after "?") and $text (the body as text).
#  Llama Chat asks some of these too (/api/downloads and /api/engine), to
#  show news on its Explore button.
# =====================================================================

$ExploreRoutes = [ordered]@{

    # Hugging Face (HuggingFace.ps1)
    '/api/hub/search'   = { Send-Json $context (Search-Hub $body.query $body.sort $body.next) }
    '/api/hub/versions' = { Send-Json $context (Get-HubVersions ([string]$body.repo)) }
    '/api/hub/card'     = { Send-Json $context (Get-HubCard ([string]$body.repo)) }
    '/api/hub/hardware' = { Send-Json $context (Get-Hardware) }

    # Downloads and deleting models (ModelDownloads.ps1)
    '/api/downloads'        = { $list = @(Get-Downloads); Send-Json $context @{ downloads = $list } }
    '/api/downloads/start'  = { Start-HubDownload ([string]$body.repo) ([string]$body.version) @($body.files); Send-Json $context @{ ok = $true } }
    '/api/downloads/pause'  = { Suspend-HubDownload ([string]$body.id); Send-Json $context @{ ok = $true } }
    '/api/downloads/resume' = { Resume-HubDownload ([string]$body.id); Send-Json $context @{ ok = $true } }
    '/api/downloads/cancel' = { Stop-HubDownload ([string]$body.id); Send-Json $context @{ ok = $true } }
    '/api/downloads/clear'  = { Remove-DownloadEntry ([string]$body.id); Send-Json $context @{ ok = $true } }
    '/api/models/delete'    = { Remove-LocalModel ([string]$body.path); Send-Json $context @{ ok = $true } }

    # llama.cpp: which build, is there a newer one, installing it (EngineUpdates.ps1)
    '/api/engine'         = { Send-Json $context (Get-EngineStatus) }
    '/api/engine/check'   = { Send-Json $context (Find-EngineUpdate) }
    '/api/engine/due'     = { Send-Json $context (Update-EngineWhenDue) }
    '/api/engine/options' = { Save-EngineOptions $body; Send-Json $context (Get-EngineStatus) }
    '/api/engine/update'  = { Start-EngineUpdate; Send-Json $context @{ ok = $true } }
    '/api/engine/cancel'  = { Stop-EngineUpdate;  Send-Json $context @{ ok = $true } }
    '/api/engine/clear'   = { Clear-EngineUpdate; Send-Json $context @{ ok = $true } }
}
