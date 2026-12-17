# How Llama Chat is built

Llama Chat loads one model and chats with it. This file is the map of this app only, for
people and AI assistants who change it. The map of all of Llama Studio (both apps, the shared
folders, security, PowerShell 5.1 pitfalls) is [../ARCHITECTURE.md](../ARCHITECTURE.md): read
that first.

## The big picture

```
 Llama Chat.bat ──► window\Window.ps1          the window (WebView2), shows web\chat.html
                      │ starts it if it is not running yet
                      ▼
                    server\Server.ps1          control server, http://127.0.0.1:8787
                      │ starts and stops
                      ▼
                    llama-server.exe           the model, http://127.0.0.1:8080 ("modelPort")
                    kiwix-serve.exe            the offline library, http://127.0.0.1:8790
                                               ("libraryPort"), started at the first search

 web\chat.html ── chats directly with llama-server (/v1/chat/completions, streamed)
               └─ asks the control server for everything else (POST /api/...)
```

- **The page does the chatting.** `conversation.js` sends the chat to llama-server and shows
  the answer as it streams in. When the model asks for a tool, the page runs it
  (`web/js/tools/`) and asks the model again (one "round" per question to the model).
- **The control server** starts and stops llama-server, saves chats and settings, reads files
  and fetches web pages for the tools. Its addresses are in `server/Routes.ps1`.
- **When the window closes**, the server runs `whenClosing` from `config\app.json`: `Stop-Model`
  ejects the model, so it never keeps memory after the app is gone, and `Stop-Library` stops
  kiwix-serve.

## The offline library

A folder (Settings, `libraryFolder`; for example `E:\Offline Library`) with Kiwix books and
programs: `zim\*.zim` (Wikipedia, Wiktionary, DevDocs, Stack Exchange...) and
`kiwix-tools\kiwix-serve.exe`, `kiwix-manage.exe`. Files still downloading end in `.part` and
are left out.

- `server/Library.ps1` makes `data\library.xml` (the book list, with `kiwix-manage`) when the
  books change, starts kiwix-serve on 127.0.0.1 only, searches it and reads its pages. It has its
  own HTTP client for this one local address, so `WebPages.ps1` (public sites only) is not changed.
- Search: kiwix-serve searches many books at once only within one language, so `Search-Library`
  asks once per language and kind of book (tag), Chinese books first when the words have Chinese
  characters, and takes results from each list in turn. Collections: `encyclopedia` (wikipedia),
  `dictionary` (wiktionary), `programming` (devdocs, stack_exchange, wikibooks, freeCodeCamp,
  archlinux, gentoo), `everything`.
- Pages: only links that start with `/content/` are read (no `..`, no `?`).
- The page: the **Library** toggle offers `search_library` and `read_library_page`
  (`web/js/tools/library-tools.js`). While it is on, the web tools ask before each search or page
  (`permission.js`, with a hint that says why) and their descriptions tell the model to try the
  library first.

## One model on the computer

The computer can hold only one model in graphics memory and normal memory. So:

- Loading another model in Llama Chat stops the one before (`Start-Model` calls `Stop-Model`).
- If another app (Llama Code, later) has a model loaded, loading is refused with a message
  that names the app: `Assert-NoOtherModel` in `server/ModelRunner.ps1` (`Find-OtherModels`
  only looks, for a page to show it before Load). Llama Chat never stops
  a model it did not start.
- The app that starts a model writes `bin\running-model.json`:
  `{ app, appPid, pid, port, model }` (`appPid`: its control server; `pid`: llama-server).
  It removes the file when it ejects. Other apps read it to know who has the model.
- A model whose app is no longer open (the app crashed or was stopped by force) is "left
  behind": the next app that loads a model stops it, so it can't block loading forever.
- A llama-server with no note in `running-model.json` (an older app, or started by hand) is
  never stopped: the app it belongs to is guessed from its port (8080 Llama Chat, 8081 Llama Code).
- Each app runs its model on its own port, `"modelPort"` in `config\app.json`. Llama Chat's is
  8080; `"pageMayConnectTo"` there must have the same number (it lets the page talk to the
  model): change both together. The page gets the port with `modelUrl()` (`web/js/config.js`).

## Files

