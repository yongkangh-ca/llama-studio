# How Llama Chat is built

Llama Chat loads one model and chats with it. This file is the map of this app only, for
people and AI assistants who change it. The map of all of Llama Studio (both apps, the shared
folders, security, Linux and Python pitfalls) is [../ARCHITECTURE.md](../ARCHITECTURE.md): read
that first.

## The big picture

```
 start.sh ──► window/window.py          the window (GTK and WebKitGTK), shows web/chat.html
                │ starts it if it is not running yet
                ▼
              server/server.py          control server, http://127.0.0.1:8787
                │ starts and stops
                ▼
              llama-server              the model, http://127.0.0.1:8080 ("modelPort")

 web/chat.html ── chats directly with llama-server (/v1/chat/completions, streamed)
               └─ asks the control server for everything else (POST /api/...)
```

- **The page does the chatting.** `conversation.js` sends the chat to llama-server and shows
  the answer as it streams in. When the model asks for a tool, the page runs it
  (`web/js/tools/`) and asks the model again (one "round" per question to the model).
- **The control server** starts and stops llama-server, saves chats and settings, reads files
  and fetches web pages for the tools. Its addresses are in `server/routes.py`.
- **Projects**: a project is a folder, `Llama Chat/Projects/<name>` (not in Git), shared by a
  group of chats. A chat is in a project when its chat file has `"project": "<name>"`. In a
  project chat the model may read the project's files (`list_folder`, `read_file`), and a file
  added to a message is attached as always and also saved into the project folder (never
  replacing a file: "notes (2).txt"). Chats outside a project read no files. Deleting a project
  sends its folder and its chats to the trash. The page: `web/js/projects.js`; the server:
  `server/projects.py`, `server/project_files.py` (only the chat's own project folder).
  On the left, as in the Claude app: each project is a heading with its chats under it (a tree;
  10 shown, then "View all"); clicking the heading folds it; its "+" starts a chat in it. Below,
  "Chats" lists the chats in no project. The buttons of a line show only on hover.
- **When the window closes**, the server runs `WHEN_CLOSING` from `server/routes.py`: `stop_model`
  ejects the model, so it never keeps memory after the app is gone.

## One model on the computer

The computer can hold only one model in graphics memory and normal memory. So:

- Loading another model in Llama Chat stops the one before (`start_model` calls `stop_model`).
- If another app (Llama Code) has a model loaded, loading is refused with a message
  that names the app: `refuse_if_other_model` in `server/model_runner.py` (`find_other_models`
  only looks, for a page to show it before Load). Llama Chat never stops
  a model it did not start.
- The app that starts a model writes `bin/running-model.json`:
  `{ app, appPid, pid, port, model }` (`appPid`: its control server; `pid`: llama-server).
  It removes the file when it ejects. Other apps read it to know who has the model.
- A model whose app is no longer open (the app crashed or was stopped by force) is "left
  behind": the next app that loads a model stops it, so it can't block loading forever.
- A llama-server with no note in `running-model.json` was started by hand. It is never stopped:
  loading is refused, with its process number and port.
- Each app runs its model on its own port, `"modelPort"` in `config/app.json`. Llama Chat's is
  8080; `"pageMayConnectTo"` there must have the same number (it lets the page talk to the
  model): change both together. The page gets the port with `modelUrl()` (`web/js/config.js`).

## The page

The look follows llama-server's own web page: white, gray and black, with a message box that
holds everything you need for a message.

- **An empty chat** is a welcome page: "Hello there" and the message box in the middle of the
  window. With the first message the box moves to the bottom (`#main.is-empty` in `chat.css`).
- **In the message box**, below the text: add files, Web, Thinking; on the right how full the
  model's memory is (a ring; click to summarize now), the model, and Send.
- **The model list** opens from the model's name. A click on a model loads it, the pencil gives
  it your own name, and the loaded one has Eject. The speed-up choice is below the list.
- **The left side folds away** with the button at the top or Ctrl+B (`sidebar.js`). In a narrow
  window it lies over the chat.

## A model in two parts

Some models (Qwen4) have a second part, an n-gram table of about 40 GB, that serves every
version of the model, so it is stored once, under its own name. `find_missing_part` in
`model_runner.py` sees from the name ("-00001-of-00002") that a part is missing, looks for the
table (next to the model, in its `ngram` or `engram` folder, or in the author's `helper` folder)
and gives it to llama-server with `--ple`.

## Files

```
Llama Chat/
├─ ARCHITECTURE.md        this file
├─ CLAUDE.md              short rules for AI assistants working here
├─ start.sh               (copy) starts the app (window/window.py)
├─ config/
│   ├─ app.json           title, ports (port 8787, modelPort 8080), paths, the icon
│   ├─ limits.json        numbers that tune the app, each explained in "_about": when to summarize
│   │                     (compactAt, keepRecent, summaryInput, imageTokens), maxToolRounds,
│   │                     maxFileChars, maxImageSize. Read by the page with limit('name').
│   │                     promptCacheMiB: llama-server's --cache-ram; gpuRoomMiB: the room it leaves
│   │                     free on the graphics card (both in model_runner.py, get_limit)
│   └─ settings.json      the user's choices (not in Git): see "settings.json" below
├─ llama.png
├─ server/                the control server (Python). Start with server.py.
│   ├─ server.py         (copy) start-up, the common addresses (also /api/config), when to stop
│   ├─ app_config.py     (copy) reads config/: who this app is, its folders, ports and limits
│   ├─ http_server.py           (copy) requests, replies, security rules
│   ├─ settings.py       (copy) config/settings.json
│   ├─ model_files.py     (copy) the models folder, the models in it, the running llama-servers
│   ├─ engine.py         (copy) which llama.cpp build is used
│   ├─ routes.py         this app's addresses (/api/...) and the function behind each
│   ├─ model_runner.py    (copy, with Llama Code) starting and stopping llama-server; status; one model on the computer
│   ├─ chats.py          chats: one file each in data/chats
│   ├─ web_pages.py       fetching web pages for the web tools (public sites only)
│   ├─ projects.py       projects: make, list, delete (trash), save added files into one
│   ├─ file_names.py     safe names for files and folders; the trash; opening a folder
│   └─ project_files.py  reading files for the model, only in the chat's project folder
├─ Projects/              one folder per project: the user's files (not in Git; see "Projects" above)
├─ window/                window.py (copy): the app's window
├─ web/
│   ├─ chat.html          the page
│   ├─ css/               base.css, markdown.css (copies), chat.css
│   ├─ js/                start with main.js: it lists every file and its job
│   │   ├─ api.js         (copy) talking to the control server
│   │   ├─ config.js      (copy, with Llama Code) the ports and limits from config/ (/api/config)
│   │   ├─ model-api.js   talking to the model (modelUrl(), port 8080): streamChat, getContextSize
│   │   └─ tools/         the tools the model can use; start with registry.js
│   └─ vendor/            libraries, never edited
├─ tests/                 see "Testing" below
└─ data/                  the user's (not in Git; never delete or rewrite)
    ├─ chats/             one file per chat: "<yyyy-MM-dd> <title>.json"
    ├─ window.json        the window's size and place
    ├─ control-server.log the control server's own errors
    ├─ server.log         llama-server's messages (shown when a model fails to load)
    └─ server.out.log     llama-server's other output, with the speed of each answer
```

## Addresses (server/routes.py)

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
| `/api/projects` | The projects: `{ projects: [{ name, folder, files }] }` |
| `/api/projects/create`, `/delete`, `/folder` | `{ name }`: make a project, send it to the trash, open it in the file manager |
| `/api/projects/upload` | `{ project, name, base64 }`: save a file added to a message (at most 30 MB) → `{ name }` it got |
| `/api/files/list`, `/api/files/read` | `{ project, path }`: folders and files of that project, for the file tools |

All need POST and the header `X-Llama-Studio: 1` (see Security in ../ARCHITECTURE.md).

## Where to change things

| To change... | look in |
|---|---|
| how llama-server is started (its flags) | `start_model` in `server/model_runner.py` |
| the one-model rule | `refuse_if_other_model`, `find_other_models`, `read_owner_note` in `server/model_runner.py` (a copy, also in Llama Code) |
| the speed-up file | `check_speedup_path` in `server/model_runner.py`; the choice: `web/js/model-picker.js` |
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
Web can be turned off; the file tools come with a project chat. If a tool needs to read or fetch something, the page can't do
that itself: add an address in `server/routes.py` and a function in a file in `server/`.

## The data files

**A chat** (`data/chats/*.json`), saved whole after every change:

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

**config/settings.json**: `page` holds every field listed in `SETTING_IDS`, plus the last model used,
`modelNames` (the user's own names for models) and `speedups` (the speed-up file chosen for each
model).

## Testing

`python3 tests/run_all.py chat` from the Llama Studio folder runs these and the shared tests of
Llama Chat. They work in a temporary copy of the app, with a pretend llama-server:
[../tests/README.md](../tests/README.md).

- `tests/page_test.py`: the real window: the welcome page, the model list, loading, an answer,
  the ring, folding the left side, ejecting, links, your own name for a model, closing.
- `tests/projects_test.py`: projects and chats in the server: make, list, save added files (safe
  names, never replacing, 30 MB limit), read only inside the chat's project (no links), delete
  (to the trash), save and rename chats, long Chinese names.
- `tests/projects_page_test.py`: projects in the real window: "+", the project's chats under it,
  a dropped file attached and saved in the project, the file tools read it, web tools ask first,
  "New chat" outside a project, the "Move to a project" window, folding, "View all", deleting.
- `tests/web_addresses_test.py`: the web tools refuse addresses on this computer or the home
  network (also tricky ones, like IPv4 written as IPv6), and go to the checked IP address.
- `../tests/one_model_test.py`: the one-model rule with the servers of both apps: the note file,
  a model left behind, a model started by hand, llama-server's arguments, a model in two parts.
- **The server alone** (`python3 "Llama Chat/server/server.py"`): without a window it never gets
  `/api/hello`, so it runs until `/api/quit`, which also ejects the model. After one hello it
  stops 30 seconds after the last. Ctrl+C ejects the model too. Stopping it by force
  (`kill -9`) skips the eject: the model is then "left behind", see above.
