// =====================================================================
//  The Connection part of the page: what any other coding tool needs to use
//  this app's model (the address, the model name, the key, the context
//  length), each with a Copy button, and ready-made settings for a few tools.
//
//  llama-server speaks the OpenAI way (/v1/chat/completions), so any tool
//  that can use "an OpenAI-compatible server" works. It answers with the
//  model it has loaded, whatever model name is sent, and checks no key.
//  Filled from the model's state (main.js calls showConnection every 2 s).
// =====================================================================

import { $, copyText } from './util.js';
import { shortModelName } from './model-part.js';

const ANY_KEY = 'local';   // llama-server checks no key; some tools want one typed in

let shown = '';   // what is shown now, to redraw only when it changes

export function setupConnectionPart() {
  // One Copy button per value: data-copy names the element whose text is copied
  for (const button of document.querySelectorAll('.connection-part [data-copy]')) {
    button.onclick = () => copyText($(button.dataset.copy).textContent, button);
  }
}

export function showConnection(status) {
  if (!status.modelPort) return;
  const address = `http://127.0.0.1:${status.modelPort}/v1`;
  const model = status.ready ? shortModelName(status.model) : '';
  const context = status.ready && status.activity ? status.activity.contextSize : 0;
  const key = `${address}|${model}|${context}`;
  if (key === shown) return;
  shown = key;

  $('connAddress').textContent = address;
  $('connModel').textContent = model || 'Load a model first';
  $('connModel').classList.toggle('muted', !model);
  $('connModelCopy').disabled = !model;
  $('connKey').textContent = ANY_KEY;
  $('connContext').textContent = context ? String(context) : 'Load a model first';
  $('connContext').classList.toggle('muted', !context);
  $('connContextCopy').disabled = !context;

  // Ready-made settings, with this address and model in them
  const name = model || 'MODEL-NAME';
  $('connContinue').textContent =
`models:
  - name: ${name} (Llama Code)
    provider: openai
    model: ${name}
    apiBase: ${address}
    apiKey: ${ANY_KEY}`;
  $('connAider').textContent =
    `aider --openai-api-base ${address} --openai-api-key ${ANY_KEY} --model openai/${name}`;
  $('connQwen').textContent =
`export OPENAI_BASE_URL=${address}
export OPENAI_API_KEY=${ANY_KEY}
export OPENAI_MODEL=${name}
qwen`;
}
