// =====================================================================
//  Models: the drop-down at the top right, the Load / Eject button,
//  and the status dot (checked every 2 seconds)
// =====================================================================

import { $ } from '../shared/util.js';
import { state } from './state.js';
import { callControl, getContextSize } from '../shared/api.js';
import { showContextMeter } from './compaction.js';
import { getSetting, setSetting } from './settings.js';

// Fills the drop-down with the .gguf files in the models folder
export async function loadModelList() {
  const result = await callControl('/api/models');
  $('modelsDir').value = result.dir;

  const select = $('modelSelect');
  select.innerHTML = '';

  const addOption = (value, label) => {
    const option = document.createElement('option');
    option.value = value;
    option.textContent = label;
    option.title = value;
    select.appendChild(option);
  };

  if (!result.exists) addOption('', '(models folder not found - see Settings)');
  else if (result.models.length === 0) addOption('', '(no .gguf files found - see Settings)');

  for (const model of result.models) {
    // Show just the file name, e.g. "Qwen3-8B-Q4_K_M · 4.7 GB"
    const fileName = model.name.split('\\').pop().replace(/\.gguf$/i, '');
    addOption(model.path, `${fileName} · ${model.size} GB`);
  }

  // Pick the model used last time, if it is still there
  if (getSetting('model')) select.value = getSetting('model');
  if (!select.value && select.options.length) select.selectedIndex = 0;
  showStatus();
}

// File name of the model picked in the drop-down
function selectedModelFile() {
  return $('modelSelect').value.split('\\').pop();
}

export function setupModelPicker() {
  $('modelSelect').onchange = () => {
    setSetting('model', $('modelSelect').value);
    showStatus();
  };
  $('loadButton').onclick = loadOrEject;
}

// The button next to the drop-down: Load / Eject / Cancel
async function loadOrEject() {
  const { status } = state;
  const selectedIsLoaded = status.running && selectedModelFile() === status.model;
  const stillLoading = status.running && !status.ready;

  if (selectedIsLoaded || stillLoading) {
    await callControl('/api/unload', {});
  } else {
    const model = $('modelSelect').value;
    if (!model) return alert('Pick a model first.');
    setSetting('model', model);
    const result = await callControl('/api/load', {
      model: model,
      ctx: Number($('contextSize').value),
      ngl: $('gpuLayers').value,
      flashAttn: $('flashAttention').checked,
    });
    if (result.error) alert(result.error);
  }
  checkStatus();
}

// Checks every 2 seconds. This also tells the control server the window is still open.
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
    hint = 'Lost connection to Llama Studio. Please restart the app.';
  } else if (status.noEngine) {
    dot.className = 'dot error';
    hint = 'llama.cpp is not installed yet: install it in Settings.';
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
    ? status.model + (status.vision ? ' (can see images)' : '')
    : 'No model loaded';
  $('statusText').textContent = hint;
  $('sendButton').disabled = !status.ready && !state.stopController;
  showContextMeter();
}
