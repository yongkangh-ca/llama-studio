# =====================================================================
#  Cline: is the coding helper Cline set up for Llama Code's model, and what
#  is it doing  (loaded by Server.ps1)
#
#  Cline is an extension for VS Code. It keeps its settings and its tasks in
#  files under %USERPROFILE%\.cline\data (found with Cline 4.1.28):
#
#    globalState.json               the provider of plan and act mode, the address,
#                                   the model name and its context window, telemetry
#    settings\providers.json        address, key and model of each provider
#    settings\models.json           the models Cline knows, with their context window
#    settings\global-settings.json  telemetryOptOut
#    secrets.json                   keys: NEVER read for anything but "is a key there"
#    sessions\<id>\<id>.json        one task: title, status, model, tokens
#    sessions\<id>\<id>.messages.json   its steps: text, tools used, files changed
#
#  Reading is always allowed. Writing happens only in Set-ClineForLlamaCode, which
#  the page calls after the user said yes, and which copies the files first.
#  The environment variable CLINE_DIR points to another folder instead of
#  %USERPROFILE%\.cline (the tests use a made-up one); VSCODE_EXTENSIONS, as in
#  VS Code, to another extensions folder.
# =====================================================================

$ClineDir = $(if ($env:CLINE_DIR) { $env:CLINE_DIR } else { Join-Path $env:USERPROFILE '.cline' })
$ClineDataDir = Join-Path $ClineDir 'data'
$VsCodeExtensionsDir = $(if ($env:VSCODE_EXTENSIONS) { $env:VSCODE_EXTENSIONS } else { Join-Path $env:USERPROFILE '.vscode\extensions' })
$ClineExtensionId = 'saoudrizwan.claude-dev'
$ClineProvider = 'openai'                       # "OpenAI Compatible" in Cline's globalState.json
$ClineProviderName = 'openai-compatible'        # the same, in settings\providers.json and models.json
$ClineMaxTokens = Get-Limit 'clineMaxTokens'     # the longest answer, if Cline has no number yet (config\limits.json)
$ClineTasksShown = Get-Limit 'clineTasksShown'

# A JSON file of Cline's as an object, or $null if it is not there or broken
function Read-ClineFile([string]$relativePath) {
    $path = Join-Path $ClineDataDir $relativePath
    if (-not (Test-Path $path)) { return $null }
    try { return ([IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) | ConvertFrom-Json) } catch { return $null }
}

# The address Cline must use for this app's model
function Get-ClineAddress { return "http://127.0.0.1:$ModelPort/v1" }

# The name of a model file as Cline shows it: "Qwen4-35B-A3B-UD-IQ3_XXS.gguf" -> "Qwen4-35B-A3B-UD-IQ3_XXS"
# (also without "-00001-of-00003" of a model in parts). The same as shortModelName in model-part.js.
function Get-ShortModelName([string]$fileName) {
    return ([IO.Path]::GetFileName($fileName) -replace '\.gguf$', '' -replace '-\d{5}-of-\d{5}$', '')
}

# The model Cline should use: the one loaded here, else the one picked on the page.
# @{ name; contextSize; loaded } or $null if neither.
function Get-ClineTargetModel {
    $page = (Read-Settings).page
    if ($Model.Process -and -not $Model.Process.HasExited -and $Model.Name) {
        # The context length llama-server really has; while it loads, the one the page asked for
        $activity = $(if ($Model.Ready) { Get-ModelActivity } else { $null })
        $context = $(if ($activity) { $activity.contextSize } elseif ($page) { $page.contextSize } else { 0 })
        return @{ name = Get-ShortModelName $Model.Name; contextSize = [int]$context; loaded = $true }
    }
    if ($page -and $page.model) {
        # No length saved yet: the page shows its default (defaultContext in config\limits.json)
        $context = $(if ($page.contextSize) { [int]$page.contextSize } else { [int](Get-Limit 'defaultContext') })
        return @{ name = Get-ShortModelName $page.model; contextSize = $context; loaded = $false }
    }
    return $null
}

# ---------- Is Cline there, and set up for Llama Code? ----------

