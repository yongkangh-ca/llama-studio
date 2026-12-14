// =====================================================================
//  Models: the drop-down at the top right, the Load / Eject button,
//  and the status dot (checked every 2 seconds). Also the list of models
//  in the Settings window, with its Refresh button. Next to the model: the
//  speed-up file chosen for it (speculative decoding, see ModelRunner.ps1).
//
//  Each model can get a name of your own (the pencil button). It is only
//  shown in this list; the file keeps its name. Saved in config\settings.json
//  as "modelNames": { "<author>\<model>\<file>.gguf": "My name" }.
// =====================================================================

import { $, ICONS } from './util.js';
import { state } from './state.js';
import { callControl } from './api.js';
import { getContextSize } from './model-api.js';
import { showContextMeter } from './compaction.js';
import { getSetting, setSetting } from './settings.js';
import { formatBytes } from './format.js';

// Fills the drop-down, and the list in Settings, with the .gguf files in the models folder
export async function loadModelList() {
  const result = await callControl('/api/models');

  const select = $('modelSelect');
  select.innerHTML = '';

  const addOption = (value, label, pathInModelsFolder = '') => {
    const option = document.createElement('option');
    option.value = value;
    option.textContent = label;
    option.title = value;
    option.dataset.name = pathInModelsFolder;
    select.appendChild(option);
  };

  if (!result.exists) addOption('', `(no models folder yet: ${result.dir})`);
  else if (result.models.length === 0) addOption('', '(no models yet - download one in Llama Explore)');

  for (const model of result.models) {
    // Your name for it, or the file name, e.g. "Qwen3-8B-Q4_K_M · 4.7 GB"
    addOption(model.path, `${displayName(model.name)} · ${model.size} GB`, model.name);
  }

  // Pick the model used last time, if it is still there
  if (getSetting('model')) select.value = getSetting('model');
  if (!select.value && select.options.length) select.selectedIndex = 0;
  helperFiles = result.helpers || [];
  showModelFiles(result);
  showSpeedupChoices();
  showStatus();
}

// ---------- Speed-up file (speculative decoding) ----------

let helperFiles = [];   // the files in the helper folders, from the last /api/models

// The speed-up files downloaded for the model picked in the drop-down.
// The model is in models\<author>\<model>, its helper files in models\<author>\helper\<model>.
function speedupFilesForSelectedModel() {
  const option = $('modelSelect').selectedOptions[0];
  const parts = option && option.dataset.name ? option.dataset.name.split('\\') : [];
  if (parts.length < 3) return [];
  const [author, model] = parts.map((p) => p.toLowerCase());
  return helperFiles.filter((h) => h.kind === 'speedup' && h.author.toLowerCase() === author && h.model.toLowerCase() === model);
}

// The speed-up drop-down next to the model: shown only when the picked model has
// speed-up files. The choice is saved per model: "speedups": { "<model name>": "<helper path>" }
function showSpeedupChoices() {
  const select = $('speedupSelect');
  const files = speedupFilesForSelectedModel();
  select.hidden = files.length === 0;
  select.innerHTML = '';
  const addOption = (value, label, title) => {
    const option = document.createElement('option');
    option.value = value;
    option.textContent = label;
    option.title = title;
    select.appendChild(option);
  };
  addOption('', 'No speed-up', 'Load the model alone');
  for (const file of files) {
    const name = file.name.split('\\').pop().replace(/\.gguf$/i, '');
    addOption(file.path, `Speed-up: ${shortSpeedupName(name)}`,
      `${name} (${formatBytes(file.bytes)}): guesses the next words, the model checks them. Same answers, often faster.`);
  }
  select.value = chosenSpeedupFile();
  select.title = select.selectedOptions[0] ? select.selectedOptions[0].title : '';
}

// "dflash-Qwen4-35B-A3B-Q4_K_M" -> "dflash Q4_K_M": the kind and the version, short
// enough for the drop-down (the whole name is in its tooltip)
function shortSpeedupName(name) {
  const kind = (name.match(/dflash2|dflash|mtp|draft/i) || [''])[0].toLowerCase();
  const version = (name.match(/(?:UD-)?(?:I?Q\d[A-Z0-9_]*|MXFP4|BF16|F16|F32)$/i) || [''])[0];
  return (kind || version) ? `${kind} ${version}`.trim() : name;
}

