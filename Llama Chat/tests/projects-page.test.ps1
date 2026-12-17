# =====================================================================
#  Projects in Llama Chat's real window (no model needed): the Files toggle
#  and the folders setting are gone, "+" makes a project and shows its
#  chats, a new chat starts in it, a file added to a message is attached and
#  saved in the project folder, the model's file tools read it, web tools
#  ask first in a project chat, the "Move to a project" window, and deleting
#  the project.
#
#  The chats used stay empty, so no chat file is written. The page's choices
#  (config\settings.json) are kept and put back. The test project is named
#  "zz-test-page-..."; its folder ends in the Recycle Bin.
#  Close Llama Chat (and any app window started with DevTools) first.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Chat\tests\projects-page.test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

$projectsDir = Join-Path $StudioDir 'Llama Chat\Projects'
$name = "zz-test-page-$PID"
$userSettings = Save-AppSettings 'Llama Chat'
$window = $null

# The tool names the model gets for the chat on screen, and whether web_search asks first
$readTools = @'
(async () => {
  const { availableTools } = await import('./js/tools/registry.js');
  const { state } = await import('./js/state.js');
  const tools = availableTools(state.currentChat);
  const web = tools.find((tool) => tool.definition.name === 'web_search');
  const asks = web ? String(web.run).includes('askPermission') : false;
  return tools.map((tool) => tool.definition.name).join(',') + '|asks=' + asks;
})()
'@

