// =====================================================================
//  Editing one of your earlier messages
//
//  Clicking "Edit" turns the message into a text box. Sending it removes
//  everything after that message, and the model answers again.
//  (Sending without changes = ask the model to answer again.)
// =====================================================================

import { state } from './state.js';
import { saveChat } from './chat-files.js';
import { showChatList } from './chat-list.js';
import { showMessages } from './messages.js';
import { replyTo } from './conversation.js';

export function startEditing(msg, view) {
  if (state.stopController) {
    return alert('Please wait until the current answer is finished, or stop it first.');
  }
  if (view.querySelector('.editor')) return;   // already editing

  const editor = document.createElement('div');
  editor.className = 'editor';
  editor.innerHTML = `
    <textarea rows="3" writingsuggestions="false"></textarea>
    <div class="editor-row">
      <span class="hint">Sending replaces everything after this message.</span>
      <button data-action="cancel">Cancel</button>
      <button data-action="send" class="primary">Send</button>
    </div>`;

  const box = editor.querySelector('textarea');
  box.value = msg.content;
  view.classList.add('editing');   // hides the bubble and its buttons (see css/chat.css)
  view.appendChild(editor);

  // Make the box as tall as its text
  const fitHeight = () => {
    box.style.height = 'auto';
    box.style.height = Math.min(box.scrollHeight, 400) + 'px';
  };
  fitHeight();
  box.oninput = fitHeight;
  box.focus();
  box.setSelectionRange(box.value.length, box.value.length);

  const cancel = () => {
    editor.remove();
    view.classList.remove('editing');
  };
  const send = () => {
    if (!state.status.ready) return alert('Load a model first.');
    if (state.stopController) return alert('Please wait until the current answer is finished.');
    const text = box.value.trim();
    if (!text && !(msg.attachments && msg.attachments.length)) return;
    sendEdited(msg, text);
  };

  editor.querySelector('[data-action=cancel]').onclick = cancel;
  editor.querySelector('[data-action=send]').onclick = send;
  box.onkeydown = (event) => {
    // Same keys as the message box: Enter sends, Shift+Enter new line; Escape cancels
    if (event.key === 'Escape') cancel();
    if (event.key === 'Enter' && !event.shiftKey && !event.isComposing) {
      event.preventDefault();
      send();
    }
  };
}

function sendEdited(msg, text) {
  const chat = state.currentChat;
  const index = chat.msgs.indexOf(msg);
  if (index === -1) return;

  msg.content = text;
  chat.msgs.length = index + 1;   // remove every message after this one

  // If this message was already summarized, the summary describes the old version: drop it
  if (chat.summary && chat.summary.upTo > index) chat.summary = null;
  chat.contextUsed = null;        // the chat changed, so the last measurement is out of date

  if (index === 0 && !chat.renamed) {
    chat.title = (text || msg.attachments[0].name).slice(0, 40);
  }
  saveChat(chat);
  showChatList();
  showMessages();
  replyTo(chat);
}