// The speed-up file chosen for the model picked now ('' = none, or no longer there)
function chosenSpeedupFile() {
  const option = $('modelSelect').selectedOptions[0];
  const chosen = option ? (getSetting('speedups') || {})[option.dataset.name] : '';
  return speedupFilesForSelectedModel().some((f) => f.path === chosen) ? chosen : '';
}

// A new choice is saved. If this model is loaded (or loading), it is loaded again
// with the new choice: llama-server takes the speed-up file only when it starts.
async function changeSpeedup() {
  const option = $('modelSelect').selectedOptions[0];
  if (!option || !option.dataset.name) return;
  const speedups = { ...(getSetting('speedups') || {}) };
  if ($('speedupSelect').value) speedups[option.dataset.name] = $('speedupSelect').value;
  else delete speedups[option.dataset.name];
  setSetting('speedups', speedups);
  showSpeedupChoices();

  const { status } = state;
  if (status.running && selectedModelFile() === status.model) {
    await callControl('/api/unload', {});
    await loadSelectedModel();
  }
}
// The list in the Settings window: one line per model, its name and size
function showModelFiles(result) {
  const list = $('modelFileList');
  list.innerHTML = '';
  for (const model of result.models) {
    const line = document.createElement('li');
    line.title = model.path;
    const name = document.createElement('span');
    name.textContent = displayName(model.name);
    const size = document.createElement('span');
    size.className = 'size';
    size.textContent = `${model.size} GB`;
    line.append(name, size);
    list.appendChild(line);
  }
  if (result.models.length === 0) {
    const line = document.createElement('li');
    line.className = 'empty';
    line.textContent = 'No models yet - download one in Llama Explore.';
    list.appendChild(line);
  }
  $('modelsFolder').textContent = `${result.models.length} in ${result.dir}`;
}

// The Refresh button in Settings: read the models folder again
async function refreshModels() {
  const button = $('refreshModelsButton');
  button.disabled = true;
  button.textContent = 'Reading…';
  try {
    await loadModelList();
  } catch (error) {
    alert('Could not read the models folder: ' + error.message);
  } finally {
    button.disabled = false;
    button.textContent = 'Refresh';
  }
}

// File name of the model picked in the drop-down
function selectedModelFile() {
  return $('modelSelect').value.split('\\').pop();
}

// ---------- Your own names ----------

// pathInModelsFolder is e.g. "unsloth\Qwen4-35B-A3B-GGUF\Qwen4-35B-A3B-UD-Q4_K_S-00001-of-00002.gguf"
function displayName(pathInModelsFolder) {
  const ownName = (getSetting('modelNames') || {})[pathInModelsFolder];
  if (ownName) return ownName;
  // The file name without ".gguf" and without "-00001-of-00002" (a model in several parts)
  return pathInModelsFolder.split('\\').pop().replace(/\.gguf$/i, '').replace(/-00001-of-\d{5}$/, '');
}

// The pencil button: the drop-down turns into a text box with the model's name.
// Enter or clicking away saves it; Escape cancels; an empty name goes back to the file name.
function renameSelectedModel() {
  const select = $('modelSelect');
  const option = select.selectedOptions[0];
  if (!option || !option.dataset.name || select.hidden) return;
  const pathInModelsFolder = option.dataset.name;

  const box = document.createElement('input');
  box.className = 'model-name';
  box.value = displayName(pathInModelsFolder);
  box.placeholder = 'Empty = the file name';
  box.title = option.value;
  select.hidden = true;
  select.after(box);
  box.focus();
  box.select();

  let finished = false;
  const finish = (keepChanges) => {
    if (finished) return;
    finished = true;
    if (keepChanges) {
      const names = { ...(getSetting('modelNames') || {}) };
      const newName = box.value.trim();
      if (newName) names[pathInModelsFolder] = newName;
      else delete names[pathInModelsFolder];
      setSetting('modelNames', names);
    }
    box.remove();
    select.hidden = false;
    if (keepChanges) loadModelList();
  };
  box.onkeydown = (event) => {
    if (event.key === 'Enter') finish(true);
    if (event.key === 'Escape') finish(false);
  };
  box.onblur = () => finish(true);
}

