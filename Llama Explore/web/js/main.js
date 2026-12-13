// =====================================================================
//  Llama Explore (explore.html) - start here
//
//  Find models on Hugging Face, download them, delete models you no
//  longer need, and install llama.cpp, the engine that runs them.
//  Chatting with a model is the other app: Llama Chat (the Llama Chat folder).
//  Each tab has its own file:
//
//    discover.js       Discover: the model list, the chosen model, its
//                      versions (size, quality, fits this PC?) and model card
//    downloads.js      Downloads: progress, pause, continue, cancel
//    local-models.js   On this computer: your models, with Delete
//    llama-cpp.js      llama.cpp: which version runs the models; installing and updating it
//    common.js         small pieces used by more than one tab
//
//  The control server does the real work, in this app's server folder:
//  HuggingFace.ps1, ModelDownloads.ps1, EngineUpdates.ps1. These files only
//  show things and send clicks. api.js, app-alive.js, util.js, format.js and markdown.js are
//  copies of the same files in Llama Chat (keep them the same).
// =====================================================================

import { $ } from './util.js';
import { callControl } from './api.js';
import { formatBytes } from './format.js';
import { keepAppAlive } from './app-alive.js';
import { setupDiscover, focusSearch } from './discover.js';
import { keepDownloadsUpdated, onDownloadsChanged } from './downloads.js';
import { setupLocalModels, showLocalModels } from './local-models.js';
import { setupLlamaCpp, showLlamaCpp } from './llama-cpp.js';

// Tell the control server this app is open (it stops when the window closes)
keepAppAlive();

for (const tab of document.querySelectorAll('.tab')) tab.onclick = () => showTab(tab.dataset.tab);

setupDiscover({ showDownloads: () => showTab('downloadsTab') });
setupLocalModels({ onDeleted: showHardware });   // more free space now
setupLlamaCpp({ showEngineTab: () => showTab('engineTab') });

// When a download finishes, show it on "On this computer" (Llama Chat finds it by
// itself: it reads the models folder again when you go back to its window)
onDownloadsChanged((downloads, finishedNow) => {
  if (finishedNow && !$('localTab').hidden) showLocalModels();
});

showHardware();
keepDownloadsUpdated();

function showTab(id) {
  for (const tab of document.querySelectorAll('.tab')) {
    tab.classList.toggle('active', tab.dataset.tab === id);
    $(tab.dataset.tab).hidden = tab.dataset.tab !== id;
  }
  if (id === 'localTab') showLocalModels();
  if (id === 'engineTab') showLlamaCpp();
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
