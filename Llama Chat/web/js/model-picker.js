// =====================================================================
//  Models: the model's name in the message box and the list that opens
//  from it, the Load / Cancel button, and the status dot (checked every
//  2 seconds). Also the list of models in the Settings window, with its
//  Refresh button.
//
//  In the list: click a model to load it; the loaded one has an Eject button.
//  Each model can get a name of your own (the pencil). It is only shown in
//  Llama Chat; the file keeps its name. Saved in config\settings.json
//  as "modelNames": { "<author>\<model>\<file>.gguf": "My name" }.
//  Below the list: the speed-up file chosen for the model (speculative
//  decoding, see ModelRunner.ps1).
// =====================================================================

import { $, ICONS } from './util.js';
import { state } from './state.js';
import { callControl } from './api.js';
import { getContextSize } from './model-api.js';
import { showContextMeter } from './compaction.js';
import { getSetting, setSetting } from './settings.js';
import { formatBytes } from './format.js';

// The version at the end of a file name, e.g. "Q4_K_M", "UD-IQ3_XXS", "BF16"
const VERSION_PATTERN = /[-.]((?:UD-)?(?:I?Q\d[A-Z0-9_]*|MXFP4|BF16|F16|F32))$/i;

let models = [];        // from the last /api/models: { path, name, size, bytes }
let helperFiles = [];   // the files in the helper folders, also from there
let selected = null;    // the model picked in the list (one of models), or null

// ---------- The list of models ----------

// Reads the models folder, and fills the list here and the one in Settings
export async function loadModelList() {
  const result = await callControl('/api/models');
  models = result.models || [];
  helperFiles = result.helpers || [];

  // Pick the model used last time, if it is still there
  const pathBefore = selected ? selected.path : getSetting('model');
  selected = models.find((model) => model.path === pathBefore) || models[0] || null;

  showModelFiles(result);
  showMenu();
  showStatus();
}

// The file name without folders. Windows paths use "\", but "/" works there too.
const FOLDER_SEPARATOR = /[\\/]/;

function fileNameOf(path) {
  return path.split(FOLDER_SEPARATOR).pop();
}

function isLoaded(model) {
  return Boolean(state.status.running && model && fileNameOf(model.path) === state.status.model);
}

// What the list shows, as text. Drawn again only when it changed: it is checked every
// 2 seconds, and a click must not land on a line that was just replaced.
let drawnMenu = '';

function showMenu() {
  const list = $('modelMenuList');
  if (list.querySelector('input')) return;   // a name is being typed
  const now = JSON.stringify([models, selected, getSetting('modelNames'), state.status.running,
                              state.status.ready, state.status.model]);
  if (now !== drawnMenu) {
    drawnMenu = now;
    list.innerHTML = '';
    for (const model of models) list.appendChild(createModelLine(model));
    if (models.length === 0) {
      const note = document.createElement('div');
      note.className = 'model-menu-note';
      note.textContent = 'No models yet. Download one in Llama Explore (Explore models, on the left).';
      list.appendChild(note);
    }
  }
  showSpeedupChoices();
}

// One line: the name, the version and the size; on the right Eject, or the pencil
function createModelLine(model) {
  const line = document.createElement('div');
  line.className = 'model-line' + (model === selected ? ' selected' : '');
  line.innerHTML = `
    <button type="button" class="model-choice"><span class="name"></span><span class="version-label"></span><span class="size"></span></button>
    <button type="button" class="icon-button" title="Give this model your own name (the file keeps its name)" aria-label="Rename">${ICONS.pencil}</button>`;
  const { name, version } = splitName(model.name);
  line.querySelector('.name').textContent = name;
  line.querySelector('.version-label').textContent = version;
  line.querySelector('.version-label').hidden = !version;
  line.querySelector('.size').textContent = `${model.size} GB`;

  const choice = line.querySelector('.model-choice');
  choice.title = model.path;
  choice.onclick = () => chooseModel(model);
  line.querySelector('.icon-button').onclick = () => renameModel(model, line);

  if (isLoaded(model)) {
    const eject = document.createElement('button');
    eject.type = 'button';
    eject.className = 'small';
    eject.textContent = state.status.ready ? 'Eject' : 'Cancel';
    eject.title = 'Take the model out of memory';
    eject.onclick = ejectModel;
    line.appendChild(eject);
  }
  return line;
}

