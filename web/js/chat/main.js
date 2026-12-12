// =====================================================================
//  The chat window (index.html) - start here
//
//  Each part of the chat window lives in its own file in this folder:
//
//    state.js           what the window remembers while it runs
//    chat-files.js      saving and loading chats (one file each in data\chats)
//    chat-list.js       the chat list on the left: new, open, rename, delete
//    messages.js        showing messages and answers (long chats a part at a time;
//                       each chat reopens where you were reading)
//    conversation.js    sending a message and reading the answer as it arrives
//    editing.js         editing one of your earlier messages
//    compaction.js      auto-compact: summarizing long chats to fit the model's memory
//    attachments.js     files and pictures you add to a message
//    model-picker.js    the model list at the top, Load / Eject, status dot
//    settings.js        the Settings window and the toggles under the message box
//    engine-updates.js  llama.cpp updates (in the Settings window)
//    models-button.js   the Models button: opens the Models window (js/models-window/)
//
//  Elsewhere:
//    ../shared/   used by both windows: api.js (control server and model),
//                 util.js, format.js, markdown.js, file-reader.js
//    ../tools/    the tools the model can use (start with registry.js)
// =====================================================================

import { state } from './state.js';
import { controlFetch } from '../shared/api.js';
import { loadChats } from './chat-files.js';
import { loadSettings, setupSettingsWindow } from './settings.js';
import { loadModelList, checkStatus, startStatusChecks, setupModelPicker } from './model-picker.js';
import { newChat, showChatList, setupChatList } from './chat-list.js';
import { setupAttachments } from './attachments.js';
import { showMessages, setupEarlierMessages } from './messages.js';
import { setupMessageBox } from './conversation.js';
import { setupContextMeter } from './compaction.js';
import { setupModelsButton } from './models-button.js';
import { setupEngineUpdates } from './engine-updates.js';

// 1. Connect buttons and boxes to what they do
await loadSettings();
setupSettingsWindow();
setupModelPicker();
setupChatList();
setupAttachments();
setupMessageBox();
setupEarlierMessages();
setupContextMeter();
setupModelsButton();
setupEngineUpdates();

// 2. When the window closes, tell the control server so it can shut down
// ("keepalive" lets the request finish even though the page is going away)
addEventListener('pagehide', () => controlFetch('/api/closing', undefined, { keepalive: true }));

// 3. Show your chats first, so they appear even if the control server has a problem
state.chats = await loadChats();
state.currentChat = state.chats[0] || null;
if (state.currentChat) {
  showChatList();
  showMessages();
} else {
  newChat();
}

// 4. Fill the model list and start checking the model's status
try {
  await loadModelList();
} catch {
  // The control server is not answering; checkStatus() shows that as a red dot
}
await checkStatus();
startStatusChecks();
