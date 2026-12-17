# =====================================================================
#  Projects in Llama Chat's real window (no model needed): the Files toggle
#  and the folders setting are gone; "+" makes a project and starts a chat in
#  it, shown under the project as a tree; a file added to a message is
#  attached and saved in the project folder; the model's file tools read it;
#  web tools ask first in a project chat; "New chat" outside a project; the
#  "Move to a project" window; folding a project; "View all"; deleting.
#
#  The chats used stay empty (or exist only in the page), so no chat file is
#  written. The page's choices (config\settings.json) are kept and put back.
#  The test project is named "zz-test-page-..."; its folder ends in the Recycle Bin.
#  Close Llama Chat (and any app window started with DevTools) first.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Chat\tests\projects-page.test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

$projectsDir = Join-Path $StudioDir 'Llama Chat\Projects'
$name = "zz-test-page-$PID"
$nameInJs = ConvertTo-Json $name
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
# The test project's group on the left: "<chats shown>|<notes>" or "missing"
$readGroup = @"
(() => {
  const group = [...document.querySelectorAll('#projectList .project-group')]
    .find((g) => g.querySelector('.project-heading .name').textContent === $nameInJs);
  if (!group) return 'missing';
  const chats = group.querySelectorAll('.project-chats .chat-item');
  const notes = [...group.querySelectorAll('.project-note')].map((n) => n.textContent).join(',');
  return chats.length + '|' + notes;
})()
"@
$clickHeading = "(() => { [...document.querySelectorAll('#projectList .project-heading')].find((h) => h.querySelector('.name').textContent === $nameInJs).click(); return true; })()"
$readChatProject = "(async () => { const { state } = await import('./js/state.js'); return state.currentChat.project || '(none)'; })()"

try {
    $window = Start-TestWindow 'Llama Chat'
    # The page's own windows (prompt, confirm, alert) would wait for a click: answer them here
    [void](Invoke-PageScript $window "(() => { window.prompt = () => $nameInJs; window.confirm = () => true; window.alert = (text) => { window.lastAlert = text; }; return true; })()")

    Write-Output '--- The old file settings are gone'
    $old = Invoke-PageScript $window "(() => String(!!document.getElementById('filesToggle')) + String(!!document.getElementById('readableFolders')))()"
    Test-Check 'no Files toggle, no folders setting' ($old -eq 'falsefalse') $old

    Write-Output '--- Making a project'
    [void](Invoke-PageScript $window "(() => { document.getElementById('newProjectButton').click(); return true; })()")
    $group = Wait-PageValue $window $readGroup { param($v) $v -ne 'missing' } 10
    Test-Check 'the project is on the left with its new chat under it' ($group -eq '1|') $group
    Test-Check 'its folder is made' (Test-Path (Join-Path $projectsDir $name))
    Test-Check 'the chat on screen is in the project' ((Invoke-PageScript $window $readChatProject) -eq $name)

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

    Write-Output '--- New chat outside a project'
    [void](Invoke-PageScript $window "(() => { document.getElementById('newChatButton').click(); return true; })()")
    Test-Check '"New chat" starts a chat in no project' ((Invoke-PageScript $window $readChatProject) -eq '(none)')
    $group = Invoke-PageScript $window $readGroup
    Test-Check 'the project now says it has no chats' ($group -eq '0|No chats yet') $group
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
  document.getElementById('moveProject').value = $nameInJs;
  document.getElementById('moveDialog').close('move');
  await new Promise((resolve) => setTimeout(resolve, 100));
  return choices + '|' + (chat.project || '(none)');
})()
"@
    $parts = $moved -split '\|'
    Test-Check 'the window lists "No project" and the projects' ($parts[0] -like "(none),*$name*") $moved
    Test-Check 'a chat can be moved into a project' ($parts[1] -eq $name) $moved
    Test-Check 'it is then shown under the project' ((Invoke-PageScript $window $readGroup) -eq '1|')
    $out = Invoke-PageScript $window @'
(async () => {
  const { state } = await import('./js/state.js');
  const { moveChat } = await import('./js/projects.js');
  moveChat(state.currentChat);
  document.getElementById('moveProject').value = '';
  document.getElementById('moveDialog').close('move');
  await new Promise((resolve) => setTimeout(resolve, 100));
  return 'project' in state.currentChat ? state.currentChat.project : '(none)';
})()
'@
    Test-Check 'and taken out again' ($out -eq '(none)') $out

    Write-Output '--- Folding a project, and "View all"'
    [void](Invoke-PageScript $window $clickHeading)
    Test-Check 'clicking the heading folds the chats away' ((Invoke-PageScript $window $readGroup) -eq '0|')
    [void](Invoke-PageScript $window $clickHeading)
    Test-Check 'clicking again shows them' ((Invoke-PageScript $window $readGroup) -eq '0|No chats yet')
    # 12 chats that exist only in the page (never saved), to see "View all"
    [void](Invoke-PageScript $window "(async () => { const { state } = await import('./js/state.js'); const { showChatList } = await import('./js/chat-list.js'); for (let i = 0; i < 12; i++) state.chats.push({ id: i + 1, title: 'Lecture ' + i, project: $nameInJs, msgs: [] }); showChatList(); return true; })()")
    Test-Check '10 chats and "View all" at first' ((Invoke-PageScript $window $readGroup) -eq '10|View all')
    [void](Invoke-PageScript $window "(() => { document.querySelector('.project-note.view-all').click(); return true; })()")
    Test-Check '"View all" shows all 12' ((Invoke-PageScript $window $readGroup) -eq '12|Show less')
    [void](Invoke-PageScript $window "(async () => { const { state } = await import('./js/state.js'); const { showChatList } = await import('./js/chat-list.js'); state.chats = state.chats.filter((c) => c.id > 12); showChatList(); return true; })()")

    Write-Output '--- Deleting the project'
    [void](Invoke-PageScript $window "(() => { const heading = [...document.querySelectorAll('#projectList .project-heading')].find((h) => h.querySelector('.name').textContent === $nameInJs); heading.querySelector('[data-action=delete]').click(); return true; })()")
    for ($i = 0; $i -lt 20 -and (Test-Path (Join-Path $projectsDir $name)); $i++) { Start-Sleep -Milliseconds 500 }
    Test-Check 'its folder is gone (to the Recycle Bin)' (-not (Test-Path (Join-Path $projectsDir $name)))
    $left = Wait-PageValue $window $readGroup { param($v) $v -eq 'missing' } 10
    Test-Check 'it is gone from the left' ($left -eq 'missing') $left
    $alert = Invoke-PageScript $window "(() => window.lastAlert || '')()"
    Test-Check 'no error was shown' ($alert -eq '') $alert
} finally {
    Stop-TestWindow $window
    Restore-AppSettings $userSettings
    $path = Join-Path $projectsDir $name
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
}

Complete-Test
