// =====================================================================
//  The Discover tab of Llama Explore
//
//    left   the model list: popular models, or what you searched for
//    right  the chosen model: what it can do, its versions (size, quality,
//           does it fit this PC?) with a Download button, and its model card
//
//  Searching: server/hugging_face.py. Downloading: downloads.js.
// =====================================================================

import { $ } from './util.js';
import { callControl } from './api.js';
import { formatBytes, shortNumber, contextText, timeAgo } from './format.js';
import { renderMarkdown, decorateCodeBlocks } from './markdown.js';
import { getDownloads, refreshDownloads, onDownloadsChanged } from './downloads.js';
import { chip, note, quantName } from './common.js';

// How well a version will run on this computer (worked out by the server)
const FIT = {
  gpu:     { text: 'Fits your GPU', className: 'fit-gpu', hint: 'Runs completely on the graphics card: fast' },
  partial: { text: 'Partly on GPU', className: 'fit-partial', hint: 'Part of it runs from computer memory: works, but slower' },
  toobig:  { text: 'Too big', className: 'fit-toobig', hint: 'Bigger than graphics card and computer memory together' },
};

let chosenRepo = null;    // the model shown on the right
let searchNumber = 0;     // answers to older searches are ignored
let showDownloadsTab = () => {};

// The list comes one page at a time (40 models). Scrolling near its end loads the next page.
const LOAD_MORE_DISTANCE = 600;   // pixels from the end of the list
let nextPage = null;              // Hugging Face's bookmark for the next page; null = no more
let isLoadingMore = false;
let shownCount = 0;               // models in the list now
let searchText = '';              // what the list shows: the words and the sort order
let sortName = '';

// showDownloads: switches to the Downloads tab (a version button in progress does that)
export function setupDiscover({ showDownloads }) {
  showDownloadsTab = showDownloads;
  let typingTimer;
  $('query').oninput = () => { clearTimeout(typingTimer); typingTimer = setTimeout(search, 500); };
  $('query').onkeydown = (event) => {
    if (event.key === 'Enter') { clearTimeout(typingTimer); search(); }
  };
  $('sort').onchange = search;
  $('results').addEventListener('scroll', loadMoreIfNearEnd, { passive: true });
  onDownloadsChanged(updateVersionButtons);
  search();
  focusSearch();
}

export function focusSearch() {
  $('query').focus();
}

// ---------- The list on the left ----------

// A new search: the first page of results
async function search() {
  const number = ++searchNumber;
  searchText = $('query').value.trim();
  sortName = $('sort').selectedOptions[0].textContent.toLowerCase();
  nextPage = null;
  $('resultsInfo').textContent = 'Searching…';

  const answer = await askForPage(null);
  if (number !== searchNumber) return;   // a newer search has started

  const list = $('results');
  list.innerHTML = '';
  list.scrollTop = 0;
  shownCount = 0;
  if (answer.error) { $('resultsInfo').textContent = `Could not search: ${answer.error}`; return; }
  if (answer.results.length === 0) {
    $('resultsInfo').textContent = 'Nothing found. Hugging Face searches model names, so use English words like "qwen", "gemma" or "llama 3".';
    return;
  }

  addResults(answer);
  if (!chosenRepo || !answer.results.some((r) => r.repo === chosenRepo)) choose(answer.results[0]);
  else markChosen();
  loadMoreIfNearEnd();   // a tall window may show the whole first page at once
}

// The next page, added to the end of the list
async function loadMoreIfNearEnd() {
  const list = $('results');
  const distanceToEnd = list.scrollHeight - list.scrollTop - list.clientHeight;
  if (!nextPage || isLoadingMore || distanceToEnd > LOAD_MORE_DISTANCE) return;

  const number = searchNumber;
  isLoadingMore = true;
  showListEnd('Loading more…');
  const answer = await askForPage(nextPage);
  isLoadingMore = false;
  if (number !== searchNumber) { loadMoreIfNearEnd(); return; }   // a new search replaced this list: serve that one
  if (answer.error) { showListEnd(`Could not load more: ${answer.error}`); return; }

  addResults(answer);
  loadMoreIfNearEnd();   // still near the end (e.g. many results were already in the list)
}

