// =====================================================================
//  Small pieces used by more than one tab of the Models window
// =====================================================================

// Tells the chat window that models were downloaded or deleted, so it
// refreshes its model picker (chat/models-button.js listens)
const chatWindow = new BroadcastChannel('llama-studio-models');
export function tellChatWindow(what) {
  chatWindow.postMessage(what);
}

// A little label, e.g. "Vision", "35B parameters", "Recommended"
export function chip(text, className = '', title = '') {
  const element = document.createElement('span');
  element.className = 'chip ' + className;
  element.textContent = text;
  if (title) element.title = title;
  return element;
}

// A line of grey text; kind 'warn' makes it orange
export function note(text, kind = '') {
  const paragraph = document.createElement('p');
  paragraph.className = 'hint mp-note ' + kind;
  paragraph.textContent = text;
  return paragraph;
}

// The version part of a file name: "Qwen3.8-27B-UD-Q4_K_XL" -> "UD-Q4_K_XL"
export function quantName(fileName) {
  const match = fileName.match(/(?:UD-)?(?:I?Q\d(?:_[A-Z0-9]+)*|MXFP4(?:_[A-Z0-9]+)*|BF16|F16|F32)$/i);
  return match ? match[0] : fileName;
}