// The name shown for a model file name (used for the status dot's tooltip)
function displayNameOfFile(fileName) {
  const option = [...$('modelSelect').options].find((o) => o.value.split('\\').pop() === fileName);
  return option && option.dataset.name ? displayName(option.dataset.name) : fileName;
}

export function setupModelPicker() {
  $('modelSelect').onchange = () => {
    setSetting('model', $('modelSelect').value);
    showSpeedupChoices();
    showStatus();
  };
  $('speedupSelect').onchange = changeSpeedup;
  $('renameModelButton').innerHTML = ICONS.pencil;
  $('renameModelButton').onclick = renameSelectedModel;
  $('loadButton').onclick = loadOrEject;
  $('refreshModelsButton').onclick = refreshModels;
}

// The button next to the drop-down: Load / Eject / Cancel
async function loadOrEject() {
  const { status } = state;
  const selectedIsLoaded = status.running && selectedModelFile() === status.model;
  const stillLoading = status.running && !status.ready;

  if (selectedIsLoaded || stillLoading) {
    await callControl('/api/unload', {});
    checkStatus();
  } else {
    await loadSelectedModel();
  }
}

// Loads the model picked in the drop-down, with the Settings and its speed-up file
async function loadSelectedModel() {
  const model = $('modelSelect').value;
  if (!model) return alert('Pick a model first.');
  setSetting('model', model);
  const result = await callControl('/api/load', {
    model: model,
    ctx: Number($('contextSize').value),
    ngl: $('gpuLayers').value,
    flashAttn: $('flashAttention').checked,
    draft: chosenSpeedupFile(),   // speed-up file, '' for none
  });
  if (result.error) alert(result.error);
  checkStatus();
}

// Checks every 2 seconds
export function startStatusChecks() {
  setInterval(checkStatus, 2000);
}

// Asks the control server how the model is doing
export async function checkStatus() {
  try {
    state.status = await callControl('/api/status');
  } catch {
    state.status = { offline: true };
  }

  // Ask a newly loaded model how much it can hold (needed for auto-compact)
  if (!state.status.ready) {
    state.contextSize = null;
  } else if (!state.contextSize) {
    try { state.contextSize = await getContextSize(); } catch {}
  }

  // If loading failed, show the end of llama-server's log (fetched once, not every check)
  const log = $('errorLog');
  if (state.status.crashed) {
    if (log.hidden) {
      const result = await callControl('/api/log');
      log.textContent = result.log;
      log.hidden = false;
      log.scrollTop = log.scrollHeight;
    }
  } else {
    log.hidden = true;
  }
  showStatus();
}

// Updates the status dot, the Load button, the hint text and the Send button
export function showStatus() {
  const { status } = state;
  const dot = $('statusDot');
  const button = $('loadButton');
  let hint = '';

  if (status.offline) {
    dot.className = 'dot error';
    hint = 'Lost connection to the control server. Please restart Llama Chat.';
  } else if (status.noEngine) {
    dot.className = 'dot error';
    hint = 'llama.cpp is not installed yet: install it in Llama Explore.';
  } else if (status.crashed) {
    dot.className = 'dot error';
    hint = 'The model failed to load. See the log above.';
  } else if (status.running && !status.ready) {
    dot.className = 'dot loading';
    hint = 'Loading model…';
  } else if (status.ready) {
    dot.className = 'dot ready';
  } else {
    dot.className = 'dot';
    hint = 'Load a model to start chatting.';
  }

  if (status.running && !status.ready) {
    button.textContent = 'Cancel';
    button.className = 'danger';
  } else if (status.ready && selectedModelFile() === status.model) {
    button.textContent = 'Eject';
    button.className = '';
  } else {
    button.textContent = 'Load';
    button.className = 'primary';
  }

  dot.title = status.model
    ? displayNameOfFile(status.model) + (status.vision ? ' (can see images)' : '') +
      (status.draft ? `\nSpeed-up: ${status.draft}` : '')
    : 'No model loaded';
  $('statusText').textContent = hint;
  $('sendButton').disabled = !status.ready && !state.stopController;
  showContextMeter();
}