# The version of the Cline extension in VS Code, or '' if it is not installed
function Get-ClineVersion {
    $list = Join-Path $VsCodeExtensionsDir 'extensions.json'   # VS Code's own list of what is installed
    if (Test-Path $list) {
        try {
            $parsed = [IO.File]::ReadAllText($list) | ConvertFrom-Json
            $entry = @($parsed) | Where-Object { $_.identifier.id -eq $ClineExtensionId } | Select-Object -First 1
            if ($entry) { return [string]$entry.version }
        } catch {}
    }
    # No list: the newest folder named saoudrizwan.claude-dev-<version>
    $folder = Get-ChildItem $VsCodeExtensionsDir -Directory -Filter "$ClineExtensionId-*" -ErrorAction SilentlyContinue |
              Sort-Object Name -Descending | Select-Object -First 1
    if ($folder) { return $folder.Name.Substring($ClineExtensionId.Length + 1) }
    return ''
}

# Is a key there for the OpenAI-compatible provider? Only yes or no: the key is never read out.
# (llama-server needs no key, but Cline wants one to be typed.)
function Test-ClineHasKey {
    $secrets = Read-ClineFile 'secrets.json'
    if ($secrets -and $secrets.PSObject.Properties['openAiApiKey'] -and $secrets.openAiApiKey) { return $true }
    $providers = Read-ClineFile 'settings\providers.json'
    $settings = $(if ($providers) { $providers.providers.$ClineProviderName.settings } else { $null })
    return [bool]($settings -and $settings.PSObject.Properties['apiKey'] -and $settings.apiKey)
}

# Is telemetry (sending use data to Cline's makers) off, in all three places?
function Get-ClineTelemetry {
    $state = Read-ClineFile 'globalState.json'
    $global = Read-ClineFile 'settings\global-settings.json'
    $variable = [Environment]::GetEnvironmentVariable('CLINE_TELEMETRY_DISABLED', 'User')
    if (-not $variable) { $variable = [Environment]::GetEnvironmentVariable('CLINE_TELEMETRY_DISABLED', 'Machine') }
    return @{
        setting   = [bool]($state -and $state.telemetrySetting -eq 'disabled')
        optOut    = [bool]($global -and $global.telemetryOptOut -eq $true)
        variable  = ($variable -eq '1' -or $variable -eq 'true')
    }
}

