// =====================================================================
//  Settings: the Settings window and the toggles under the message box.
//  They are saved by the control server in data\settings.json.
// =====================================================================

import { $ } from '../shared/util.js';
import { callControl } from '../shared/api.js';
import { loadModelList } from './model-picker.js';

const SETTING_IDS = [
  'contextSize', 'gpuLayers', 'flashAttention',   // model (Settings window)
  'systemPrompt', 'temperature', 'maxTokens',     // chat (Settings window)
  'expandThinking',
  'readableFolders',                              // files (Settings window)
  'engineAutoCheck', 'engineAutoInstall',         // llama.cpp updates (Settings window)
  'thinkingToggle', 'toolsToggle', 'filesToggle', // toggles under the message box
];

let saved = {};   // id -> value, as stored in data\settings.json

export async function loadSettings() {
  try {
    saved = (await callControl('/api/pagesettings')).settings || {};
  } catch {
    // The control server is not answering: keep the defaults in the page
  }
  if (Object.keys(saved).length === 0) moveBrowserSettings();

  for (const id of SETTING_IDS) {
    const field = $(id);
    const isCheckbox = field.type === 'checkbox';

    if (saved[id] !== undefined) {
      if (isCheckbox) field.checked = (saved[id] === true || saved[id] === 'true');
      else field.value = saved[id];
    }
    // Save again whenever the user changes it
    field.onchange = () => {
      saved[id] = isCheckbox ? field.checked : field.value;
      callControl('/api/pagesettings', saved).catch(() => {});
    };
  }
}

// For settings without a field on the page, such as the last model used
export function getSetting(name) {
  return saved[name];
}

export function setSetting(name, value) {
  saved[name] = value;
  callControl('/api/pagesettings', saved).catch(() => {});
}

// One-time: earlier versions kept settings inside the browser ("setting_<id>").
// Copy them to the control server.
function moveBrowserSettings() {
  for (const id of SETTING_IDS) {
    const value = localStorage['setting_' + id];
    if (value !== undefined) saved[id] = value;
  }
  if (localStorage.model) saved.model = localStorage.model;
  if (Object.keys(saved).length === 0) return;
  callControl('/api/pagesettings', saved)
    .then(() => localStorage.clear())
    .catch(() => {});
}

export function setupSettingsWindow() {
  const dialog = $('settingsDialog');
  $('settingsButton').onclick = () => dialog.showModal();

  // Clicking the dark area outside the window closes it
  dialog.onclick = (event) => {
    if (event.target === dialog) dialog.close();
  };

  $('applyDirButton').onclick = async () => {
    await callControl('/api/modelsdir', { dir: $('modelsDir').value });
    await loadModelList();
  };
}
