# =====================================================================
#  Llama Code's addresses: what each /api/... address does  (loaded by Server.ps1)
#
#  Each entry is an address and the code that answers it. The code can use
#  what Server.ps1 read from the request: $context (to reply), $body (the JSON
#  the page sent), $query (the part after "?") and $text (the body as text).
#
#  The model addresses are the same as Llama Chat's, so both pages can load a
#  model the same way. Llama Code's model runs on port 8081 ("modelPort").
# =====================================================================

$AppRoutes = [ordered]@{

    # The models on this computer, and the helper files (for the speed-up) (ModelFiles.ps1)
    '/api/models' = {
        $dir = Get-ModelsDir
        Send-Json $context @{ dir = $dir; exists = (Test-Path $dir); models = @(Get-ModelList $dir); helpers = @(Get-HelperList $dir) }
    }

    # The model: load, eject, status (ModelRunner.ps1)
    '/api/status' = {
        $status = Get-ModelStatus
        $status.modelPort = $ModelPort   # the page shows it: Cline must use this port
        Send-Json $context $status
    }
    '/api/load' = {
        $modelPath = [string]$body.model
        if (-not (Test-Path $modelPath)) { Send-Json $context @{ error = 'Model file not found' } 400; return }
        Start-Model $modelPath $body.ctx $body.ngl $body.flashAttn ([string]$body.draft)
        Send-Json $context @{ ok = $true }
    }
    '/api/unload' = { Stop-Model; Send-Json $context @{ ok = $true } }
    '/api/log'    = { Send-Json $context @{ log = (Get-LogTail) } }

    # The page's choices (the model, context length...). With a body: save them. (Settings.ps1)
    '/api/pagesettings' = {
        if ($body) { Save-Setting 'page' $body }
        $saved = (Read-Settings).page
        Send-Json $context @{ settings = $(if ($saved) { $saved } else { @{} }) }
    }
}
