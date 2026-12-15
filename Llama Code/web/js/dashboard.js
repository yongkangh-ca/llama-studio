// =====================================================================
//  The Dashboard part of the page: what the model and the computer are doing.
//
//    - working or idle, and whether it reads the request or writes the answer
//    - the conversation size: how big the last request was, of the context length (a bar)
//    - graphics memory, the computer's memory, and llama-server's own memory
//    - the last answer: reading and writing speed, how much came from the cache
//    - the last 50 answers, newest first
//
//  Everything comes from one address, /api/dashboard (server/Routes.ps1),
//  asked every 2 seconds. The answers are read from llama-server's log by
//  server/RequestLog.ps1 and kept in data\requests.json, so they stay after
//  the model is ejected.
// =====================================================================

import { $ } from './util.js';
import { callControl } from './api.js';
import { formatBytes } from './format.js';
import { limit } from './config.js';

// The warning limits and how often to ask are in config\limits.json (limit(...)):
// warnFreeGB, dangerFreeGB, contextWarn, contextDanger, gpuWarn, dashboardEveryMs
const GB = 1024 ** 3;

let lastShownRequest = '';   // the newest answer in the table, to redraw it only when it changes

export async function setupDashboard() {
  await checkDashboard();
  setInterval(checkDashboard, limit('dashboardEveryMs'));
}

async function checkDashboard() {
  let info;
  try { info = await callControl('/api/dashboard'); } catch { return; }   // the model part says "offline"
  if (!info || info.error) return;
  showState(info);
  showContext(info.activity);
  showGpu(info.computer);
  showMemory(info.computer, info.modelMemory);
  const requests = info.requests || [];
  showLastAnswer(requests[requests.length - 1]);
  showHistory(requests);
}

// ---------- Working or idle ----------

function showState(info) {
  let text = 'No model loaded';
  let detail = '';
  let dot = '';
  if (info.running && !info.ready) { text = 'Loading'; dot = 'loading'; }
  if (info.ready) {
    const activity = info.activity || {};
    if (activity.working) {
      dot = 'working';
      text = activity.phase === 'writing' ? 'Writing the answer' : 'Reading the request';
      if (activity.phase === 'writing') detail = `${activity.written.toLocaleString()} tokens written so far`;
    } else {
      dot = 'ready';
      text = 'Idle';
      detail = 'Waiting for a request';
    }
  }
  $('dashStateDot').className = 'dot ' + dot;
  $('dashState').textContent = text;
  $('dashStateDetail').textContent = detail;
}

// ---------- The bars ----------

// Fills a bar: share 0..1, level '' | 'warn' | 'danger' (the color), and its text lines
function setMeter(id, share, level, valueText, noteText) {
  const fill = $(id + 'Fill');
  fill.style.width = `${Math.max(0, Math.min(1, share)) * 100}%`;
  fill.className = 'meter-fill' + (level ? ' ' + level : '');
  $(id + 'Value').textContent = valueText;
  const note = $(id + 'Note');
  note.textContent = noteText;
  note.className = 'meter-note' + (level ? ' ' + level : '');
}

function showContext(activity) {
  if (!activity || !activity.contextSize) {
    setMeter('dashContext', 0, '', '–', 'Shown while a model is loaded');
    return;
  }
  const share = activity.contextUsed / activity.contextSize;
  let level = '';
  // The size of the conversation sent last: a new task starts small again
  let note = activity.contextUsed
    ? `${Math.round(share * 100)}% of the context length. The last conversation sent; a new task starts small`
    : 'No request yet';
  if (share >= limit('contextDanger')) { level = 'danger'; note = `Full (${Math.round(share * 100)}%): the coding agent must shorten the conversation`; }
  else if (share >= limit('contextWarn')) { level = 'warn'; note = `Almost full (${Math.round(share * 100)}%)`; }
  setMeter('dashContext', share, level,
    `${activity.contextUsed.toLocaleString()} of ${activity.contextSize.toLocaleString()} tokens`, note);
}

