# =====================================================================
#  Makes (or remakes) an app's desktop shortcut, like the ones Llama Chat
#  and Llama Explore have: it starts shared\window\Window.ps1 for the app through
#  "conhost --headless", so no terminal window shows up (the .bat flashes one).
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tools\make-shortcut.ps1 -App Code
#  Changes: writes "<Desktop>\Llama <App>.lnk" (an old one is replaced).
# =====================================================================

param([Parameter(Mandatory)][ValidateSet('Chat', 'Explore', 'Code')][string]$App)

$ErrorActionPreference = 'Stop'
$StudioDir = Split-Path -Parent $PSScriptRoot
$appDir = Join-Path $StudioDir "Llama $App"
$appInfo = [IO.File]::ReadAllText((Join-Path $appDir 'config\app.json')) | ConvertFrom-Json

$desktop = [Environment]::GetFolderPath('Desktop')
$shortcutPath = Join-Path $desktop "$($appInfo.title).lnk"
$shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcutPath)
$shortcut.TargetPath = Join-Path $env:SystemRoot 'System32\conhost.exe'
$windowFile = Join-Path $StudioDir 'shared\window\Window.ps1'
$shortcut.Arguments = "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$windowFile`" -AppDir `"$appDir`""
$shortcut.WorkingDirectory = $appDir
$shortcut.IconLocation = (Join-Path $appDir $appInfo.icon) + ',0'
$shortcut.Description = $appInfo.title
$shortcut.Save()
Write-Output "Made $shortcutPath"