function askForPage(bookmark) {
  return callControl('/api/hub/search', { query: searchText, sort: $('sort').value, next: bookmark })
    .catch((error) => ({ error: error.message }));
}

// Adds a page of results (skipping any already in the list) and updates the line above it
function addResults(answer) {
  const list = $('results');
  nextPage = answer.next || null;
  for (const result of answer.results) {
    if (list.querySelector(`.mp-result[data-repo="${CSS.escape(result.repo)}"]`)) continue;
    list.insertBefore(createResult(result), list.querySelector('.mp-list-end'));
    shownCount++;
  }
  // "40+": Hugging Face does not say how many there are, only whether there are more
  const count = `${shownCount}${nextPage ? '+' : ''} GGUF models`;
  $('resultsInfo').textContent = searchText ? `${count} for "${searchText}", ${sortName} first` : `Popular models (${count}), ${sortName} first`;
  $('resultsInfo').title = 'Only models in GGUF format are listed: llama.cpp cannot run the other formats. ' +
    'That is why the Hugging Face website can show more results for the same words.';
  showListEnd(nextPage ? '' : (shownCount > 0 ? `That is all: ${shownCount} GGUF models.` : ''));
}

// A short note under the last model ("Loading more…", "That is all"); empty text removes it
function showListEnd(text) {
  const list = $('results');
  let note = list.querySelector('.mp-list-end');
  if (!text) { if (note) note.remove(); return; }
  if (!note) {
    note = document.createElement('div');
    note.className = 'hint mp-list-end';
    list.appendChild(note);
  }
  note.textContent = text;
}

// One model in the list, e.g.
//   Qwen4-35B-A3B
//   unsloth · 35B (3B active) · qwen4exp
//   [Vision] [Tools] [Thinking]          ↓ 24.1M  ♥ 3.5k  · 3 days ago
function createResult(result) {
  const item = document.createElement('button');
  item.type = 'button';
  item.className = 'mp-result';
  item.dataset.repo = result.repo;
  item.innerHTML = `
    <div class="mp-result-name"></div>
    <div class="hint mp-result-sub"></div>
    <div class="mp-result-bottom"><span class="chips"></span><span class="hint mp-result-stats"></span></div>`;
  item.querySelector('.mp-result-name').textContent = result.name.replace(/[-_]GGUF$/i, '');
  item.querySelector('.mp-result-sub').textContent = [result.author, result.params, result.arch].filter(Boolean).join(' · ');
  item.querySelector('.chips').append(...capabilityChips(result));
  item.querySelector('.mp-result-stats').textContent = `↓ ${shortNumber(result.downloads)}  ♥ ${shortNumber(result.likes)}  · ${timeAgo(result.updated)}`;
  item.onclick = () => choose(result);
  return item;
}

function markChosen() {
  for (const item of document.querySelectorAll('.mp-result')) item.classList.toggle('active', item.dataset.repo === chosenRepo);
}

// ---------- The chosen model on the right ----------

