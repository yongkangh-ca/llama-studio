// =====================================================================
//  Llama Code (code.html) - start here
//
//  Runs a model for coding helpers in VS Code (Cline) and shows what the
//  model and the computer are doing. The plan is in LLAMA-CODE-DESIGN.md
//  (Llama Studio folder). Each part of the page has its own file:
//
//    config.js          the config folder's ports and limits (/api/config)
//    settings.js        the page's choices, kept in config\settings.json
//    model-part.js      Model: pick, load, eject; state; memory hint
//    dashboard.js       Dashboard: conversation size, speed, memory, the last answers
//    cline-part.js      Cline: connected to this model?, and how to set it up
//    connection-part.js Connection: address, model name, key, context, for other tools
//
//  This file starts them, and fills the top bar.
//
//  Copies of the same files are in the other apps (keep them the same):
//    api.js             talking to the control server
//    util.js, format.js small helpers
// =====================================================================

import { $ } from './util.js';
import { loadConfig } from './config.js';
import { loadSettings } from './settings.js';
import { setupModelPart, shortModelName } from './model-part.js';
import { setupDashboard } from './dashboard.js';
import { setupClinePart } from './cline-part.js';
import { setupConnectionPart, showConnection } from './connection-part.js';

await loadConfig();     // first: the other parts use its limits (config\limits.json)
await loadSettings();
setupConnectionPart();   // before the model part: its first state fills the Connection part
await setupModelPart(showTopBar);
await setupDashboard();
await setupClinePart();

// Called with each new state of the model (every 2 seconds).
// Top right: one short line; the Model part has the details.
function showTopBar(status) {
  showConnection(status);
  let text = 'No model loaded';
  if (status.offline) text = 'The control server does not answer';
  else if (status.crashed) text = 'The model stopped';
  else if (status.ready) text = (status.activity && status.activity.working ? 'Working · ' : 'Ready · ') + shortModelName(status.model);
  else if (status.running) text = 'Loading…';
  else if (status.otherModel) text = `The model is in ${status.otherModel.app}`;
  $('topState').textContent = text;
}
