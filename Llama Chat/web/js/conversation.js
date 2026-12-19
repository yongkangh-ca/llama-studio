// =====================================================================
//  The conversation: sending your message, letting the model use tools,
//  and reading its answer as it arrives. Also the message box itself.
//
//    sendMessage()  takes what you typed and adds it to the chat
//    replyTo(chat)  gets the model's answer to the chat's last message
//                   (also used after you edit a message, see editing.js)
// =====================================================================

import { $, ICONS } from './util.js';
import { state } from './state.js';
import { streamChat } from './model-api.js';
import { saveChat } from './chat-files.js';
import { newChat, showChatList } from './chat-list.js';
import { showPendingFiles } from './attachments.js';
import { addMessageView, updateMessageView, splitThinking, planRedraw, scrollToBottom } from './messages.js';
import { showStatus } from './model-picker.js';
import { availableTools, toolDefinitions, runTool } from './tools/registry.js';
import { makeRoomIfNeeded, compactConversation, rememberContextUsed, showContextMeter } from './compaction.js';
import { limit } from './config.js';


export function setupMessageBox() {
  $('sendButton').onclick = sendMessage;
  $('input').oninput = resizeInput;
  $('input').onkeydown = (event) => {
    // Enter sends; Shift+Enter makes a new line.
    // "isComposing" is true while typing with an input method (e.g. Chinese pinyin),
    // where Enter only confirms the characters.
    if (event.key === 'Enter' && !event.shiftKey && !event.isComposing) {
      event.preventDefault();
      sendMessage();
    }
  };
}

async function sendMessage() {
  // While the model is answering, this button means "Stop"
  if (state.stopController) {
    state.stopController.abort();
    return;
  }

  const text = $('input').value.trim();
  const files = state.pendingFiles;
  if (!text && files.length === 0) return;
  if (!state.status.ready) return;
  if (files.some((file) => file.busy)) return alert('Please wait until the files have been read.');
  if (files.some((file) => file.type === 'image') && !state.status.vision) {
    return alert('This model cannot see pictures: there is no "mmproj" file next to it in its folder.\n' +
                 'Remove the pictures, or load a model that has one.');
  }

  if (!state.currentChat) newChat();
  const chat = state.currentChat;

  // Add your message (with its files)
  const userMessage = { role: 'user', content: text, attachments: files };
  chat.msgs.push(userMessage);
  if (!chat.renamed && chat.msgs.length === 1) chat.title = (text || files[0].name).slice(0, 40);

  $('input').value = '';
  resizeInput();
  state.pendingFiles = [];
  showPendingFiles();
  showChatList();
  addMessageView(userMessage);

  await replyTo(chat);
}

