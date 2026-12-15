// =====================================================================
//  The Cline part of the page: is Cline (the coding helper in VS Code)
//  connected to this app's model, and the steps to set it up by hand.
//
//  The control server only reads Cline's files (server/Cline.ps1) and never
//  sends a key: only whether one is there. Llama Code does not change Cline's
//  settings: the user does, in Cline, with the values shown in the steps.
//  Asked every few seconds (clineEveryMs), so the checks turn OK as the user
//  goes through the steps.
// =====================================================================

import { $, copyText } from './util.js';
import { callControl } from './api.js';
import { limit } from './config.js';

const LEVEL_WORDS = { ok: 'OK', warn: 'Check', bad: 'Wrong' };
const ANY_KEY = 'local';   // llama-server checks no key; Cline wants one typed in

let openedOnce = false;   // the steps open by themselves once, when Cline is not connected

export async function setupClinePart() {
  // One Copy button per value: data-copy names the element whose text is copied
  for (const button of document.querySelectorAll('.cline-part [data-copy]')) {
    button.onclick = () => copyText($(button.dataset.copy).textContent, button);
  }
  await checkCline();
  setInterval(checkCline, limit('clineEveryMs'));   // config\limits.json
}

async function checkCline() {
  let connection;
  try { connection = await callControl('/api/cline'); } catch { return; }
  if (!connection || connection.error) return;
  showChecks(connection);
  showSteps(connection);
}

function showChecks(connection) {
  // Three states: settings wrong (red); settings right but no model loaded (yellow); both (green)
  const summary = $('clineSummary');
  let level = 'bad';
  let words = 'Cline is not set up for this model yet: see what is wrong below, and the steps to set it up.';
  if (connection.connected) {
    level = 'ok';
    words = 'Cline is connected: it can use the model now.';
  } else if (connection.setUp) {
    level = 'warn';
    words = 'Cline is set up for this model. Load the model to use it.';
  }
  summary.textContent = words;
  summary.className = 'cline-summary ' + level;

  const list = $('clineChecks');
  list.innerHTML = '';
  for (const check of connection.checks || []) {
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

  if (!connection.setUp && !openedOnce) {
    openedOnce = true;
    $('clineHowTo').open = true;
  }
}

// The values to type into Cline: this app's address, and the model loaded (or picked) here
function showSteps(connection) {
  const target = connection.target;
  $('clineStepAddress').textContent = connection.address;
  $('clineStepKey').textContent = ANY_KEY;
  showValue('clineStepModel', target ? target.name : '');
  showValue('clineStepContext', target && target.contextSize ? String(target.contextSize) : '');
}

function showValue(id, value) {
  $(id).textContent = value || 'Pick a model above first';
  $(id).classList.toggle('muted', !value);
  $(id + 'Copy').disabled = !value;
}