async function choose(result) {
  chosenRepo = result.repo;
  markChosen();

  const box = $('details');
  box.scrollTop = 0;
  box.innerHTML = `
    <div class="mp-head">
      <div class="mp-head-text">
        <div class="hint mp-author"></div>
        <h1 class="mp-title"></h1>
      </div>
      <a class="mp-link" target="_blank" rel="noreferrer">Open on Hugging Face ↗</a>
    </div>
    <div class="chips mp-facts"></div>
    <div class="mp-notes"></div>
    <h3 class="mp-section">Versions <span class="hint mp-versions-hint"></span></h3>
    <div class="mp-versions"><p class="hint">Loading versions…</p></div>
    <div class="mp-helpers" hidden>
      <h3 class="mp-section">Helper files <span class="hint mp-helpers-hint"></span></h3>
      <div class="mp-helpers-list"></div>
    </div>
    <h3 class="mp-section">Model card</h3>
    <div class="answer mp-card"><p class="hint">Loading the model card…</p></div>`;
  box.querySelector('.mp-author').textContent = result.author;
  box.querySelector('.mp-title').textContent = result.name;
  box.querySelector('.mp-link').href = `https://huggingface.co/${result.repo}`;
  showFacts(box, result);

  loadCard(result.repo, box.querySelector('.mp-card'));   // at the same time as the versions

  const info = await callControl('/api/hub/versions', { repo: result.repo }).catch((error) => ({ error: error.message }));
  if (chosenRepo !== result.repo) return;   // another model was chosen meanwhile
  const versionsBox = box.querySelector('.mp-versions');
  if (info.error) { versionsBox.innerHTML = ''; versionsBox.append(note(`Could not load the versions: ${info.error}`)); return; }

  if (info.info) showFacts(box, info.info);   // the details page knows a little more
  const notes = box.querySelector('.mp-notes');
  notes.innerHTML = '';
  if (result.gated) notes.append(note('This model needs a Hugging Face login, which this app does not support yet. Downloads will fail.', 'warn'));
  if (info.vision) notes.append(note('This model can see pictures: its vision file is downloaded with the version you pick.'));
  showVersions(versionsBox, result.repo, info.versions);
  showHelpers(box.querySelector('.mp-helpers'), result.repo, info.helpers || []);
}

// Size, kind, memory, license... and what the model can do
function showFacts(box, model) {
  const facts = box.querySelector('.mp-facts');
  facts.innerHTML = '';
  const add = (text, title) => { if (text) facts.append(chip(text, '', title)); };
  add(model.params && `${model.params} parameters`, 'How big the model is: more parameters usually means smarter, but bigger and slower');
  add(model.arch, 'Architecture: the kind of model (llama.cpp needs to know it)');
  add(model.context && `${contextText(model.context)} context`, 'The longest conversation the model was made for (in tokens)');
  facts.append(...capabilityChips(model));
  add(model.license && `License: ${model.license}`);
  add(model.baseModel && `Based on ${model.baseModel}`, 'The original model that this GGUF version was made from');
  add(model.updated && `Updated ${timeAgo(model.updated)}`, model.updated && new Date(model.updated).toLocaleString());
  add(`↓ ${shortNumber(model.downloads)} downloads`, 'Downloads in the last 30 days');
  add(`♥ ${shortNumber(model.likes)}`, 'Likes on Hugging Face');
}

// Vision / Tools / Thinking, read from the model's files (shown only when known)
function capabilityChips(model) {
  const chips = [];
  if (model.vision) chips.push(chip('Vision', 'cap-vision', 'Can look at pictures you add'));
  if (model.tools) chips.push(chip('Tools', 'cap-tools', 'Can use tools: web search, files, calculator'));
  if (model.thinking) chips.push(chip('Thinking', 'cap-thinking', 'Can think before it answers'));
  if (model.gated) chips.push(chip('Needs login', 'cap-gated', 'Needs a Hugging Face login: cannot be downloaded here yet'));
  return chips;
}

// ---------- Versions ----------

