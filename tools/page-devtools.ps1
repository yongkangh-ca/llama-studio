# =====================================================================
#  Looks into an app's page while its window is open: runs JavaScript in
#  the page, or saves a screenshot. Uses the DevTools protocol of WebView2.
#
#  The app must be started with DevTools on port 9334 (only the first app
#  started gets the port; each app has its own WebView2 data):
#    $env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS = '--remote-debugging-port=9334'
#    cmd /c "Llama Code\Llama Code.bat"
#
#  Run:  ... tools\page-devtools.ps1 -App Code -Run "(() => document.title)()"
#        ... tools\page-devtools.ps1 -App Code -RunFile C:\temp\check.js
#        ... tools\page-devtools.ps1 -App Code -Screenshot C:\temp\code.png
#  Wrap JavaScript in a function as above: a top-level "const" stays declared,
#  and running the same code twice then fails. "JS ERROR: ..." means it threw.
# =====================================================================

param(
    [Parameter(Mandatory)][ValidateSet('Chat', 'Explore', 'Code')][string]$App,
    [string]$Run = '',          # JavaScript to run; its value is printed (promises are awaited)
    [string]$RunFile = '',      # or: a file with the JavaScript (no trouble with quotes on the command line)
    [string]$Screenshot = '',   # or: a .png file to save the page into
    [int]$TimeoutSeconds = 120,
    [int]$DevToolsPort = 9334
)

$ErrorActionPreference = 'Stop'
if ($RunFile) { $Run = [IO.File]::ReadAllText($RunFile) }
$StudioDir = Split-Path -Parent $PSScriptRoot
$appInfo = [IO.File]::ReadAllText((Join-Path $StudioDir "Llama $App\config\app.json")) | ConvertFrom-Json

# Find the app's page among the pages DevTools knows
try { $pages = Invoke-RestMethod "http://127.0.0.1:$DevToolsPort/json" }
catch { throw "Nothing answers on DevTools port $DevToolsPort. Start the app as the header of this file says." }
$page = @($pages) | ForEach-Object { $_ } |
    Where-Object { $_.type -eq 'page' -and $_.url -like "*127.0.0.1:$($appInfo.port)*" } | Select-Object -First 1
if (-not $page) { throw "Llama $App's page is not in this DevTools (another app may have the port)." }

# One DevTools command over a WebSocket, and its answer
function Invoke-DevTools($method, $params) {
    $socket = New-Object Net.WebSockets.ClientWebSocket
    $socket.ConnectAsync([Uri]$page.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()
    $message = @{ id = 1; method = $method; params = $params } | ConvertTo-Json -Depth 5 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($message)
    $socket.SendAsync([ArraySegment[byte]]$bytes, 'Text', $true, [Threading.CancellationToken]::None).Wait()

    # The answer can be big (a screenshot): read until its last piece
    $buffer = New-Object byte[] 262144
    $answer = New-Object IO.MemoryStream
    $cancel = New-Object Threading.CancellationTokenSource([TimeSpan]::FromSeconds($TimeoutSeconds))
    do {
        $piece = $socket.ReceiveAsync([ArraySegment[byte]]$buffer, $cancel.Token).GetAwaiter().GetResult()
        $answer.Write($buffer, 0, $piece.Count)
    } until ($piece.EndOfMessage)
    $socket.Dispose()
    return ([Text.Encoding]::UTF8.GetString($answer.ToArray()) | ConvertFrom-Json).result
}

if ($Screenshot) {
    $result = Invoke-DevTools 'Page.captureScreenshot' @{ format = 'png' }
    [IO.File]::WriteAllBytes($Screenshot, [Convert]::FromBase64String($result.data))
    Write-Output "Saved $Screenshot"
} elseif ($Run) {
    $result = Invoke-DevTools 'Runtime.evaluate' @{ expression = $Run; returnByValue = $true; awaitPromise = $true }
    if ($result.exceptionDetails) { Write-Output ('JS ERROR: ' + $result.exceptionDetails.exception.description) }
    else { Write-Output $result.result.value }
} else {
    throw 'Give -Run "<JavaScript>" or -Screenshot <file.png>.'
}
