// =====================================================================
//  The page's choices: which model, context length, GPU layers, flash
//  attention, the speed-up file of each model. Kept by the control server
//  in config\settings.json ("page"), so they are there next time.
//  Nothing is chosen at first: Llama Code has no default model.
// =====================================================================

import { callControl } from './api.js';

let saved = {};   // name -> value, as in config\settings.json

// Reads the saved choices once, when the page opens
export async function loadSettings() {
  try {
    saved = (await callControl('/api/pagesettings')).settings || {};
  } catch {
    saved = {};   // the control server does not answer: start with nothing chosen
  }
}

export function getSetting(name) {
  return saved[name];
}

// Saves one choice (the server keeps all of them together)
export function setSetting(name, value) {
  saved[name] = value;
  callControl('/api/pagesettings', saved).catch(() => {});
}
