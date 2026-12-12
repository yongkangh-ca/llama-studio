# =====================================================================
#  Downloads the files of one model in the background   (started by ModelDownloads.ps1)
#
#  Uses curl, which comes with Windows. Each file is first saved as
#  "<name>.part" and renamed when it is complete. If a download stops
#  (paused, no internet, app closed), curl continues from where the
#  .part file ends next time, instead of starting again.
#
#  Progress is not reported from here: the control server simply looks at
#  how big the files are. This script only writes its state:
#  downloading -> done, or failed with a message.
# =====================================================================

param([string]$JobFile, [string]$UserAgent)

$ErrorActionPreference = 'Stop'
$StateFile = $JobFile -replace '\.json$', '.state.json'
$Utf8 = New-Object Text.UTF8Encoding($false)

function Set-State($state, $message) {
    [IO.File]::WriteAllText($StateFile, (@{ state = $state; message = $message } | ConvertTo-Json), $Utf8)
}

try {
    $job = [IO.File]::ReadAllText($JobFile) | ConvertFrom-Json
    New-Item -ItemType Directory -Force $job.folder | Out-Null

    foreach ($file in $job.files) {
        $part = "$($file.path).part"
        if ((Test-Path -LiteralPath $file.path) -and (Get-Item -LiteralPath $file.path).Length -eq $file.size) { continue }   # already here

        $partSize = if (Test-Path -LiteralPath $part) { (Get-Item -LiteralPath $part).Length } else { 0 }
        if ($partSize -lt $file.size) {
            $errors = $JobFile -replace '\.json$', '.curl.log'   # curl's error messages, kept next to the job
            $curl = Start-Process curl.exe -Wait -PassThru -WindowStyle Hidden -RedirectStandardError $errors -ArgumentList @(
                '--location',               # follow Hugging Face's redirect to its download servers
                '--fail',                   # treat "404 not found" and the like as errors
                '--silent', '--show-error',
                '--continue-at', '-',       # continue from the end of the .part file
                '--retry', '5', '--retry-delay', '5',
                '--user-agent', "`"$UserAgent`"",
                '--output', "`"$part`"",
                "`"$($file.url)`"")
            $problem = if (Test-Path $errors) { ([IO.File]::ReadAllText($errors)).Trim() } else { '' }
            Remove-Item $errors -ErrorAction SilentlyContinue
            if ($curl.ExitCode -ne 0) {
                if ($problem -match '401|403') { $problem = 'This model needs a Hugging Face login, which Llama Studio does not support yet.' }
                throw "Download failed (curl error $($curl.ExitCode)): $problem"
            }
        }

        if ((Get-Item -LiteralPath $part).Length -ne $file.size) { throw "The file $(Split-Path $file.path -Leaf) does not have the expected size. Try again." }
        Move-Item -LiteralPath $part -Destination $file.path -Force
    }
    Set-State 'done' ''
} catch {
    Set-State 'failed' $_.Exception.Message
    exit 1
}
