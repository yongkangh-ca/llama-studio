# How Llama Studio is built

A map of the code for anyone changing it, people and AI assistants alike.
For what the apps do and how to use them, see [README.md](README.md).
Each app folder has its own, more detailed map: `Llama Chat/ARCHITECTURE.md`,
`Llama Explore/ARCHITECTURE.md`, `Llama Code/ARCHITECTURE.md`.

## The big picture

Nothing needs installing: everything uses what comes with Windows 11 (PowerShell 5.1, WebView2,
curl) plus llama.cpp.

Llama Studio is three separate apps: each has its own control server, port, window, pages and
data. The code they have in common is in one place, `shared/`, and each app runs it for itself.

| App | Window port | Model port | What it does |
|---|---|---|---|
| **Llama Chat** | 8787 | 8080 | Load a model and chat with it |
| **Llama Explore** | 8788 | (none) | Find, download and delete models; install and update llama.cpp |
| **Llama Code** | 8789 | 8081 | Run a model for coding agents (OpenCode in the WSL sandbox): dashboard, settings for tools |

Besides `shared/` they share only two folders: `models` and `bin` (llama.cpp).

```
 <App>\<App>.bat ──► shared\window\Window.ps1 -AppDir <App>     the window (WebView2), shows the app's page
 (or desktop           │ starts it if it is not running yet
  shortcut)            ▼
                     shared\server\Server.ps1 -AppDir <App>     control server: 8787 Chat, 8788 Explore, 8789 Code
                       │ loads the parts in <App>\config\app.json "serverParts"
                       │ (from <App>\server, or else shared\server)
                       ├─ Llama Chat, Llama Code: starts and stops ──► llama-server.exe (8080 / 8081)
                       └─ Llama Explore: starts in the background ──► Llama Explore\server\jobs\*.ps1
```

- **The config folder** in each app holds everything that sets how the app runs:
  - `config\app.json` says what makes the app different: its title, icon, port, model port
    (`modelPort`), the folders it uses (`paths`: models, engine, data, relative to the app's
    folder), start page, which servers its pages may talk to (`pageMayConnectTo`), which server
    files to load (`serverParts`), what to run when it closes (`whenClosing`), and which other
    apps it may open (`otherApps`). The code reads it; the code itself is the same where possible.
  - `config\limits.json`: the numbers that tune the app (warning lines, how often to ask, how
    much to keep...), each explained in its `"_about"`. The server reads them with
    `Get-Limit 'name'` (Server.ps1), the pages with `limit('name')` (`web/js/config.js`, from
    `/api/config`). A name that is not there is an error, never a silent default.
  - `config\settings.json`: the user's choices (Settings.ps1). Not in Git. Before 2026-12-13
    it was `data\settings.json`; Settings.ps1 moves an old one once.
  - Not in config, on purpose: the security rules (Http.ps1, Files.ps1...), and keys.
- **Code several apps use is in `shared/`, once**: `server/` (`Server.ps1`, `Http.ps1`,
  `Settings.ps1`, `ModelFiles.ps1`, `Engine.ps1`, and `ModelRunner.ps1` for Chat and Code),
  `window/` (`Window.ps1` and the WebView2 files), `web/` (`css/base.css`, `css/markdown.css`,
  `js/api.js`, `util.js`, `format.js`, `config.js`, `markdown.js`, and the libraries in `vendor/`
  that Chat and Explore both use). Before 2026-12-19 each app had its own copy of these.
  - A file a page asks for (`/css/base.css`) is looked up in the app's `web` folder, then in
    `shared\web` (`Find-WebFile` in `Http.ps1`). So pages load shared files as if they were their own.
  - A server part in `serverParts` is looked up in the app's `server` folder, then in
    `shared\server` (`Find-ServerPart` in `Server.ps1`). The app's own file wins.
  - A change to a shared file changes every app that uses it: test all of them.
- **The control server does what a page can't**: start llama-server, read and write files
  (chats, settings, the model's files), fetch web pages, download models, update llama.cpp.
- **Llama Chat's page chats with the model itself** (port 8080, OpenAI-style
  `/v1/chat/completions`, in `model-api.js`). Llama Code's page talks only to its control server;
  OpenCode, in the WSL sandbox, talks to Llama Code's model on 8081 (`docs/agent-sandbox.md`).
- **Addresses**: each app lists its own `/api/...` addresses and the code that answers them in its
  `server\Routes.ps1` (`$AppRoutes`). The few every app has (`/api/hello`, `/api/closing`,
  `/api/quit`) are in `Server.ps1`.
