// =====================================================================
//  The Downloads tab: progress, pause, continue, cancel
//
//  Downloads run in the control server's background processes
//  (server/ModelDownloads.ps1); this file asks how far they are and shows it.
//  Other parts of the window can listen for changes (onDownloadsChanged),
//  e.g. the version buttons on the Discover tab show "Downloading 45%".
// =====================================================================

import { $ } from '../shared/util.js';
import { callControl } from '../shared/api.js';
import { formatBytes } from '../shared/format.js';
import { note, quantName } from './common.js';

let downloads = [];       // the latest list from the server
const lastState = {};     // download id -> its state last time, to notice when one finishes
const listeners = [];

// listener(downloads, finishedNow) runs after every check
export function onDownloadsChanged(listener) {
  listeners.push(listener);
}

export function getDownloads() {
  return downloads;
}

// Checks every 1.5 seconds while a download runs, otherwise every 5
export function keepDownloadsUpdated() {
  const check = async () => {
    let busy = false;
    try { busy = await refreshDownloads(); } catch { /* the control server is not answering */ }
    setTimeout(check, busy ? 1500 : 5000);
  };
  check();
}

// Asks the server and shows the list; returns true if a download is running
export async function refreshDownloads() {
  downloads = (await callControl('/api/downloads')).downloads;

  let finishedNow = false;
  for (const download of downloads) {
    if (download.state === 'done' && lastState[download.id] && lastState[download.id] !== 'done') finishedNow = true;
    lastState[download.id] = download.state;
  }

  showDownloads();
  const waiting = downloads.filter((d) => d.state !== 'done').length;
  $('downloadsBadge').hidden = waiting === 0;
  $('downloadsBadge').textContent = waiting;
  for (const listener of listeners) listener(downloads, finishedNow);
  return downloads.some((d) => d.state === 'downloading');
}

function showDownloads() {
  const list = $('downloads');
  list.innerHTML = '';
  if (downloads.length === 0) list.append(note('No downloads. Find a model on the Discover tab and pick a version.'));
  for (const download of downloads) list.appendChild(createDownloadView(download));
}

// One download: name, progress bar, what is happening, and its buttons
function createDownloadView(download) {
  const item = document.createElement('div');
  item.className = 'download';
  item.innerHTML = `
    <div class="download-top"><b></b><span class="hint repo"></span><span class="download-buttons"></span></div>
    <div class="bar"><div></div></div>
    <div class="hint info"></div>`;
  item.querySelector('b').textContent = quantName(download.version);
  item.querySelector('b').title = download.version;
  item.querySelector('.repo').textContent = download.repo;

  const share = download.total ? download.done / download.total : 0;
  item.querySelector('.bar > div').style.width = (share * 100).toFixed(1) + '%';
  item.querySelector('.bar').classList.toggle('finished', download.state === 'done');
  item.querySelector('.info').textContent = describeDownload(download);

  const buttons = item.querySelector('.download-buttons');
  const addButton = (label, action) => {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = label;
    button.onclick = async () => {
      button.disabled = true;
      await callControl('/api/downloads/' + action, { id: download.id }).catch(() => {});
      refreshDownloads();
    };
    buttons.appendChild(button);
  };
  if (download.state === 'downloading') addButton('Pause', 'pause');
  if (download.state === 'paused') addButton('Continue', 'resume');
  if (download.state === 'failed') addButton('Try again', 'resume');
  if (download.state === 'done') addButton('OK', 'clear');
  else addButton('Cancel', 'cancel');
  return item;
}

// e.g. "12.3 GB of 21.5 GB · 48.2 MB/s · about 3 min left"
function describeDownload(download) {
  const amount = `${formatBytes(download.done)} of ${formatBytes(download.total)}`;
  if (download.state === 'done') return `Finished: ${formatBytes(download.total)}. It is in the model list of the chat window now.`;
  if (download.state === 'failed') return `${amount} · ${download.message}`;
  if (download.state === 'paused') return `${amount} · paused (continues where it stopped)`;
  if (download.speed < 100 * 1024) return `${amount} · starting…`;   // too slow to measure yet
  const secondsLeft = (download.total - download.done) / download.speed;
  const timeLeft = secondsLeft < 90 ? `${Math.ceil(secondsLeft)} s` : `${Math.ceil(secondsLeft / 60)} min`;
  return `${amount} · ${(download.speed / 1024 / 1024).toFixed(1)} MB/s · about ${timeLeft} left`;
}
