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
        # Working on a request? How full is its context? (ModelActivity.ps1)
        $status.activity = $(if ($status.ready) { Get-ModelActivity } else { $null })
        # Another app's model, which blocks loading here: @{ app; model } or $null
        $status.otherModel = $null
        if (-not $status.running) {
            $other = @(Find-OtherModels | Where-Object { -not $_.leftBehind }) | Select-Object -First 1
            if ($other) { $status.otherModel = @{ app = $other.app; model = $other.model } }
        }
        Send-Json $context $status
    }
    '/api/load' = {
        $modelPath = [string]$body.model
        if (-not (Test-Path $modelPath)) { Send-Json $context @{ error = 'Model file not found' } 400; return }
        Update-RequestLog   # a model still running: keep its last answers
        Start-Model $modelPath $body.ctx $body.ngl $body.flashAttn ([string]$body.draft)
        Send-Json $context @{ ok = $true }
    }
    # Read the last answers from the log before the model (and its log) goes (RequestLog.ps1)
    '/api/unload' = { Update-RequestLog; Stop-Model; Send-Json $context @{ ok = $true } }
    '/api/log'    = { Send-Json $context @{ log = (Get-LogTail) } }

    # Memory and graphics memory now (Computer.ps1): the hint before loading
    '/api/computer' = { Send-Json $context (Get-ComputerMemory) }

    # Everything the dashboard shows, asked every 2 seconds while the window is open:
    # what the model does, the computer's memory, and the last answers (RequestLog.ps1)
    '/api/dashboard' = {
        Update-RequestLog
        $status = Get-ModelStatus
        $modelMemory = 0   # llama-server's own memory (the part in the computer's memory, not the GPU)
        if ($status.running) {
            try { $Model.Process.Refresh(); $modelMemory = [double]$Model.Process.WorkingSet64 } catch {}
        }
        Send-Json $context @{
            running     = $status.running
            ready       = $status.ready
            model       = $status.model
            activity    = $(if ($status.ready) { Get-ModelActivity } else { $null })
            computer    = Get-ComputerMemory
            modelMemory = $modelMemory
            requests    = @(Get-RequestHistory)
        }
    }

    # Cline (Cline.ps1): is it set up for this model, and its tasks. Read only.
    '/api/cline' = { Send-Json $context @{ setup = Get-ClineSetup; tasks = @(Get-ClineTasks) } }
    # What "Set up Cline" would change, in words: the page asks the user with it
    '/api/cline/plan' = {
        $plan = Get-ClineSetupPlan
        if ($plan.error) { Send-Json $context $plan 400 } else { Send-Json $context $plan }
    }
    # Set up Cline: writes outside this app's folder, so only with { confirm: true },
    # which the page sends after the user said yes. Backs up Cline's files first.
    '/api/cline/setup' = {
        if (-not $body -or $body.confirm -ne $true) { Send-Json $context @{ error = 'Not confirmed' } 400; return }
        $result = Set-ClineForLlamaCode
        if ($result.error) { Send-Json $context $result 400 } else { Send-Json $context $result }
    }

    # The page's choices (the model, context length...). With a body: save them. (Settings.ps1)
    '/api/pagesettings' = {
        if ($body) { Save-Setting 'page' $body }
        $saved = (Read-Settings).page
        Send-Json $context @{ settings = $(if ($saved) { $saved } else { @{} }) }
    }
}
