// =====================================================================
//  Llama Code (code.html) - start here
//
//  Runs a model for coding helpers in VS Code (Cline) and shows what the
//  model and the computer are doing. The plan is in LLAMA-CODE-DESIGN.md
//  (Llama Studio folder). For now this file only shows the model's state;
//  each part of the page will get its own file here.
//
//  Copies of the same files are in the other apps (keep them the same):
//    api.js             talking to the control server
//    util.js, format.js small helpers
// =====================================================================

import { $ } from './util.js';
import { callControl } from './api.js';

const STATUS_EVERY_MS = 3000;   // how often the state at the top is checked

showModelState();
setInterval(showModelState, STATUS_EVERY_MS);

// Top right: is a model loaded in Llama Code, and on which port
async function showModelState() {
  try {
    const status = await callControl('/api/status');
    $('modelAddress').textContent = `http://127.0.0.1:${status.modelPort}/v1`;
    $('modelState').textContent = describeModelState(status);
  } catch {
    $('modelState').textContent = 'The control server does not answer.';
  }
}

function describeModelState(status) {
  if (status.noEngine) return 'llama.cpp is not installed yet. Install it in Llama Explore.';
  if (status.crashed) return 'The model stopped. See the log.';
  if (status.ready) return `Model ready: ${status.model}`;
  if (status.running) return `Loading ${status.model}…`;
  return 'No model loaded';
}
