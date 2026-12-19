# =====================================================================
#  Test helpers, for the test scripts in tests\ and in each app's tests\
#
#  Load it at the top of a test:   . (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')
#  (from Llama Studio\tests itself: '.\TestHelpers.ps1')
#
#  What is here:
#    Start-TestServer 'Llama Chat'    starts an app's control server, hidden,
#                                     and refuses if the app is open already
#    Stop-TestServer $server          ejects its model, stops it (always, in finally)
#    Invoke-AppApi $server '/api/status' @{ ... }   POST to the app, UTF-8, header set
#    Wait-ModelReady $server          until /api/status says ready (or fails)
#    Find-TestModel                   the smallest model in the models folder
#    New-BadTestModel / Remove-BadTestModel   a file in models\ that is not a model (to see a crash)
#    Get-LlamaServers                 the running llama-server.exe (CIM, no handles)
#    Test-Check 'what' $condition     prints PASS or FAIL and counts them
#    Complete-Test                    prints the count; exit code 1 if anything failed
#
#  The real window (for tests that click in the page):
#    Start-TestWindow 'Llama Code'    opens the app's window with DevTools on port 9334
#    Invoke-PageScript $window '(() => ...)()'   runs JavaScript in its page, returns the value
#    Wait-PageValue $window '...' { param($v) $v -eq 'x' }   asks again until the check is true
#    Stop-TestWindow $window          closes it as the user would (by force if it will not);
#                                     its server stops by itself
#    Save-AppSettings / Restore-AppSettings   a page saves its choices in config\settings.json:
#                                     keep the user's file and put it back (in finally)
#
#  Rules the helpers keep (see CLAUDE.md): never touch an app the user has open,
#  stop only what the test started, leave an app's data\ files as they were.
# =====================================================================

$ErrorActionPreference = 'Stop'
# A dot-sourced file gets its own $PSScriptRoot: this tests folder, wherever the test is
$StudioDir = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
# Every app runs these two files, told which app it is with -AppDir
$SharedServerFile = Join-Path $StudioDir 'shared\server\Server.ps1'
$SharedWindowFile = Join-Path $StudioDir 'shared\window\Window.ps1'
$Script:Passed = 0
$Script:Failed = 0

# ---------- Results ----------

function Test-Check([string]$what, $isTrue, [string]$detail = '') {
    $isTrue = [bool]$isTrue   # any value: $null, "" and 0 count as false
    if ($isTrue) { $Script:Passed++; Write-Output "PASS  $what" }
    else         { $Script:Failed++; Write-Output "FAIL  $what  $detail" }
}

function Complete-Test {
    Write-Output ''
    Write-Output "$Script:Passed passed, $Script:Failed failed."
    if ($Script:Failed -gt 0) { exit 1 }
}

# ---------- An app's control server ----------

function Get-AppInfo([string]$appName) {
    $folder = Join-Path $StudioDir $appName
    $app = [IO.File]::ReadAllText((Join-Path $folder 'config\app.json')) | ConvertFrom-Json
    return @{ name = $appName; folder = $folder; port = [int]$app.port; modelPort = [int]$app.modelPort }
}

