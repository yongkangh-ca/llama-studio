// =====================================================================
//  The "On this computer" tab: the models you have, with Delete
// =====================================================================

import { $ } from '../shared/util.js';
import { callControl } from '../shared/api.js';
import { tellChatWindow } from './common.js';

let afterDelete = () => {};

// onDeleted runs after a model was deleted (e.g. to show the new free space)
export function setupLocalModels({ onDeleted }) {
  afterDelete = onDeleted;
}

export async function showLocalModels() {
  const table = $('local');
  const [result, status] = await Promise.all([
    callControl('/api/models'),
    callControl('/api/status').catch(() => ({})),
  ]);
  $('localFolder').textContent = `Models folder: ${result.dir}`;
  table.innerHTML = '';
  if (result.models.length === 0) {
    table.innerHTML = '<tr><td class="hint">No models yet. Find one on the Discover tab.</td></tr>';
    return;
  }
  table.innerHTML = '<thead><tr><th>Model</th><th>Folder</th><th>Size</th><th></th></tr></thead><tbody></tbody>';
  for (const model of result.models) table.tBodies[0].appendChild(createModelRow(model, status));
}

// One model: name, folder, size, and Delete (or "Loaded" if it is running)
function createModelRow(model, status) {
  const parts = model.name.split('\\');
  const fileName = parts.pop();
  const isLoaded = status.running && status.model === fileName;
  const row = document.createElement('tr');
  row.innerHTML = '<td class="mp-local-name"></td><td class="hint"></td><td class="mp-size"></td><td class="mp-action"><button type="button"></button></td>';
  row.cells[0].textContent = fileName.replace(/\.gguf$/i, '').replace(/-00001-of-\d{5}$/, '');
  row.cells[0].title = model.path;
  row.cells[1].textContent = parts.join(' / ');
  row.cells[2].textContent = `${model.size} GB`;

  const button = row.querySelector('button');
  button.textContent = isLoaded ? 'Loaded' : 'Delete';
  button.disabled = isLoaded;
  button.title = isLoaded ? 'Eject the model in the chat window first' : 'Delete this model from the computer';
  button.onclick = async () => {
    if (!confirm(`Delete "${fileName}" (${model.size} GB) for good?\n\nThis frees the space and cannot be undone.`)) return;
    const answer = await callControl('/api/models/delete', { path: model.path }).catch((error) => ({ error: error.message }));
    if (answer.error) alert(answer.error);
    tellChatWindow('deleted');
    showLocalModels();
    afterDelete();
  };
  return row;
}