// A table of versions ("quantizations"): smaller ones are faster and need less
// memory, bigger ones are closer to the original model
function showVersions(box, repo, versions) {
  box.innerHTML = '';
  if (versions.length === 0) { box.append(note('No GGUF files found in this model.')); return; }

  // Recommended: the biggest version that still fits the graphics card completely
  const fitting = versions.filter((v) => v.fit === 'gpu' && !/(^|[-_.])(F32|F16|BF16)$/i.test(v.name));
  const recommended = fitting.length ? fitting[fitting.length - 1] : null;
  box.closest('.mp-details').querySelector('.mp-versions-hint').textContent =
    `${versions.length} · smaller = faster and less memory, bigger = closer to the original`;

  const table = document.createElement('table');
  table.className = 'mp-table';
  table.innerHTML = '<thead><tr><th>Version</th><th>Quality</th><th>Size</th><th>On this PC</th><th></th></tr></thead><tbody></tbody>';
  for (const version of versions) {
    const row = document.createElement('tr');
    row.className = 'mp-version';
    row.dataset.repo = repo;                 // so the button can follow its download
    row.dataset.version = version.name;
    if (version.downloaded) row.dataset.downloaded = 'yes';
    const fit = FIT[version.fit];
    const tag = quantName(version.name);
    row.innerHTML = `
      <td><b class="mp-quant"></b></td>
      <td class="hint mp-quality"></td>
      <td class="mp-size"></td>
      <td><span class="fit"></span></td>
      <td class="mp-action"><button type="button"></button></td>`;
    row.querySelector('.mp-quant').textContent = tag;
    row.querySelector('.mp-quant').title = version.name + '.gguf' + (version.files.length > 1 ? ` (${version.files.length} parts)` : '') +
      (tag.toUpperCase().startsWith('UD-') ? '\nUD = Unsloth Dynamic: a little better than usual for its size' : '');
    if (version === recommended) row.querySelector('td').append(chip('Recommended', 'cap-recommended', 'The biggest (best) version that still fits your graphics card'));
    row.querySelector('.mp-quality').textContent = describeQuality(tag);
    row.querySelector('.mp-size').textContent = formatBytes(version.size);
    row.querySelector('.fit').textContent = fit.text;
    // onDrive: a lookup table that llama.cpp reads from the drive (server/hugging_face.py)
    row.querySelector('.fit').title = fit.hint + (version.onDrive
      ? `\n${formatBytes(version.onDrive)} of the size is a table that stays on the drive and needs no memory` : '');
    row.querySelector('.fit').classList.add(fit.className);

    row.querySelector('button').onclick = (event) => startDownload(event.currentTarget, repo, version);
    table.tBodies[0].appendChild(row);
  }
  // Above the table: the recommended version, or why there is none
  const advice = note('');
  advice.classList.add('mp-advice');
  if (recommended) {
    advice.append(`Best for your PC: ${quantName(recommended.name)} (${formatBytes(recommended.size)}), the biggest version that fits your graphics card. `);
    const show = document.createElement('a');
    show.href = '#';
    show.textContent = 'Show it';
    show.onclick = (event) => {
      event.preventDefault();
      const row = [...table.rows].find((r) => r.dataset.version === recommended.name);
      row.scrollIntoView({ block: 'center', behavior: 'smooth' });
      row.classList.add('flash');
      setTimeout(() => row.classList.remove('flash'), 1500);
    };
    advice.append(show);
  } else if (versions.some((v) => v.fit === 'partial')) {
    advice.append('No version fits your graphics card completely. The smaller ones still work, partly from computer memory, but slower.');
  } else {
    advice.append('This model is too big for this PC.');
  }
  box.append(advice, table);
  updateVersionButtons();
}

// ---------- Helper files ----------

// What each kind of helper file is for (kinds from Get-HelperKind in model_files.py)
const HELPER_KINDS = {
  speedup: 'Makes the model answer faster (speculative decoding): choose it in Llama Chat, next to the model at the top',
  engram: 'An extra table the model can swap in (llama.cpp --ple)',
  imatrix: 'Data used to make the versions; not needed for chatting',
};

// Files that are not a model to chat with. They are downloaded into the author's
// helper folder, models/<author>/helper/<model>. Llama Chat offers the speed-up ones
// next to the model (model-picker.js).
function showHelpers(section, repo, helpers) {
  section.hidden = helpers.length === 0;
  if (section.hidden) return;
  section.querySelector('.mp-helpers-hint').textContent =
    `${helpers.length} · saved in models/${repo.split('/')[0]}/helper, not models to chat with. Llama Chat offers speed-up files next to the model.`;

  const table = document.createElement('table');
  table.className = 'mp-table';
  table.innerHTML = '<thead><tr><th>File</th><th>What it is</th><th>Size</th><th></th></tr></thead><tbody></tbody>';
  for (const helper of helpers) {
    const row = document.createElement('tr');
    row.className = 'mp-version';            // same button as a version (updateVersionButtons)
    row.dataset.repo = repo;
    row.dataset.version = helper.name;
    if (helper.downloaded) row.dataset.downloaded = 'yes';
    row.innerHTML = `
      <td><b class="mp-quant"></b></td>
      <td class="hint"></td>
      <td class="mp-size"></td>
      <td class="mp-action"><button type="button"></button></td>`;
    row.cells[0].firstElementChild.textContent = helper.name;
    row.cells[0].title = helper.files.join('\n');
    row.cells[1].textContent = HELPER_KINDS[helper.kind] || '';
    row.cells[2].textContent = formatBytes(helper.size);
    row.querySelector('button').onclick = (event) => startDownload(event.currentTarget, repo, helper);
    table.tBodies[0].appendChild(row);
  }
  const list = section.querySelector('.mp-helpers-list');
  list.innerHTML = '';
  list.append(table);
  updateVersionButtons();
}