function Test-PortListening([int]$port) {
    return [bool](Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
}

# Starts the app's control server (shared\server\Server.ps1) in a hidden PowerShell. It runs until
# Stop-TestServer: without a window it never gets "hello", so it does not stop by itself.
function Start-TestServer([string]$appName) {
    $info = Get-AppInfo $appName
    if (Test-PortListening $info.port) {
        throw "$appName is open (port $($info.port)). Close it before testing."
    }
    $info.process = Start-Process powershell -WindowStyle Hidden -PassThru -ArgumentList `
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$SharedServerFile`"", '-AppDir', "`"$($info.folder)`""
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Milliseconds 500
        if ($info.process.HasExited) { throw "$appName's server stopped while starting." }
        # Ask for the page, not /api/hello: after a hello, the server stops 30 seconds
        # after the last one, as if its window had closed.
        try { Invoke-WebRequest "http://127.0.0.1:$($info.port)/" -UseBasicParsing | Out-Null; return $info } catch {}
    }
    throw "$appName's server did not answer within 20 seconds."
}

# Ejects the model (whenClosing runs on /api/quit) and waits for the server to end.
# Only the server this test started: by its process.
function Stop-TestServer($server) {
    if (-not $server -or -not $server.process) { return }
    try { Invoke-AppApi $server '/api/quit' | Out-Null } catch {}
    if (-not $server.process.WaitForExit(15000)) { Stop-Process -Id $server.process.Id -Force }
}

# POST to an app's control server, as its page does. $data becomes JSON, sent
# as UTF-8 bytes (Windows PowerShell 5.1 would not send Chinese text right).
# Error replies ({ error }) are returned, not thrown.
function Invoke-AppApi($server, [string]$path, $data) {
    $url = "http://127.0.0.1:$($server.port)$path"
    # [byte[]] on the variable: "$x = if ... { bytes }" would make it a list of numbers
    [byte[]]$bytes = @()
    if ($data) { $bytes = [Text.Encoding]::UTF8.GetBytes(($data | ConvertTo-Json -Depth 10)) }
    try {
        return Invoke-RestMethod -Uri $url -Method Post -Headers @{ 'X-Llama-Studio' = '1' } -Body $bytes -ContentType 'application/json'
    } catch {
        $response = $_.Exception.Response
        if (-not $response) { throw }
        $text = (New-Object IO.StreamReader($response.GetResponseStream())).ReadToEnd()
        try { return $text | ConvertFrom-Json } catch { return @{ error = $text } }
    }
}

# ---------- The model ----------

function Wait-ModelReady($server, [int]$timeoutSeconds = 180) {
    for ($i = 0; $i -lt $timeoutSeconds; $i++) {
        $status = Invoke-AppApi $server '/api/status'
        if ($status.ready) { return $status }
        if ($status.crashed) { throw "The model stopped while loading. Log: $((Invoke-AppApi $server '/api/log').log)" }
        Start-Sleep 1
    }
    throw "The model was not ready after $timeoutSeconds seconds."
}

# The smallest model (all parts of a split model added up): loads fastest.
# Returns the path to load: the file itself, or the first part.
function Find-TestModel {
    $modelsDir = Join-Path $StudioDir 'models'
    $files = Get-ChildItem $modelsDir -Recurse -Filter '*.gguf' -File |
        Where-Object { $_.FullName -notmatch '\\helper\\' -and $_.Name -notmatch '(?i)mmproj' -and
                       -not $_.FullName.StartsWith($BadModelFolder + '\', 'OrdinalIgnoreCase') }   # never the fake one below
    # "X-00001-of-00002.gguf" and "X-00002-of-00002.gguf" are one model: X
    $smallest = $files |
        Group-Object { Join-Path $_.DirectoryName ($_.Name -replace '-\d{5}-of-\d{5}\.gguf$', '') } |
        Sort-Object { ($_.Group | Measure-Object Length -Sum).Sum } |
        Select-Object -First 1
    if (-not $smallest) { throw "No model in ${modelsDir}: download one in Llama Explore." }
    return ($smallest.Group | Sort-Object Name | Select-Object -First 1).FullName
}

# A file that is not a model, for tests of a model that fails to start. It must be inside
# models\: the apps load nothing from elsewhere (Assert-InModelsFolder in ModelRunner.ps1).
# Its own folder, so Remove-BadTestModel takes nothing else away, and Find-TestModel skips it.
$BadModelFolder = Join-Path $StudioDir 'models\_test-not-a-model'

function New-BadTestModel {
    New-Item -ItemType Directory -Force $BadModelFolder | Out-Null
    $path = Join-Path $BadModelFolder 'not-a-model.gguf'
    [IO.File]::WriteAllText($path, 'this is not a model')
    return $path
}

function Remove-BadTestModel {
    Remove-Item -LiteralPath $BadModelFolder -Recurse -Force -ErrorAction SilentlyContinue
}

# Settings for a quick test load: small context, so it loads fast
function New-TestLoad([string]$modelPath) {
    return @{ model = $modelPath; ctx = 8192; ngl = ''; flashAttn = $true; draft = '' }
}

# Running llama-server.exe, asked by number through CIM. Never keep a process
# object of llama-server in a test: a stopped one stays in the process list
# while anyone holds it. Entries with no command line are stopping: left out.
function Get-LlamaServers {
    return @(Get-CimInstance Win32_Process -Filter "Name = 'llama-server.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine } |
        ForEach-Object {
            $port = if ($_.CommandLine -match '--port\s+(\d+)') { [int]$Matches[1] } else { 0 }
            @{ pid = $_.ProcessId; port = $port }
        })
}

# The note of the app that has the model (bin\running-model.json), or $null
function Read-ModelOwnerFile {
    $file = Join-Path $StudioDir 'bin\running-model.json'
    if (-not (Test-Path $file)) { return $null }
    return [IO.File]::ReadAllText($file) | ConvertFrom-Json
}

# ---------- The real window ----------

$DevToolsPort = 9334

# Opens the app's window as its .bat does (conhost --headless), with DevTools on,
# and waits until its page is there. Refuses if the app is open already.
function Start-TestWindow([string]$appName) {
    $info = Get-AppInfo $appName
    if (Test-PortListening $info.port) { throw "$appName is open (port $($info.port)). Close it before testing." }
    if (Test-PortListening $DevToolsPort) { throw "DevTools port $DevToolsPort is taken: close the app window that has it." }

    $env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS = "--remote-debugging-port=$DevToolsPort"   # the window inherits it
    try {
        Start-Process (Join-Path $env:SystemRoot 'System32\conhost.exe') -ArgumentList `
            '--headless', 'powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$SharedWindowFile`"", '-AppDir', "`"$($info.folder)`""
    } finally {
        Remove-Item Env:\WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS
    }
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Milliseconds 500
        try {
            $pages = Invoke-RestMethod "http://127.0.0.1:$DevToolsPort/json"
            $page = @($pages) | ForEach-Object { $_ } | Where-Object { $_.url -like "*127.0.0.1:$($info.port)*" }
            if ($page) {
                # The window's PowerShell, to close it later (this test started it).
                # Every app runs the same Window.ps1: its -AppDir tells which app it is.
                $window = Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
                    Where-Object { $_.CommandLine -like "*$SharedWindowFile*-AppDir*$($info.folder)*" } | Select-Object -First 1
                $info.windowProcessId = $window.ProcessId
                Start-Sleep 2   # let the page's modules start
                return $info
            }
        } catch {}
    }
    throw "$appName's window did not show its page within 30 seconds."
}

