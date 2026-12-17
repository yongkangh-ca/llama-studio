# =====================================================================
#  Projects in Llama Chat's control server (no model, no window):
#  making a project, the list, saving uploaded files (safe names, never
#  replacing a file, the size limit), reading the files of a project and
#  nothing outside it, and deleting a project (its folder goes to the
#  Recycle Bin).
#
#  Uses two projects named "zz-test-..." in Llama Chat\Projects; anything
#  left of them is removed at the end. The deleted one is in the Recycle Bin.
#  Close Llama Chat first.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Chat\tests\projects.test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

$projectsDir = Join-Path $StudioDir 'Llama Chat\Projects'
$name = "zz-test-$PID"
$otherName = "zz-test-other-$PID"
$server = $null

# Base64 text of some UTF-8 text, as the page sends a file
function ConvertTo-Base64([string]$text) { return [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text)) }

try {
    $server = Start-TestServer 'Llama Chat'

    Write-Output '--- Making projects'
    $made = Invoke-AppApi $server '/api/projects/create' @{ name = $name }
    Test-Check 'a project is made' ($made.name -eq $name -and (Test-Path (Join-Path $projectsDir $name))) "$($made | ConvertTo-Json -Compress)"
    $again = Invoke-AppApi $server '/api/projects/create' @{ name = $name }
    Test-Check 'the same name twice is refused' ($again.error -like '*already exists*') "$($again.error)"
    $unsafe = Invoke-AppApi $server '/api/projects/create' @{ name = "$otherName/..\x?" }
    Test-Check 'an unsafe name is made safe' ($unsafe.name -eq "$otherName-..-x-") "$($unsafe.name)"
    $otherName = $unsafe.name
    $empty = Invoke-AppApi $server '/api/projects/create' @{ name = '  ' }
    Test-Check 'an empty name is refused' ($empty.error -like '*name*') "$($empty.error)"
    $list = Invoke-AppApi $server '/api/projects'
    $listed = @($list.projects | Where-Object { $_.name -eq $name })
    Test-Check 'the list has the project, with its folder and file count' ($listed.Count -eq 1 -and $listed[0].files -eq 0 -and $listed[0].folder -like '*\Projects\*')

    Write-Output '--- Saving files into a project'
    $saved = Invoke-AppApi $server '/api/projects/upload' @{ project = $name; name = 'notes.txt'; base64 = (ConvertTo-Base64 'first notes') }
    Test-Check 'a file is saved' ($saved.name -eq 'notes.txt') "$($saved | ConvertTo-Json -Compress)"
    $second = Invoke-AppApi $server '/api/projects/upload' @{ project = $name; name = 'notes.txt'; base64 = (ConvertTo-Base64 'second notes') }
    Test-Check 'the same name never replaces a file' ($second.name -eq 'notes (2).txt') "$($second.name)"
    $first = [IO.File]::ReadAllText((Join-Path $projectsDir "$name\notes.txt"))
    Test-Check 'the first file is unchanged' ($first -eq 'first notes')
    $tricky = Invoke-AppApi $server '/api/projects/upload' @{ project = $name; name = '..\..\escape.txt'; base64 = (ConvertTo-Base64 'x') }
    Test-Check 'a path in the name stays in the project' ($tricky.name -eq 'escape.txt' -and (Test-Path (Join-Path $projectsDir "$name\escape.txt"))) "$($tricky.name)"
    $noProject = Invoke-AppApi $server '/api/projects/upload' @{ project = '..'; name = 'x.txt'; base64 = (ConvertTo-Base64 'x') }
    Test-Check 'saving into no real project is refused' ($noProject.error -like 'Not a project name*') "$($noProject.error)"
    $big = [Convert]::ToBase64String((New-Object byte[] (31MB)))
    $tooBig = Invoke-AppApi $server '/api/projects/upload' @{ project = $name; name = 'big.bin'; base64 = $big }
    Test-Check 'a file over 30 MB is refused' ($tooBig.error -like 'Too big*') "$($tooBig.error)"
    New-Item -ItemType Directory (Join-Path $projectsDir "$name\week 1") | Out-Null
    [IO.File]::WriteAllText((Join-Path $projectsDir "$name\week 1\slides.txt"), 'week one')
    [IO.File]::WriteAllText((Join-Path $projectsDir "$otherName\secret.txt"), 'other project')

    Write-Output '--- Reading the files of a project'
    $root = Invoke-AppApi $server '/api/files/list' @{ project = $name; path = '' }
    $names = @($root.entries | ForEach-Object { $_.name })
    Test-Check 'no path lists the project folder' ($names -contains 'notes.txt' -and $names -contains 'week 1') ($names -join ', ')
    $inside = Invoke-AppApi $server '/api/files/list' @{ project = $name; path = 'week 1' }
    Test-Check 'a folder inside can be listed' (@($inside.entries).Count -eq 1 -and $inside.entries[0].name -eq 'slides.txt')
    $read = Invoke-AppApi $server '/api/files/read' @{ project = $name; path = 'week 1\slides.txt' }
    Test-Check 'a path inside the project can be read' ("$read" -eq 'week one') "$read"
    $full = Invoke-AppApi $server '/api/files/read' @{ project = $name; path = (Join-Path $projectsDir "$name\notes.txt") }
    Test-Check 'a full path inside the project can be read' ("$full" -eq 'first notes') "$full"
    foreach ($path in @(('..\' + $otherName + '\secret.txt'), (Join-Path $projectsDir "$otherName\secret.txt"), 'C:\Windows\win.ini', '..\..\config\app.json')) {
        $refused = Invoke-AppApi $server '/api/files/read' @{ project = $name; path = $path }
        Test-Check "refused: $path" ("$($refused.error)" -like 'Not allowed*') "$($refused.error)$refused"
    }
    $noChatProject = Invoke-AppApi $server '/api/files/list' @{ project = ''; path = '' }
    Test-Check 'a chat without a project reads nothing' ("$($noChatProject.error)" -like 'Not a project name*') "$($noChatProject.error)"
    $count = @((Invoke-AppApi $server '/api/projects').projects | Where-Object { $_.name -eq $name })[0].files
    Test-Check 'the file count includes folders inside' ($count -eq 4) "$count"

    Write-Output '--- Deleting a project'
    $deleted = Invoke-AppApi $server '/api/projects/delete' @{ name = $name }
    Test-Check 'delete answers ok' ($deleted.ok -eq $true) "$($deleted | ConvertTo-Json -Compress)"
    Test-Check 'its folder is gone (to the Recycle Bin)' (-not (Test-Path (Join-Path $projectsDir $name)))
    $gone = Invoke-AppApi $server '/api/files/list' @{ project = $name; path = '' }
    Test-Check 'its files can no longer be read' ("$($gone.error)" -like '*no project named*') "$($gone.error)"
    Test-Check 'the other project is still there' (Test-Path (Join-Path $projectsDir "$otherName\secret.txt"))
} finally {
    Stop-TestServer $server
    foreach ($leftOver in @($name, $otherName)) {
        $path = Join-Path $projectsDir $leftOver
        if ($leftOver -like 'zz-test-*' -and (Test-Path -LiteralPath $path)) { Remove-Item -LiteralPath $path -Recurse -Force }
    }
}

Complete-Test
