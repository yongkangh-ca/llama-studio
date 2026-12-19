// =====================================================================
//  Auto-compact: keeping long chats inside the model's memory
//
//  Every time you send a message, the whole chat is sent to the model again.
//  The model can only hold a limited number of tokens at once ("context").
//  When a chat gets close to that limit, the older messages are summarized
//  by the model, and from then on it sees:
//      the summary  +  the recent messages word for word
//  Your old messages stay on screen; only what the model sees changes.
// =====================================================================

import { $ } from './util.js';
import { state } from './state.js';
import { streamChat } from './model-api.js';
import { saveChat } from './chat-files.js';
import { splitThinking, planRedraw, showMessages } from './messages.js';
import { limit } from './config.js';

// The shares are in config\limits.json (limit(...)), each explained there:
// compactAt (summarize at 70% full), keepRecent (keep about 25% word for word),
// summaryInput (at most 60% for the text being summarized), imageTokens (one picture)

// ---------- Measuring ----------

// A rough token count: about 1 token per Chinese/Japanese/Korean character,
// and 1 token per 4 other characters. Good enough to decide when to summarize.
export function estimateTokens(text) {
  if (!text) return 0;
  // Chinese, Japanese and full-width symbols (U+3000-U+9FFF, U+FF00-U+FFEF), Korean (U+AC00-U+D7AF)
  const cjk = (text.match(/[\u3000-\u9fff\uac00-\ud7af\uff00-\uffef]/g) || []).length;
  return Math.ceil(cjk + (text.length - cjk) / 4);
}

function messageTokens(msg) {
  if (msg.role === 'assistant') return 10 + estimateTokens(splitThinking(msg).answer);
  let tokens = 10 + estimateTokens(msg.content);
  for (const file of msg.attachments || []) {
    tokens += file.type === 'image' ? limit('imageTokens') : estimateTokens(file.text);
  }
  return tokens;
}

function sumTokens(msgs) {
  return msgs.reduce((total, msg) => total + messageTokens(msg), 0);
}

// How many tokens the model would need to read this chat right now.
// Uses the exact number from the model's last answer when there is one,
// plus a guess for anything added since.
export function contextUsage(chat) {
  const start = chat.summary ? chat.summary.upTo : 0;
  const measured = chat.contextUsed;
  if (measured && measured.summaryUpTo === start && measured.messageCount <= chat.msgs.length) {
    return measured.tokens + sumTokens(chat.msgs.slice(measured.messageCount));
  }
  return estimateTokens($('systemPrompt').value) +
         estimateTokens(chat.summary ? chat.summary.text : '') +
         sumTokens(chat.msgs.slice(start));
}

// Remembers the exact size the model reported (called after each answer)
export function rememberContextUsed(chat, promptTokens, answerText) {
  chat.contextUsed = {
    tokens: promptTokens + estimateTokens(answerText),
    messageCount: chat.msgs.length,
    summaryUpTo: chat.summary ? chat.summary.upTo : 0,
  };
}

// ---------- Summarizing ----------

// Called before the model answers. "reply" is the empty answer about to be written.
export async function makeRoomIfNeeded(chat, reply) {
  if (!state.contextSize) return;
  if (contextUsage(chat) > limit('compactAt') * state.contextSize) {
    await compactConversation(chat, reply);
  }
}

// Summarizes the older part of a chat. Returns false if there was nothing to summarize.
// "reply" (optional) is the answer being written; a note is shown in it while this runs.
export async function compactConversation(chat, reply) {
  if (!state.contextSize) return false;

  // The messages the model can see (without the empty answer being written)
  const msgs = reply ? chat.msgs.slice(0, -1) : chat.msgs;
  const start = chat.summary ? chat.summary.upTo : 0;

  // Choose where the word-for-word part begins: always at one of your messages,
  // always including your newest message, and then as many older ones as fit.
  let keepFrom = msgs.map((msg) => msg.role).lastIndexOf('user');
  let recentTokens = sumTokens(msgs.slice(keepFrom));
  for (let i = keepFrom - 1; i > start; i--) {
    recentTokens += messageTokens(msgs[i]);
    if (recentTokens > limit('keepRecent') * state.contextSize) break;
    if (msgs[i].role === 'user') keepFrom = i;
  }
  if (keepFrom <= start) return false;   // nothing older left to summarize

  // Show "Summarizing…" in the answer while the model works
  const note = { name: 'compact_conversation', args: {}, result: null };
  if (reply) {
    reply.tools.push(note);
    planRedraw();
  }

  const previousSummary = chat.summary ? chat.summary.text : '';
  const summary = await summarize(previousSummary, msgs.slice(start, keepFrom));

  chat.summary = { text: summary, upTo: keepFrom };
  chat.contextUsed = null;   // the old measurement no longer fits
  note.result = summary;
  saveChat(chat);
  if (chat === state.currentChat) showMessages();   // show the "summarized" divider
  return true;
}

