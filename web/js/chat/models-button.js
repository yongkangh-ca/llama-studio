// =====================================================================
//  The Models button in the chat window
//
//  Finding, downloading and deleting models happens in a window of its own
//  (models.html, run by js/models-window/). Here we only open that window, show
//  download progress next to the button, and refresh the model picker when
//  a model was downloaded or deleted.
// =====================================================================

import { $ } from '../shared/util.js';
import { callControl } from '../shared/api.js';
import { loadModelList } from './model-picker.js';

const lastState = {};   // download id -> its state last time, to notice when one finishes

export function setupModelsButton() {
  // In the app, Window.ps1 shows this in its own window (as big as this one)
  $('hubButton').onclick = () => window.open('models.html', 'models');

  // The Models window says when models were downloaded or deleted
  new BroadcastChannel('llama-studio-models').onmessage = () => loadModelList().catch(() => {});

  keepBadgeUpdated();
}

// Checks the downloads every 2 seconds while one is running, otherwise every 10
// seconds (downloads can also be started in the Models window, or after a restart)
function keepBadgeUpdated() {
  const check = async () => {
    let busy = false;
    try { busy = await refreshBadge(); } catch { /* the control server is not answering */ }
    setTimeout(check, busy ? 2000 : 10000);
  };
  check();
}

async function refreshBadge() {
  const { downloads } = await callControl('/api/downloads');

  for (const download of downloads) {
    const finishedNow = download.state === 'done' && lastState[download.id] && lastState[download.id] !== 'done';
    lastState[download.id] = download.state;
    if (finishedNow) await loadModelList();
  }

  const running = downloads.filter((d) => d.state === 'downloading');
  const badge = $('hubBadge');
  badge.hidden = running.length === 0;
  if (running.length) {
    const done = running.reduce((sum, d) => sum + d.done, 0);
    const total = running.reduce((sum, d) => sum + d.total, 0);
    badge.textContent = Math.floor((done / total) * 100) + '%';
  }
  return running.length > 0;
}