// Gets the model's answer to the last message of a chat
export async function replyTo(chat) {
  // An empty answer that fills up as the model writes
  const reply = { role: 'assistant', content: '', reasoning: '', tools: [] };
  chat.msgs.push(reply);

  state.answering = { chat, msg: reply, view: null };
  state.stopController = new AbortController();
  saveChat(chat);
  if (chat === state.currentChat) addMessageView(reply);   // this also sets state.answering.view
  scrollToBottom();
  setSendButton('stop');

  // Numbers for the info line under the answer, and for reply.timing (see makeTiming).
  // They add up over all rounds when the model uses tools.
  const progress = {
    startTime: performance.now(),
    firstTokenTime: null,    // when the first word (or thinking, or tool request) arrived
    answerStartTime: null,   // when the answer itself began (after thinking)
    tokens: 0,               // tokens the model wrote
    writeMs: 0,              // time it spent writing them
    readTokens: 0,           // tokens of the question it read (not counting ones it remembered from before)
    readMs: 0,               // time it spent reading them
    guesses: 0,              // speed-up file: words it guessed
    guessesRight: 0,         //   and how many of them were right
    rounds: 0,               // how many times the model was asked (more than 1 when it uses tools)
    promptTokens: null,      // the size of the whole chat for the model, for auto-compact
  };

  try {
    // If the chat is getting too long for the model, summarize older messages first
    await makeRoomIfNeeded(chat, reply);
    try {
      await answerWithTools(chat, reply, progress);
    } catch (error) {
      // Still too long (e.g. big web pages came in): summarize now and try once more
      if (!error.contextFull || !(await compactConversation(chat, reply))) throw error;
      reply.content = '';
      reply.reasoning = '';
      reply.tools = reply.tools.filter((tool) => tool.name === 'compact_conversation');
      progress.promptTokens = null;
      await answerWithTools(chat, reply, progress);
    }
  } catch (error) {
    if (error.name !== 'AbortError') {
      reply.content += `\n\n**Error:** ${error.message}`;
      if (error.contextFull) {
        reply.content += '\n\nThis is too long for the model\'s memory, even after summarizing. ' +
                         'Attach less, or raise "Context length" in Settings and load the model again.';
      }
    }
  }

  // Finished (or stopped): work out the numbers shown under the answer
  const endTime = performance.now();
  if (reply.reasoning) {
    reply.thinkSeconds = Math.round(((progress.answerStartTime || endTime) - progress.startTime) / 1000);
  }
  reply.timing = makeTiming(progress, endTime, state.stopController.signal.aborted);
  if (progress.tokens) {
    const speed = reply.timing.tokensPerSecond || progress.tokens / ((endTime - progress.startTime) / 1000);
    reply.stat = `${progress.tokens} tokens · ${speed.toFixed(1)} tok/s`;
  }
  // Remember how much of the model's memory this chat now uses (for auto-compact)
  if (progress.promptTokens !== null) {
    rememberContextUsed(chat, progress.promptTokens, splitThinking(reply).answer);
  }

  const view = state.answering.view;
  state.answering = null;
  state.stopController = null;
  if (view) updateMessageView(view, reply, false);
  if (state.chats.includes(chat)) saveChat(chat);   // unless the chat was deleted meanwhile
  setSendButton('send');
  showStatus();
  showContextMeter();
}

// The numbers saved with each answer in the chat file, to compare models and
// speed-up files later. Example:
//   { at: "2026-12-13 10:05:12", model: "x.gguf", speedup: null, totalSeconds: 3.2,
//     firstTokenSeconds: 0.4, tokens: 78, tokensPerSecond: 45.6, readTokens: 120,
//     readTokensPerSecond: 850.2, rounds: 1, stopped: false }
// "guessesRight" (in percent) is added only when a speed-up file was used.
// "stopped": you pressed Stop, so the token numbers are rough and the reading numbers are 0.
function makeTiming(progress, endTime, stopped) {
  const oneDecimal = (number) => Math.round(number * 10) / 10;
  const timing = {
    at: localTimeText(new Date()),
    model: state.status.model || null,
    speedup: state.status.draft || null,
    totalSeconds: oneDecimal((endTime - progress.startTime) / 1000),
    firstTokenSeconds: progress.firstTokenTime ? oneDecimal((progress.firstTokenTime - progress.startTime) / 1000) : null,
    tokens: progress.tokens,
    tokensPerSecond: writingSpeed(progress, endTime, oneDecimal),
    readTokens: progress.readTokens,
    readTokensPerSecond: progress.readMs ? oneDecimal(progress.readTokens / (progress.readMs / 1000)) : null,
    rounds: progress.rounds,
    stopped: stopped,
  };
  if (progress.guesses) timing.guessesRight = Math.round(progress.guessesRight / progress.guesses * 100);
  return timing;
}

// Tokens written per second. Exact from llama-server's numbers; when you pressed
// Stop there are none, so it is worked out from the time since the first word.
function writingSpeed(progress, endTime, oneDecimal) {
  if (progress.writeMs) return oneDecimal(progress.tokens / (progress.writeMs / 1000));
  if (progress.tokens && progress.firstTokenTime) {
    return oneDecimal(progress.tokens / ((endTime - progress.firstTokenTime) / 1000));
  }
  return null;
}

