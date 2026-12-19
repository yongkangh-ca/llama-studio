// =====================================================================
//  Talking to the control server (shared/server/Server.ps1), on the same address
//  as this page. Shared by every app (shared\web, served as if in the app's web folder).
//  Llama Chat talks to the model in model-api.js.
// =====================================================================

// Sends a request to the control server. It accepts only POST requests with this
// header, so a picture or link in a model's answer can't trigger anything there.
export function controlFetch(path, body, extraOptions = {}) {
  return fetch(path, { method: 'POST', headers: { 'X-Llama-Studio': '1' }, body, ...extraOptions });
}

// Talk to the control server and read its JSON answer. "data" is sent along, if given.
export async function callControl(path, data) {
  const response = await controlFetch(path, data ? JSON.stringify(data) : undefined);
  return response.json();
}

// Asks the control server to download a web page (the browser isn't allowed to).
// Returns { status, url, type, html }.
export async function downloadPage(url, form) {
  const page = await callControl('/api/fetch', { url, form });
  if (page.error) throw new Error(page.error);
  return page;
}
