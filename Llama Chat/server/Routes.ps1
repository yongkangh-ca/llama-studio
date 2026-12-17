# =====================================================================
#  Llama Chat's addresses: what each /api/... address does  (loaded by Server.ps1)
#
#  Each entry is an address and the code that answers it. The code can use
#  what Server.ps1 read from the request: $context (to reply), $body (the JSON
#  the page sent), $query (the part after "?") and $text (the body as text).
# =====================================================================

$AppRoutes = [ordered]@{

    # The models on this computer, and the helper files (for the speed-up) (ModelFiles.ps1)
    '/api/models' = {
        $dir = Get-ModelsDir
        Send-Json $context @{ dir = $dir; exists = (Test-Path $dir); models = @(Get-ModelList $dir); helpers = @(Get-HelperList $dir) }
    }

    # The model: load, eject, status (ModelRunner.ps1)
    '/api/status' = { Send-Json $context (Get-ModelStatus) }
    '/api/load' = {
        $modelPath = [string]$body.model
        if (-not (Test-Path $modelPath)) { Send-Json $context @{ error = 'Model file not found' } 400; return }
        Start-Model $modelPath $body.ctx $body.ngl $body.flashAttn ([string]$body.draft)
        Send-Json $context @{ ok = $true }
    }
    '/api/unload' = { Stop-Model; Send-Json $context @{ ok = $true } }
    '/api/log'    = { Send-Json $context @{ log = (Get-LogTail) } }

    # Chats: one file each in data\chats (Chats.ps1)
    '/api/chats'        = { $files = @(Get-ChatFiles); Send-Json $context @{ files = $files } }   # @() keeps it a list, even with 0 or 1 files
    '/api/chats/read'   = { Send-JsonText $context ([IO.File]::ReadAllText((Get-ChatPath $query['file']))) }
    '/api/chats/save'   = { Send-Json $context @{ file = (Save-ChatFile $query['name'] $query['old'] $text) } }
    '/api/chats/delete' = { Remove-ChatFile $body.file; Send-Json $context @{ ok = $true } }
    '/api/chats/folder' = { Start-Process explorer.exe $ChatsDir; Send-Json $context @{ ok = $true } }

    # The Settings window and the toggles. With a body: save them. (Settings.ps1)
    '/api/pagesettings' = {
        if ($body) { Save-Setting 'page' $body }
        $saved = (Read-Settings).page
        Send-Json $context @{ settings = $(if ($saved) { $saved } else { @{} }) }
    }

    # Projects: a folder of files shared by a group of chats, in Llama Chat\Projects (Projects.ps1)
    '/api/projects'        = { Send-Json $context @{ projects = @(Get-Projects) } }
    '/api/projects/create' = { Send-Json $context @{ name = (New-Project ([string]$body.name)) } }
    '/api/projects/delete' = { Remove-Project ([string]$body.name); Send-Json $context @{ ok = $true } }
    '/api/projects/upload' = { Send-Json $context @{ name = (Save-ProjectFile ([string]$body.project) ([string]$body.name) ([string]$body.base64)) } }
    '/api/projects/folder' = { Start-Process explorer.exe (Get-ProjectPath ([string]$body.name)); Send-Json $context @{ ok = $true } }

    # The model's tools: web pages (WebPages.ps1) and the files of the chat's project (Files.ps1)
    '/api/fetch'      = { Send-Json $context (Get-WebPageSafely ([string]$body.url) $body.form) }
    '/api/files/list' = { Send-Json $context (Get-FolderListing ([string]$body.path) ([string]$body.project)) }
    '/api/files/read' = { $file = Read-AllowedFile ([string]$body.path) ([string]$body.project); Send-Bytes $context $file.bytes $file.type }
}
