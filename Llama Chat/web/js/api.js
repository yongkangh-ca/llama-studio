// =====================================================================
//  Talking to the two local servers:
//    - the control server (server/Server.ps1), on the same address as this page
//    - llama-server.exe, which runs the model, on port 8080
//      (Llama Chat's "modelPort" in app.json: change both together)
// =====================================================================

const MODEL_URL = 'http://127.0.0.1:8080';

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

// Sends a chat request to the model. The answer arrives in small pieces;
// each piece is passed to onData as soon as it arrives.
export async function streamChat(request, signal, onData) {
  const response = await fetch(MODEL_URL + '/v1/chat/completions', {
    method: 'POST',
    signal: signal,
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ...request, stream: true }),
  });
  if (!response.ok) {
    const message = readErrorMessage(await response.text());
    const error = new Error(message);
    // "Too long for the model's memory" errors are marked, so the app can summarize and retry
    error.contextFull = /context/i.test(message);
    throw error;
  }
  await readStream(response, onData);
}

// How many tokens the loaded model can hold at once
export async function getContextSize() {
  const response = await fetch(MODEL_URL + '/props');
  const info = await response.json();
  return info.default_generation_settings.n_ctx;
}

// The pieces come as lines like:
//   data: {"choices":[{"delta":{"content":"Hel"}}]}
async function readStream(response, onData) {
  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  let unfinishedLine = '';

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;

    unfinishedLine += decoder.decode(value, { stream: true });
    const lines = unfinishedLine.split('\n');
    unfinishedLine = lines.pop();   // the last line may be cut off; finish it next time

    for (const line of lines) {
      if (!line.startsWith('data: ') || line.includes('[DONE]')) continue;
      let data;
      try { data = JSON.parse(line.slice(6)); } catch { continue; }
      if (data.error) throw new Error(data.error.message || 'The model reported an error');
      onData(data);
    }
  }
}

// Takes the message out of llama-server's error reply
function readErrorMessage(text) {
  try {
    return JSON.parse(text).error.message;
  } catch {
    return text;
  }
}
