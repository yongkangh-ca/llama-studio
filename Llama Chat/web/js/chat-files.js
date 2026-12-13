// =====================================================================
//  Saving chats
//
//  Each chat is one file in the app's "data\chats" folder, named after
//  the day it started and its title, e.g. "2026-12-11 Trip ideas.json".
//  The control server reads and writes those files for us.
// =====================================================================

import { callControl, controlFetch } from '/shared/js/api.js';

const fileNames = new Map();   // chat -> the name of its file
const lastTask = new Map();    // chat -> its newest save or delete, so they happen in order

function reportProblem(error) {
  console.error('Could not save:', error);
}

// Runs saves and deletes for one chat one after another, never at the same time
function queue(chat, task) {
  const previous = lastTask.get(chat) || Promise.resolve();
  const next = previous.then(task).catch(reportProblem);
  lastTask.set(chat, next);
  return next;
}

export function saveChat(chat) {
  // An empty chat isn't worth a file yet
  if (chat.msgs.length === 0 && !fileNames.has(chat)) return;
  queue(chat, () => writeChat(chat));
}

export function forgetChat(chat) {
  queue(chat, async () => {
    const file = fileNames.get(chat);
    if (!file) return;
    await callControl('/api/chats/delete', { file });
    fileNames.delete(chat);
  });
}

// All chats, newest first (a chat's id is the time it was created)
export async function loadChats() {
  try {
    await moveBrowserChats();
  } catch (error) {
    console.error('Could not move the old chats (they are kept and tried again next time):', error);
  }

  let files = [];
  try {
    files = (await callControl('/api/chats')).files;
  } catch (error) {
    console.error('The control server is not answering, so no chats could be loaded:', error);
  }
  const chats = [];
  for (const file of files) {
    try {
      const response = await controlFetch('/api/chats/read?file=' + encodeURIComponent(file));
      const chat = await response.json();
      if (!Array.isArray(chat.msgs)) throw new Error('no messages');
      fileNames.set(chat, file);
      chats.push(chat);
    } catch (error) {
      console.warn('Skipped a chat file that could not be read:', file, error);
    }
  }
  return chats.sort((a, b) => b.id - a.id);
}

async function writeChat(chat) {
  const address = '/api/chats/save?' + new URLSearchParams({
    name: dateOf(chat) + ' ' + chat.title,
    old: fileNames.get(chat) || '',
  });
  const response = await controlFetch(address, JSON.stringify(chat));
  const result = await response.json();
  if (result.error) throw new Error(result.error);
  fileNames.set(chat, result.file);
}

// "2026-12-11": the day the chat started
function dateOf(chat) {
  const day = new Date(chat.id);
  const twoDigits = (n) => String(n).padStart(2, '0');
  return `${day.getFullYear()}-${twoDigits(day.getMonth() + 1)}-${twoDigits(day.getDate())}`;
}

// One-time: earlier versions kept chats inside the browser's own database
// (IndexedDB). Copy them to files, then remove that database.
async function moveBrowserChats() {
  const databases = await indexedDB.databases();
  if (!databases.some((db) => db.name === 'llama-studio')) return;

  const db = await promiseOf(indexedDB.open('llama-studio'));
  const chats = [];
  for (const storeName of db.objectStoreNames) {
    const store = db.transaction(storeName).objectStore(storeName);
    if (storeName === 'chats') chats.push(...await promiseOf(store.getAll()));
    if (storeName === 'store') chats.push(...(await promiseOf(store.get('chats')) || []));   // the oldest layout
  }
  db.close();

  for (const chat of chats) {
    if (Array.isArray(chat.msgs) && chat.msgs.length > 0) await writeChat(chat);
  }
  await promiseOf(indexedDB.deleteDatabase('llama-studio'));
}

// Waits for an IndexedDB request to finish
function promiseOf(request) {
  return new Promise((resolve, reject) => {
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}
