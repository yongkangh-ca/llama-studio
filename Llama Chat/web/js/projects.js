// =====================================================================
//  Projects: a folder of files shared by a group of chats
//
//  Each project is a folder in Llama Chat\Projects (server/Projects.ps1).
//  A chat belongs to a project when it has  project: '<name>'  (saved in
//  its chat file). In a project chat the model may read the project's
//  files (tools/file-tools.js), and files added to a message are also
//  saved into the project folder (attachments.js).
//
//  On the left: the project list. Clicking a project shows only its chats,
//  and "New chat" then starts a chat in it. Clicking it again shows all chats.
// =====================================================================

import { $, escapeHtml } from './util.js';
import { state } from './state.js';
import { callControl } from './api.js';
import { saveChat, forgetChat } from './chat-files.js';
import { showChatList, newChat, visibleChats } from './chat-list.js';
import { showMessages } from './messages.js';

const FOLDER_ICON = '<svg viewBox="0 0 24 24"><path d="M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg>';
const OPEN_ICON = '<svg viewBox="0 0 24 24"><path d="M14 3h7v7M10 14L21 3M19 14v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h5"/></svg>';
const TRASH_ICON = '<svg viewBox="0 0 24 24"><path d="M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6"/></svg>';

export function setupProjects() {
  $('newProjectButton').onclick = createProject;
}

// Reads the project list from the control server
export async function loadProjects() {
  try {
    const answer = await callControl('/api/projects');
    state.projects = answer.projects || [];
  } catch (error) {
    console.error('Could not read the projects:', error);
    state.projects = [];
  }
  // A project removed in File Explorer is no longer shown
  if (!state.projects.some((project) => project.name === state.currentProject)) state.currentProject = null;
}

// Draws the project list on the left
export function showProjectList() {
  const list = $('projectList');
  list.innerHTML = '';
  for (const project of state.projects) {
    const item = document.createElement('div');
    item.className = 'chat-item project-item' + (project.name === state.currentProject ? ' active' : '');
    item.innerHTML = `
      <span class="project-icon">${FOLDER_ICON}</span>
      <span class="name"></span>
      <span class="project-count" title="Files in the project folder">${project.files}</span>
      <button class="icon-button" data-action="open" title="Open the project folder">${OPEN_ICON}</button>
      <button class="icon-button" data-action="delete" title="Delete the project">${TRASH_ICON}</button>`;
    item.querySelector('.name').textContent = project.name;
    item.title = project.folder;

    item.onclick = () => selectProject(project.name === state.currentProject ? null : project.name);
    item.querySelector('[data-action=open]').onclick = (event) => {
      event.stopPropagation();
      callControl('/api/projects/folder', { name: project.name });
    };
    item.querySelector('[data-action=delete]').onclick = (event) => {
      event.stopPropagation();
      deleteProject(project.name);
    };
    list.appendChild(item);
  }
}

// Shows only the chats of one project (or all chats for null),
// and opens one of them: the newest, or a new empty one
async function selectProject(name) {
  state.currentProject = name;
  await loadProjects();   // the file counts may have changed
  showProjectList();
  const chats = visibleChats();
  if (name && !chats.includes(state.currentChat)) {
    if (chats.length) {
      state.currentChat = chats[0];
      showChatList();
      showMessages();
    } else {
      newChat();
    }
    return;
  }
  showChatList();
}

async function createProject() {
  const name = prompt('Name of the new project:\n\nIts files will be in Llama Chat\\Projects\\<name>.');
  if (!name || !name.trim()) return;
  const answer = await callControl('/api/projects/create', { name });
  if (answer.error) {
    alert(answer.error);
    return;
  }
  await loadProjects();
  await selectProject(answer.name);
}

async function deleteProject(name) {
  const project = state.projects.find((p) => p.name === name);
  const chats = state.chats.filter((chat) => chat.project === name);
  const question = `Delete the project "${name}"?\n\n` +
    `Its folder (${project ? project.files : 0} files) and its ${chats.length} chats go to the Recycle Bin.`;
  if (!confirm(question)) return;

  // Stop the model if it is still writing into one of these chats
  if (state.answering && chats.includes(state.answering.chat)) state.stopController.abort();

  const answer = await callControl('/api/projects/delete', { name });
  if (answer.error) {
    alert(`Could not delete the project folder:\n${answer.error}`);
    return;
  }
  for (const chat of chats) forgetChat(chat);
  state.chats = state.chats.filter((chat) => chat.project !== name);

  if (state.currentProject === name) state.currentProject = null;
  await loadProjects();
  showProjectList();
  if (!state.chats.includes(state.currentChat)) {
    state.currentChat = visibleChats()[0] || null;
    if (!state.currentChat) {
      newChat();
      return;
    }
    showMessages();
  }
  showChatList();
}

// The "Move to project" window for one chat: a project, or "No project"
export function moveChat(chat) {
  const dialog = $('moveDialog');
  $('moveChatName').textContent = chat.title;
  const options = ['<option value="">No project</option>'].concat(state.projects.map((project) =>
    `<option value="${escapeHtml(project.name)}">${escapeHtml(project.name)}</option>`));
  $('moveProject').innerHTML = options.join('');
  $('moveProject').value = chat.project || '';

  dialog.returnValue = '';
  dialog.showModal();
  dialog.addEventListener('close', () => {
    if (dialog.returnValue !== 'move') return;
    const project = $('moveProject').value;
    if (project) chat.project = project;
    else delete chat.project;
    saveChat(chat);
    showChatList();
  }, { once: true });
}

// Saves a file the user added to a message into the project folder.
// Returns the name it got there (a file with the same name is never replaced).
export async function saveFileToProject(project, file) {
  const base64 = await readAsBase64(file);
  const answer = await callControl('/api/projects/upload', { project, name: fileNameOf(file), base64 });
  if (answer.error) throw new Error(answer.error);
  return answer.name;
}

// A pasted picture has no name: "pasted image.png"
function fileNameOf(file) {
  if (file.name) return file.name;
  const extension = (file.type.split('/')[1] || 'png').replace('jpeg', 'jpg');
  return `pasted image.${extension}`;
}

// The file's bytes as base64 text, so they can be sent inside JSON
function readAsBase64(file) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result).split(',')[1] || '');
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(file);
  });
}
