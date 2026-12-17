// =====================================================================
//  Files and pictures you attach (button, Ctrl+V, or drag and drop)
//
//  Pictures are sent to the model as images (needs a model that can see).
//  PDF, Word and text files are turned into plain text first, and that
//  text is put in front of your message. (Reading: file-reader.js)
//  In a project chat, a copy of each file also goes into the project folder.
// =====================================================================

import { $, ICONS } from './util.js';
import { formatBytes } from './format.js';
import { readFile } from './file-reader.js';
import { state } from './state.js';
import { saveFileToProject, loadProjects, showProjectList } from './projects.js';

export function setupAttachments() {
  // The paperclip button opens the normal "choose files" window
  $('attachButton').onclick = () => $('fileInput').click();
  $('fileInput').onchange = () => {
    addFiles([...$('fileInput').files]);
    $('fileInput').value = '';   // so the same file can be picked again later
  };

  // Pasting a screenshot (Ctrl+V) adds it as a picture.
  // If the clipboard also holds text (e.g. copied from Word), paste the text as usual.
  $('input').onpaste = (event) => {
    const files = [...event.clipboardData.files];
    const hasText = event.clipboardData.getData('text/plain').trim() !== '';
    if (files.length && !hasText) {
      event.preventDefault();
      addFiles(files);
    }
  };

  // Dragging files anywhere onto the window
  document.addEventListener('dragover', (event) => {
    event.preventDefault();
    $('composerBox').classList.add('drop');
  });
  document.addEventListener('dragleave', (event) => {
    if (!event.relatedTarget) $('composerBox').classList.remove('drop');   // left the window
  });
  document.addEventListener('drop', (event) => {
    event.preventDefault();
    $('composerBox').classList.remove('drop');
    addFiles([...event.dataTransfer.files]);
  });
}

// Adds files to the message box, reading each one.
// In a project chat, each file is also saved into the project folder,
// so the project's other chats can read it later (projects.js).
async function addFiles(files) {
  const project = state.currentChat && state.currentChat.project;
  for (const file of files) {
    const item = { name: file.name || 'pasted image', size: file.size, busy: true };
    state.pendingFiles.push(item);
    showPendingFiles();
    try {
      Object.assign(item, await readFile(file));   // adds "type" and "text" or "dataUrl"
      item.busy = false;
    } catch (error) {
      state.pendingFiles = state.pendingFiles.filter((f) => f !== item);
      alert(`Could not add "${item.name}":\n${error.message}`);
    }
    showPendingFiles();
    if (project) await saveToProject(project, file);
  }
}

// The file stays attached to the message even if saving it into the project fails
async function saveToProject(project, file) {
  try {
    await saveFileToProject(project, file);
    await loadProjects();   // its file count changed
    showProjectList();
  } catch (error) {
    alert(`"${file.name || 'pasted image'}" is attached, but could not be saved in the project "${project}":\n${error.message}`);
  }
}

// Draws the files waiting in the message box, each with an "×" to remove it
export function showPendingFiles() {
  const box = $('attachments');
  box.hidden = state.pendingFiles.length === 0;
  box.innerHTML = '';

  for (const file of state.pendingFiles) {
    const chip = createFileChip(file);
    const remove = document.createElement('button');
    remove.className = 'remove-file';
    remove.textContent = '×';
    remove.title = 'Remove';
    remove.onclick = () => {
      state.pendingFiles = state.pendingFiles.filter((f) => f !== file);
      showPendingFiles();
    };
    chip.appendChild(remove);
    box.appendChild(chip);
  }
}

// A small preview of one file: a thumbnail for pictures, name + size for other files
export function createFileChip(file) {
  const chip = document.createElement('div');

  if (file.type === 'image') {
    chip.className = 'image-chip';
    const image = document.createElement('img');
    image.src = file.dataUrl;
    image.title = file.name;
    chip.appendChild(image);
    return chip;
  }

  chip.className = 'file-chip' + (file.busy ? ' busy' : '');
  chip.innerHTML = `${ICONS.file}<span class="file-name"></span><span class="file-size"></span>`;
  chip.querySelector('.file-name').textContent = file.name;
  chip.querySelector('.file-size').textContent = file.busy ? 'reading…' : formatBytes(file.size);
  chip.title = file.name;
  return chip;
}