# Everything the Cline part shows at the top. Each check: @{ name; level ('ok'|'warn'|'bad'); text }.
# Nothing in it comes from secrets.json but "a key is there".
function Get-ClineSetup {
    $version = Get-ClineVersion
    $found = Test-Path (Join-Path $ClineDataDir 'globalState.json')
    $target = Get-ClineTargetModel
    $address = Get-ClineAddress
    $checks = @()
    $current = @{ provider = ''; address = ''; model = ''; contextWindow = 0 }

    if ($version) { $checks += @{ name = 'Cline'; level = 'ok'; text = "Cline $version is installed in VS Code" } }
    else { $checks += @{ name = 'Cline'; level = 'bad'; text = 'Cline is not installed in VS Code (extension "Cline" by saoudrizwan)' } }

    if (-not $found) {
        $checks += @{ name = 'Settings'; level = 'bad'; text = "Cline's settings were not found in $ClineDataDir. Open Cline in VS Code once." }
    } else {
        $state = Read-ClineFile 'globalState.json'
        $current.provider = [string]$state.actModeApiProvider
        $current.address = [string]$state.openAiBaseUrl
        $current.model = [string]$state.actModeOpenAiModelId
        $current.contextWindow = [int]$state.actModeOpenAiModelInfo.contextWindow

        $providerOk = $state.actModeApiProvider -eq $ClineProvider -and $state.planModeApiProvider -eq $ClineProvider
        $checks += $(if ($providerOk) { @{ name = 'Provider'; level = 'ok'; text = 'Provider: OpenAI Compatible' } }
                     else { @{ name = 'Provider'; level = 'bad'; text = "Provider is ""$($state.actModeApiProvider)"", not OpenAI Compatible" } })

        $checks += $(if ($current.address -eq $address) { @{ name = 'Address'; level = 'ok'; text = "Address: $address" } }
                     else { @{ name = 'Address'; level = 'bad'; text = "Address is ""$($current.address)"", not $address (Llama Code's model)" } })

        if ($target) {
            $checks += $(if ($current.model -eq $target.name) { @{ name = 'Model'; level = 'ok'; text = "Model name: $($target.name)" } }
                         else { @{ name = 'Model'; level = 'warn'; text = "Model name is ""$($current.model)"", not $($target.name). It still works (llama-server answers with the model it has), but the name is wrong." } })
            $window = $current.contextWindow
            if ($window -eq $target.contextSize) {
                $checks += @{ name = 'Context'; level = 'ok'; text = "Context window: $($window.ToString('N0')), the same as the model's" }
            } elseif ($window -gt $target.contextSize) {
                $checks += @{ name = 'Context'; level = 'bad'; text = "Context window is $($window.ToString('N0')), more than the model's $($target.contextSize.ToString('N0')): long tasks will fail" }
            } else {
                $checks += @{ name = 'Context'; level = 'warn'; text = "Context window is $($window.ToString('N0')), less than the model's $($target.contextSize.ToString('N0')): Cline shortens its conversation sooner than needed" }
            }
        } else {
            $checks += @{ name = 'Model'; level = 'warn'; text = 'Pick a model above: then the model name and context window can be checked' }
        }

        $checks += $(if (Test-ClineHasKey) { @{ name = 'Key'; level = 'ok'; text = 'A key is typed in (any text works: llama-server does not check it)' } }
                     else { @{ name = 'Key'; level = 'warn'; text = 'No key typed in. Cline wants one: type any text as "API Key" in its settings.' } })
    }

    $telemetry = Get-ClineTelemetry
    $off = @($telemetry.setting, $telemetry.optOut, $telemetry.variable | Where-Object { $_ }).Count
    $checks += $(if ($off -eq 3) { @{ name = 'Privacy'; level = 'ok'; text = 'Telemetry is off in all three places' } }
                 else { @{ name = 'Privacy'; level = 'bad'; text = "Telemetry is off in $off of 3 places (Cline's setting, telemetryOptOut, CLINE_TELEMETRY_DISABLED)" } })

    return @{
        installed = [bool]$version
        version   = $version
        found     = $found
        folder    = $ClineDataDir
        address   = $address
        target    = $target
        current   = $current
        telemetry = $telemetry
        checks    = $checks
        ready     = -not ($checks | Where-Object { $_.level -eq 'bad' })
    }
}

# ---------- Set up Cline (only after the user said yes) ----------

# What Set-ClineForLlamaCode would change, in words, for the page to ask about
function Get-ClineSetupPlan {
    $target = Get-ClineTargetModel
    if (-not $target) { return @{ error = 'Pick a model first: Cline is set up for the model picked here.' } }
    if (-not (Test-Path (Join-Path $ClineDataDir 'globalState.json'))) { return @{ error = "Cline's settings were not found in $ClineDataDir. Open Cline in VS Code once." } }
    $changes = @(
        "Provider: OpenAI Compatible, address $(Get-ClineAddress)",
        "Model: $($target.name), context window $($target.contextSize.ToString('N0'))",
        'Telemetry off (Cline''s setting and telemetryOptOut)'
    )
    if (-not (Get-ClineTelemetry).variable) { $changes += 'The environment variable CLINE_TELEMETRY_DISABLED=1 (for your user)' }
    return @{ changes = $changes; folder = $ClineDataDir; target = $target }
}