// Asks the model to write the summary
async function summarize(previousSummary, msgs) {
  // Write the messages out as plain text. Very long messages (e.g. files) are shortened.
  let lines = msgs.map((msg) => {
    let text;
    if (msg.role === 'assistant') {
      text = 'Assistant: ' + splitThinking(msg).answer;
    } else {
      const extras = (msg.attachments || []).map((file) =>
        file.type === 'image' ? `[picture: ${file.name}]` : `[file "${file.name}":\n${file.text}\n]`);
      text = 'User: ' + [msg.content, ...extras].filter(Boolean).join('\n');
    }
    return text.length > 4000 ? text.slice(0, 4000) + ' [...]' : text;
  });

  // If it is still too long for the model, leave out the oldest messages
  const budget = limit('summaryInput') * state.contextSize - estimateTokens(previousSummary);
  while (lines.length > 1 && estimateTokens(lines.join('\n\n')) > budget) lines.shift();

  const prompt =
    'Summarize the conversation below, so it can be continued without seeing it. ' +
    'Keep the user\'s goals and preferences, important facts, names, numbers, decisions, ' +
    'code that still matters, and open questions. Write in the same language as the conversation. ' +
    'Be short but complete. Reply with the summary only.\n\n' +
    (previousSummary ? `<earlier_summary>\n${previousSummary}\n</earlier_summary>\n\n` : '') +
    `<conversation>\n${lines.join('\n\n')}\n</conversation>`;

  let summary = '';
  const signal = state.stopController ? state.stopController.signal : undefined;
  await streamChat({
    messages: [{ role: 'user', content: prompt }],
    temperature: 0.3,
    max_tokens: 2048,
    chat_template_kwargs: { enable_thinking: false },   // faster, and thinking isn't needed here
  }, signal, (data) => {
    summary += data.choices?.[0]?.delta?.content || '';
  });

  summary = summary.trim();
  if (!summary) throw new Error('The model did not write a summary');
  return summary;
}

// ---------- The meter under the message box, e.g. "12.3k / 32.8k" ----------

export function showContextMeter() {
  const meter = $('contextMeter');
  const chat = state.currentChat;
  if (!state.status.ready || !state.contextSize || !chat) {
    meter.hidden = true;
    return;
  }
  const used = chat.msgs.length ? contextUsage(chat) : 0;
  meter.hidden = false;
  meter.style.setProperty('--used', Math.min(100, (used / state.contextSize) * 100));   // the ring (chat.css)
  meter.classList.toggle('full', used > limit('compactAt') * state.contextSize);
  meter.title = `This chat uses about ${used.toLocaleString()} of the ${state.contextSize.toLocaleString()} tokens the model can hold.\n` +
                'Earlier messages are summarized automatically when it gets full.\n' +
                'Click to summarize now.';
}

export function setupContextMeter() {
  $('contextMeter').onclick = async () => {
    const chat = state.currentChat;
    if (state.stopController || !chat || chat.msgs.length === 0) return;
    const meter = $('contextMeter');
    meter.classList.add('busy');
    $('statusText').textContent = 'Summarizing…';
    try {
      const done = await compactConversation(chat, null);
      if (!done) alert('There is nothing older to summarize yet.');
    } catch (error) {
      alert('Could not summarize: ' + error.message);
    }
    meter.classList.remove('busy');
    $('statusText').textContent = '';
    showContextMeter();
  };
}