try {
    $window = Start-TestWindow 'Llama Chat'
    # The page's own windows (prompt, confirm, alert) would wait for a click: answer them here
    [void](Invoke-PageScript $window "(() => { window.prompt = () => $(ConvertTo-Json $name); window.confirm = () => true; window.alert = (text) => { window.lastAlert = text; }; return true; })()")

    Write-Output '--- The old file settings are gone'
    $old = Invoke-PageScript $window "(() => String(!!document.getElementById('filesToggle')) + String(!!document.getElementById('readableFolders')))()"
    Test-Check 'no Files toggle, no folders setting' ($old -eq 'falsefalse') $old

    Write-Output '--- Making a project'
    [void](Invoke-PageScript $window "(() => { document.getElementById('newProjectButton').click(); return true; })()")
    $label = Wait-PageValue $window "(() => document.getElementById('chatListLabel').textContent)()" { param($v) $v -like 'Chats in*' } 10
    Test-Check 'the new project is selected' ($label -eq "Chats in $name") $label
    Test-Check 'its folder is made' (Test-Path (Join-Path $projectsDir $name))
    $shown = Invoke-PageScript $window "(() => [...document.querySelectorAll('#projectList .project-item.active .name')].map((e) => e.textContent).join(','))()"
    Test-Check 'it is in the project list' ($shown -eq $name) $shown
    $chatProject = Invoke-PageScript $window "(async () => { const { state } = await import('./js/state.js'); return state.currentChat.project || ''; })()"
    Test-Check 'the chat on screen is in the project' ($chatProject -eq $name) $chatProject

    Write-Output '--- Tools in a project chat'
    $tools = Invoke-PageScript $window $readTools
    Test-Check 'the model gets the file tools' ($tools -like '*list_folder,read_file*') $tools
    Test-Check 'web tools ask first' ($tools -like '*asks=true') $tools

    Write-Output '--- Adding a file to a message'
    [void](Invoke-PageScript $window @'
(() => {
  const files = new DataTransfer();
  files.items.add(new File(['Photosynthesis turns light into sugar.'], 'biology notes.txt', { type: 'text/plain' }));
  document.dispatchEvent(new DragEvent('drop', { dataTransfer: files, bubbles: true }));
  return true;
})()
'@)
    $saved = Join-Path $projectsDir "$name\biology notes.txt"
    for ($i = 0; $i -lt 20 -and -not (Test-Path $saved); $i++) { Start-Sleep -Milliseconds 500 }
    Test-Check 'the file is saved in the project folder' ((Test-Path $saved) -and ([IO.File]::ReadAllText($saved) -like 'Photosynthesis*'))
    $attached = Invoke-PageScript $window "(async () => { const { state } = await import('./js/state.js'); return state.pendingFiles.map((f) => f.name + ':' + (f.text || '').length).join(','); })()"
    Test-Check 'it is also attached to the message' ($attached -like 'biology notes.txt:*' -and $attached -notlike '*:0') $attached
    $count = Wait-PageValue $window "(() => document.querySelector('#projectList .project-item.active .project-count').textContent)()" { param($v) $v -eq '1' } 10
    Test-Check 'the project shows 1 file' ($count -eq '1') $count
    $read = Invoke-PageScript $window @'
(async () => {
  const { availableTools, runTool } = await import('./js/tools/registry.js');
  const { state } = await import('./js/state.js');
  const tools = availableTools(state.currentChat);
  return (await runTool(tools, 'list_folder', {})) + '\n---\n' + (await runTool(tools, 'read_file', { path: 'biology notes.txt' }));
})()
'@
    Test-Check 'the model can list the project folder' ($read -like '*biology notes.txt*') $read
    Test-Check 'the model can read the file' ($read -like '*Photosynthesis turns light into sugar.*') $read
    [void](Invoke-PageScript $window "(async () => { const { state } = await import('./js/state.js'); const { showPendingFiles } = await import('./js/attachments.js'); state.pendingFiles = []; showPendingFiles(); return true; })()")

    Write-Output '--- Outside the project'
    [void](Invoke-PageScript $window "(() => { document.querySelector('#projectList .project-item.active').click(); return true; })()")
    $label = Wait-PageValue $window "(() => document.getElementById('chatListLabel').textContent)()" { param($v) $v -eq 'Chats' } 10
    Test-Check 'clicking the project again shows all chats' ($label -eq 'Chats') $label
    [void](Invoke-PageScript $window "(async () => { const { state } = await import('./js/state.js'); state.savedChatForTest = state.currentChat; state.currentChat = { id: 1, title: 'test', msgs: [] }; return true; })()")
    $tools = Invoke-PageScript $window $readTools
    Test-Check 'a chat without a project gets no file tools' ($tools -notlike '*read_file*' -and $tools -like '*asks=false') $tools

    Write-Output '--- The "Move to a project" window'
    $moved = Invoke-PageScript $window @"
(async () => {
  const { state } = await import('./js/state.js');
  const { moveChat } = await import('./js/projects.js');
  const chat = state.currentChat;
  moveChat(chat);
  const choices = [...document.getElementById('moveProject').options].map((o) => o.value || '(none)').join(',');
  document.getElementById('moveProject').value = $(ConvertTo-Json $name);
  document.getElementById('moveDialog').close('move');
  await new Promise((resolve) => setTimeout(resolve, 100));
  const inProject = chat.project;
  moveChat(chat);
  document.getElementById('moveProject').value = '';
  document.getElementById('moveDialog').close('move');
  await new Promise((resolve) => setTimeout(resolve, 100));
  const afterRemove = 'project' in chat ? chat.project : '(none)';
  state.currentChat = state.savedChatForTest;
  return choices + '|' + inProject + '|' + afterRemove;
})()
"@
    $parts = $moved -split '\|'
    Test-Check 'the window lists "No project" and the projects' ($parts[0] -like "(none),*$name*") $moved
    Test-Check 'a chat can be moved into a project' ($parts[1] -eq $name) $moved
    Test-Check 'and taken out again' ($parts[2] -eq '(none)') $moved

    Write-Output '--- Deleting the project'
    [void](Invoke-PageScript $window "(() => { const item = [...document.querySelectorAll('#projectList .project-item')].find((e) => e.querySelector('.name').textContent === $(ConvertTo-Json $name)); item.querySelector('[data-action=delete]').click(); return true; })()")
    for ($i = 0; $i -lt 20 -and (Test-Path (Join-Path $projectsDir $name)); $i++) { Start-Sleep -Milliseconds 500 }
    Test-Check 'its folder is gone (to the Recycle Bin)' (-not (Test-Path (Join-Path $projectsDir $name)))
    $left = Wait-PageValue $window "(() => [...document.querySelectorAll('#projectList .name')].map((e) => e.textContent).join(','))()" { param($v) $v -notlike "*$name*" } 10
    Test-Check 'it is gone from the list' ($left -notlike "*$name*") $left
    $alert = Invoke-PageScript $window "(() => window.lastAlert || '')()"
    Test-Check 'no error was shown' ($alert -eq '') $alert
} finally {
    Stop-TestWindow $window
    Restore-AppSettings $userSettings
    $path = Join-Path $projectsDir $name
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
}

Complete-Test