- **Window.ps1** is only a frame: it starts the app's control server if needed, shows its page,
  and sends web links to your normal browser. Llama Chat's Explore button opens
  `/open-app/explore`: the window sees that address and starts Window.ps1 again for Llama Explore
  (the folder comes from `otherApps` in config\app.json). Each app has one window at most.
  Each app's browser cache is in its own `<App>\window\webview-data` (not in Git).
  Window.ps1 is always started through `conhost.exe --headless` (the `.bat` files, the desktop
  shortcuts, Open-OtherApp): PowerShell then gets no console window, so no terminal shows up.
- **When the control server stops**: the window (Window.ps1, not the page) says hello every
  5 seconds (`/api/hello`) and says when it closes (`/api/closing`). Not the page, because a
  minimized page's timers are slowed down for so long that the server thought the app was closed.
  When the window is gone, the server runs `whenClosing` (Llama Chat and Llama Code eject the
  model; Llama Explore pauses downloads) and stops.
- **One model on the whole computer.** The graphics card and memory hold only one model. An
  app that has a model writes `bin\running-model.json` (which app, which model, which port);
  any other app refuses to load until that model is ejected, and never stops it. Each app runs
  its model on its own port. Details: "One model on the computer" in `Llama Chat/ARCHITECTURE.md`.
- **The apps never call each other's server.** Llama Explore learns which model runs (in any
  app) by looking at the running llama-server.exe (`Get-RunningModel` in `ModelFiles.ps1`), so
  it won't delete that model or the llama.cpp build in use. Llama Chat reloads its model list
  when its window gets the focus, so new downloads show up.

## Folders and files

```
Llama Studio/
├─ README.md                  for people who use the apps
├─ ARCHITECTURE.md            this file
├─ CLAUDE.md                  working rules for AI assistants
├─ ROADMAP.md                 what was done, when and why (newest first)
├─ mistake_note.md            walls helpers hit, and how they got past them
├─ .ignore                    folders that searches skip (vendor/, webview2/: libraries nobody edits)
├─ docs/                      guides and plans around the apps
│   ├─ agent-sandbox.md       coding with OpenCode in the WSL sandbox, with VSCodium
│   └─ llama-code-design.md   the plan for Llama Code, with the user's decisions (history)
│
├─ shared/                    code every app runs, once (see "Code several apps use" above)
│   ├─ server/                Server.ps1 (start here), Http.ps1, Settings.ps1, ModelFiles.ps1,
│   │                         Engine.ps1, ModelRunner.ps1
│   ├─ window/                Window.ps1, webview2/ (Microsoft's WebView2 SDK files)
│   └─ web/                   css/, js/, vendor/: served as if they were in each app's web/
│
├─ Llama Chat/                load a model and chat with it
├─ Llama Explore/             find, download and delete models; install llama.cpp
├─ Llama Code/                run a model for coding agents; dashboard, connection
│   Each app folder has the same shape:
│   ├─ <App>.bat              starts it (..\shared\window\Window.ps1 -AppDir <this folder>)
│   ├─ config/                app.json, limits.json, settings.json (the user's; not in Git): see above
│   ├─ <icon>.ico
│   ├─ ARCHITECTURE.md        this app's map: its files, addresses, data files, tests
│   ├─ CLAUDE.md              this app's rules for AI assistants
│   ├─ server/                the app's own server parts; Routes.ps1 lists its addresses
│   ├─ window/webview-data/   the window's browser cache (not in Git)
│   ├─ web/                   the page (.html), css/, js/ (start with main.js); Llama Chat also vendor/
│   ├─ tests/                 tests for this app (see tests/README.md)
│   └─ data/                  the user's chats, logs, downloads (not in Git; never delete or rewrite)
│
├─ tests/                     tests for all the apps, TestHelpers.ps1, run-all.ps1, README.md
├─ tools/                     scripts for people and AI helpers (project map, status, icons...),
│                             listed in tools/README.md
└─ .claude/skills/            how to write code, explain it, commit; count-changes.ps1

models\<author>\<model>\     the models (.gguf), used by every app. Not in Git (too big)
models\<author>\helper\<model>\   helper files (speed-up models, engram, imatrix; see
                              Test-HelperFile): downloaded by Llama Explore, never listed as models
bin\llama-b<build>-bin-win-<kind>\   llama.cpp; the highest build number is used. Not in Git
                              (too big, and it changes daily): without one the apps still
                              start and Llama Explore offers to install it.
bin\running-model.json        which app started the model that runs now (see above)
```

`tools\project-map.ps1` prints the whole tree with the first line of each file's header comment.

## Where to change things

