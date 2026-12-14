// =====================================================================
//  The app's config folder, as the page needs it: the ports from
//  config\app.json and the numbers in config\limits.json. Asked once from
//  the control server (/api/config, in server/Server.ps1) when the page
//  starts: main.js waits for loadConfig() before anything else.
//  The same file is in Llama Chat and Llama Code (a copy).
// =====================================================================

import { callControl } from './api.js';

let config = null;

export async function loadConfig() {
  config = await callControl('/api/config');
}

// A number from config\limits.json, e.g. limit('keepRequests') -> 50.
// A name that is not there throws: a typo must not pass unseen.
export function limit(name) {
  if (!config) throw new Error('loadConfig() has not run yet');
  if (!(name in config.limits)) throw new Error(`config\\limits.json has no "${name}"`);
  return config.limits[name];
}

// The model's address (llama-server), from "modelPort" in config\app.json
export function modelUrl() {
  if (!config) throw new Error('loadConfig() has not run yet');
  return `http://127.0.0.1:${config.modelPort}`;
}
