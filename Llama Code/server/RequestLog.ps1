# =====================================================================
#  RequestLog: the history of requests the model answered  (loaded by Server.ps1)
#
#  llama-server writes a few lines into its log (data\server.log) for every
#  request it answers, for example:
#
#    0.12.191.088 I slot launch_slot_: id  0 | task 12 | processing task
#    0.12.434.543 I slot print_timing: id  0 | task 12 | prompt eval time =   81.19 ms /     4 tokens (...)
#    0.12.434.548 I slot print_timing: id  0 | task 12 |        eval time =  162.24 ms /     8 tokens (...)
#    0.12.434.549 I slot print_timing: id  0 | task 12 |       total time =  243.43 ms /    12 tokens
#    0.12.434.582 I slot      release: id  0 | task 12 | stop processing: n_tokens = 1243, ...
#
#  The time at the start of a line is minutes.seconds.milliseconds.microseconds
#  since llama-server started. "prompt eval" is reading the request (only the
#  tokens not taken from the cache), "eval" is writing the answer.
#
#  Update-RequestLog reads the lines added since last time and keeps the last
#  50 requests in data\requests.json, so the dashboard can show them, also
#  after the model was ejected. It must run before the model is stopped
#  (the log is started again with the next model): the eject address and
#  "whenClosing" in app.json call it first.
# =====================================================================

$RequestsFile = Join-Path $DataDir 'requests.json'
$KeepRequests = Get-Limit 'keepRequests'   # config\limits.json

# Where reading stopped: the llama-server it belongs to, the place in its log,
# a line cut in half at the end, and requests seen but not finished yet
$RequestLogReader = @{ ProcessId = 0; Offset = 0; Unfinished = ''; Tasks = @{} }

function Update-RequestLog {
    if (-not $Model.Process -or -not (Test-Path $LogFile)) { return }
    $reader = $RequestLogReader
    if ($reader.ProcessId -ne $Model.Process.Id) {
        # A new llama-server: its log starts from the beginning
        $reader.ProcessId = $Model.Process.Id
        $reader.Offset = 0; $reader.Unfinished = ''; $reader.Tasks = @{}
    }

    [byte[]]$newBytes = Read-LogFrom $reader.Offset
    if ($newBytes.Length -eq 0) { return }
    $reader.Offset += $newBytes.Length
    $newText = [Text.Encoding]::UTF8.GetString($newBytes)

    $lines = ($reader.Unfinished + $newText) -split "`n"
    $reader.Unfinished = $lines[-1]   # the last line may not be finished yet
    $finished = @()
    foreach ($line in $lines[0..($lines.Count - 2)]) {
        $request = Read-RequestLine $line.TrimEnd("`r") $reader
        if ($request) { $finished += $request }
    }
    if ($finished.Count -gt 0) { Add-Requests $finished }
}

# The bytes of the log from a position on. Opened with sharing: llama-server is writing it.
function Read-LogFrom([long]$offset) {
    [byte[]]$bytes = @()
    try {
        $stream = [IO.File]::Open($LogFile, 'Open', 'Read', 'ReadWrite')
        $count = $stream.Length - $offset
        if ($count -gt 0) {
            $bytes = New-Object byte[] $count
            [void]$stream.Seek($offset, 'Begin')
            $done = 0
            while ($done -lt $count) {
                $got = $stream.Read($bytes, $done, $count - $done)
                if ($got -le 0) { break }
                $done += $got
            }
            if ($done -eq 0) { $bytes = @() }
            elseif ($done -lt $count) { $bytes = $bytes[0..($done - 1)] }
        }
        $stream.Close()
    } catch {}
    return , $bytes   # the comma keeps PowerShell from unrolling the bytes
}

# Reads one log line. Returns a finished request (at its "release" line), or $null.
function Read-RequestLine([string]$line, $reader) {

    if ($line -match '\| task (\d+) \| processing task') {
        $reader.Tasks[$Matches[1]] = @{}
        return $null
    }
    if ($line -notmatch '^(\d+)\.(\d+)\.(\d+)\.\d+ .*\| task (\d+) \|(.*)$') { return $null }
    $secondsSinceStart = [int]$Matches[1] * 60 + [int]$Matches[2] + [int]$Matches[3] / 1000
    $taskId = $Matches[4]   # keep it: the next -match replaces $Matches
    $task = $reader.Tasks[$taskId]
    $rest = $Matches[5]
    if (-not $task) { return $null }   # started before we began reading: skip it

    # The speed is llama-server's own number at the end of the line ("... tokens per second")
    if ($rest -match 'prompt eval time =\s*[\d.]+ ms /\s*(\d+) tokens.*?([\d.]+) tokens per second') {
        $task.readTokens = [int]$Matches[1]; $task.readPerSecond = [double]$Matches[2]
    } elseif ($rest -match '^\s*eval time =\s*[\d.]+ ms /\s*(\d+) tokens.*?([\d.]+) tokens per second') {
        $task.writtenTokens = [int]$Matches[1]; $task.writePerSecond = [double]$Matches[2]
    } elseif ($rest -match 'total time =\s*([\d.]+) ms') {
        $task.totalMs = [double]$Matches[1]
    } elseif ($rest -match 'stop processing: n_tokens = (\d+)') {
        $reader.Tasks.Remove($taskId) | Out-Null
        if ($null -eq $task.totalMs) { return $null }   # stopped before it answered
        return New-RequestRecord $task ([int]$Matches[1]) $secondsSinceStart
    }
    return $null
}

# One request as the dashboard shows it
function New-RequestRecord($task, [int]$contextTokens, [double]$secondsSinceStart) {
    $finishedAt = $Model.Process.StartTime.AddSeconds($secondsSinceStart)
    $read = [int]$task.readTokens
    $written = [int]$task.writtenTokens
    return [ordered]@{
        at              = $finishedAt.ToString('yyyy-MM-dd HH:mm:ss')
        model           = $Model.Name
        readTokens      = $read                                          # read now
        # Taken from the cache. The log has no exact number: the conversation in the
        # context at the end, less what was read and written. The last written token
        # is usually not in the context yet (+ 1), so it can be off by one token.
        cachedTokens    = [Math]::Max(0, $contextTokens - $read - $written + 1)
        writtenTokens   = $written
        readPerSecond   = [Math]::Round([double]$task.readPerSecond, 1)
        writePerSecond  = [Math]::Round([double]$task.writePerSecond, 1)
        seconds         = [Math]::Round($task.totalMs / 1000, 2)
        contextTokens   = $contextTokens                                 # the whole conversation after it
    }
}

# Adds requests to data\requests.json and keeps only the newest $KeepRequests
function Add-Requests($newRequests) {
    $all = @(Get-RequestHistory) + @($newRequests)
    if ($all.Count -gt $KeepRequests) { $all = $all[($all.Count - $KeepRequests)..($all.Count - 1)] }
    $json = ConvertTo-Json -InputObject @($all) -Depth 4   # -InputObject: a list stays a list
    [IO.File]::WriteAllText($RequestsFile, $json, (New-Object Text.UTF8Encoding $false))
}

# The saved requests, oldest first
function Get-RequestHistory {
    if (-not (Test-Path $RequestsFile)) { return @() }
    try {
        $parsed = [IO.File]::ReadAllText($RequestsFile) | ConvertFrom-Json   # assign first (PowerShell 5.1)
        return @($parsed)
    } catch { return @() }
}