| To change...                                  | look in                                                   |
|-----------------------------------------------|-----------------------------------------------------------|
| what an address like `/api/...` does          | the app's `server/Routes.ps1`, then the function it calls |
| an app's title, icon, ports, folders, server files | the app's `config/app.json`                       |
| a number that tunes an app (limits, intervals) | the app's `config/limits.json`                          |
| anything inside one app                       | "Where to change things" in that app's `ARCHITECTURE.md`  |
| how llama-server is started; the one-model rule | `shared/server/ModelRunner.ps1` (Chat and Code)         |
| colors                                        | the variables at the top of `shared/web/css/base.css`     |
| what may be loaded or called (security)       | `shared/server/Http.ps1`                                  |
| how the app finds its folders, parts and page files | `shared/server/Server.ps1`, `Find-WebFile` in `Http.ps1` |

## The data files

Each app's data files are described in its own ARCHITECTURE.md ("The data files", or the
`data/` lines of its file tree).

## Security

A model can be tricked by text it reads (a web page, a file, a model card) into trying to
send your data somewhere. The defenses, and where they are:

- **Only the app's pages may use `/api/`**: POST only, with the header `X-Llama-Studio: 1`,
  and no foreign Origin (`Test-FromApp` in `Http.ps1`). Pictures, links and other web sites
  can't send that.
- **Content-Security-Policy on every page** (`Get-SecurityPolicy` in `Http.ps1`): pages may
  load only from this app and connect only to this app and the addresses in its
  `pageMayConnectTo` (Llama Chat: its model on 8080; the others: none).
- **Pictures in Markdown** load only if stored inside the text (`data:`); others become links
  (`keepPicturesFromLoading` in `web/js/markdown.js`). Links in model cards are made
  into full https addresses, so they open in the browser, never in the app.
- **Web on in a project chat** (Llama Chat): each web tool asks first and shows exactly what it would send
  (`Llama Chat/web/js/tools/permission.js`).
- **The calculator** runs in a Web Worker whose own policy blocks every network request
  (`calculator-worker.js`, policy in `Http.ps1`), with a 10 second limit.
- **Files**: the model reads only the folder of its chat's project; the server checks every path
  against it, refuses links (junctions, symlinks) and never writes for the model
  (`Llama Chat/server/Files.ps1`). Only a file the user adds to a message is written, into that
  project folder, under a safe name that never replaces a file (`Projects.ps1`).
- **Web pages**: only public sites, never this computer or the home network; every redirect
  is checked (`Llama Chat/server/WebPages.ps1`). The ranges that are refused are listed in
  `$NonPublicNetworks` (also IPv4 written as IPv6, VPN ranges like Tailscale's, IPv6 home
  networks). An http request goes to the IP address that was checked, so a site name that
  changes its address a moment later ("DNS rebinding") can't reach the home network; for https
  the site's certificate stops that. Test: `Llama Chat/tests/web-addresses.test.ps1`.
- **Loading a model**: only a `.gguf` file inside the models folder (`Assert-InModelsFolder`
  in `ModelRunner.ps1`), like the speed-up helper files (`Get-SpeedupType`).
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
- A function that returns a byte array (or any array) hands on its items one by one: the
  caller gets an `object[]`. Return it with a comma, `return , $bytes`, and cast it again
  (`[byte[]]$bytes`) before giving it to a .NET method (`tools\make-app-icon.ps1`).
- `$x = if (...) { $bytes } else { ... }` also unrolls the array; declare the type first:
  `[byte[]]$x = @()`, then assign in the `if` (`Invoke-AppApi` in `tests\TestHelpers.ps1`).
- A string like `"$folder:"` is read as a drive-qualified variable: write `"${folder}:"`.
- A stopped process stays in the process list (with no command line) while any program still
  holds a process object of it. Look for llama-server with `Get-CimInstance Win32_Process` and
  skip entries without a command line; never keep `Get-Process` objects of it.

## Testing

Tests are scripts in `tests\` (for all apps) and in each app's `tests\` folder. How to run and
write them: [tests/README.md](tests/README.md). In short:

- Close the apps first (ports 8787, 8788, 8789; `tools\llama-status.ps1` shows what runs).
  Each app has one window at most, and the tests never touch an app the user has open.
- `tests\run-all.ps1`: the quick tests (seconds, no model). `-WithModel`: also the tests that load
  the smallest model (minutes, uses the graphics card).
- After changing a file in `shared/`, run the tests of every app that uses it.
- To look at a real window: start its `.bat` with
  `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=9334` and use
  `tools\page-devtools.ps1` (run JavaScript in the page, or save a screenshot). Only the first app
  started gets that port (each app has its own WebView2 data), so test each app on its own.
- Server functions can be tried alone by dot-sourcing the server files in a separate
  PowerShell with test folders for `$DataDir`, `$ModelsDir` and `$EngineDir`.
