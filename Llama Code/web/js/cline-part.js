// =====================================================================
//  The Cline part of the page: is Cline (the coding helper in VS Code) set
//  up for this app's model, the "Set up Cline" button, and Cline's tasks.
//
//  The control server reads Cline's files (server/Cline.ps1) and never sends
//  a key: only whether one is there. "Set up Cline" writes outside this app,
//  so the page first shows what will change and asks; the server copies
//  Cline's files to a backup folder before writing.
//  Asked every 5 seconds (Cline's tasks change while it works).
// =====================================================================

import { $ } from './util.js';
import { callControl } from './api.js';
import { timeAgo } from './format.js';
import { limit } from './config.js';

const LEVEL_WORDS = { ok: 'OK', warn: 'Check', bad: 'Wrong' };
// Cline's task states (sessions\<id>\<id>.json "status") in words. Seen with Cline 4.1.28:
// "pending" between steps, while Cline asks the user to approve a step; "idle" when it has
// answered and waits for the user's next message (also at the end of a task).
const STATUS_WORDS = {
  running: 'Working', pending: 'Waiting for your OK', idle: 'Waiting for you',
  completed: 'Done', failed: 'Stopped', cancelled: 'Cancelled', aborted: 'Cancelled',
};

let asking = false;   // the "are you sure" box is open: don't redraw under it

export async function setupClinePart() {
  $('clineSetupButton').onclick = askToSetUp;
  $('clineConfirmYes').onclick = setUp;
  $('clineConfirmNo').onclick = closeQuestion;
  await checkCline();
  setInterval(checkCline, limit('clineEveryMs'));   // config\limits.json
}

async function checkCline() {
  let info;
  try { info = await callControl('/api/cline'); } catch { return; }
  if (!info || info.error) return;
  showChecks(info.setup);
  showTasks(info.tasks || []);
}

// ---------- Set up for Llama Code? ----------

function showChecks(setup) {
  const list = $('clineChecks');
  list.innerHTML = '';
  for (const check of setup.checks || []) {
    const row = document.createElement('li');
    row.className = 'cline-check ' + check.level;
    const badge = document.createElement('span');
    badge.className = 'check-badge';
    badge.textContent = LEVEL_WORDS[check.level] || check.level;
    const text = document.createElement('span');
    text.textContent = check.text;
    row.append(badge, text);
    list.append(row);
  }
  const button = $('clineSetupButton');
  button.disabled = !setup.found || asking;
  // The button stands out only while something is wrong
  button.className = setup.ready ? 'ghost' : 'primary';
  $('clineSetupHint').textContent = setup.ready
    ? 'Cline is set up for Llama Code. Press the button again after you change the model or its context length.'
    : `Sets Cline to ${setup.address} and turns its telemetry off. Asks first, and copies Cline's files before writing.`;
}

async function askToSetUp() {
  $('clineResult').hidden = true;
  const plan = await callControl('/api/cline/plan').catch((error) => ({ error: error.message }));
  if (plan.error) { showResult(plan.error, true); return; }
  const list = $('clineChanges');
  list.innerHTML = '';
  for (const change of plan.changes) {
    const item = document.createElement('li');
    item.textContent = change;
    list.append(item);
  }
  $('clineFolder').textContent = plan.folder;
  asking = true;
  $('clineConfirm').hidden = false;
  $('clineSetupButton').disabled = true;
}

function closeQuestion() {
  asking = false;
  $('clineConfirm').hidden = true;
  $('clineSetupButton').disabled = false;
}

async function setUp() {
  $('clineConfirmYes').disabled = true;
  const result = await callControl('/api/cline/setup', { confirm: true }).catch((error) => ({ error: error.message }));
  $('clineConfirmYes').disabled = false;
  closeQuestion();
  if (result.error) { showResult(`Not set up: ${result.error}`, true); return; }
  showResult(`Done. The old files are kept in ${result.backup}. ` +
    'Now reload VS Code so Cline reads them: Ctrl+Shift+P, then "Developer: Reload Window".', false);
  checkCline();
}

function showResult(text, isError) {
  const box = $('clineResult');
  box.textContent = text;
  box.className = 'cline-result' + (isError ? ' error' : '');
  box.hidden = false;
}

// ---------- Cline's tasks ----------

function statusWords(status) {
  return STATUS_WORDS[status] || status || 'unknown';
}

function showTasks(tasks) {
  $('clineNoTasks').hidden = tasks.length > 0;
  $('clineCurrent').hidden = tasks.length === 0;
  $('clineTaskList').hidden = tasks.length < 2;
  if (tasks.length === 0) return;

  // The newest task, with its steps
  const task = tasks[0];
  $('clineTaskTitle').textContent = task.title || '(no title)';
  $('clineTaskTitle').title = task.folder ? `In ${task.folder}` : '';
  const status = $('clineTaskStatus');
  status.textContent = statusWords(task.status);
  status.className = 'task-status ' + (task.status || '');
  const steps = task.steps || { answers: 0, tools: [], files: [] };
  const last = steps.lastAt ? new Date(steps.lastAt).toISOString() : task.startedAt;
  $('clineTaskFacts').textContent = [
    `Started ${timeAgo(task.startedAt)}`,
    `last step ${timeAgo(last)}`,
    `${steps.answers} steps`,
    `${task.tokensIn.toLocaleString()} tokens sent, ${task.tokensOut.toLocaleString()} written, ${task.cacheReads.toLocaleString()} from the cache`,
    task.model,
  ].filter(Boolean).join(' · ');
  $('clineTaskTools').textContent = steps.tools.length
    ? 'Tools: ' + steps.tools.map((tool) => `${tool.name} ×${tool.count}`).join(', ')
    : 'No tools used yet';
  const files = $('clineTaskFiles');
  files.innerHTML = '';
  for (const path of steps.files) {
    const item = document.createElement('li');
    item.textContent = path;
    files.append(item);
  }
  $('clineTaskFilesLabel').textContent = steps.files.length ? 'Files changed:' : 'No files changed';

  // The ones before it
  const body = $('clineTasks');
  body.innerHTML = '';
  for (const older of tasks.slice(1)) {
    const row = document.createElement('tr');
    row.title = `${older.startedAt} · ${older.model}${older.folder ? ' · ' + older.folder : ''}`;
    const cells = [
      timeAgo(older.startedAt), older.title || '(no title)', statusWords(older.status),
      older.tokensIn.toLocaleString(), older.tokensOut.toLocaleString(),
    ];
    for (const text of cells) {
      const cell = document.createElement('td');
      cell.textContent = text;
      row.append(cell);
    }
    body.append(row);
  }
}
