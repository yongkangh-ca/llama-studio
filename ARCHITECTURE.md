# How Llama Studio is built

A map of the code for anyone changing it, people and AI assistants alike.
For what the app does and how to use it, see [README.md](README.md).

## The big picture

Three kinds of programs run together. Nothing needs installing: everything uses what comes
with Windows 11 (PowerShell 5.1, WebView2, curl) plus llama.cpp.

Llama Studio is two apps that share one control server. Each app has its own folder with
everything that is only its own; what both use is in `Shared`:

- **Llama Chat** (`Llama Chat\`): load a model and chat with it.
- **Llama Explore** (`Llama Explore\`): find, download and delete models; install and update llama.cpp.
- **Shared** (`Shared\`): the control server's core, the app window, and pages' common parts.

```
 Llama Chat\Llama Chat.bat       ──► Shared\window\Window.ps1 -App chat      window: /chat/chat.html
 Llama Explore\Llama Explore.bat ──► Shared\window\Window.ps1 -App explore   window: /explore/explore.html
                                       │ starts it if it is not running yet
                                       ▼
                                     Shared\server\Server.ps1     control server, http://127.0.0.1:8787
                                       │  loads each app's server files and Routes.ps1
                                       │  serves the pages and answers /api/... requests
                                       │  starts and stops ──► llama-server.exe   the model, port 8080
                                       │  starts in the background ──► Llama Explore\server\jobs\*.ps1
```

- **The pages do the chatting.** Llama Chat sends your messages straight to llama-server
  (port 8080, OpenAI-style `/v1/chat/completions`) and shows the answer as it streams in.
  Tools the model asks for (web search, reading files...) run in the page.
- **The control server does what a page can't**: start llama-server, read and write files
  (chats, settings, the model's files), fetch web pages, download models, update llama.cpp.
  It is one PowerShell process: `Server.ps1` loads the server files of `Shared`, `Llama Chat` and
  `Llama Explore`, so a function in one can call a function in another.
- **Addresses**: each app lists its own `/api/...` addresses and the code that answers them in its
  `server\Routes.ps1` (`$ChatRoutes`, `$ExploreRoutes`); the few both use are in `Server.ps1`
  ("Shared addresses"). An address may be listed only once.
- **Page addresses** start with the folder they come from: `/chat/...` is `Llama Chat\web\...`,
  `/explore/...` is `Llama Explore\web\...`, `/shared/...` is `Shared\web\...` (`$WebFolders` in
  `Server.ps1`, `Send-WebFile` in `Http.ps1`). Pages import shared code as `/shared/js/api.js`.
- **Window.ps1** is only a frame: it starts the control server if needed, shows one app's page,
  and sends web links to your normal browser. Llama Chat's Explore button asks it to open
  Llama Explore (a second Window.ps1). Each app has one window at most (a lock per app).
- **When the control server stops**: each page says hello every 5 seconds (`/api/hello`,
  `Shared/web/js/app-alive.js`) and says when it closes (`/api/closing`). When Llama Chat is gone,
  the model is ejected; when both apps are gone, the server stops ("Which apps are open" in
  `Server.ps1`). A page reload is not a close: the next hello within 4 seconds keeps it open.
- **The two apps talk** through the server (both read the same downloads and models), and
  Llama Explore tells Llama Chat about new or deleted models on a `BroadcastChannel`; Llama Chat
  also refreshes its model list when its window gets the focus.

## Folders and files

```
Llama Studio/
├─ README.md                  for people who use the apps
├─ ARCHITECTURE.md            this file
├─ CLAUDE.md                  working rules for AI assistants
│
├─ Llama Chat/                load a model and chat with it
│   ├─ Llama Chat.bat         starts it (Shared\window\Window.ps1 -App chat)
│   ├─ llama.ico              its icon
│   ├─ server/
│   │   ├─ Routes.ps1         its addresses (/api/...) and the function that answers each
│   │   ├─ Chats.ps1          chats: one file each in data\chats
│   │   ├─ ModelRunner.ps1    starting/stopping llama-server.exe; status
│   │   ├─ WebPages.ps1       fetching web pages for the model's web tools (public sites only)
│   │   └─ Files.ps1          reading files for the model, only in the folders allowed in Settings
│   └─ web/                   served as /chat/...
│       ├─ chat.html          the page ("/" leads here)
│       ├─ css/chat.css
│       └─ js/                start with main.js, which lists every file
│           ├─ file-reader.js an attached file -> text or picture (PDF, Word, text, images)
│           └─ tools/         the tools the model can use. Start with registry.js.
│               ├─ registry.js    which tools exist and when they are offered
│               ├─ calculator.js  (+ calculator-worker.js, the sandbox)
│               ├─ web-tools.js   web_search, open_webpage
│               ├─ file-tools.js  list_folder, read_file
│               └─ permission.js  the "Allow this?" window
│
├─ Llama Explore/             find, download and delete models; install llama.cpp
│   ├─ Llama Explore.bat      starts it (Shared\window\Window.ps1 -App explore)
│   ├─ explore.ico            its icon (the llama with a magnifying glass)
│   ├─ server/
│   │   ├─ Routes.ps1         its addresses (/api/...) and the function that answers each
│   │   ├─ HuggingFace.ps1    searching Hugging Face: models, versions, model cards, fit for this PC
│   │   ├─ ModelDownloads.ps1 model downloads (start, pause, resume, cancel, list); deleting models
│   │   ├─ EngineUpdates.ps1  looking for and installing newer llama.cpp builds from GitHub; the
│   │   │                     first install on a new computer (kind chosen from the graphics card)
│   │   └─ jobs/              scripts that run as their own hidden PowerShell process
│   │       ├─ DownloadModel.ps1  downloads one model's files with curl (resumable)
│   │       └─ UpdateEngine.ps1   downloads, checks and installs llama.cpp (newer or first build)
│   └─ web/                   served as /explore/...
│       ├─ explore.html
│       ├─ css/explore.css
│       └─ js/                start with main.js
│           ├─ discover.js    model list, chosen model, versions, model card
│           ├─ downloads.js   Downloads tab (+ progress on version buttons)
│           ├─ local-models.js  "On this computer" tab
│           ├─ llama-cpp.js   llama.cpp tab: the version in use, install, update
│           └─ common.js      small pieces shared by the tabs
│
├─ Shared/                    used by both apps
│   ├─ server/                the control server (PowerShell 5.1). Start with Server.ps1.
│   │   ├─ Server.ps1         start-up, which apps are open, the shared addresses, the request loop
│   │   ├─ Http.ps1           reading requests, sending replies, security rules (who may call
│   │   │                     /api/, Content-Security-Policy, which files may be served)
│   │   ├─ Settings.ps1       data\settings.json
│   │   ├─ ModelFiles.ps1     the models folder and the models in it
│   │   └─ Engine.ps1         which llama.cpp build is installed and used
│   ├─ window/
│   │   ├─ Window.ps1         one app window (-App chat or explore; WinForms + WebView2);
│   │   │                     starts the control server if it is not running
│   │   ├─ webview2/          Microsoft's WebView2 SDK files (NuGet Microsoft.Web.WebView2)
│   │   └─ webview-data/      WebView2's working files (private mode: nothing of yours)
│   └─ web/                   served as /shared/...
│       ├─ css/
│       │   ├─ base.css       colors (light and dark), text, buttons, inputs
│       │   └─ markdown.css   formatted text: answers and model cards
│       ├─ js/
│       │   ├─ api.js         talking to the control server (controlFetch, callControl) and the model
│       │   ├─ app-alive.js   telling the control server the app is open (hello, closing)
│       │   ├─ util.js        $(id), icons, copy, limitText, loadScript
│       │   ├─ format.js      sizes, numbers, dates as short text
│       │   └─ markdown.js    Markdown + math + code -> safe HTML
│       └─ vendor/            ready-made libraries, never edited: marked, DOMPurify, KaTeX,
│                             highlight.js, pdf.js, mammoth
│
└─ data/                      created by the apps; everything of yours is here
    ├─ chats/                 one file per chat: "<yyyy-MM-dd> <title>.json"
    ├─ settings.json          modelsDir, page (Llama Chat's Settings window and toggles), engine,
    │                         engineOptions
    ├─ downloads/             one model download each: <id>.json (+ .state.json, .curl.log)
    ├─ engine/                a llama.cpp update in progress: update.json, update.state.json
    ├─ window-chat.json       each app's window size and place
    ├─ window-explore.json
    └─ server.log             llama-server's messages (shown when a model fails to load)

..\models\<author>\<model>\   the models (.gguf); the folder can be changed in Llama Chat's Settings
..\llama-b<build>-bin-win-<kind>\   llama.cpp; the highest build number is used. Not in Git
                              (too big, and it changes daily): without one the apps still
                              start and Llama Explore offers to install it.
```

## Where to change things

| To change...                                  | look in                                                   |
|-----------------------------------------------|-----------------------------------------------------------|
| what an address like `/api/...` does          | the app's `server/Routes.ps1`, then the function it calls |
| how llama-server is started (flags)           | `Start-Model` in `Llama Chat/server/ModelRunner.ps1`      |
| what is sent to the model, reading the answer | `Llama Chat/web/js/conversation.js`                       |
| how messages look                             | `Llama Chat/web/js/messages.js`, `Llama Chat/web/css/chat.css` |
| add a tool for the model                      | a new file in `Llama Chat/web/js/tools/`, then add it in `registry.js` (see below) |
| auto-compact (summarizing long chats)         | `Llama Chat/web/js/compaction.js`                         |
| a setting in the Settings window              | `Llama Chat/web/chat.html` (the field) + `SETTING_IDS` in `Llama Chat/web/js/settings.js` |
| colors                                        | the variables at the top of `Shared/web/css/base.css`     |
| Hugging Face search and model facts           | `Llama Explore/server/HuggingFace.ps1`, `Llama Explore/web/js/discover.js` |
| how downloads work                            | `Llama Explore/server/ModelDownloads.ps1`, `Llama Explore/server/jobs/DownloadModel.ps1` |
| llama.cpp updates                             | `Llama Explore/server/EngineUpdates.ps1`, `.../jobs/UpdateEngine.ps1`, `Llama Explore/web/js/llama-cpp.js` |
| what may be loaded or called (security)       | `Shared/server/Http.ps1`                                  |
### Adding a tool

A tool is an object with three parts (see `Llama Chat/web/js/tools/calculator.js`):

```js
{
  definition: { name, description, parameters },   // what the model sees (JSON Schema)
  run: async (args) => 'text for the model',        // what it does
  describe: (args) => ['Searched the web for', args.query],   // the line shown in the chat
}
```

Add it to `availableTools()` in `registry.js`. If it needs to read or fetch something, the page
can't do that itself: add an address in `Llama Chat/server/Routes.ps1` and a function in a file in `Llama Chat/server`.

## The data files

**A chat** (`data\chats\*.json`), saved whole after every change:

```js
{
  id, title, renamed,                 // renamed: the user chose the title (no automatic title)
  msgs: [
    { role: 'user', content, attachments: [{ type: 'image', dataUrl } | { type: 'file', name, text }] },
    { role: 'assistant', content, reasoning, thinkSeconds, stat, tools: [{ name, args, result }] },
  ],
  summary: { text, upTo },            // auto-compact: messages before index upTo are summarized
  contextUsed: { tokens, messageCount, summaryUpTo },   // last measured size, for the meter
}
```

**settings.json**: `modelsDir`; `page` (every field listed in `SETTING_IDS`, plus the last model
used, and `modelNames`: your own names for models); `engine` (`latest`: the newest llama.cpp build found on GitHub, `checkedAt`); `engineOptions` (`autoCheck`, `autoInstall`: the two choices on the llama.cpp tab).

## Security

A model can be tricked by text it reads (a web page, a file, a model card) into trying to
send your data somewhere. The defenses, and where they are:

- **Only the app's pages may use `/api/`**: POST only, with the header `X-Llama-Studio: 1`,
  and no foreign Origin (`Test-FromApp` in `Http.ps1`). Pictures, links and other web sites
  can't send that.
- **Content-Security-Policy on every page** (`Get-SecurityPolicy` in `Http.ps1`): pages may
  load only from this app and connect only to this app and llama-server.
- **Pictures in Markdown** load only if stored inside the text (`data:`); others become links
  (`keepPicturesFromLoading` in `Shared/web/js/markdown.js`). Links in model cards are made
  into full https addresses, so they open in the browser, never in the app.
- **Web + Files both on**: each web tool asks first and shows exactly what it would send
  (`Llama Chat/web/js/tools/permission.js`).
- **The calculator** runs in a Web Worker whose own policy blocks every network request
  (`calculator-worker.js`, policy in `Http.ps1`), with a 10 second limit.
- **Files**: the server checks every path against the allowed folders, refuses links
  (junctions, symlinks) and never writes (`Llama Chat/server/Files.ps1`).
- **Web pages**: only public sites, never this computer or the home network; every redirect
  is checked (`Llama Chat/server/WebPages.ps1`).
- **Downloads and updates** only from huggingface.co and GitHub; names and paths are checked;
  llama.cpp updates must match GitHub's checksum and pass a test run before use.

## Conventions

- **English only** in code, comments and names. Comments explain *why*, in plain words, for
  readers who are not programmers.
- **One file, one job.** Each file starts with a comment saying what it does and which files
  it works with. Folder `main.js` / `Server.ps1` files list the others.
- **Names say what things are**: `ModelRunner` runs a model, `ModelDownloads` downloads them,
  `model-picker.js` is the model list at the top of Llama Chat. "Hub" in function and address
  names means the Hugging Face Hub.
- **No build step, no packages.** The pages are plain ES modules loaded by the browser; the
  server is plain Windows PowerShell 5.1. Libraries live in `Shared/web/vendor/`.
- **Files are written whole and safely**: chats are written to a temporary file and then swapped
  in (`Save-ChatFile`), so a crash never leaves half a chat.
- **Talk honestly to other sites**: Hugging Face, GitHub and Wikipedia get the real User-Agent
  (`$HonestAgent` in `Server.ps1`). Other web pages for the web tools are fetched with a normal
  browser User-Agent (`Get-UserAgent` in `WebPages.ps1`).

## Windows PowerShell 5.1 pitfalls (all met in this project)

- A list with 0 or 1 items becomes `{}` or a single value in JSON. Keep lists with
  `$x = @(...)` before putting them in a reply.
- `Invoke-RestMethod` hands a JSON list on as one object: assign it to a variable and return
  the variable (`Invoke-HubApi`).
- `@(@('a','b'))` is flattened into one list: a list of pairs needs care.
- `$null` passed to a .NET method becomes `""`: use `[NullString]::Value`.
- `Get-Content` and `Set-Content` use the old Windows code page: read and write text with
  `[IO.File]` and UTF-8 (without BOM) instead.
- `$Request.QueryString` decodes Chinese wrongly: use `[Web.HttpUtility]::ParseQueryString`.
- A file that is dot-sourced (`. file.ps1`) gets its own `$PSScriptRoot`: the folder of that file.

## Testing

There are no automated tests. To check a change, run the app and use it. For scripted checks:

- Set `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=9334` before starting
  `Shared\window\Window.ps1`; the pages can then be driven over the Chrome DevTools Protocol.
- Each app has one window at most (a lock per app): close both apps before starting test windows.
  Start a test with `Shared\window\Window.ps1 -App chat` (with Start-Process, but without its `-WindowStyle Hidden`: that would hide the app window); it starts the control server too.
- Server functions can be tried alone by dot-sourcing the server files in a separate
  PowerShell with test folders for `$DataDir` and `$RootDir`.
