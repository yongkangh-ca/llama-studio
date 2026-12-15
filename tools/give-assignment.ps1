# =====================================================================
#  Gives an assignment to the local model through OpenCode in the WSL sandbox,
#  so the user can watch it: in OpenCode (a session with the assignment's
#  name), in the sandbox folder ~/projects/homework/<date>-<name>/
#  (task.md, answer.md, review.md) and in its Git history.
#  For AI helpers (the skill .claude\skills\local-model-helper). It never
#  loads, ejects or changes a model: the user loads one in Llama Code.
#
#  Run (from the Llama Studio folder):
#    powershell -NoProfile -ExecutionPolicy Bypass -File tools\give-assignment.ps1 -Check
#        is a model loaded? Prints its name and context length.
#    powershell -NoProfile -ExecutionPolicy Bypass -File tools\give-assignment.ps1 -Name add-function -TaskFile task.md
#        makes the folder, puts task.md in it, lets OpenCode do it, prints answer.md,
#        commits both. Prints the folder name for the review.
#    powershell -NoProfile -ExecutionPolicy Bypass -File tools\give-assignment.ps1 -Folder 2026-12-15-0230-add-function -ReviewFile review.md
#        puts your review into that folder and commits it.
#  More: -TimeoutMinutes 20.
#
#  Exit codes: 0 done, 2 no model loaded, 1 another error (also: no answer.md).
# =====================================================================

param(
    [switch]$Check,
    [string]$Name,
    [string]$TaskFile,
    [string]$Folder,
    [string]$ReviewFile,
    [int]$TimeoutMinutes = 20
)

$ErrorActionPreference = 'Stop'
$Utf8 = New-Object System.Text.UTF8Encoding $false   # no BOM
$StudioDir = Split-Path -Parent $PSScriptRoot
# Llama Code's model port, from its config (not written into this script)
$codeApp = [IO.File]::ReadAllText((Join-Path $StudioDir 'Llama Code\config\app.json')) | ConvertFrom-Json
$ModelUrl = "http://127.0.0.1:$($codeApp.modelPort)"
$Distro = 'agent-sandbox'
# The same folder, seen from Windows and from inside the sandbox. Tests use another
# folder (HOMEWORK_FOLDER), so test homework never mixes with the real homework.
$homeworkName = if ($env:HOMEWORK_FOLDER) { $env:HOMEWORK_FOLDER } else { 'homework' }
if ($homeworkName -notmatch '^[a-z0-9-]+$') { Write-Output 'HOMEWORK_FOLDER: small letters, digits and "-" only.'; exit 1 }
$HomeworkUnc = "\\wsl.localhost\$Distro\home\agent\projects\$homeworkName"
$HomeworkLinux = "~/projects/$homeworkName"

# Runs a bash command in the sandbox as the user "agent" and returns its output.
# Only names made of a-z, 0-9 and "-" go into the command, so no quoting can break it.
function Invoke-Sandbox([string]$command, [int]$timeoutMs = 60000) {
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = 'wsl.exe'
    $info.Arguments = "-d $Distro -- bash -l -c `"$command < /dev/null 2>&1`""
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $info.StandardOutputEncoding = $Utf8
    $info.EnvironmentVariables['WSL_UTF8'] = '1'
    $process = [System.Diagnostics.Process]::Start($info)
    $output = $process.StandardOutput.ReadToEndAsync()   # read while it runs: a full pipe would block it
    if (-not $process.WaitForExit($timeoutMs)) {
        $process.Kill()
        throw "Timed out after $([int]($timeoutMs / 60000)) minutes."
    }
    return $output.Result
}

function Save-Commit([string]$message) {
    $null = Invoke-Sandbox "cd $HomeworkLinux && git add -A && git commit -q -m '$message'"
}

# --- Is a model loaded? (/health answers 200 only when it is ready)
# Returns a line about the model, or $null.
function Get-LoadedModel {
    try {
        $props = Invoke-RestMethod "$ModelUrl/props" -TimeoutSec 5
        $null = Invoke-RestMethod "$ModelUrl/health" -TimeoutSec 5
        return "Model: $(Split-Path ([string]$props.model_path) -Leaf), context $($props.default_generation_settings.n_ctx) tokens"
    } catch { return $null }
}

# --- The review: put it next to the task and the answer
if ($ReviewFile) {
    if ($Folder -notmatch '^[a-z0-9-]+$') { Write-Output 'Give -Folder: the folder name the assignment printed.'; exit 1 }
    $target = Join-Path $HomeworkUnc $Folder
    if (-not (Test-Path $target)) { Write-Output "No such assignment: $Folder"; exit 1 }
    $review = [IO.File]::ReadAllText((Resolve-Path $ReviewFile).Path, $Utf8)
    [IO.File]::WriteAllText((Join-Path $target 'review.md'), $review, $Utf8)
    Save-Commit "$Folder`: review"
    Write-Output "Review saved: $target\review.md"
    exit 0
}

