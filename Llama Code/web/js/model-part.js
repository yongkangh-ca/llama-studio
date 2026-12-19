// =====================================================================
//  The Model part of the page: pick a model, its context length, GPU layers,
//  flash attention and speed-up file; Load / Eject / Cancel; what the model
//  is doing; and, before loading, how its size compares with free memory.
//
//  The control server does the work (server/model_runner.py, a copy shared
//  with Llama Chat). It refuses to load while another app has a model: this
//  computer runs one model at a time. The state is asked every 2 seconds.
// =====================================================================

import { $ } from './util.js';
import { callControl } from './api.js';
import { formatBytes } from './format.js';
import { getSetting, setSetting } from './settings.js';
import { limit } from './config.js';

// How often to ask, the default context length and the memory warnings are in
// config/limits.json (limit(...)): statusEveryMs, computerEveryMs (nvidia-smi is slow),
// defaultContext (coding agents send a lot each time), warnFreeGB, dangerFreeGB
const GB = 1024 ** 3;

let models = [];        // from /api/models: { path, name, size, bytes, onDrive }
let helperFiles = [];   // the files in the helper folders (speed-up files among them)
let status = {};        // the last /api/status
let computer = null;    // the last /api/computer
let loadStartedAt = 0;  // when Load was pressed, to show the seconds while loading
let onStatusChange = () => {};

// ---------- Start ----------

export async function setupModelPart(whenStatusChanges) {
  onStatusChange = whenStatusChanges;
  restoreChoices();
  $('modelSelect').onchange = () => { setSetting('model', $('modelSelect').value); showSpeedupChoices(); showModelPart(); };
  $('speedupSelect').onchange = saveSpeedupChoice;
  $('contextSize').onchange = () => setSetting('contextSize', $('contextSize').value);
  $('gpuLayers').onchange = () => setSetting('gpuLayers', $('gpuLayers').value.trim());
  $('flashAttention').onchange = () => setSetting('flashAttention', $('flashAttention').checked);
  $('loadButton').onclick = loadOrEject;
  $('refreshModelsButton').onclick = loadModelList;
  // A model downloaded in Llama Explore shows up when you come back to this window
  window.addEventListener('focus', loadModelList);

  await loadModelList();
  await checkComputer();
  await checkStatus();
  setInterval(checkStatus, limit('statusEveryMs'));
  setInterval(checkComputer, limit('computerEveryMs'));
}

function restoreChoices() {
  $('contextSize').value = getSetting('contextSize') || String(limit('defaultContext'));
  $('gpuLayers').value = getSetting('gpuLayers') || '';
  const flash = getSetting('flashAttention');
  $('flashAttention').checked = flash === undefined ? true : Boolean(flash);
}

// ---------- The model list ----------

async function loadModelList() {
  const result = await callControl('/api/models');
  models = result.models || [];
  helperFiles = result.helpers || [];

  const select = $('modelSelect');
  const keep = select.value || getSetting('model') || '';
  select.innerHTML = '';
  addOption(select, '', models.length ? 'Pick a model…' : 'No models yet: download one in Llama Explore');
  for (const model of models) {
    addOption(select, model.path, `${shortModelName(model.name)} · ${model.size} GB`, model.path);
  }
  // The model picked before, if it is still there. Never a model picked for you.
  select.value = models.some((m) => m.path === keep) ? keep : '';
  showSpeedupChoices();
  showModelPart();
}

function addOption(select, value, label, title = '') {
  const option = document.createElement('option');
  option.value = value;
  option.textContent = label;
  option.title = title;
  select.appendChild(option);
}

// "unsloth/Qwen4-35B-A3B-GGUF/Qwen4-35B-A3B-UD-Q4_K_S-00001-of-00002.gguf" -> "Qwen4-35B-A3B-UD-Q4_K_S"
// (also for a file name alone, as /api/status gives it)
export function shortModelName(pathInModelsFolder) {
  return pathInModelsFolder.split('/').pop().replace(/\.gguf$/i, '').replace(/-00001-of-\d{5}$/, '');
}

