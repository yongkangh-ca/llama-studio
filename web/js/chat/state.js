// =====================================================================
//  Everything the app remembers while it runs, kept in one object
//  so every file reads and changes the same values.
// =====================================================================

export const state = {
  chats: [],             // every chat: { id, title, renamed, msgs: [...] }, newest first
  currentChat: null,     // the chat on screen
  status: {},            // last reply from /api/status: { running, ready, crashed, model, vision }
  contextSize: null,     // how many tokens the loaded model can hold at once (its "memory")
  stopController: null,  // lets us stop the model while it is answering
  answering: null,       // { chat, msg, view } for the answer being written right now
  pendingFiles: [],      // files and pictures in the message box, not sent yet
};

// A chat looks like this:
//   { id, title, renamed, msgs: [...],
//     summary: { text, upTo },           // messages before msgs[upTo] were summarized (see compaction.js)
//     contextUsed: { tokens, messageCount, summaryUpTo } }   // last measured size, from the model
//
// A message looks like one of these:
//   { role: 'user', content: 'Hi', attachments: [{ type: 'file', name, size, text } or { type: 'image', name, size, dataUrl }] }
//   { role: 'assistant', content: 'Hello!', reasoning: '...thinking...', tools: [{ name, args, result }],
//     thinkSeconds: 4, stat: '123 tokens · 55.0 tok/s' }
