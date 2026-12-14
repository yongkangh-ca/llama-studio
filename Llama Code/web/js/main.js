// =====================================================================
//  Llama Code (code.html) - start here
//
//  Runs a model for coding helpers in VS Code (Cline) and shows what the
//  model and the computer are doing. The plan is in LLAMA-CODE-DESIGN.md
//  (Llama Studio folder). Each part of the page has its own file:
//
//    settings.js        the page's choices, kept in data\settings.json
//    model-part.js      Model: pick, load, eject; state; memory hint
//    dashboard.js       Dashboard: context, speed, memory, the last answers
//    cline-part.js      Cline: set up for this model?, the Set up button, its tasks
//
//  This file starts them, and fills the top bar and the Connection part.
//
//  Copies of the same files are in the other apps (keep them the same):
//    api.js             talking to the control server
//    util.js, format.js small helpers
// =====================================================================

import { $ } from './util.js';
import { loadSettings } from './settings.js';
import { setupModelPart, shortModelName } from './model-part.js';
import { setupDashboard } from './dashboard.js';
import { setupClinePart } from './cline-part.js';

await loadSettings();
await setupModelPart(showTopBar);
await setupDashboard();
await setupClinePart();

// Top right: one short line; the Model part has the details.
// The Connection part: the address coding helpers use.
function showTopBar(status) {
  if (status.modelPort) $('modelAddress').textContent = `http://127.0.0.1:${status.modelPort}/v1`;
  let text = 'No model loaded';
  if (status.offline) text = 'The control server does not answer';
  else if (status.crashed) text = 'The model stopped';
  else if (status.ready) text = (status.activity && status.activity.working ? 'Working · ' : 'Ready · ') + shortModelName(status.model);
  else if (status.running) text = 'Loading…';
  else if (status.otherModel) text = `The model is in ${status.otherModel.app}`;
  $('topState').textContent = text;
}