$modelLine = Get-LoadedModel
if (-not $modelLine) {
    Write-Output "NO MODEL: nothing answers on $ModelUrl. Ask the user to load a model in Llama Code."
    exit 2
}
Write-Output $modelLine
if ($Check) { exit 0 }

# --- A new assignment
if ($Name -notmatch '^[a-z0-9-]+$') { Write-Output 'Give -Name: small letters, digits and "-" only, e.g. add-function.'; exit 1 }
if (-not $TaskFile) { Write-Output 'Give -TaskFile: the assignment, a UTF-8 text file.'; exit 1 }
$task = [IO.File]::ReadAllText((Resolve-Path $TaskFile).Path, $Utf8)

# The folder; the first time, the homework folder becomes a Git repository, with a first
# commit at once: OpenCode names a project by its first commit, and remembers a folder it
# saw with no commit as another project (then its session list there stays empty).
$null = Invoke-Sandbox "mkdir -p $HomeworkLinux && cd $HomeworkLinux && (test -d .git || (git init -q && git config user.name agent && git config user.email agent@sandbox.local && git commit -q --allow-empty -m start))"
$Folder = (Get-Date -Format 'yyyy-MM-dd-HHmm') + "-$Name"
$target = Join-Path $HomeworkUnc $Folder
New-Item -ItemType Directory -Force $target | Out-Null
[IO.File]::WriteAllText((Join-Path $target 'task.md'), $task, $Utf8)
Save-Commit "$Folder`: task"
Write-Output "Folder: $Folder (in the sandbox: $HomeworkLinux/$Folder)"

# OpenCode does it, through its background service: the session is kept, with this title.
# Started in the homework folder itself, so the user sees every session when opening
# OpenCode there.
$message = "Do the assignment in $Folder/task.md. Write your answer into $Folder/answer.md. Do not change other files."
$started = Get-Date
try {
    $log = Invoke-Sandbox "cd $HomeworkLinux && opencode run --title '$Name' '$message'" ($TimeoutMinutes * 60000)
} catch {
    Write-Output "FAILED: $($_.Exception.Message)"
    exit 1
}
$seconds = [math]::Round(((Get-Date) - $started).TotalSeconds)
$answerPath = Join-Path $target 'answer.md'
if (-not (Test-Path $answerPath)) {
    Write-Output "NO ANSWER: OpenCode wrote no answer.md ($seconds s). Its last lines:"
    Write-Output (($log -split "`n") | Select-Object -Last 15)
    Save-Commit "$Folder`: no answer"
    exit 1
}
Save-Commit "$Folder`: answer"
Write-Output "--- answer.md ($seconds s)"
Write-Output ([IO.File]::ReadAllText($answerPath, $Utf8))
Write-Output '---'
Write-Output "Review it, then: tools\give-assignment.ps1 -Folder $Folder -ReviewFile review.md"
exit 0
