// =====================================================================
//  The left side (projects and chats): folding it away and back
//
//  The button at the top left, or Ctrl+B. The choice is remembered
//  ("sidebarClosed" in config/settings.json). In a narrow window the list lies
//  over the conversation, so there it starts folded away, and folds away
//  again when you click next to it.
// =====================================================================

import { $ } from './util.js';
import { getSetting, setSetting } from './settings.js';
import { newChat } from './chat-list.js';

const narrowWindow = matchMedia('(max-width: 760px)');   // the same width as in chat.css

export function setupSidebar() {
  showSidebar(!narrowWindow.matches && !getSetting('sidebarClosed'));

  $('sidebarButton').onclick = toggleSidebar;
  $('newChatSmallButton').onclick = () => newChat();
  addEventListener('keydown', (event) => {
    if (event.ctrlKey && !event.shiftKey && !event.altKey && event.key.toLowerCase() === 'b') {
      event.preventDefault();
      toggleSidebar();
    }
  });
  $('messages').addEventListener('click', () => { if (narrowWindow.matches) showSidebar(false); });
  narrowWindow.addEventListener('change', () => showSidebar(!narrowWindow.matches && !getSetting('sidebarClosed')));
}

function toggleSidebar() {
  const isClosed = document.body.classList.contains('sidebar-closed');
  showSidebar(isClosed);
  // In a narrow window it is folded away most of the time: that is not a choice to remember
  if (!narrowWindow.matches) setSetting('sidebarClosed', !isClosed);
}

function showSidebar(isOpen) {
  document.body.classList.toggle('sidebar-closed', !isOpen);
  $('sidebarButton').setAttribute('aria-expanded', String(isOpen));
}
