// =====================================================================
//  The Explore button in Llama Chat
//
//  Finding, downloading and deleting models, and installing llama.cpp,
//  happens in the other app, Llama Explore (Llama Explore\web).
//  Here we only open it, show news on the button (download progress, a new
//  llama.cpp), and refresh the model picker when models came or went.
// =====================================================================

import { $ } from '/shared/js/util.js';
import { callControl } from '/shared/js/api.js';
import { loadModelList } from './model-picker.js';

const HOUR = 60 * 60 * 1000;
const lastState = {};   // download id -> its state last time, to notice when one finishes

export function setupExploreButton() {
  // In the app, Window.ps1 opens Llama Explore for this (or brings it to the front)
  $('exploreButton').onclick = openExplore;

  // Llama Explore says when models were downloaded or deleted. Coming back to
  // this window also refreshes the list, in case that message did not arrive.
  new BroadcastChannel('llama-studio-models').onmessage = () => loadModelList().catch(() => {});
  addEventListener('focus', () => loadModelList().catch(() => {}));

  startWithEngineCheck();
  keepBadgeUpdated();
}

function openExplore() {
  window.open('/explore/explore.html', 'explore');
}

// Looks for a new llama.cpp once a day (the control server decides when).
// On a new computer, where llama.cpp is not installed yet, Llama Explore opens
// by itself: it shows how to install it.
async function startWithEngineCheck() {
  try {
    const engine = await callControl('/api/engine/due');
    if (!engine.current) openExplore();
  } catch { /* the control server is not answering */ }
  setInterval(() => callControl('/api/engine/due').catch(() => {}), HOUR);   // the app may stay open for days
}

// Checks every 2 seconds while something downloads, otherwise every 10 seconds
// (downloads are started in Llama Explore, or continue after a restart)
function keepBadgeUpdated() {
  const check = async () => {
    let busy = false;
    try { busy = await refreshBadge(); } catch { /* the control server is not answering */ }
    setTimeout(check, busy ? 2000 : 10000);
  };
  check();
}

// The badge on the button shows the most important news. Returns true while something downloads.
async function refreshBadge() {
  const [{ downloads }, engine] = await Promise.all([callControl('/api/downloads'), callControl('/api/engine')]);

  for (const download of downloads) {
    const finishedNow = download.state === 'done' && lastState[download.id] && lastState[download.id] !== 'done';
    lastState[download.id] = download.state;
    if (finishedNow) await loadModelList();
  }

  const running = downloads.filter((d) => d.state === 'downloading');
  const update = engine.update;
  const engineDownloading = update && update.state === 'downloading';
  let text = '';
  let tip = 'Open Llama Explore: find, download and delete models, install llama.cpp';

  if (running.length) {
    const done = running.reduce((sum, d) => sum + d.done, 0);
    const total = running.reduce((sum, d) => sum + d.total, 0);
    text = percent(done, total);
    tip = `Downloading ${running.length === 1 ? 'a model' : running.length + ' models'}`;
  } else if (engineDownloading) {
    text = percent(update.done, update.total);
    tip = `Downloading llama.cpp build ${update.build}`;
  } else if (!engine.current) {
    text = '!';
    tip = 'llama.cpp is not installed yet: install it in Llama Explore';
  } else if (engine.newer && !update) {
    text = 'New';
    tip = `llama.cpp build ${engine.latest.build} is out: update it in Llama Explore`;
  }

  const badge = $('exploreBadge');
  badge.hidden = !text;
  badge.textContent = text;
  $('exploreButton').title = tip;
  return running.length > 0 || engineDownloading;
}

function percent(done, total) {
  return Math.floor((done / (total || 1)) * 100) + '%';
}
