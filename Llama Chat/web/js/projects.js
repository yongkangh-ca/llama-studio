// =====================================================================
//  Projects: a folder of files shared by a group of chats
//
//  Each project is a folder in Llama Chat\Projects (server/Projects.ps1).
//  A chat belongs to a project when it has  project: '<name>'  (saved in
//  its chat file). In a project chat the model may read the project's
//  files (tools/file-tools.js), and files added to a message are also
//  saved into the project folder (attachments.js).
//
//  On the left, each project is a heading with its chats under it, as a tree.
//  Clicking the heading folds the project away or opens it again; at most
//  CHATS_SHOWN chats are shown until "View all" is clicked. The chats that are
//  in no project are listed below, under "Chats" (chat-list.js).
// =====================================================================

import { $, escapeHtml } from './util.js';
import { state } from './state.js';
import { callControl } from './api.js';
import { saveChat, forgetChat } from './chat-files.js';
import { showChatList, newChat, createChatItem } from './chat-list.js';
import { showMessages } from './messages.js';

const CHATS_SHOWN = 10;   // a project shows this many chats until "View all" is clicked

const FOLDER_ICON = '<svg viewBox="0 0 24 24"><path d="M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg>';
const PLUS_ICON = '<svg viewBox="0 0 24 24"><path d="M12 5v14M5 12h14"/></svg>';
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
}

// Draws every project with its chats under it (called by showChatList)
export function showProjectList() {
  const list = $('projectList');
  list.innerHTML = '';
  for (const project of state.projects) {
    const chats = state.chats.filter((chat) => chat.project === project.name);
    const group = document.createElement('div');
    group.className = 'project-group';
    group.appendChild(createProjectHeading(project));
    if (!state.closedProjects.has(project.name)) group.appendChild(createProjectChats(project, chats));
    list.appendChild(group);
  }
}

// The project's heading: its name; on hover, "new chat here", "open folder", "delete"
function createProjectHeading(project) {
  const heading = document.createElement('div');
  heading.className = 'chat-item project-heading' + (state.closedProjects.has(project.name) ? ' closed' : '');
  heading.innerHTML = `
    <span class="project-icon">${FOLDER_ICON}</span>
    <span class="name"></span>
    <button class="icon-button" data-action="new" title="New chat in this project">${PLUS_ICON}</button>
    <button class="icon-button" data-action="open" title="Open the project folder">${OPEN_ICON}</button>
    <button class="icon-button" data-action="delete" title="Delete the project">${TRASH_ICON}</button>`;
  heading.querySelector('.name').textContent = project.name;
  heading.title = `${project.folder}\n${project.files} files`;

  // Clicking the heading folds the project's chats away, or shows them again
  heading.onclick = () => {
    if (state.closedProjects.has(project.name)) state.closedProjects.delete(project.name);
    else state.closedProjects.add(project.name);
    showProjectList();
  };
  heading.querySelector('[data-action=new]').onclick = (event) => {
    event.stopPropagation();
    state.closedProjects.delete(project.name);
    newChat(project.name);
  };
  heading.querySelector('[data-action=open]').onclick = (event) => {
    event.stopPropagation();
    callControl('/api/projects/folder', { name: project.name });
  };
  heading.querySelector('[data-action=delete]').onclick = (event) => {
    event.stopPropagation();
    deleteProject(project.name);
  };
  return heading;
}

// The project's chats, indented under its heading, with "View all" when there are many
function createProjectChats(project, chats) {
  const box = document.createElement('div');
  box.className = 'project-chats';
  if (chats.length === 0) {
    const empty = document.createElement('div');
    empty.className = 'project-note';
    empty.textContent = 'No chats yet';
    box.appendChild(empty);
    return box;
  }

  const showAll = state.fullyShownProjects.has(project.name);
  // The open chat is always shown, even if it is not among the newest
  let shown = showAll ? chats : chats.slice(0, CHATS_SHOWN);
  if (!shown.includes(state.currentChat) && chats.includes(state.currentChat)) shown = shown.concat(state.currentChat);
  for (const chat of shown) box.appendChild(createChatItem(chat));

  if (chats.length > CHATS_SHOWN) {
    const more = document.createElement('div');
    more.className = 'project-note view-all';
    more.textContent = showAll ? 'Show less' : 'View all';
    more.onclick = () => {
      if (showAll) state.fullyShownProjects.delete(project.name);
      else state.fullyShownProjects.add(project.name);
      showProjectList();
    };
    box.appendChild(more);
  }
  return box;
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
  newChat(answer.name);   // start right away with a chat in the new project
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

  await loadProjects();
  if (!state.chats.includes(state.currentChat)) {
    state.currentChat = state.chats[0] || null;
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