function selectedModel() {
  return models.find((m) => m.path === $('modelSelect').value) || null;
}

// ---------- Speed-up file (speculative decoding) ----------

// The speed-up files for the picked model: models/<author>/<model> has its helper
// files in models/<author>/helper/<model>
function speedupFilesForSelectedModel() {
  const model = selectedModel();
  const parts = model ? model.name.split('/') : [];
  if (parts.length < 3) return [];
  const [author, folder] = parts.map((part) => part.toLowerCase());
  return helperFiles.filter((h) => h.kind === 'speedup' && h.author.toLowerCase() === author && h.model.toLowerCase() === folder);
}

// The speed-up file chosen for the picked model ('' = none, or no longer there).
// Saved per model: "speedups": { "<model path>": "<helper path>" }
function chosenSpeedupFile() {
  const model = selectedModel();
  const chosen = model ? (getSetting('speedups') || {})[model.path] : '';
  return speedupFilesForSelectedModel().some((f) => f.path === chosen) ? chosen : '';
}

function showSpeedupChoices() {
  const select = $('speedupSelect');
  const files = speedupFilesForSelectedModel();
  select.hidden = files.length === 0;
  select.innerHTML = '';
  addOption(select, '', 'No speed-up', 'Load the model alone');
  for (const file of files) {
    const name = file.name.split('/').pop().replace(/\.gguf$/i, '');
    addOption(select, file.path, `Speed-up: ${name}`,
      `${formatBytes(file.bytes)}: guesses the next words, the model checks them. Same answers, often faster for code.`);
  }
  select.value = chosenSpeedupFile();
}

function saveSpeedupChoice() {
  const model = selectedModel();
  if (!model) return;
  const speedups = { ...(getSetting('speedups') || {}) };
  if ($('speedupSelect').value) speedups[model.path] = $('speedupSelect').value;
  else delete speedups[model.path];
  setSetting('speedups', speedups);
}

// ---------- Load / Eject ----------

async function loadOrEject() {
  $('loadError').hidden = true;
  if (status.running) {
    // Eject, or Cancel while loading
    await callControl('/api/unload', {});
  } else {
    await loadSelectedModel();
  }
  await checkStatus();
}

async function loadSelectedModel() {
  const model = selectedModel();
  if (!model) return showLoadError('Pick a model first.');
  const gpuLayers = $('gpuLayers').value.trim();
  if (gpuLayers && !/^\d+$/.test(gpuLayers)) return showLoadError('GPU layers: a whole number, or empty for "auto".');

  loadStartedAt = Date.now();
  const result = await callControl('/api/load', {
    model: model.path,
    ctx: Number($('contextSize').value),
    ngl: gpuLayers,
    flashAttn: $('flashAttention').checked,
    draft: chosenSpeedupFile(),
  });
  // For example: another app has a model loaded
  if (result.error) showLoadError(result.error);
}

function showLoadError(message) {
  $('loadError').textContent = message;
  $('loadError').hidden = false;
}

// ---------- State ----------

async function checkStatus() {
  try {
    status = await callControl('/api/status');
  } catch {
    status = { offline: true };
  }
  await showCrashLog();
  showModelPart();
  onStatusChange(status);
}

async function checkComputer() {
  try {
    computer = await callControl('/api/computer');
  } catch {
    computer = null;
  }
  showMemoryHint();
}

// When loading failed: the end of llama-server's log (asked once, not every 2 seconds)
async function showCrashLog() {
  const log = $('errorLog');
  if (!status.crashed) { log.hidden = true; return; }
  if (!log.hidden) return;
  const result = await callControl('/api/log');
  log.textContent = result.log || '(llama-server wrote nothing)';
  log.hidden = false;
  log.scrollTop = log.scrollHeight;
}

