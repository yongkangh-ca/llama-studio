// =====================================================================
//  The "On this computer" tab: the models you have, with Delete, and below
//  them the helper files (in models\<author>\helper\<model>)
// =====================================================================

import { $ } from './util.js';
import { callControl } from './api.js';
import { formatBytes } from './format.js';

let afterDelete = () => {};

// onDeleted runs after a model was deleted (e.g. to show the new free space)
export function setupLocalModels({ onDeleted }) {
  afterDelete = onDeleted;
}

export async function showLocalModels() {
  const table = $('local');
  const result = await callControl('/api/models');   // result.inUse: the model Llama Chat runs now
  table.innerHTML = '';
  if (result.error) {   // the server could not read the models folder
    $('localFolder').textContent = `Could not list the models: ${result.error}`;
    return;
  }
  $('localFolder').textContent = `Models folder: ${result.dir}`;
  const helpers = result.helpers || [];
  if (result.models.length === 0 && helpers.length === 0) {
    table.innerHTML = '<tr><td class="hint">No models yet. Find one on the Discover tab.</td></tr>';
    return;
  }
  table.innerHTML = '<thead><tr><th>Model</th><th>Folder</th><th>Size</th><th></th></tr></thead><tbody></tbody>';
  for (const model of result.models) table.tBodies[0].appendChild(createModelRow(model, result.inUse));

  // Helper files: under their own heading, in the same table
  if (helpers.length) {
    const heading = document.createElement('tr');
    heading.innerHTML = '<th colspan="4" class="mp-local-heading">Helper files (in the helper folder of each author): not models to chat with</th>';
    table.tBodies[0].appendChild(heading);
    for (const helper of helpers) table.tBodies[0].appendChild(createModelRow(helper, null));
  }
}

// One model: name, folder, size, and Delete (or "Loaded" if it is running)
// inUse: the full path of the model Llama Chat runs now (or null)
function createModelRow(model, inUse) {
  const parts = model.name.split('\\');
  const fileName = parts.pop();
  const isLoaded = !!inUse && inUse.toLowerCase() === model.path.toLowerCase();
  const row = document.createElement('tr');
  row.innerHTML = '<td class="mp-local-name"></td><td class="hint"></td><td class="mp-size"></td><td class="mp-action"><button type="button"></button></td>';
  row.cells[0].textContent = fileName.replace(/\.gguf$/i, '').replace(/-00001-of-\d{5}$/, '');
  row.cells[0].title = model.path;
  row.cells[1].textContent = parts.join(' / ');
  row.cells[2].textContent = formatBytes(model.bytes);

  const button = row.querySelector('button');
  button.textContent = isLoaded ? 'Loaded' : 'Delete';
  button.disabled = isLoaded;
  button.title = isLoaded ? 'Eject the model in Llama Chat first' : 'Delete this model from the computer';
  button.onclick = async () => {
    if (!confirm(`Delete "${fileName}" (${formatBytes(model.bytes)}) for good?\n\nThis frees the space and cannot be undone.`)) return;
    const answer = await callControl('/api/models/delete', { path: model.path }).catch((error) => ({ error: error.message }));
    if (answer.error) alert(answer.error);
    showLocalModels();
    afterDelete();
  };
  return row;
}