// Clicking a model in the list loads it (unless it is loaded already)
async function chooseModel(model) {
  selected = model;
  setSetting('model', model.path);
  openMenu(false);
  if (isLoaded(model)) showStatus();
  else await loadSelectedModel();
}

function openMenu(isOpen) {
  $('modelMenu').hidden = !isOpen;
  $('modelButton').setAttribute('aria-expanded', String(isOpen));
  if (isOpen) showMenu();
}

// ---------- Speed-up file (speculative decoding) ----------

// The speed-up files downloaded for the picked model.
// The model is in models\<author>\<model>, its helper files in models\<author>\helper\<model>.
// Windows does not care about upper or lower case in folder names, so neither does this.
function speedupFilesForSelectedModel() {
  const parts = selected ? selected.name.split(FOLDER_SEPARATOR) : [];
  if (parts.length < 3) return [];
  const [author, model] = parts.map((part) => part.toLowerCase());
  return helperFiles.filter((h) => h.kind === 'speedup' && h.author.toLowerCase() === author && h.model.toLowerCase() === model);
}

// The speed-up choice: shown only when the picked model has speed-up files.
// Saved per model: "speedups": { "<model name>": "<helper path>" }
function showSpeedupChoices() {
  const select = $('speedupSelect');
  if (document.activeElement === select) return;   // it may be open right now
  const files = speedupFilesForSelectedModel();
  $('speedupChoice').hidden = files.length === 0;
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
    const name = fileNameOf(file.name).replace(/\.gguf$/i, '');
    addOption(file.path, shortSpeedupName(name),
      `${name} (${formatBytes(file.bytes)}): guesses the next words, the model checks them. Same answers, often faster.`);
  }
  select.value = chosenSpeedupFile();
  select.title = select.selectedOptions[0] ? select.selectedOptions[0].title : '';
}

// "dflash-Qwen4-35B-A3B-Q4_K_M" -> "dflash Q4_K_M": the kind and the version, short
// enough for the list (the whole name is in its tooltip)
function shortSpeedupName(name) {
  const kind = (name.match(/dflash2|dflash|mtp|draft/i) || [''])[0].toLowerCase();
  const version = (name.match(VERSION_PATTERN) || ['', ''])[1];
  return (kind || version) ? `${kind} ${version}`.trim() : name;
}

// The speed-up file chosen for the model picked now ('' = none, or no longer there)
function chosenSpeedupFile() {
  const chosen = selected ? (getSetting('speedups') || {})[selected.name] : '';
  return speedupFilesForSelectedModel().some((f) => f.path === chosen) ? chosen : '';
}

// A new choice is saved. If this model is loaded (or loading), it is loaded again
// with the new choice: llama-server takes the speed-up file only when it starts.
async function changeSpeedup() {
  if (!selected) return;
  const speedups = { ...(getSetting('speedups') || {}) };
  if ($('speedupSelect').value) speedups[selected.name] = $('speedupSelect').value;
  else delete speedups[selected.name];
  setSetting('speedups', speedups);
  $('speedupSelect').blur();
  showSpeedupChoices();

  if (isLoaded(selected)) {
    await callControl('/api/unload', {});
    await loadSelectedModel();
  }
}

// ---------- The list in the Settings window ----------