```
Llama Chat/
├─ ARCHITECTURE.md        this file
├─ CLAUDE.md              short rules for AI assistants working here
├─ Llama Chat.bat         starts the app (window\Window.ps1, through conhost --headless)
├─ config/
│   ├─ app.json           title, ports (port 8787, modelPort 8080), paths, server files, whenClosing
│   ├─ limits.json        numbers that tune the app, each explained in "_about": when to summarize
│   │                     (compactAt, keepRecent, summaryInput, imageTokens), maxToolRounds,
│   │                     maxFileChars, maxImageSize. Read by the page with limit('name').
│   │                     promptCacheMiB: llama-server's --cache-ram (ModelRunner.ps1, Get-Limit)
│   │                     libraryResults, libraryPageChars, libraryStartSeconds: the offline library
│   └─ settings.json      the user's choices (not in Git): see "settings.json" below
├─ llama.ico
├─ server/                the control server (PowerShell 5.1). Start with Server.ps1.
│   ├─ Server.ps1         (copy) start-up, config\, the common addresses (also /api/config), the request loop
│   ├─ Http.ps1           (copy) requests, replies, security rules
│   ├─ Settings.ps1       (copy) config\settings.json (moves an old data\settings.json once)
│   ├─ ModelFiles.ps1     (copy) the models folder, the models in it, the running model
│   ├─ Engine.ps1         (copy) which llama.cpp build is used
│   ├─ Routes.ps1         this app's addresses (/api/...) and the function behind each
│   ├─ ModelRunner.ps1    starting and stopping llama-server.exe; status; one model on the computer
│   ├─ Chats.ps1          chats: one file each in data\chats
│   ├─ WebPages.ps1       fetching web pages for the web tools (public sites only)
│   ├─ Files.ps1          reading files for the model, only in the allowed folders
│   └─ Library.ps1        the offline library: kiwix-serve, search, pages (see above)
├─ window/                Window.ps1 (copy), the WebView2 files, webview-data (browser cache, not in Git)
├─ web/
│   ├─ chat.html          the page
│   ├─ css/               base.css, markdown.css (copies), chat.css
│   ├─ js/                start with main.js: it lists every file and its job
│   │   ├─ api.js         (copy) talking to the control server
│   │   ├─ config.js      (copy, with Llama Code) the ports and limits from config\ (/api/config)
│   │   ├─ model-api.js   talking to the model (modelUrl(), port 8080): streamChat, getContextSize
│   │   └─ tools/         the tools the model can use; start with registry.js
│   └─ vendor/            libraries, never edited
├─ tests/                 see "Testing" below
└─ data/                  the user's (not in Git; never delete or rewrite)
    ├─ chats/             one file per chat: "<yyyy-MM-dd> <title>.json"
    ├─ window.json        the window's size and place
    ├─ library.xml        the offline library's book list for kiwix-serve (made again when books change)
    ├─ library-books.txt  the names and sizes library.xml was made from
    ├─ server.log         llama-server's messages (shown when a model fails to load)
    └─ server.out.log     llama-server's other output, with the speed of each answer
```

## Addresses (server/Routes.ps1)

| Address | What it does |
|---|---|
| `/api/models` | The models and helper files on this computer |
| `/api/status` | The model: running, ready, crashed, its name, vision, speed-up file |
| `/api/load` | Load a model: `{ model, ctx, ngl, flashAttn, draft }`. Error: `{ error }`, shown by the page |
| `/api/unload` | Eject the model |
| `/api/log` | The last 60 lines of llama-server's messages |
| `/api/chats`, `/api/chats/read`, `/save`, `/delete`, `/folder` | Chat files |
| `/api/pagesettings` | Read and save the page's settings |
| `/api/fetch` | A web page for the web tools |
| `/api/files/list`, `/api/files/read` | Folders and files for the file tools |
| `/api/library/status` | The offline library: `{ folder, problem, books, running }` |
| `/api/library/search` | `{ query, collection }` → `{ results: [{ title, link, snippet, book }] }` |
| `/api/library/read` | `{ link }` (from a search) → `{ link, html }` |

All need POST and the header `X-Llama-Studio: 1` (see Security in ../ARCHITECTURE.md).

## Where to change things

| To change... | look in |
|---|---|
| how llama-server is started (its flags) | `Start-Model` in `server/ModelRunner.ps1` |
| the one-model rule | `Assert-NoOtherModel`, `Find-OtherModels`, `Get-ModelOwner` in `server/ModelRunner.ps1` (a copy, also in Llama Code) |
| the speed-up file | `Get-SpeedupType` in `server/ModelRunner.ps1`; the choice: `web/js/model-picker.js` |
| what is sent to the model, reading the answer, timing numbers | `web/js/conversation.js` |
| how messages look | `web/js/messages.js`, `web/css/chat.css` |
| a tool for the model | a new file in `web/js/tools/`, then `registry.js` (see below) |
| auto-compact (summarizing long chats) | `web/js/compaction.js` |
| a setting in the Settings window | `web/chat.html` (the field) + `SETTING_IDS` in `web/js/settings.js` |

### Adding a tool

A tool is an object with three parts (see `web/js/tools/calculator.js`):

