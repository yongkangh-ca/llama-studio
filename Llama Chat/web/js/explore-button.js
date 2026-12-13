// =====================================================================
//  The Explore button in Llama Chat
//
//  Finding, downloading and deleting models, and installing llama.cpp,
//  happens in the other app, Llama Explore. It is a separate program, so
//  here we only open it (also by itself when llama.cpp is not installed yet,
//  so Llama Explore can install it). When you come back to this window, the
//  model list is read again, so models downloaded or deleted there show up.
// =====================================================================

import { $ } from './util.js';
import { callControl } from './api.js';
import { loadModelList } from './model-picker.js';

export function setupExploreButton() {
  $('exploreButton').onclick = openExplore;
  addEventListener('focus', () => loadModelList().catch(() => {}));

  // On a new computer llama.cpp is not installed yet: Llama Explore installs it
  callControl('/api/status').then((status) => { if (status.noEngine) openExplore(); }).catch(() => {});
}

// window\Window.ps1 opens Llama Explore for this (or brings it to the front)
export function openExplore() {
  window.open('/open-app/explore');
}