// One line per model, its name and size
function showModelFiles(result) {
  const list = $('modelFileList');
  list.innerHTML = '';
  for (const model of models) {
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
  if (models.length === 0) {
    const line = document.createElement('li');
    line.className = 'empty';
    line.textContent = 'No models yet - download one in Llama Explore.';
    list.appendChild(line);
  }
  $('modelsFolder').textContent = `${models.length} in ${result.dir}`;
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

// ---------- Names ----------

// Your own name, or the file name without ".gguf" and without "-00001-of-00002"
// (a model in several parts). pathInModelsFolder is e.g.
// "unsloth\Qwen4-35B-A3B-GGUF\Qwen4-35B-A3B-UD-Q4_K_S-00001-of-00002.gguf"
function displayName(pathInModelsFolder) {
  const ownName = (getSetting('modelNames') || {})[pathInModelsFolder];
  return ownName || fileNameOf(pathInModelsFolder).replace(/\.gguf$/i, '').replace(/-00001-of-\d{5}$/, '');
}

// "Qwen4-35B-A3B-Q4_K_M" -> { name: "Qwen4-35B-A3B", version: "Q4_K_M" }
function splitName(pathInModelsFolder) {
  const name = displayName(pathInModelsFolder);
  const version = name.match(VERSION_PATTERN);
  return version ? { name: name.slice(0, version.index), version: version[1] } : { name, version: '' };
}

// The pencil: the line turns into a text box with the model's name.
// Enter or clicking away saves it; Escape cancels; an empty name goes back to the file name.
function renameModel(model, line) {
  const box = document.createElement('input');
  box.className = 'model-name';
  box.value = displayName(model.name);
  box.placeholder = 'Empty = the file name';
  box.title = model.path;
  line.replaceChildren(box);
  box.focus();
  box.select();

  let isFinished = false;
  const finish = (keepChanges) => {
    if (isFinished) return;
    isFinished = true;
    const newName = box.value.trim();
    if (keepChanges && newName !== displayName(model.name)) {
      const names = { ...(getSetting('modelNames') || {}) };
      if (newName) names[model.name] = newName;
      else delete names[model.name];
      setSetting('modelNames', names);
    }
    box.remove();
    drawnMenu = '';   // draw the list again, also when nothing changed
    loadModelList().catch(() => {});
  };
  box.onkeydown = (event) => {
    event.stopPropagation();   // Escape closes the text box, not the whole list
    if (event.key === 'Enter') finish(true);
    if (event.key === 'Escape') finish(false);
  };
  box.onblur = () => finish(true);
}

// ---------- Load and eject ----------

export function setupModelPicker() {
  $('modelButton').onclick = () => openMenu($('modelMenu').hidden);
  $('speedupSelect').onchange = changeSpeedup;
  $('loadButton').onclick = () => (state.status.running ? ejectModel() : loadSelectedModel());
  $('refreshModelsButton').onclick = refreshModels;

  // A click anywhere else, or Escape, closes the list
  document.addEventListener('pointerdown', (event) => {
    if (!event.target.closest('.model-box')) openMenu(false);
  });
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape' && !$('modelMenu').hidden) {
      openMenu(false);
      $('modelButton').focus();
    }
  });
}

async function ejectModel() {
  await callControl('/api/unload', {});
  await checkStatus();
}

// Loads the picked model, with the Settings and its speed-up file
async function loadSelectedModel() {
  if (!selected) return alert('There is no model yet. Download one in Llama Explore.');
  setSetting('model', selected.path);
  const result = await callControl('/api/load', {
    model: selected.path,
    ctx: Number($('contextSize').value),
    ngl: $('gpuLayers').value,
    flashAttn: $('flashAttention').checked,
    draft: chosenSpeedupFile(),   // speed-up file, '' for none
  });
  if (result.error) alert(result.error);
  await checkStatus();
}

// ---------- Status ----------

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

// The dot's color and the hint next to the model's name
function describeStatus(status) {
  if (status.offline) return ['error', 'Lost connection to the control server. Please restart Llama Chat.'];
  if (status.noEngine) return ['error', 'llama.cpp is not installed yet: install it in Llama Explore.'];
  if (status.crashed) return ['error', 'The model failed to load. See the log above.'];
  if (status.running && !status.ready) return ['loading', 'Loading…'];
  if (status.ready) return ['ready', ''];
  if (status.otherModel) return ['', `A model is loaded in ${status.otherModel.app}`];
  return ['', ''];
}

// Updates the model's name and dot, the Load button, the hint and the Send button
export function showStatus() {
  const { status } = state;
  const [dotColor, hint] = describeStatus(status);
  $('statusDot').className = `dot ${dotColor}`;
  $('statusText').textContent = hint;
  $('statusText').title = hint;

  // The loaded model, or else the picked one
  const shown = (status.running && models.find(isLoaded)) || selected;
  const { name, version } = shown ? splitName(shown.name) : { name: 'No model', version: '' };
  $('modelButtonName').textContent = name;
  $('modelButtonVersion').textContent = version;
  $('modelButtonVersion').hidden = !version;
  $('modelButton').title = status.ready
    ? displayName(status.model) + (status.vision ? ' (can see images)' : '') +
      (status.draft ? `\nSpeed-up: ${status.draft}` : '')
    : 'Choose a model';

  // Load while none is loaded, Cancel while loading. A ready model is ejected in the list.
  const button = $('loadButton');
  button.hidden = Boolean(status.ready);
  button.disabled = !status.running && (!selected || status.offline || status.noEngine);
  button.textContent = status.running ? 'Cancel' : 'Load';
  button.className = status.running ? 'small' : 'primary small';

  $('sendButton').disabled = !status.ready && !state.stopController;
  if (!$('modelMenu').hidden) showMenu();
  showContextMeter();
}
