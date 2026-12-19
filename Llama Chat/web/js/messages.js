// =====================================================================
//  Showing messages: your messages (with files), and the model's answers
//  (thinking, tools used, the answer, speed)
// =====================================================================

import { $, ICONS, copyText } from './util.js';
import { state } from './state.js';
import { renderMarkdown, decorateCodeBlocks } from './markdown.js';
import { createFileChip } from './attachments.js';
import { describeTool } from './tools/registry.js';
import { startEditing } from './editing.js';
import { showContextMeter } from './compaction.js';

const EMPTY_CHAT_HTML = `
  <div class="empty">
    <h1>Hello there</h1>
    <p>Type a message or add files to get started</p>
  </div>`;

// Long chats are drawn a part at a time, so they open fast: first the latest
// messages, then earlier ones each time you scroll near the top.
// (All messages are already in memory; only drawing them takes time.)
const MESSAGES_PER_PART = 30;
let firstShown = 0;   // index of the oldest message on screen
let shownChat = null; // the chat whose messages are on screen

// Where you were reading in each chat you left, so switching back opens there.
// Kept only while the app is open. No entry = open at the latest message
// (also when you left it at the bottom).
const readingPlaces = new WeakMap();   // chat -> { index, offset }

// Draws the current chat: the latest messages, or where you were reading
// if you switched away in the middle of it
export function showMessages() {
  const box = $('messages');
  const chat = state.currentChat;
  if (shownChat && shownChat !== chat) rememberReadingPlace(shownChat);
  const place = chat && chat !== shownChat ? readingPlaces.get(chat) : null;
  shownChat = chat;
  box.innerHTML = '';

  showContextMeter();
  const isEmpty = !chat || chat.msgs.length === 0;
  $('main').classList.toggle('is-empty', isEmpty);   // the message box in the middle (chat.css)
  if (isEmpty) {
    box.innerHTML = EMPTY_CHAT_HTML;
    return;
  }
  firstShown = partStart(chat, chat.msgs.length);
  if (place) while (firstShown > place.index) firstShown = partStart(chat, firstShown);
  box.appendChild(createMessageViews(chat, firstShown, chat.msgs.length));
  for (const view of box.querySelectorAll('.message')) {
    // If an answer is still being written, send further updates to its view
    if (state.answering && view.msg === state.answering.msg) state.answering.view = view;
  }
  updateEarlierNote();
  if (!place || !returnToReadingPlace(chat, place)) scrollToBottom();
  fillScreen();
}

// Notes the message at the top of the screen and how far it is scrolled past
function rememberReadingPlace(chat) {
  const box = $('messages');
  readingPlaces.delete(chat);
  if (isNearBottom()) return;
  const top = box.getBoundingClientRect().top;
  for (const view of box.querySelectorAll('.message')) {
    const rect = view.getBoundingClientRect();
    if (rect.bottom <= top) continue;
    const index = chat.msgs.indexOf(view.msg);
    if (index >= 0) readingPlaces.set(chat, { index, offset: top - rect.top });
    return;
  }
}

// Scrolls back to a remembered place; false if that message is gone (e.g. edited away)
function returnToReadingPlace(chat, place) {
  const msg = chat.msgs[place.index];
  const view = [...$('messages').querySelectorAll('.message')].find((v) => v.msg === msg);
  if (!msg || !view) return false;
  const box = $('messages');
  box.scrollTop += view.getBoundingClientRect().top - box.getBoundingClientRect().top + place.offset;
  return true;
}

// Where the part before message "end" starts: about 30 messages earlier,
// moved back to a question of yours, so no answer is shown without its question
function partStart(chat, end) {
  let start = Math.max(0, end - MESSAGES_PER_PART);
  while (start > 0 && chat.msgs[start].role !== 'user') start--;
  return start;
}

// The views of messages start..end-1, with the "summarized" divider where it belongs
function createMessageViews(chat, start, end) {
  const views = document.createDocumentFragment();
  for (let index = start; index < end; index++) {
    // A divider where the summarized part ends (see compaction.js)
    if (chat.summary && index === chat.summary.upTo) views.appendChild(createSummaryDivider(chat.summary));
    views.appendChild(createMessageView(chat.msgs[index]));
  }
  return views;
}