// The dot, the button, the state line and whether the choices can be changed
function showModelPart() {
  const dot = $('statusDot');
  const button = $('loadButton');
  const isLoading = status.running && !status.ready;

  dot.className = 'dot' + (status.offline || status.crashed || status.noEngine ? ' error'
    : isLoading ? ' loading' : status.activity && status.activity.working ? ' working' : status.ready ? ' ready' : '');

  if (isLoading) { button.textContent = 'Cancel'; button.className = 'danger'; }
  else if (status.running) { button.textContent = 'Eject'; button.className = ''; }
  else { button.textContent = 'Load'; button.className = 'primary'; }
  button.disabled = !status.running && (!selectedModel() || Boolean(status.otherModel) || Boolean(status.noEngine));

  // While a model runs, its settings can't change: they are used when it starts
  for (const id of ['modelSelect', 'speedupSelect', 'contextSize', 'gpuLayers', 'flashAttention']) {
    $(id).disabled = Boolean(status.running);
  }
  if (status.running) $('loadError').hidden = true;

  $('modelState').textContent = describeState();
  showMemoryHint();
}

function describeState() {
  if (status.offline) return 'The control server does not answer. Close Llama Code and open it again.';
  if (status.noEngine) return 'llama.cpp is not installed yet: install it in Llama Explore, on the llama.cpp tab.';
  if (status.crashed) return 'The model stopped. The end of its log is below.';
  if (status.otherModel) {
    return `${shortModelName(status.otherModel.model)} is loaded in ${status.otherModel.app}. This computer runs one model at a time: eject it there to load one here.`;
  }
  if (status.running && !status.ready) {
    const seconds = loadStartedAt ? Math.round((Date.now() - loadStartedAt) / 1000) : 0;
    return `Loading ${shortModelName(status.model)}…` + (seconds ? ` ${seconds} s` : '');
  }
  if (status.ready) {
    const activity = status.activity;
    const doing = activity && activity.working ? 'Working on a request' : 'Ready';
    const context = activity ? ` · context ${activity.contextUsed.toLocaleString()} of ${activity.contextSize.toLocaleString()} tokens used` : '';
    const speedup = status.draft ? ` · speed-up ${status.draft}` : '';
    return `${doing}: ${shortModelName(status.model)}${context}${speedup}`;
  }
  return 'No model loaded. Pick one and press Load.';
}

// Before loading: the model's size against free graphics memory and free memory.
// What does not fit in the graphics card runs from memory. An n-gram table (onDrive) does
// not count: llama.cpp reads it from the drive. Only a rough guess: the context needs more
// on top.
function showMemoryHint() {
  const hint = $('memoryHint');
  const model = selectedModel();
  hint.className = 'hint';
  if (!computer) { hint.textContent = ''; return; }

  const memoryText = `${formatBytes(computer.freeMemory)} of ${formatBytes(computer.totalMemory)} memory free`;
  const gpuFree = Math.max(0, computer.gpuTotal - computer.gpuUsed);
  const gpuText = computer.gpuName ? ` · graphics card ${formatBytes(gpuFree)} free of ${formatBytes(computer.gpuTotal)}` : '';

  // A model runs (here, or in another app, using memory now): no guess, only the numbers
  if (status.running || status.otherModel || !model) {
    hint.textContent = `Now: ${memoryText}${gpuText}.`;
    if (!status.otherModel) markLowMemory(hint, computer.freeMemory);
    return;
  }
  const neededBytes = model.bytes - model.onDrive;
  const inMemory = Math.max(0, neededBytes - gpuFree);
  const leftFree = computer.freeMemory - inMemory;
  const leftText = leftFree > 512 * 1024 ** 2 ? `about ${formatBytes(leftFree)}` : 'almost nothing';
  const where = inMemory > 0
    ? `about ${formatBytes(inMemory)} of the model will run from memory; while it works, ${leftText} stays free`
    : 'it fits in the graphics card';
  const tableText = model.onDrive ? ` + a ${formatBytes(model.onDrive)} table that stays on the drive` : '';
  hint.textContent = `Model ${formatBytes(neededBytes)}${tableText}: ${where} (the context needs more). Now: ${memoryText}${gpuText}.`;
  markLowMemory(hint, leftFree);
}

function markLowMemory(hint, freeBytes) {
  if (freeBytes < limit('dangerFreeGB') * GB) hint.className = 'hint danger';
  else if (freeBytes < limit('warnFreeGB') * GB) hint.className = 'hint warn';
}