function showGpu(computer) {
  if (!computer || !computer.gpuTotal) {
    setMeter('dashGpu', 0, '', '–', 'No NVIDIA graphics card found');
    return;
  }
  const share = computer.gpuUsed / computer.gpuTotal;
  const level = share >= limit('gpuWarn') ? 'warn' : '';
  const note = level ? 'Almost full: more of the model runs from slower memory' : computer.gpuName;
  setMeter('dashGpu', share, level, `${formatBytes(computer.gpuUsed)} of ${formatBytes(computer.gpuTotal)}`, note);
}

function showMemory(computer, modelMemory) {
  if (!computer || !computer.totalMemory) return;
  const used = computer.totalMemory - computer.freeMemory;
  const free = computer.freeMemory;
  let level = '';
  let note = `${formatBytes(free)} free`;
  if (free < limit('dangerFreeGB') * GB) { level = 'danger'; note = `Only ${formatBytes(free)} free: the computer may get very slow`; }
  else if (free < limit('warnFreeGB') * GB) { level = 'warn'; note = `Only ${formatBytes(free)} free`; }
  if (modelMemory) note += ` · llama-server uses ${formatBytes(modelMemory)}`;
  setMeter('dashMemory', used / computer.totalMemory, level,
    `${formatBytes(used)} of ${formatBytes(computer.totalMemory)} used`, note);
}

// ---------- The last answer ----------

// Of the conversation the model had to read, how much it took from its cache
function cacheShare(request) {
  const all = request.cachedTokens + request.readTokens;
  return all ? request.cachedTokens / all : 0;
}

function showLastAnswer(request) {
  const set = (id, value) => { $(id).textContent = value; };
  if (!request) {
    for (const id of ['dashWriteSpeed', 'dashReadSpeed', 'dashCache', 'dashSeconds']) set(id, '–');
    $('dashLastWhen').textContent = 'No answers yet';
    return;
  }
  set('dashWriteSpeed', request.writePerSecond.toFixed(1));
  set('dashReadSpeed', request.readTokens ? Math.round(request.readPerSecond).toLocaleString() : '–');
  set('dashCache', `${Math.round(cacheShare(request) * 100)}%`);
  set('dashSeconds', request.seconds.toFixed(1));
  $('dashLastWhen').textContent = `Last answer at ${request.at.slice(11)}: ` +
    `${request.readTokens.toLocaleString()} tokens read, ${request.cachedTokens.toLocaleString()} from the cache, ` +
    `${request.writtenTokens.toLocaleString()} written`;
}

// ---------- The last 50 answers ----------

function showHistory(requests) {
  const newest = requests.length ? requests[requests.length - 1].at + requests.length : '';
  if (newest === lastShownRequest) return;
  lastShownRequest = newest;

  const body = $('dashHistory');
  body.innerHTML = '';
  $('dashHistoryEmpty').hidden = requests.length > 0;
  $('dashHistoryTable').hidden = requests.length === 0;
  const now = new Date();
  const today = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
  for (const request of [...requests].reverse()) {
    const row = document.createElement('tr');
    row.title = `${request.at} · ${request.model}\n` +
      `Context after it: ${request.contextTokens.toLocaleString()} tokens`;
    const cells = [
      // Today: "21:40:12"; before: "12/13 21:40" (request.at is "2026-12-13 21:40:12")
      request.at.startsWith(today) ? request.at.slice(11) : request.at.slice(5, 16).replace('-', '/'),
      request.readTokens.toLocaleString(),
      `${request.cachedTokens.toLocaleString()} (${Math.round(cacheShare(request) * 100)}%)`,
      request.writtenTokens.toLocaleString(),
      request.readTokens ? Math.round(request.readPerSecond).toLocaleString() : '–',
      request.writePerSecond.toFixed(1),
      request.seconds.toFixed(1),
    ];
    for (const text of cells) {
      const cell = document.createElement('td');
      cell.textContent = text;
      row.append(cell);
    }
    body.append(row);
  }
}
