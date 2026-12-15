# =====================================================================
#  Cline: is the coding helper Cline connected to Llama Code's model?
#  (loaded by Server.ps1)
#
#  Cline is an extension for VS Code. It keeps its settings in files under
#  %USERPROFILE%\.cline\data (found with Cline 4.1.28):
#
#    globalState.json               the provider of plan and act mode, the address,
#                                   the model name and its context window, telemetry
#    settings\providers.json        address, key and model of each provider
#    settings\global-settings.json  telemetryOptOut
#    secrets.json                   keys: NEVER read for anything but "is a key there"
#
#  Only read, never written: the user sets Cline up in Cline's own settings,
#  with the steps the page shows (js/cline-part.js).
#  The environment variable CLINE_DIR points to another folder instead of
#  %USERPROFILE%\.cline (the tests use a made-up one); VSCODE_EXTENSIONS, as in
#  VS Code, to another extensions folder, and VSCODIUM_EXTENSIONS the same for VSCodium.
#
#  Cline can be in VS Code or in VSCodium (VS Code built from its open source
#  code, without Microsoft's telemetry). Both keep Cline's settings in the same
#  .cline folder; only their extensions folders differ.
# =====================================================================

$ClineDir = $(if ($env:CLINE_DIR) { $env:CLINE_DIR } else { Join-Path $env:USERPROFILE '.cline' })
$ClineDataDir = Join-Path $ClineDir 'data'
# Where each editor keeps its extensions
$EditorExtensionDirs = [ordered]@{
    'VS Code'  = $(if ($env:VSCODE_EXTENSIONS) { $env:VSCODE_EXTENSIONS } else { Join-Path $env:USERPROFILE '.vscode\extensions' })
    'VSCodium' = $(if ($env:VSCODIUM_EXTENSIONS) { $env:VSCODIUM_EXTENSIONS } else { Join-Path $env:USERPROFILE '.vscode-oss\extensions' })
}
$ClineExtensionId = 'saoudrizwan.claude-dev'
$ClineProvider = 'openai'                       # "OpenAI Compatible" in Cline's globalState.json
$ClineProviderName = 'openai-compatible'        # the same, in settings\providers.json and models.json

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

# ---------- Is Cline there, and connected to Llama Code? ----------

# Each editor Cline is installed in: @(@{ editor = 'VS Code'; version = '4.1.28' }, ...)
function Get-ClineInstalls {
    $installs = @()
    foreach ($editor in $EditorExtensionDirs.Keys) {
        $version = Get-ClineVersion $EditorExtensionDirs[$editor]
        if ($version) { $installs += @{ editor = $editor; version = $version } }
    }
    return $installs
}

# The version of the Cline extension in one editor's extensions folder, or '' if it is not there
function Get-ClineVersion([string]$extensionsDir) {
    $list = Join-Path $extensionsDir 'extensions.json'   # the editor's own list of what is installed
    if (Test-Path $list) {
        try {
            $parsed = [IO.File]::ReadAllText($list) | ConvertFrom-Json
            $entry = @($parsed) | Where-Object { $_.identifier.id -eq $ClineExtensionId } | Select-Object -First 1
            if ($entry) { return [string]$entry.version }
        } catch {}
    }
    # No list: the newest folder named saoudrizwan.claude-dev-<version>
    $folder = Get-ChildItem $extensionsDir -Directory -Filter "$ClineExtensionId-*" -ErrorAction SilentlyContinue |
              Sort-Object Name -Descending | Select-Object -First 1
    # Only the numbers: VSCodium names it "saoudrizwan.claude-dev-4.1.28-universal"
    if ($folder -and $folder.Name.Substring($ClineExtensionId.Length + 1) -match '^\d+(\.\d+)*') { return $Matches[0] }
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

# Everything the Cline part shows. Each check: @{ name; level ('ok'|'warn'|'bad'); text }.
# Nothing in it comes from secrets.json but "a key is there".
function Get-ClineConnection {
    $installs = @(Get-ClineInstalls)
    $version = $(if ($installs.Count) { $installs[0].version } else { '' })
    $found = Test-Path (Join-Path $ClineDataDir 'globalState.json')
    $target = Get-ClineTargetModel
    $address = Get-ClineAddress
    $checks = @()
    $current = @{ provider = ''; address = ''; model = ''; contextWindow = 0 }

    if ($installs.Count -eq 0) {
        $checks += @{ name = 'Cline'; level = 'bad'; text = 'Cline is not installed in VS Code or VSCodium (extension "Cline" by saoudrizwan)' }
    } elseif (@($installs | ForEach-Object { $_.version } | Select-Object -Unique).Count -eq 1) {
        # The same version everywhere: "Cline 4.1.28 is installed in VS Code and VSCodium"
        $where = ($installs | ForEach-Object { $_.editor }) -join ' and '
        $checks += @{ name = 'Cline'; level = 'ok'; text = "Cline $version is installed in $where" }
    } else {
        $where = ($installs | ForEach-Object { "$($_.version) in $($_.editor)" }) -join ', '
        $checks += @{ name = 'Cline'; level = 'ok'; text = "Cline is installed: $where" }
    }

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

    # Telemetry: Cline's own switch (either of its two files) and the environment variable
    $telemetry = Get-ClineTelemetry
    $switchOff = $telemetry.setting -or $telemetry.optOut
    if ($switchOff -and $telemetry.variable) {
        $checks += @{ name = 'Privacy'; level = 'ok'; text = 'Telemetry is off (Cline''s setting and CLINE_TELEMETRY_DISABLED)' }
    } elseif ($switchOff) {
        $checks += @{ name = 'Privacy'; level = 'warn'; text = 'Telemetry is off in Cline''s settings, but CLINE_TELEMETRY_DISABLED=1 is not set' }
    } elseif ($telemetry.variable) {
        $checks += @{ name = 'Privacy'; level = 'warn'; text = 'CLINE_TELEMETRY_DISABLED=1 is set, but telemetry is still on in Cline''s settings' }
    } else {
        $checks += @{ name = 'Privacy'; level = 'bad'; text = 'Telemetry is on: Cline sends use data to its makers' }
    }
    # Up to here: are Cline's settings right? Wrong ones are 'bad'.
    $setUp = -not ($checks | Where-Object { $_.level -eq 'bad' })

    # Right settings are not enough: Cline gets an answer only while the model is loaded here
    $status = Get-ModelStatus
    if ($status.ready) {
        $checks += @{ name = 'Loaded'; level = 'ok'; text = 'The model is loaded: Cline can use it' }
    } elseif ($status.running) {
        $checks += @{ name = 'Loaded'; level = 'warn'; text = 'The model is still loading' }
    } else {
        $checks += @{ name = 'Loaded'; level = 'warn'; text = 'No model is loaded: press Load above' }
    }

    return @{
        installed = [bool]$version
        version   = $version
        editors   = $installs                    # each editor Cline is in, with its version
        found     = $found
        folder    = $ClineDataDir
        address   = $address
        target    = $target
        current   = $current
        telemetry = $telemetry
        checks     = $checks
        setUp      = $setUp                      # Cline's settings are right
        modelReady = [bool]$status.ready         # the model is loaded and answers
        connected  = $setUp -and $status.ready   # both: Cline can use the model now
    }
}