// "2026-12-13 10:05:12" in this computer's time zone
function localTimeText(date) {
  const two = (number) => String(number).padStart(2, '0');
  return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())} ` +
         `${two(date.getHours())}:${two(date.getMinutes())}:${two(date.getSeconds())}`;
}

// The model may use tools several times before it gives its final answer:
//   ask the model -> it wants a tool -> run it -> give it the result -> ask again ...
async function answerWithTools(chat, reply, progress) {
  const messages = buildHistory(chat);
  const tools = availableTools(chat);   // decided once per answer, from the toggles and the chat's project

  // How many times in a row the model may use tools for one answer (config\limits.json)
  const maxToolRounds = limit('maxToolRounds');
  for (let round = 1; round <= maxToolRounds; round++) {
    // In the last round no tools are offered, so the model has to answer
    const result = await askModel(messages, reply, progress, round < maxToolRounds ? tools : []);
    // How big the conversation was when the model first read it (cached + newly read tokens)
    if (round === 1 && result.timings) {
      progress.promptTokens = result.timings.cache_n + result.timings.prompt_n;
    }
    if (result.toolCalls.length === 0) return;   // no tools wanted: the answer is complete

    // Remember what the model asked for...
    messages.push({
      role: 'assistant',
      content: result.content,
      reasoning_content: result.reasoning,
      tool_calls: result.toolCalls.map((call) => ({
        id: call.id,
        type: 'function',
        function: { name: call.name, arguments: call.arguments },
      })),
    });

    // ...run each tool, and add its result for the model to read
    for (const call of result.toolCalls) {
      const tool = { name: call.name, args: readArguments(call.arguments), result: null };
      reply.tools.push(tool);
      planRedraw();
      tool.result = await runTool(tools, tool.name, tool.args);
      planRedraw();
      messages.push({ role: 'tool', tool_call_id: call.id, content: tool.result });
      if (state.stopController.signal.aborted) throw new DOMException('Stopped', 'AbortError');
    }
  }
}

// Sends the conversation to the model once and reads its reply as it arrives.
// Text and thinking are added to "reply" straight away, so they appear on screen.
// Returns what this round produced, including any tools the model wants to use.
async function askModel(messages, reply, progress, tools) {
  const request = {
    messages: messages,
    temperature: Number($('temperature').value),
    max_tokens: Number($('maxTokens').value),
    // Turns thinking on/off for models that support it (ignored by others)
    chat_template_kwargs: { enable_thinking: $('thinkingToggle').checked },
  };
  if (tools.length) request.tools = toolDefinitions(tools);

  // Keep text from earlier rounds apart from this round's text
  if (reply.content && !reply.content.endsWith('\n')) reply.content += '\n\n';

  const round = { content: '', reasoning: '', toolCalls: [] };
  let pieces = 0;        // rough token count, if the server gives no exact one
  let timings = null;    // exact numbers from llama-server

  try {
    // Read the answer as it arrives, piece by piece
    await streamChat(request, state.stopController.signal, (data) => {
      // "?." means: if the thing on the left is missing, give up quietly instead of failing
      const delta = data.choices?.[0]?.delta || {};

      if (delta.reasoning_content) {
        round.reasoning += delta.reasoning_content;
        reply.reasoning += delta.reasoning_content;
        pieces++;
      }
      if (delta.content) {
        round.content += delta.content;
        reply.content += delta.content;
        pieces++;
        if (!progress.answerStartTime) progress.answerStartTime = performance.now();
      }
      // A tool request also arrives in pieces: the name first, then its inputs bit by bit
      for (const piece of delta.tool_calls || []) {
        if (!round.toolCalls[piece.index]) {
          round.toolCalls[piece.index] = { id: '', name: '', arguments: '' };
        }
        const call = round.toolCalls[piece.index];
        if (piece.id) call.id = piece.id;
        if (piece.function?.name) call.name += piece.function.name;
        if (piece.function?.arguments) call.arguments += piece.function.arguments;
      }
      if (data.timings) timings = data.timings;
      const somethingCame = delta.reasoning_content || delta.content || delta.tool_calls;
      if (somethingCame && !progress.firstTokenTime) progress.firstTokenTime = performance.now();
      planRedraw();
    });
  } finally {
    // Add up the numbers for the info line and reply.timing. "finally" also runs when
    // you press Stop: then llama-server sends no exact numbers, and the pieces that
    // came are counted instead.
    progress.rounds++;
    progress.tokens += timings?.predicted_n || pieces;
    if (timings) {
      progress.writeMs      += timings.predicted_ms || 0;
      progress.readTokens   += timings.prompt_n || 0;
      progress.readMs       += timings.prompt_ms || 0;
      progress.guesses      += timings.draft_n || 0;
      progress.guessesRight += timings.draft_n_accepted || 0;
    }
  }

  round.toolCalls = round.toolCalls.filter(Boolean);
  round.toolCalls.forEach((call, i) => { if (!call.id) call.id = 'call_' + i; });
  round.timings = timings;
  return round;
}

// Tool inputs arrive as JSON text, e.g. '{"query": "weather"}'
function readArguments(text) {
  try {
    return JSON.parse(text || '{}');
  } catch {
    return {};
  }
}

// The conversation so far, in the format the model expects.
// If older messages were summarized, the model gets the summary instead of them.
function buildHistory(chat) {
  const start = chat.summary ? chat.summary.upTo : 0;
  const history = chat.msgs
    .slice(start, -1)    // leave out summarized messages, and the empty answer we just added
    .map((msg) => {
      if (msg.role === 'user') return userMessageForModel(msg);
      // For earlier answers send only the final text: not the thinking or tool
      // results (they take a lot of room, and the answer already uses them)
      return { role: 'assistant', content: splitThinking(msg).answer };
    });

  // Instructions for the model: your system prompt, and the summary (if any)
  const instructions = [];
  const systemPrompt = $('systemPrompt').value.trim();
  if (systemPrompt) instructions.push(systemPrompt);
  if (chat.summary) {
    instructions.push('Summary of the earlier part of this conversation (those messages are no longer shown):\n' +
                      chat.summary.text);
  }
  if (instructions.length) history.unshift({ role: 'system', content: instructions.join('\n\n') });
  return history;
}

// Your message as the model sees it: file text goes first, then what you typed,
// and pictures are sent alongside as images
function userMessageForModel(msg) {
  const attachments = msg.attachments || [];
  const files = attachments.filter((a) => a.type === 'file');
  const images = attachments.filter((a) => a.type === 'image');

  let text = msg.content || 'Please look at the attached file(s).';
  if (files.length) {
    const fileTexts = files.map((file) => `<file name="${file.name}">\n${file.text}\n</file>`);
    text = fileTexts.join('\n\n') + '\n\n' + text;
  }

  if (images.length === 0) return { role: 'user', content: text };
  return {
    role: 'user',
    content: [
      ...images.map((image) => ({ type: 'image_url', image_url: { url: image.dataUrl } })),
      { type: 'text', text: text },
    ],
  };
}

// Switches the round button between "send" (arrow) and "stop" (square)
function setSendButton(mode) {
  const button = $('sendButton');
  button.innerHTML = mode === 'stop' ? ICONS.stop : ICONS.send;
  button.classList.toggle('stop', mode === 'stop');
  button.title = mode === 'stop' ? 'Stop' : 'Send';
  button.setAttribute('aria-label', button.title);
  button.disabled = false;
}

// Makes the message box grow with the text (up to a limit)
function resizeInput() {
  const input = $('input');
  input.style.height = 'auto';
  input.style.height = Math.min(input.scrollHeight, 220) + 'px';
}