# Copies Cline's settings files to a backup folder, then writes Llama Code's model into them
# and turns telemetry off. Never touches secrets.json or the tasks.
# Returns @{ backup; changed } or @{ error }.
function Set-ClineForLlamaCode {
    $plan = Get-ClineSetupPlan
    if ($plan.error) { return $plan }
    $target = $plan.target
    $address = Get-ClineAddress
    $files = @('globalState.json', 'settings\providers.json', 'settings\models.json', 'settings\global-settings.json')

    # 1. The backup, next to Cline's files (like the ones made by hand in the trial)
    $backup = Join-Path $ClineDataDir ('backup-before-llama-code-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    New-Item -ItemType Directory -Force $backup | Out-Null
    foreach ($file in $files) {
        $path = Join-Path $ClineDataDir $file
        if (Test-Path $path) { Copy-Item $path (Join-Path $backup (Split-Path $file -Leaf)) }
    }

    # 2. globalState.json: plan and act mode use the local model
    $state = Read-ClineFile 'globalState.json'
    $oldInfo = $state.actModeOpenAiModelInfo
    $maxTokens = $ClineMaxTokens
    if ($oldInfo -and $oldInfo.maxTokens -gt 0 -and $oldInfo.maxTokens -lt $target.contextSize) { $maxTokens = [int]$oldInfo.maxTokens }
    $modelInfo = [ordered]@{
        maxTokens = $maxTokens; contextWindow = $target.contextSize; supportsImages = $false
        supportsPromptCache = $false; inputPrice = 0; outputPrice = 0; cacheWritesPrice = 0; cacheReadsPrice = 0
        description = 'Local model in Llama Code (llama.cpp)'
    }
    foreach ($mode in 'planMode', 'actMode') {
        Set-JsonValue $state "${mode}ApiProvider" $ClineProvider
        Set-JsonValue $state "${mode}OpenAiModelId" $target.name
        Set-JsonValue $state "${mode}OpenAiModelInfo" $modelInfo
    }
    Set-JsonValue $state 'openAiBaseUrl' $address
    Set-JsonValue $state 'telemetrySetting' 'disabled'
    Write-ClineFile 'globalState.json' $state

    # 3. settings\providers.json: the OpenAI-compatible provider's address and model (its key stays)
    $providers = Read-ClineFile 'settings\providers.json'
    if (-not $providers) { $providers = [pscustomobject]@{ version = 1; modes = [pscustomobject]@{}; providers = [pscustomobject]@{} } }
    if (-not $providers.providers) { Set-JsonValue $providers 'providers' ([pscustomobject]@{}) }
    $entry = $providers.providers.$ClineProviderName
    if (-not $entry) { $entry = [pscustomobject]@{ settings = [pscustomobject]@{ provider = $ClineProviderName } }; Set-JsonValue $providers.providers $ClineProviderName $entry }
    if (-not $entry.settings) { Set-JsonValue $entry 'settings' ([pscustomobject]@{ provider = $ClineProviderName }) }
    Set-JsonValue $entry.settings 'model' $target.name
    Set-JsonValue $entry.settings 'baseUrl' $address
    Set-JsonValue $entry 'updatedAt' ((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ'))
    Write-ClineFile 'settings\providers.json' $providers

    # 4. settings\models.json: the model, with its context window
    $models = Read-ClineFile 'settings\models.json'
    if (-not $models) { $models = [pscustomobject]@{ version = 1; providers = [pscustomobject]@{} } }
    if (-not $models.providers) { Set-JsonValue $models 'providers' ([pscustomobject]@{}) }
    if (-not $models.providers.$ClineProviderName) { Set-JsonValue $models.providers $ClineProviderName ([pscustomobject]@{ models = [pscustomobject]@{} }) }
    if (-not $models.providers.$ClineProviderName.models) { Set-JsonValue $models.providers.$ClineProviderName 'models' ([pscustomobject]@{}) }
    Set-JsonValue $models.providers.$ClineProviderName.models $target.name ([ordered]@{
        maxTokens = $maxTokens; contextWindow = $target.contextSize; supportsVision = $false
        cacheReadsPrice = 0; cacheWritesPrice = 0 })
    Write-ClineFile 'settings\models.json' $models

    # 5. settings\global-settings.json and the environment variable: telemetry off
    $global = Read-ClineFile 'settings\global-settings.json'
    if (-not $global) { $global = [pscustomobject]@{} }
    Set-JsonValue $global 'telemetryOptOut' $true
    Write-ClineFile 'settings\global-settings.json' $global
    if (-not (Get-ClineTelemetry).variable) {
        [Environment]::SetEnvironmentVariable('CLINE_TELEMETRY_DISABLED', '1', 'User')
    }

    return @{ backup = $backup; changed = $plan.changes }
}

# Sets a value on an object read from JSON, adding the name if it is not there yet
function Set-JsonValue($object, [string]$name, $value) {
    if ($object.PSObject.Properties[$name]) { $object.$name = $value }
    else { $object | Add-Member -NotePropertyName $name -NotePropertyValue $value }
}

function Write-ClineFile([string]$relativePath, $object) {
    $path = Join-Path $ClineDataDir $relativePath
    New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
    $json = ConvertTo-Json -InputObject $object -Depth 50
    [IO.File]::WriteAllText($path, $json, (New-Object Text.UTF8Encoding $false))
}

# ---------- Cline's tasks (read only) ----------

# The steps of a task are read again only when its file changed (they can be large)
$ClineStepsCache = @{}

# The newest tasks, newest first; the first one with its steps.
function Get-ClineTasks {
    $sessionsDir = Join-Path $ClineDataDir 'sessions'
    if (-not (Test-Path $sessionsDir)) { return @() }
    # A task's folder name starts with the time it started (milliseconds): the newest sort last
    $folders = Get-ChildItem $sessionsDir -Directory | Sort-Object Name -Descending | Select-Object -First $ClineTasksShown
    $tasks = @()
    foreach ($folder in $folders) {
        $file = Join-Path $folder.FullName "$($folder.Name).json"
        if (-not (Test-Path $file)) { continue }
        try { $session = [IO.File]::ReadAllText($file, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { continue }
        $info = $session.metadata
        $title = [string]$(if ($info -and $info.title) { $info.title } else { $session.prompt })
        if ($title.Length -gt 200) { $title = $title.Substring(0, 200) + '…' }
        $task = [ordered]@{
            id         = $folder.Name
            title      = $title
            status     = [string]$session.status
            startedAt  = [string]$session.started_at
            endedAt    = [string]$session.ended_at
            model      = [string]$session.model
            folder     = [string]$session.cwd
            tokensIn   = [long]$(if ($info) { $info.tokensIn } else { 0 })
            tokensOut  = [long]$(if ($info) { $info.tokensOut } else { 0 })
            cacheReads = [long]$(if ($info) { $info.cacheReads } else { 0 })
        }
        if ($tasks.Count -eq 0) { $task.steps = Get-ClineTaskSteps (Join-Path $folder.FullName "$($folder.Name).messages.json") }
        $tasks += $task
    }
    return $tasks
}

# A task's steps: how many answers, the tools used (how often) and the files changed
function Get-ClineTaskSteps([string]$file) {
    if (-not (Test-Path $file)) { return $null }
    $item = Get-Item $file
    $stamp = "$($item.LastWriteTimeUtc.Ticks)/$($item.Length)"
    $kept = $ClineStepsCache[$file]
    if ($kept -and $kept.stamp -eq $stamp) { return $kept.steps }

    try { $parsed = [IO.File]::ReadAllText($file, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { return $null }
    $answers = 0
    $tools = [ordered]@{}
    $changedFiles = New-Object Collections.Generic.List[string]
    $lastAt = 0
    foreach ($message in @($parsed.messages)) {
        if ($message.ts) { $lastAt = [long]$message.ts }
        if ($message.role -ne 'assistant') { continue }
        $answers++
        foreach ($part in @($message.content)) {
            if ($part.type -ne 'tool_use') { continue }
            $name = [string]$part.name
            $tools[$name] = 1 + $(if ($tools.Contains($name)) { $tools[$name] } else { 0 })
            # Tools that change a file (editor, write_to_file, replace_in_file...) name it in "path"
            if ($name -match '(?i)edit|write|replace|patch|create' -and $part.input -and $part.input.path) {
                $path = [string]$part.input.path
                if (-not $changedFiles.Contains($path)) { $changedFiles.Add($path) }
            }
        }
    }
    $steps = @{
        answers = $answers
        tools   = @($tools.Keys | ForEach-Object { @{ name = $_; count = $tools[$_] } })
        files   = @($changedFiles)
        lastAt  = $lastAt   # milliseconds since 1970, as JavaScript counts
    }
    $ClineStepsCache[$file] = @{ stamp = $stamp; steps = $steps }
    return $steps
}
