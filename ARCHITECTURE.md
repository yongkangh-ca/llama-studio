# How Llama Studio is built

A map of the code for anyone changing it, people and AI assistants alike.
For what the app does and how to use it, see [README.md](README.md).

## The big picture

Nothing needs installing: everything uses what comes with Windows 11 (PowerShell 5.1, WebView2,
curl) plus llama.cpp.

Llama Studio is two separate apps. Each app folder works alone: its own control server, its own
port, its own window, its own pages and its own data.

- **Llama Chat** (`Llama Chat\`, port 8787): load a model and chat with it.
- **Llama Explore** (`Llama Explore\`, port 8788): find, download and delete models; install and
  update llama.cpp.

They share only two folders: `models` and `bin` (llama.cpp), both inside `Llama Studio`.

```
 Llama Chat\Llama Chat.bat ──► Llama Chat\window\Window.ps1        window: chat.html
                                 │ starts it if it is not running yet
                                 ▼
                               Llama Chat\server\Server.ps1        http://127.0.0.1:8787
                                 │  starts and stops ──► llama-server.exe   the model, port 8080 ("modelPort")

 Llama Explore\Llama Explore.bat ──► Llama Explore\window\Window.ps1   window: explore.html
                                 │
                                 ▼
                               Llama Explore\server\Server.ps1     http://127.0.0.1:8788
                                 │  starts in the background ──► Llama Explore\server\jobs\*.ps1
```

- **app.json** in each app folder says what makes the app different: its title, icon, port, start
  page, which servers its pages may talk to (`pageMayConnectTo`), which server files to load
  (`serverParts`), what to run when it closes (`whenClosing`), and which other apps it may open
  (`otherApps`). The code reads it; the code itself is the same where possible.
- **Some files are in both apps, as copies** (`Server.ps1`, `Http.ps1`, `Settings.ps1`,
  `ModelFiles.ps1`, `Engine.ps1`, `Window.ps1`, `base.css`, `markdown.css`, `api.js`,
  `util.js`, `format.js`, `markdown.js`). Change both copies the same way and run
  `.claude\skills\how-to-write-code\compare-copies.ps1`: it lists copies that differ.
- **The pages do the chatting.** Llama Chat sends your messages straight to llama-server
  (port 8080, OpenAI-style `/v1/chat/completions`) and shows the answer as it streams in.
  Tools the model asks for (web search, reading files...) run in the page.
- **The control server does what a page can't**: start llama-server, read and write files
  (chats, settings, the model's files), fetch web pages, download models, update llama.cpp.
- **Addresses**: each app lists its own `/api/...` addresses and the code that answers them in its
  `server\Routes.ps1` (`$AppRoutes`). The few every app has (`/api/hello`, `/api/closing`,
  `/api/quit`) are in `Server.ps1`.
- **Window.ps1** is only a frame: it starts the app's control server if needed, shows its page,
  and sends web links to your normal browser. Llama Chat's Explore button opens
  `/open-app/explore`: the window sees that address and starts Llama Explore's own Window.ps1
  (the folder comes from `otherApps` in app.json). Each app has one window at most.
  Window.ps1 is always started through `conhost.exe --headless` (the `.bat` files, the desktop
  shortcuts, Open-OtherApp): PowerShell then gets no console window, so no terminal shows up.
- **When the control server stops**: the window (Window.ps1, not the page) says hello every
  5 seconds (`/api/hello`) and says when it closes (`/api/closing`). Not the page, because a
  minimized page's timers are slowed down for so long that the server thought the app was closed.
  When the window is gone, the server runs `whenClosing` (Llama Chat ejects the model; Llama
  Explore pauses downloads) and stops.
- **One model on the whole computer.** The graphics card and memory hold only one model. An
  app that has a model writes `bin\running-model.json` (which app, which model, which port);
  any other app refuses to load until that model is ejected, and never stops it. Each app runs
  its model on its own port (`"modelPort"` in app.json: Llama Chat 8080, Llama Code 8081 later).
  Details: "One model on the computer" in `Llama Chat/ARCHITECTURE.md`.
- **Each app folder has its own `ARCHITECTURE.md` and `CLAUDE.md`** for what is true of that
  app only (Llama Chat has them; Llama Explore will get them). This file is the map of the whole.
- **The two apps never call each other's server.** Llama Explore learns which model Llama Chat
  has loaded by looking at the running llama-server.exe (`Get-RunningModel` in `ModelFiles.ps1`),
  so it won't delete that model or the llama.cpp build in use. Llama Chat reloads its model list
  when its window gets the focus, so new downloads show up.

## Folders and files

```
Llama Studio/
├─ README.md                  for people who use the apps
├─ ARCHITECTURE.md            this file
├─ CLAUDE.md                  working rules for AI assistants
│
├─ Llama Chat/                load a model and chat with it. Its own map: Llama Chat/ARCHITECTURE.md
│   ├─ Llama Chat.bat         starts it (window\Window.ps1)
│   ├─ app.json               what makes this app different (see above)
│   ├─ ARCHITECTURE.md, CLAUDE.md   this app's map and rules
│   ├─ server/                the control server: Server.ps1, Http.ps1, Settings.ps1, ModelFiles.ps1,
│   │                         Engine.ps1 (copies); Routes.ps1, ModelRunner.ps1, Chats.ps1,
│   │                         WebPages.ps1, Files.ps1
│   ├─ window/                Window.ps1 (copy), the WebView2 SDK, webview-data (browser cache)
│   ├─ web/                   chat.html; css/; js/ (start with main.js; tools/ for the model's tools)
│   └─ data/                  everything of the user's: chats/, settings.json, window.json, server.log
│
└─ Llama Explore/             find, download and delete models; install llama.cpp
    ├─ Llama Explore.bat      starts it (window\Window.ps1)
    ├─ app.json
    ├─ explore.ico            its icon (the llama with a magnifying glass)
    ├─ server/
    │   ├─ Server.ps1, Http.ps1, Settings.ps1, ModelFiles.ps1, Engine.ps1   (copies)
    │   ├─ Routes.ps1         its addresses (/api/...) and the function that answers each
    │   ├─ HuggingFace.ps1    searching Hugging Face: models, versions, model cards, fit for this PC
    │   ├─ ModelDownloads.ps1 model downloads (start, pause, resume, cancel, list); deleting models
    │   ├─ EngineUpdates.ps1  looking for and installing newer llama.cpp builds from GitHub; the
    │   │                     first install on a new computer (kind chosen from the graphics card)
    │   └─ jobs/              scripts that run as their own hidden PowerShell process
    │       ├─ DownloadModel.ps1  downloads one model's files with curl (resumable)
    │       └─ UpdateEngine.ps1   downloads, checks and installs llama.cpp (newer or first build)
    ├─ window/                (copy of Llama Chat's)
    ├─ web/
    │   ├─ explore.html
    │   ├─ css/               base.css, markdown.css (copies), explore.css
    │   ├─ js/                start with main.js
    │   │   ├─ discover.js    model list, chosen model, versions, model card
    │   │   ├─ downloads.js   Downloads tab (+ progress on version buttons)
    │   │   ├─ local-models.js  "On this computer" tab
    │   │   ├─ llama-cpp.js   llama.cpp tab: the version in use, install, update
    │   │   └─ common.js      small pieces shared by the tabs
    │   └─ vendor/            the libraries it needs: marked, DOMPurify, KaTeX, highlight.js
    └─ data/                  created by the app
        ├─ settings.json      engine, engineOptions
        ├─ downloads/         one model download each: <id>.json (+ .state.json, .curl.log)
        ├─ engine/            a llama.cpp update in progress: update.json, update.state.json
        └─ window.json

models\<author>\<model>\     the models (.gguf), used by both apps. Not in Git (too big)
models\<author>\helper\<model>\   helper files (speed-up models, engram, imatrix; see
                              Test-HelperFile): downloaded by Llama Explore, never listed as models
bin\llama-b<build>-bin-win-<kind>\   llama.cpp; the highest build number is used. Not in Git
                              (too big, and it changes daily): without one the apps still
                              start and Llama Explore offers to install it.
```

## Where to change things

| To change...                                  | look in                                                   |
|-----------------------------------------------|-----------------------------------------------------------|
| what an address like `/api/...` does          | the app's `server/Routes.ps1`, then the function it calls |
| an app's title, icon, port, server files      | the app's `app.json`                                      |
| anything in Llama Chat (the model, chatting, tools, settings) | "Where to change things" in `Llama Chat/ARCHITECTURE.md` |
| colors                                        | the variables at the top of `web/css/base.css` (both copies) |
| Hugging Face search and model facts           | `Llama Explore/server/HuggingFace.ps1`, `Llama Explore/web/js/discover.js` |
| how downloads work                            | `Llama Explore/server/ModelDownloads.ps1`, `Llama Explore/server/jobs/DownloadModel.ps1` |
| llama.cpp updates                             | `Llama Explore/server/EngineUpdates.ps1`, `.../jobs/UpdateEngine.ps1`, `Llama Explore/web/js/llama-cpp.js` |
| what may be loaded or called (security)       | `server/Http.ps1` (both copies)                           |

## The data files

Llama Chat's chats and settings: see "The data files" in
[Llama Chat/ARCHITECTURE.md](Llama%20Chat/ARCHITECTURE.md).

**settings.json** of Llama Explore: `engine` (`latest`: the newest llama.cpp build found on GitHub, `checkedAt`); `engineOptions` (`autoCheck`, `autoInstall`: the two choices on the llama.cpp tab).

## Security

A model can be tricked by text it reads (a web page, a file, a model card) into trying to
send your data somewhere. The defenses, and where they are:

- **Only the app's pages may use `/api/`**: POST only, with the header `X-Llama-Studio: 1`,
  and no foreign Origin (`Test-FromApp` in `Http.ps1`). Pictures, links and other web sites
  can't send that.
- **Content-Security-Policy on every page** (`Get-SecurityPolicy` in `Http.ps1`): pages may
  load only from this app and connect only to this app and llama-server.
- **Pictures in Markdown** load only if stored inside the text (`data:`); others become links
  (`keepPicturesFromLoading` in `web/js/markdown.js`). Links in model cards are made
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
  server is plain Windows PowerShell 5.1. Libraries live in each app's `web/vendor/`.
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
  an app's `.bat`; its page can then be driven over the Chrome DevTools Protocol. Only the first
  app started gets that port (each app has its own WebView2 data), so test each app on its own.
- Each app has one window at most: close both apps (ports 8787 and 8788) before starting test
  windows. Start a test with `cmd /c "Llama Chat\Llama Chat.bat"`; it starts the control server too.
- After changing a copied file, run `compare-copies.ps1`.
- Server functions can be tried alone by dot-sourcing the server files in a separate
  PowerShell with test folders for `$DataDir`, `$ModelsDir` and `$EngineDir`.
