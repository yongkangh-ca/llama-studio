// =====================================================================
//  llama.cpp updates: the "llama.cpp" part of the Settings window
//
//  The control server does the real work (server/Engine.ps1 and
//  server/jobs/UpdateEngine.ps1): it asks GitHub for the newest build, downloads it in the
//  background, checks it and puts it next to the old one. This file shows
//  where that is, and looks for a new version once a day by itself.
//
//  On a new computer llama.cpp is not installed yet: then Settings opens
//  by itself when the app starts, with an Install button.
// =====================================================================

import { $ } from '../shared/util.js';
import { callControl } from '../shared/api.js';
import { formatBytes, timeAgo } from '../shared/format.js';

const DAY = 24 * 60 * 60 * 1000;
let watching = false;   // true while the page checks the update every second

export function setupEngineUpdates() {
  $('engineCheckButton').onclick = () => check();
  // Show the latest state whenever the Settings window opens
  $('settingsButton').addEventListener('click', () => refresh().catch(() => {}));
  // Turning on "install by itself" while a new version is waiting starts it now
  $('engineAutoInstall').addEventListener('change', () => refresh().then(installIfWanted).catch(() => {}));

  checkWhenDue(true);
  setInterval(checkWhenDue, 60 * 60 * 1000);   // the app may stay open for days
}

// Looks for a new version if the last look was more than a day ago
async function checkWhenDue(starting = false) {
  try {
    let status = await refresh();
    if (!status.current) {
      // Nothing installed yet: ask GitHub what to install, and show it
      if (!status.update && !status.latest) status = await check();
      if (starting) $('settingsButton').click();
    } else {
      const lastCheck = status.checkedAt ? Date.parse(status.checkedAt) : 0;
      if ($('engineAutoCheck').checked && Date.now() - lastCheck > DAY) status = await check();
    }
    await installIfWanted(status);
  } catch {
    // The control server is not answering: try again in an hour
  }
}

async function installIfWanted(status) {
  if (!$('engineAutoInstall').checked) return;
  const update = status.update;
  const waiting = status.newer && !update;               // a new version, not started yet
  const stopped = update && update.state === 'paused';   // e.g. the app was closed while downloading
  if (waiting || stopped) await act('update');
}

async function check() {
  $('engineCheckButton').disabled = true;
  $('engineStatus').textContent = 'Asking GitHub…';
  try {
    const status = await callControl('/api/engine/check');
    show(status);
    return status;
  } finally {
    $('engineCheckButton').disabled = false;
  }
}

async function refresh() {
  const status = await callControl('/api/engine');
  show(status);
  return status;
}

async function act(action) {
  const answer = await callControl('/api/engine/' + action).catch((error) => ({ error: error.message }));
  if (answer.error) alert(answer.error);
  await refresh();
}

// While an update runs, check on it every second
function watch() {
  if (watching) return;
  watching = true;
  const step = async () => {
    let busy = false;
    try {
      const status = await refresh();
      busy = ['downloading', 'installing', 'checking'].includes(status.update?.state);
    } catch { /* the control server is not answering */ }
    if (busy) setTimeout(step, 1000);
    else watching = false;
  };
  setTimeout(step, 1000);
}

// ---------- Showing it ----------

function show(status) {
  const { current, latest, update } = status;
  $('engineVersion').textContent = current ? `Build ${current.build} · ${describeKind(current.kind)}` : 'Not installed';
  $('engineVersion').title = current ? current.kind : '';

  const buttons = $('engineButtons');
  buttons.innerHTML = '';
  const addButton = (label, action, primary = false) => {
    const button = document.createElement('button');
    button.type = 'button';            // inside the Settings form: must not close the window
    button.textContent = label;
    if (primary) button.className = 'primary';
    button.onclick = () => { button.disabled = true; act(action).then(() => action === 'update' && watch()); };
    buttons.appendChild(button);
  };

  const bar = $('engineBar');
  bar.hidden = !update || update.state === 'done';
  if (update) bar.firstElementChild.style.width = (update.total ? (update.done / update.total) * 100 : 0).toFixed(1) + '%';

  const statusLine = $('engineStatus');
  statusLine.textContent = '';
  const badge = $('settingsBadge');
  badge.hidden = true;

  if (update) {
    const amount = `${formatBytes(update.done)} of ${formatBytes(update.total)}`;
    switch (update.state) {
      case 'downloading':
        statusLine.textContent = `Downloading build ${update.build}: ${amount}`;
        badge.hidden = false;
        badge.textContent = Math.floor((update.done / (update.total || 1)) * 100) + '%';
        watch();
        break;
      case 'installing':
        statusLine.textContent = `Unpacking build ${update.build}…`;
        watch();
        break;
      case 'checking':
        statusLine.textContent = `Checking that build ${update.build} works with your graphics card…`;
        watch();
        break;
      case 'paused':
        statusLine.textContent = `Downloading build ${update.build} stopped at ${amount}. It continues where it stopped.`;
        addButton('Continue', 'update', true);
        addButton('Cancel', 'cancel');
        break;
      case 'failed':
        statusLine.textContent = `Could not install build ${update.build}: ${update.message}`;
        addButton('Try again', 'update', true);
        addButton('Cancel', 'cancel');
        break;
      case 'done': {
        const loadedOld = status.modelUses && status.modelUses !== current.build;
        statusLine.textContent = `Build ${update.build} is installed.` +
          (loadedOld ? ' The model loaded now still runs on the old build: eject it and load it again to use the new one.'
                     : ' Models load with it from now on.');
        addButton('OK', 'clear');
        break;
      }
    }
    return;
  }

  if (!current) {
    // A new computer: llama.cpp must be installed before any model can run
    badge.hidden = false;
    badge.textContent = '!';
    if (latest) {
      statusLine.append(`Llama Studio needs llama.cpp to run models. Build ${latest.build} for ` +
        `${describeKind(latest.kind)} is ready to install (${formatBytes(latest.size)} to download). `);
      statusLine.append(link('About this build', latest.page));
      addButton('Install', 'update', true);
    } else {
      statusLine.textContent = status.error || 'Llama Studio needs llama.cpp to run models. Click "Check now" to find it.';
    }
  } else if (status.error) {
    statusLine.textContent = status.error;
  } else if (status.newer) {
    statusLine.append(`Build ${latest.build} is out (${shortDate(latest.published)}, ${formatBytes(latest.size)} to download). `);
    statusLine.append(link("What's new", latest.page));
    if (latest.kind !== current.kind) statusLine.append(` It is made for ${describeKind(latest.kind)}.`);
    addButton('Update', 'update', true);
    badge.hidden = false;
    badge.textContent = 'New';
  } else if (latest) {
    statusLine.textContent = `This is the newest version (looked ${timeAgo(status.checkedAt)}).`;
  } else if (status.checkedAt) {
    statusLine.textContent = 'GitHub has no newer build of this kind.';
  } else {
    statusLine.textContent = 'Not checked yet.';
  }
}

// "win-cuda-13.5-x64" -> "NVIDIA graphics cards (CUDA 13.5)"
function describeKind(kind) {
  const cuda = kind.match(/cuda-([\d.]+)/);
  if (cuda) return `NVIDIA, CUDA ${cuda[1]}`;
  if (kind.includes('vulkan')) return 'any graphics card (Vulkan)';
  if (kind.includes('cpu')) return 'processor only';
  return kind;
}

// Opens in your web browser (the app window sends links there)
function link(text, address) {
  const anchor = document.createElement('a');
  anchor.href = address;
  anchor.target = '_blank';
  anchor.textContent = text;
  return anchor;
}

function shortDate(iso) {
  return new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' });
}