// The Download button of a version or helper file. Once it is in the download
// list, the button shows its progress, and a click opens the Downloads tab.
async function startDownload(button, repo, item) {
  if (button.dataset.goto) { showDownloadsTab(); return; }
  button.disabled = true;
  const answer = await callControl('/api/downloads/start', { repo, version: item.name, files: item.files })
    .catch((error) => ({ error: error.message }));
  if (answer.error) { alert(answer.error); button.disabled = false; return; }
  refreshDownloads();
}

// The button of each version: Download, Downloading 45%, Paused, Downloaded
function updateVersionButtons() {
  for (const row of document.querySelectorAll('.mp-version')) {
    const button = row.querySelector('button');
    const download = getDownloads().find((d) => d.repo === row.dataset.repo && d.version === row.dataset.version);
    if (download && download.state === 'done') row.dataset.downloaded = 'yes';
    delete button.dataset.goto;
    button.className = '';

    if (row.dataset.downloaded) {
      button.textContent = 'Downloaded';
      button.disabled = true;
    } else if (download) {
      const percent = download.total ? Math.floor((download.done / download.total) * 100) : 0;
      button.textContent = download.state === 'downloading' ? `Downloading ${percent}%`
                         : download.state === 'failed' ? 'Failed: see Downloads' : `Paused at ${percent}%`;
      button.disabled = false;
      button.dataset.goto = 'downloads';   // a click shows the Downloads tab
    } else {
      button.textContent = 'Download';
      button.className = 'primary';
      button.disabled = false;
    }
  }
}

function describeQuality(tag) {
  const plain = tag.toUpperCase().replace(/^UD-/, '');
  if (/^F32/.test(plain)) return 'Full precision: huge, no benefit for chatting';
  if (/^(BF16|F16)/.test(plain)) return 'Original quality: very big';
  if (/^Q8/.test(plain)) return 'Almost the same as the original';
  if (/^Q6/.test(plain)) return 'Very good';
  if (/^Q5/.test(plain)) return 'Good';
  if (/^(I?Q4|MXFP4)/.test(plain)) return 'Good balance of size and quality';
  if (/^I?Q3/.test(plain)) return 'Smaller, a little worse';
  if (/^(I?Q2|IQ1|Q1)/.test(plain)) return 'Smallest, clearly worse';
  return '';
}

// ---------- Model card ----------

async function loadCard(repo, box) {
  const answer = await callControl('/api/hub/card', { repo }).catch(() => ({ text: '' }));
  if (chosenRepo !== repo) return;
  if (!answer.text || !answer.text.trim()) { box.innerHTML = '<p class="hint">This model has no model card.</p>'; return; }
  box.innerHTML = renderMarkdown(answer.text);
  decorateCodeBlocks(box, true);
  pointLinksToHuggingFace(box, repo);
}

// Links in a model card are written for huggingface.co. Make them full addresses
// there, so they open in your browser (never inside this window).
function pointLinksToHuggingFace(box, repo) {
  const base = `https://huggingface.co/${repo}/blob/main/`;
  for (const link of box.querySelectorAll('a')) {
    const written = link.getAttribute('href') || '';
    let address = null;
    try { address = new URL(written, base); } catch { /* not an address */ }
    if (!written || written.startsWith('#') || !address || !/^https?:$/.test(address.protocol)) {
      link.removeAttribute('href');   // jumps inside the card, or something odd
      continue;
    }
    link.href = address.href;
    link.target = '_blank';
    link.rel = 'noreferrer';
    link.title = address.href;
  }
}