```js
{
  definition: { name, description, parameters },   // what the model sees (JSON Schema)
  run: async (args) => 'text for the model',        // what it does
  describe: (args) => ['Searched the web for', args.query],   // the line shown in the chat
}
```

Add it to `availableTools()` in `registry.js`. The calculator and date tools are always offered;
Web, Files and Library can be turned off. If a tool needs to read or fetch something, the page can't do
that itself: add an address in `server/Routes.ps1` and a function in a file in `server/`.

## The data files

**A chat** (`data\chats\*.json`), saved whole after every change:

```js
{
  id, title, renamed,                 // renamed: the user chose the title (no automatic title)
  msgs: [
    { role: 'user', content, attachments: [{ type: 'image', dataUrl } | { type: 'file', name, text }] },
    { role: 'assistant', content, reasoning, thinkSeconds, stat, tools: [{ name, args, result }],
      timing },                       // stat: the text under the answer; timing: its numbers (below)
  ],
  summary: { text, upTo },            // auto-compact: messages before index upTo are summarized
  contextUsed: { tokens, messageCount, summaryUpTo },   // last measured size, for the meter
}
```

`timing` (made by `makeTiming` in conversation.js; answers from before 2026-12-13 have none), to
compare models and speed-up files later:

| Field | Meaning |
|---|---|
| `at` | When the answer finished, `"2026-12-13 10:05:12"` (this computer's time) |
| `model`, `speedup` | File name of the model, and of the speed-up file (or null) |
| `totalSeconds` | From sending the question to the end of the answer |
| `firstTokenSeconds` | Until the first word (or thinking) appeared |
| `tokens`, `tokensPerSecond` | Tokens written (thinking included), and how fast |
| `readTokens`, `readTokensPerSecond` | Tokens of the question read, without those remembered from earlier messages |
| `rounds` | Times the model was asked: more than 1 when it used tools (the numbers add up all rounds) |
| `stopped` | You pressed Stop: token numbers are rough, reading numbers 0 |
| `guessesRight` | Only with a speed-up file: percent of its guesses that were right |

**config\settings.json**: `page` holds every field listed in `SETTING_IDS`, plus the last model used,
`modelNames` (the user's own names for models) and `speedups` (the speed-up file chosen for each
model).

## Testing

Close Llama Chat first (port 8787), and stop only what you started. Tests:
[../tests/README.md](../tests/README.md) (they use `tests\TestHelpers.ps1`, which keeps these rules).

- `tests\page.model-test.ps1`: the real window: `limits.json` reaches the page, the model
  address comes from `config\app.json`, a name not in `limits.json` is an error, and an answer
  streams through `modelUrl()`. No chat is saved. Loads the smallest model once.
- `tests\one-model.model-test.ps1`: the one-model rule from Llama Chat's side: the note file,
  reload, eject, a model left behind by a Chat stopped by force, a model with no note. The
  "other app" is `ModelRunner.ps1` dot-sourced in another PowerShell with Llama Code's port.
  Loads the smallest model four times. `..\Llama Code\tests\chat-and-code.model-test.ps1` does
  the same with both real servers.
- `tests\library.test.ps1 [-LibraryFolder 'E:\Offline Library']`: the offline library
  addresses: no folder, a missing folder, search, read, bad links refused, kiwix-serve stopped
  with the server. The real-folder part needs DevDocs Babel in it; otherwise it is skipped.
- `tests\library-page.test.ps1 [-LibraryFolder ...]`: the same in the real window, no model:
  the Library toggle, the folder and its status line in Settings, the tools offered, the library
  tools run from the page, and the "Allow this?" window before a web search.
- **The server alone** (`Start-TestServer 'Llama Chat'`): without a window it never gets
  `/api/hello`, so it runs until `/api/quit`, which also ejects the model. After one hello it
  stops 30 seconds after the last. Stopping it by force skips the eject: llama-server keeps
  running (then it is "left behind", see above).
- **Don't hold a process object of llama-server** in a test script (`Get-Process`,
  `Wait-Process`): after it is stopped, Windows keeps it in the process list until the handle is
  let go. Ask with `Get-CimInstance Win32_Process` (`Get-LlamaServers` in the test helpers).
- **The page**: start `Llama Chat.bat` with
  `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=9334` and use
  `tools\page-devtools.ps1 -App Chat -Run "..."` or `-Screenshot`. Wrap page code in
  `(() => { ... })()`; after loading, check the model with `POST /api/status`, not the page;
  the Load button changes from Eject to Load only at the next status check. More lessons:
  ROADMAP.md, 2026-12-13 "Record the model test and how to drive Llama Chat".
- Requests with Chinese text must be sent as UTF-8 bytes from Windows PowerShell 5.1
  (`tools\call-api.ps1` and the test helpers do).
