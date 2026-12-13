// =====================================================================
//  The chat list on the left: new, open, rename, delete
// =====================================================================

import { $, ICONS } from '/shared/js/util.js';
import { state } from './state.js';
import { saveChat, forgetChat } from './chat-files.js';
import { callControl } from '/shared/js/api.js';
import { showMessages } from './messages.js';

export function setupChatList() {
  $('newChatButton').onclick = newChat;

  // Opens data\chats in File Explorer: one file per chat
  $('chatsFolderButton').onclick = () => callControl('/api/chats/folder', {});

  // The title at the top can be clicked to rename, too
  $('chatTitle').onclick = () => {
    if (state.currentChat) renameChat(state.currentChat, $('chatTitle'));
  };
}

export function newChat() {
  // Don't pile up empty chats: reuse the current one if it has no messages
  if (state.currentChat && state.currentChat.msgs.length === 0) {
    $('input').focus();
    return;
  }
  state.currentChat = { id: Date.now(), title: 'New chat', msgs: [] };
  state.chats.unshift(state.currentChat);
  saveChat(state.currentChat);
  showChatList();
  showMessages();
  $('input').focus();
}

function openChat(chat) {
  if (chat === state.currentChat) return;
  state.currentChat = chat;
  showChatList();
  showMessages();
}

// Draws the list of chats on the left, and the title at the top
export function showChatList() {
  const list = $('chatList');
  list.innerHTML = '';

  for (const chat of state.chats) {
    const item = document.createElement('div');
    item.className = 'chat-item' + (chat === state.currentChat ? ' active' : '');
    item.innerHTML = `
      <span class="name"></span>
      <button class="icon-button" data-action="rename" title="Rename">${ICONS.pencil}</button>
      <button class="icon-button" data-action="delete" title="Delete">${ICONS.trash}</button>`;

    const name = item.querySelector('.name');
    name.textContent = chat.title;

    item.onclick = () => openChat(chat);
    item.ondblclick = () => renameChat(chat, name);
    item.querySelector('[data-action=rename]').onclick = (event) => {
      event.stopPropagation();
      renameChat(chat, name);
    };
    item.querySelector('[data-action=delete]').onclick = (event) => {
      event.stopPropagation();
      deleteChat(chat);
    };
    list.appendChild(item);
  }

  $('chatTitle').textContent = state.currentChat ? state.currentChat.title : '';
}

// Turns a title into a text box so it can be edited.
// Enter or clicking away saves it; Escape cancels.
function renameChat(chat, titleElement) {
  if (titleElement.querySelector('input')) return;   // already editing

  const box = document.createElement('input');
  box.value = chat.title;
  titleElement.textContent = '';
  titleElement.appendChild(box);
  box.focus();
  box.select();

  // Clicks inside the box should not open the chat or start another rename
  box.onclick = (event) => event.stopPropagation();
  box.ondblclick = (event) => event.stopPropagation();

  let finished = false;
  const finish = (keepChanges) => {
    if (finished) return;
    finished = true;
    const newTitle = box.value.trim();
    if (keepChanges && newTitle) {
      chat.title = newTitle;
      chat.renamed = true;    // so the title is never replaced automatically
      saveChat(chat);
    }
    showChatList();
  };

  box.onkeydown = (event) => {
    if (event.key === 'Enter') finish(true);
    if (event.key === 'Escape') finish(false);
  };
  box.onblur = () => finish(true);
}

function deleteChat(chat) {
  if (!confirm(`Delete "${chat.title}"?\n\nIts file goes to the Recycle Bin.`)) return;

  // Stop the model if it is still writing into this chat
  if (state.answering && state.answering.chat === chat) state.stopController.abort();

  state.chats = state.chats.filter((c) => c !== chat);
  forgetChat(chat);

  if (state.currentChat === chat) state.currentChat = state.chats[0] || null;
  if (state.currentChat) {
    showChatList();
    showMessages();
  } else {
    newChat();
  }
}
