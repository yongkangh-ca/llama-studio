// =====================================================================
//  Talking to the model: llama-server.exe, on port 8080
//
//  Llama Chat only. The port is Llama Chat's "modelPort" in config\app.json
//  (modelUrl() in config.js reads it); it is also in "pageMayConnectTo" there,
//  which lets the page talk to it. Change both together.
//  Talking to the control server is in api.js (a copy in every app).
// =====================================================================

import { modelUrl } from './config.js';

// Sends a chat request to the model. The answer arrives in small pieces;
// each piece is passed to onData as soon as it arrives.
export async function streamChat(request, signal, onData) {
  const response = await fetch(modelUrl() + '/v1/chat/completions', {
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
  const response = await fetch(modelUrl() + '/props');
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