// Draws the part before the oldest message on screen, above it.
// What you are looking at stays where it is.
function showEarlierMessages() {
  const chat = state.currentChat;
  if (!chat || firstShown === 0) return;
  const box = $('messages');
  const start = partStart(chat, firstShown);
  const views = createMessageViews(chat, start, firstShown);

  const heightBefore = box.scrollHeight;
  const note = box.querySelector('.earlier-note');
  box.insertBefore(views, note ? note.nextSibling : box.firstChild);
  box.scrollTop += box.scrollHeight - heightBefore;   // the new messages went in above
  firstShown = start;
  updateEarlierNote();
}

// "12 earlier messages" at the very top while not all are drawn (click = show them)
function updateEarlierNote() {
  const box = $('messages');
  let note = box.querySelector('.earlier-note');
  if (firstShown === 0) { if (note) note.remove(); return; }
  if (!note) {
    note = document.createElement('button');
    note.className = 'earlier-note';
    note.onclick = showEarlierMessages;
    box.prepend(note);
  }
  note.textContent = `${firstShown} earlier message${firstShown === 1 ? '' : 's'} · scroll up or click to show`;
}

// Short messages may not fill the screen, and then there is nothing to scroll:
// draw earlier parts until there is
function fillScreen() {
  const box = $('messages');
  while (firstShown > 0 && box.scrollHeight <= box.clientHeight) showEarlierMessages();
}

// Scrolling near the top shows the next earlier part
export function setupEarlierMessages() {
  $('messages').addEventListener('scroll', () => {
    if (firstShown > 0 && $('messages').scrollTop < 400) showEarlierMessages();
  }, { passive: true });
}

// "Earlier messages were summarized" - click to read the summary the model sees
function createSummaryDivider(summary) {
  const divider = document.createElement('details');
  divider.className = 'summary-divider';
  divider.innerHTML = '<summary>Messages above are summarized · the model now sees only this summary of them</summary><div></div>';
  divider.querySelector('div').textContent = summary.text;
  return divider;
}

// Adds one message to the bottom of the screen (without redrawing the others)
export function addMessageView(msg) {
  const box = $('messages');
  const empty = box.querySelector('.empty');
  if (empty) empty.remove();
  $('main').classList.remove('is-empty');

  const view = createMessageView(msg);
  box.appendChild(view);
  // If this answer is still being written, send further updates to this view
  if (state.answering && state.answering.msg === msg) state.answering.view = view;
  return view;
}

// Builds the HTML for one message
function createMessageView(msg) {
  const view = document.createElement('div');
  view.className = 'message ' + msg.role;
  view.msg = msg;

  if (msg.role === 'user') {
    // Attached files and pictures, then the text bubble
    if (msg.attachments && msg.attachments.length) {
      const files = document.createElement('div');
      files.className = 'attachments';
      for (const file of msg.attachments) files.appendChild(createFileChip(file));
      view.appendChild(files);
    }
    if (msg.content) {
      const bubble = document.createElement('div');
      bubble.className = 'bubble';
      bubble.textContent = msg.content;
      view.appendChild(bubble);
    }

    // Edit and Copy buttons, shown when the mouse is over the message
    const actions = document.createElement('div');
    actions.className = 'user-actions';
    actions.innerHTML = `
      <button data-action="edit" title="Edit and send again">${ICONS.pencil} Edit</button>
      <button data-action="copy" title="Copy">${ICONS.copy} Copy</button>`;
    actions.querySelector('[data-action=edit]').onclick = () => startEditing(msg, view);
    actions.querySelector('[data-action=copy]').onclick = (event) => copyText(msg.content, event.currentTarget);
    view.appendChild(actions);
    return view;
  }

  // An answer has four parts: thinking (folded), tools used, the answer, and a small info line
  view.innerHTML = `
    <details class="thinking" hidden><summary></summary><div class="thinking-text"></div></details>
    <div class="tools"></div>
    <div class="answer"></div>
    <div class="meta" hidden>
      <button title="Copy answer">${ICONS.copy} Copy</button>
      <span class="stats"></span>
    </div>`;

  view.querySelector('.thinking').open = $('expandThinking').checked;
  view.querySelector('.meta button').onclick = (event) =>
    copyText(splitThinking(msg).answer, event.currentTarget);

  const isLive = Boolean(state.answering && state.answering.msg === msg);
  updateMessageView(view, msg, isLive);
  return view;
}

