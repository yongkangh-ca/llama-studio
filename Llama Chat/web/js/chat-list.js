// =====================================================================
//  The chat list on the left: new, open, rename, move to a project, delete
//
//  Two parts, in one scrolling list:
//    Projects   each project with its chats under it (drawn by projects.js)
//    Chats      the chats that are in no project
// =====================================================================

import { $, ICONS } from './util.js';
import { state } from './state.js';
import { saveChat, forgetChat } from './chat-files.js';
import { callControl } from './api.js';
import { showMessages } from './messages.js';
import { moveChat, showProjectList } from './projects.js';

const MOVE_ICON = '<svg viewBox="0 0 24 24"><path d="M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><path d="M10 13h6M13 10l3 3-3 3"/></svg>';

export function setupChatList() {
  $('newChatButton').onclick = () => newChat();

  // Opens data/chats in the file manager: one file per chat
  $('chatsFolderButton').onclick = () => callControl('/api/chats/folder', {});

  // The title at the top can be clicked to rename, too
  $('chatTitle').onclick = () => {
    if (state.currentChat) renameChat(state.currentChat, $('chatTitle'));
  };
}

// Starts a new chat, in a project if one is given (the "+" of a project, projects.js)
export function newChat(project = null) {
  // Don't pile up empty chats: reuse the current one if it has no messages
  if (state.currentChat && state.currentChat.msgs.length === 0) {
    setProject(state.currentChat, project);
    showChatList();
    $('input').focus();
    return;
  }
  state.currentChat = { id: Date.now(), title: 'New chat', msgs: [] };
  setProject(state.currentChat, project);
  state.chats.unshift(state.currentChat);
  saveChat(state.currentChat);
  showChatList();
  showMessages();
  $('input').focus();
}

// No project: no "project" in the chat's file
function setProject(chat, project) {
  if (project) chat.project = project;
  else delete chat.project;
}

export function openChat(chat) {
  if (chat === state.currentChat) return;
  state.currentChat = chat;
  showChatList();
  showMessages();
}

// Draws the whole list on the left (projects and their chats, then the other chats),
// and the title at the top
export function showChatList() {
  showProjectList();

  const list = $('chatList');
  list.innerHTML = '';
  const projectNames = new Set(state.projects.map((project) => project.name));
  // A chat whose project folder was removed in the file manager shows here too
  for (const chat of state.chats.filter((c) => !projectNames.has(c.project))) {
    list.appendChild(createChatItem(chat));
  }

  $('chatTitle').textContent = state.currentChat ? state.currentChat.title : '';
}

// One line of the list: the chat's title, and buttons that show on hover
export function createChatItem(chat) {
  const item = document.createElement('div');
  item.className = 'chat-item' + (chat === state.currentChat ? ' active' : '');
  item.innerHTML = `
    <span class="name"></span>
    <button class="icon-button" data-action="move" title="Move to a project">${MOVE_ICON}</button>
    <button class="icon-button" data-action="rename" title="Rename">${ICONS.pencil}</button>
    <button class="icon-button" data-action="delete" title="Delete">${ICONS.trash}</button>`;

  const name = item.querySelector('.name');
  name.textContent = chat.title;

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
  return item;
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
  if (!confirm(`Delete "${chat.title}"?\n\nIts file goes to the trash.`)) return;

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