# Runs JavaScript in the window's page (tools\page-devtools.ps1) and returns its value.
# Wrap the code in a function, "(() => { ... })()": a top-level const stays declared.
function Invoke-PageScript($window, [string]$javaScript) {
    $tool = Join-Path $StudioDir 'tools\page-devtools.ps1'
    $appShortName = $window.name -replace '^Llama ', ''
    # Through a file: Windows PowerShell 5.1 breaks double quotes in arguments to programs
    $scriptFile = Join-Path $env:TEMP "llama-studio-test-$PID.js"
    [IO.File]::WriteAllText($scriptFile, $javaScript)
    try {
        $value = & powershell -NoProfile -ExecutionPolicy Bypass -File $tool -App $appShortName -RunFile $scriptFile
    } finally {
        Remove-Item $scriptFile -ErrorAction SilentlyContinue
    }
    if ("$value" -like 'JS ERROR:*') { throw "In the page: $value" }
    return "$value"
}

# Asks the page again every second until $isDone says yes; returns the last value
function Wait-PageValue($window, [string]$javaScript, [scriptblock]$isDone, [int]$timeoutSeconds = 180) {
    $value = $null
    for ($i = 0; $i -lt $timeoutSeconds; $i++) {
        $value = Invoke-PageScript $window $javaScript
        if (& $isDone $value) { return $value }
        Start-Sleep 1
    }
    return $value
}

$WindowCloseSeconds = 10   # how long a window may take to close when asked
$ServerStopSeconds  = 20   # how long its server may take to stop after that

# Closes the window as the user would (the X button). Its server notices and
# stops a few seconds later, after running whenClosing (ejecting the model).
function Stop-TestWindow($window) {
    if (-not $window -or -not $window.windowProcessId) { return }
    $closedByItself = Close-TestWindowProcess $window.windowProcessId
    if (-not $closedByItself) {
        # The window did not close (seen once in run-all.ps1: it stayed open for minutes,
        # so the next test found the app "open" and failed). This test started it, so
        # stop it by force. Its server then never hears "closing": tell it to quit.
        Write-Output "NOTE  $($window.name)'s window did not close; it was stopped by force."
        Stop-Process -Id $window.windowProcessId -Force -ErrorAction SilentlyContinue
        try { Invoke-AppApi $window '/api/quit' | Out-Null } catch {}
    }
    if (-not (Wait-PortFree $window.port $ServerStopSeconds)) {
        Write-Output "NOTE  $($window.name)'s server still runs $ServerStopSeconds seconds after its window closed."
    }
}

# Asks the window to close, as the close button does, until its process has ended.
# Asks again each time: a window that is still busy (starting, or showing a
# message) may miss the first request. True when it closed within the time.
function Close-TestWindowProcess([int]$processId) {
    $tries = $WindowCloseSeconds * 2   # one try every half second
    for ($i = 0; $i -lt $tries; $i++) {
        # A fresh process object each time: an old one keeps the window handle it first saw
        $process = Get-Process -Id $processId -ErrorAction SilentlyContinue
        if (-not $process) { return $true }
        [void]$process.CloseMainWindow()
        Start-Sleep -Milliseconds 500
    }
    return -not (Get-Process -Id $processId -ErrorAction SilentlyContinue)
}

# Waits until nothing listens on the port any more. True when it became free in time.
function Wait-PortFree([int]$port, [int]$seconds) {
    for ($i = 0; $i -lt $seconds * 2; $i++) {
        if (-not (Test-PortListening $port)) { return $true }
        Start-Sleep -Milliseconds 500
    }
    return $false
}

# ---------- The user's settings file ----------

# The page saves its choices in config\settings.json. A test that clicks in the page
# keeps the user's file first and puts it back afterwards, exactly as it was.
# Another file the test changes can be kept the same way (its path in the app's folder),
# e.g. Save-AppSettings 'Llama Code' 'data\requests.json' (the dashboard's last answers).
function Save-AppSettings([string]$appName, [string]$fileInApp = 'config\settings.json') {
    $file = Join-Path (Get-AppInfo $appName).folder $fileInApp
    $kept = @{ file = $file; bytes = $null }
    if (Test-Path $file) { $kept.bytes = [IO.File]::ReadAllBytes($file) }
    return $kept
}

function Restore-AppSettings($kept) {
    if ($null -ne $kept.bytes) { [IO.File]::WriteAllBytes($kept.file, $kept.bytes) }
    elseif (Test-Path $kept.file) { Remove-Item $kept.file }
}