// Fills in (or refreshes) an answer. "isLive" = the model is still writing it.
export function updateMessageView(view, msg, isLive) {
  const { thinking, answer } = splitThinking(msg);
  const tools = msg.tools || [];

  // Thinking box: only shown if the model thought; folded unless the user opens it
  const thinkingBox = view.querySelector('.thinking');
  const stillThinking = isLive && !answer;
  thinkingBox.hidden = !thinking;
  thinkingBox.classList.toggle('active', stillThinking);
  thinkingBox.querySelector('.thinking-text').textContent = thinking;
  thinkingBox.querySelector('summary').textContent =
    stillThinking ? 'Thinking…' :
    msg.thinkSeconds ? `Thought for ${msg.thinkSeconds} seconds` : 'Show thinking';

  // Tools the model used
  updateToolViews(view.querySelector('.tools'), tools);

  // The answer itself. Turning Markdown into HTML is the slowest step,
  // so it is only done again when the text (or the live/finished state) changed.
  const answerBox = view.querySelector('.answer');
  const nothingYet = isLive && !answer && !thinking && tools.length === 0;
  const drawn = answer + (isLive ? '|live' : '|done') + (nothingYet ? '|typing' : '');
  if (answerBox.lastDrawn !== drawn) {
    answerBox.lastDrawn = drawn;
    if (answer) {
      answerBox.innerHTML = renderMarkdown(answer);
      decorateCodeBlocks(answerBox, !isLive);
    } else {
      answerBox.innerHTML = nothingYet ? '<span class="typing"></span>' : '';
    }
  }

  // Info line (speed + copy) once the answer is complete
  view.querySelector('.meta').hidden = isLive;
  view.querySelector('.stats').textContent = msg.stat || '';
}

// One folded box per tool use, e.g. "✓ Searched the web for  llama.cpp".
// Boxes already on screen are reused, so ones you opened stay open.
function updateToolViews(container, tools) {
  while (container.children.length < tools.length) {
    const box = document.createElement('details');
    box.className = 'tool';
    box.innerHTML = '<summary></summary><pre></pre>';
    container.appendChild(box);
  }

  tools.forEach((tool, index) => {
    const box = container.children[index];
    const running = tool.result === null || tool.result === undefined;
    const [action, detail] = describeTool(tool);

    const summary = box.querySelector('summary');
    summary.textContent = (running ? '⏳ ' : '✓ ') + action + ' ';
    const detailText = document.createElement('b');
    detailText.textContent = detail;
    summary.appendChild(detailText);

    box.classList.toggle('running', running);
    box.querySelector('pre').textContent = running ? 'Working…' : tool.result;
  });
}

// Separates the model's thinking from its real answer.
// Most models send thinking separately ("reasoning"), but some put it
// inside <think> ... </think> at the start of the answer.
export function splitThinking(msg) {
  let thinking = msg.reasoning || '';
  let answer = msg.content || '';

  const match = answer.match(/^\s*<think>([\s\S]*?)(<\/think>|$)/);
  if (match) {
    thinking += match[1];
    answer = answer.slice(match[0].length);
  }
  return { thinking: thinking.trim(), answer: answer.trim() };
}

// While the model writes, redraw at most 10 times a second.
// (Redrawing for every tiny piece would waste time on long answers.)
let redrawTimer = null;
export function planRedraw() {
  if (redrawTimer) return;
  redrawTimer = setTimeout(() => {
    redrawTimer = null;
    const answering = state.answering;
    if (!answering || !answering.view) return;
    const stickToBottom = isNearBottom();
    updateMessageView(answering.view, answering.msg, true);
    if (stickToBottom) scrollToBottom();
  }, 100);
}

export function scrollToBottom() {
  const box = $('messages');
  box.scrollTop = box.scrollHeight;
}

// True when the user has not scrolled up to read older text
function isNearBottom() {
  const box = $('messages');
  return box.scrollHeight - box.scrollTop - box.clientHeight < 80;
}
