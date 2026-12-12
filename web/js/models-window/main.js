// =====================================================================
//  The Models window (models.html) - start here
//
//  Find models on Hugging Face, download them, delete models you no
//  longer need. Each tab has its own file:
//
//    discover.js       Discover: the model list, the chosen model, its
//                      versions (size, quality, fits this PC?) and model card
//    downloads.js      Downloads: progress, pause, continue, cancel
//    local-models.js   On this computer: your models, with Delete
//    common.js         small pieces used by more than one tab
//
//  The control server does the real work (server/HuggingFace.ps1 and
//  server/ModelDownloads.ps1). These files only show things and send clicks.
// =====================================================================

import { $ } from '../shared/util.js';
import { callControl } from '../shared/api.js';
import { formatBytes } from '../shared/format.js';
import { setupDiscover, focusSearch } from './discover.js';
import { keepDownloadsUpdated, onDownloadsChanged } from './downloads.js';
import { setupLocalModels, showLocalModels } from './local-models.js';
import { tellChatWindow } from './common.js';

for (const tab of document.querySelectorAll('.tab')) tab.onclick = () => showTab(tab.dataset.tab);

setupDiscover({ showDownloads: () => showTab('downloadsTab') });
setupLocalModels({ onDeleted: showHardware });   // more free space now

// When a download finishes: tell the chat window, and show it on "On this computer"
onDownloadsChanged((downloads, finishedNow) => {
  if (!finishedNow) return;
  tellChatWindow('downloaded');
  if (!$('localTab').hidden) showLocalModels();
});

// Esc closes this window
addEventListener('keydown', (event) => {
  if (event.key === 'Escape' && !event.target.matches('input')) window.close();
});

showHardware();
keepDownloadsUpdated();

function showTab(id) {
  for (const tab of document.querySelectorAll('.tab')) {
    tab.classList.toggle('active', tab.dataset.tab === id);
    $(tab.dataset.tab).hidden = tab.dataset.tab !== id;
  }
  if (id === 'localTab') showLocalModels();
  if (id === 'discoverTab') focusSearch();
}

// Top right: graphics card, memory, free space on the models drive
async function showHardware() {
  try {
    const pc = await callControl('/api/hub/hardware');
    const gpu = pc.vram ? `${pc.gpu.replace(/^NVIDIA (GeForce )?/, '')} · ${formatBytes(pc.vram)} graphics memory` : 'No NVIDIA graphics card found';
    $('hardware').textContent = `${gpu} · ${formatBytes(pc.ram)} memory · ${formatBytes(pc.freeDisk)} free`;
  } catch { /* not important */ }
}
