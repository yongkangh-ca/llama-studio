// =====================================================================
//  Llama Chat (chat.html) - start here
//
//  Loading a model and chatting with it. Finding, downloading and deleting
//  models, and installing llama.cpp, is the other app: Llama Explore
//  (the Llama Explore folder).
//
//  Each part of the chat window lives in its own file in this folder:
//
//    config.js          the config folder's ports and limits (/api/config; a copy in Llama Code)
//    state.js           what the window remembers while it runs
//    chat-files.js      saving and loading chats (one file each in data/chats)
//    chat-list.js       the chat list on the left: new, open, rename, move, delete
//    sidebar.js         folding the left side away and back
//    projects.js        projects: a folder of files shared by a group of chats (Llama Chat/Projects)
//    messages.js        showing messages and answers (long chats a part at a time;
//                       each chat reopens where you were reading)
//    conversation.js    sending a message and reading the answer as it arrives
//    editing.js         editing one of your earlier messages
//    compaction.js      auto-compact: summarizing long chats to fit the model's memory
//    attachments.js     files and pictures you add to a message
//    model-picker.js    the model's name and list in the message box, Load / Eject, status dot
//    model-api.js       talking to the model (llama-server, port 8080)
//    settings.js        the Settings window and the toggles under the message box
//    explore-button.js  the Explore button: opens Llama Explore
//
//    file-reader.js     reading an attached file: text or picture (PDF, Word, text, images)
//    tools/             the tools the model can use (start with registry.js)
//
//  Copies of the same files are in the other apps (keep them the same):
//    api.js             talking to the control server
//    util.js, format.js, markdown.js   small helpers; Markdown -> safe HTML
// =====================================================================

import { loadConfig } from './config.js';
import { state } from './state.js';
import { loadChats } from './chat-files.js';
import { loadSettings, setupSettingsWindow } from './settings.js';
import { loadModelList, checkStatus, startStatusChecks, setupModelPicker } from './model-picker.js';
import { newChat, showChatList, setupChatList } from './chat-list.js';
import { setupProjects, loadProjects, showProjectList } from './projects.js';
import { setupAttachments } from './attachments.js';
import { showMessages, setupEarlierMessages } from './messages.js';
import { setupMessageBox } from './conversation.js';
import { setupContextMeter } from './compaction.js';
import { setupExploreButton } from './explore-button.js';
import { setupSidebar } from './sidebar.js';

// 1. Connect buttons and boxes to what they do
await loadConfig();     // first: other parts use its limits and the model port (config\)
await loadSettings();
setupSettingsWindow();
setupModelPicker();
setupSidebar();
setupChatList();
setupProjects();
setupAttachments();
setupMessageBox();
setupEarlierMessages();
setupContextMeter();
setupExploreButton();

// 2. Show your chats first, so they appear even if the control server has a problem
await loadProjects();
showProjectList();
state.chats = await loadChats();
state.currentChat = state.chats[0] || null;
if (state.currentChat) {
  showChatList();
  showMessages();
} else {
  newChat();
}

// 3. Fill the model list and start checking the model's status
try {
  await loadModelList();
} catch {
  // The control server is not answering; checkStatus() shows that as a red dot
}
await checkStatus();
startStatusChecks();
