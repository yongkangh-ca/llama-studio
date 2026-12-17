# =====================================================================
#  The offline library in Llama Chat's real window (no model needed):
#  the Library toggle, the library folder in Settings and its status line,
#  which tools are offered, the library tools run from the page, and the
#  "Allow this?" window before a web search while the library is on.
#
#  The page saves its choices in config\settings.json: the test keeps the
#  user's file and puts it back at the end. Needs books in the folder.
#  Close Llama Chat (and any app window started with DevTools) first.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Chat\tests\library-page.test.ps1"
# =====================================================================

param([string]$LibraryFolder = 'E:\Offline Library')

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

if (-not (Test-Path (Join-Path $LibraryFolder 'zim\*.zim'))) {
    Write-Output "SKIP  no books in $LibraryFolder"
    exit 0
}

$userSettings = Save-AppSettings 'Llama Chat'
$window = $null

# The tool names the page offers now, and the description of web_search
$readTools = @'
(async () => {
  const registry = await import('./js/tools/registry.js');
  const tools = registry.availableTools();
  const web = tools.find((tool) => tool.definition.name === 'web_search');
  return tools.map((tool) => tool.definition.name).join(',') + '|' + (web ? web.definition.description : '');
})()
'@
$readStatus = "(() => document.getElementById('libraryStatus').textContent)()"

# Runs one of the offered tools in the page, as the chat would
function Invoke-PageTool([string]$name, $toolArgs) {
    $argsInJs = ConvertTo-Json $toolArgs -Compress
    return Invoke-PageScript $window @"
(async () => {
  const registry = await import('./js/tools/registry.js');
  return registry.runTool(registry.availableTools(), '$name', $argsInJs);
})()
"@
}

try {
    Remove-Item $userSettings.file -ErrorAction SilentlyContinue   # start as on a new computer
    $window = Start-TestWindow 'Llama Chat'

    Write-Output '--- At first: no library folder'
    Test-Check 'the Library toggle is there and on' ((Invoke-PageScript $window "(() => document.getElementById('libraryToggle').checked)()") -eq 'True')
    $tools = Invoke-PageScript $window $readTools
    Test-Check 'no library tools without a folder' ($tools -notlike '*search_library*') $tools
    Test-Check 'web tools do not mention the library' ($tools -notlike '*Try search_library*')
    $opened = Invoke-PageScript $window "(() => { document.getElementById('settingsButton').click(); return document.getElementById('settingsDialog').open; })()"
    Test-Check 'Settings opens' ($opened -eq 'True')

    Write-Output '--- Setting the library folder'
    $folderInJs = ConvertTo-Json $LibraryFolder
    [void](Invoke-PageScript $window "(() => { const field = document.getElementById('libraryFolder'); field.value = $folderInJs; field.dispatchEvent(new Event('change')); return true; })()")
    $status = Wait-PageValue $window $readStatus { param($v) $v -like '*books ready*' } 20
    Test-Check 'the status line counts the books' ($status -match '^\d+ books ready\.$') $status
    $saved = (Get-Content $userSettings.file -Raw | ConvertFrom-Json).page.libraryFolder
    Test-Check 'the folder is saved in settings.json' ($saved -eq $LibraryFolder) "$saved"

    Write-Output '--- With the library on'
    $tools = Invoke-PageScript $window $readTools
    Test-Check 'library tools are offered' ($tools -like '*search_library,read_library_page*') $tools
    Test-Check 'web_search says to try the library first' ($tools -like '*Try search_library first*')

    $found = Invoke-PageTool 'search_library' @{ query = 'babel'; collection = 'programming' }
    Test-Check 'search_library runs from the page' ($found -like 'Results from the offline library*') $found.Substring(0, [Math]::Min(200, $found.Length))
    $link = [regex]::Match($found, '/content/\S+').Value
    $page = Invoke-PageTool 'read_library_page' @{ link = $link }
    Test-Check 'read_library_page reads the first result' ($page -like 'Title:*' -and $page.Length -gt 200) $link

    Write-Output '--- A web search asks first'
    [void](Invoke-PageScript $window @'
(async () => {
  const registry = await import('./js/tools/registry.js');
  window.webSearchAnswer = registry.runTool(registry.availableTools(), 'web_search', { query: 'library test' });
  return true;
})()
'@)
    $asking = Wait-PageValue $window "(() => document.getElementById('permissionDialog').open + '|' + document.getElementById('permissionHint').textContent)()" { param($v) $v -like 'true|*' } 10
    Test-Check 'the "Allow this?" window opens' ($asking -like 'true|*') $asking
    Test-Check 'its hint names the offline library' ($asking -like '*offline library is on*') $asking
    $blocked = Invoke-PageScript $window "(async () => { document.getElementById('permissionDialog').close('block'); return await window.webSearchAnswer; })()"
    Test-Check 'Block stops the search' ($blocked -like 'The user did not allow this*') $blocked

    Write-Output '--- Library toggle off'
    [void](Invoke-PageScript $window "(() => { const box = document.getElementById('libraryToggle'); box.checked = false; box.dispatchEvent(new Event('change')); return true; })()")
    $tools = Invoke-PageScript $window $readTools
    Test-Check 'no library tools when off' ($tools -notlike '*search_library*') $tools
} finally {
    Stop-TestWindow $window
    Restore-AppSettings $userSettings
}

Complete-Test
