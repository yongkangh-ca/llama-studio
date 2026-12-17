// =====================================================================
//  The chat list on the left: new, open, rename, move to a project, delete
//  With a project selected (projects.js), only that project's chats are shown.
// =====================================================================

import { $, ICONS } from './util.js';
import { state } from './state.js';
import { saveChat, forgetChat } from './chat-files.js';
import { callControl } from './api.js';
import { showMessages } from './messages.js';
import { moveChat } from './projects.js';

const MOVE_ICON = '<svg viewBox="0 0 24 24"><path d="M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><path d="M10 13h6M13 10l3 3-3 3"/></svg>';

// The chats shown in the list: those of the selected project, or all of them
export function visibleChats() {
  if (!state.currentProject) return state.chats;
  return state.chats.filter((chat) => chat.project === state.currentProject);
}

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
    setProject(state.currentChat, state.currentProject);
    showChatList();
    $('input').focus();
    return;
  }
  state.currentChat = { id: Date.now(), title: 'New chat', msgs: [] };
  setProject(state.currentChat, state.currentProject);
  state.chats.unshift(state.currentChat);
  saveChat(state.currentChat);
  showChatList();
  showMessages();
  $('input').focus();
}

// A new chat starts in the selected project (none: no "project" in its file)
function setProject(chat, project) {
  if (project) chat.project = project;
  else delete chat.project;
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

  $('chatListLabel').textContent = state.currentProject ? `Chats in ${state.currentProject}` : 'Chats';

  for (const chat of visibleChats()) {
    const item = document.createElement('div');
    item.className = 'chat-item' + (chat === state.currentChat ? ' active' : '');
    item.innerHTML = `
      <span class="name"></span>
      <span class="project-tag"></span>
      <button class="icon-button" data-action="move" title="Move to a project">${MOVE_ICON}</button>
      <button class="icon-button" data-action="rename" title="Rename">${ICONS.pencil}</button>
      <button class="icon-button" data-action="delete" title="Delete">${ICONS.trash}</button>`;

    const name = item.querySelector('.name');
    name.textContent = chat.title;
    // In the list of all chats, a chat in a project shows the project's name
    const tag = item.querySelector('.project-tag');
    if (chat.project && !state.currentProject) tag.textContent = chat.project;
    else tag.remove();

    item.onclick = () => openChat(chat);
    item.ondblclick = () => renameChat(chat, name);
    item.querySelector('[data-action=move]').onclick = (event) => {
      event.stopPropagation();
      moveChat(chat);
    };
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

  if (state.currentChat === chat) state.currentChat = visibleChats()[0] || null;
  if (state.currentChat) {
    showChatList();
    showMessages();
  } else {
    newChat();
  }
}
