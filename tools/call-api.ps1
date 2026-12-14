# =====================================================================
#  Calls an app's control server from the command line, as its page does:
#  POST, the X-Llama-Studio header, the body as UTF-8 JSON. Prints the answer.
#  The app must be running (its window open, or a test server).
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tools\call-api.ps1 -App Chat -Path /api/status
#        ... -App Code -Path /api/load -Json '{"model":"C:\\...gguf","ctx":8192}'
#  Careful: some addresses change things (load, unload, delete, save). Read the
#  app's server\Routes.ps1 first. Never delete the user's models or chats.
# =====================================================================

param(
    [Parameter(Mandatory)][ValidateSet('Chat', 'Explore', 'Code')][string]$App,
    [Parameter(Mandatory)][string]$Path,
    [string]$Json = ''
)

$ErrorActionPreference = 'Stop'
$StudioDir = Split-Path -Parent $PSScriptRoot
$appInfo = [IO.File]::ReadAllText((Join-Path $StudioDir "Llama $App\config\app.json")) | ConvertFrom-Json
$url = "http://127.0.0.1:$($appInfo.port)$Path"
$body = [Text.Encoding]::UTF8.GetBytes($Json)   # Windows PowerShell 5.1 would not send Chinese right

try {
    $answer = Invoke-WebRequest -Uri $url -Method Post -Headers @{ 'X-Llama-Studio' = '1' } `
        -Body $body -ContentType 'application/json; charset=utf-8' -UseBasicParsing
    $text = [Text.Encoding]::UTF8.GetString($answer.RawContentStream.ToArray())
} catch {
    $response = $_.Exception.Response
    if (-not $response) { throw "Llama $App does not answer on port $($appInfo.port). Is it open?" }
    $text = "HTTP $([int]$response.StatusCode): " + (New-Object IO.StreamReader($response.GetResponseStream())).ReadToEnd()
}
Write-Output $text
