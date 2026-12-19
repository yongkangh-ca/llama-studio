# How Llama Studio is built

A map of the code for anyone changing it, people and AI assistants alike.
For what the apps do and how to use them, see [README.md](README.md).
Each app folder has its own, more detailed map: `Llama Chat/ARCHITECTURE.md`,
`Llama Explore/ARCHITECTURE.md`, `Llama Code/ARCHITECTURE.md`.

## The big picture

Llama Studio runs on Linux (made for Linux Mint and Ubuntu; the Windows version is in Git, on the
branch `main`). Nothing needs installing: everything uses what comes with the desktop (Python 3,
GTK 3 and WebKitGTK for the window, curl) plus llama.cpp.

Llama Studio is three separate apps. Each app folder works alone: its own control server, its own
port, its own window, its own pages and its own data.

| App | Window port | Model port | What it does |
|---|---|---|---|
| **Llama Chat** | 8787 | 8080 | Load a model and chat with it |
| **Llama Explore** | 8788 | (none) | Find, download and delete models; install and update llama.cpp |
| **Llama Code** | 8789 | 8081 | Run a model for coding agents (OpenCode, for example): dashboard, settings for tools |

They share only two folders: `models` and `bin` (llama.cpp), both inside `Llama Studio`.

```
 <App>/start.sh ──► <App>/window/window.py     the window (GTK and WebKitGTK), shows the app's page
 (or the menu        │ starts it if it is not running yet
  entry)             ▼
                   <App>/server/server.py     control server: 8787 Chat, 8788 Explore, 8789 Code
                     │
                     ├─ Llama Chat, Llama Code: starts and stops ──► llama-server (8080 / 8081)
                     └─ Llama Explore: starts in the background ──► server/jobs/*.py
```

- **The config folder** in each app holds everything that sets how the app runs:
  - `config/app.json` says what makes the app different: its title, icon, port, model port
    (`modelPort`), the folders it uses (`paths`: models, engine, data, relative to the app's
    folder), start page, which servers its pages may talk to (`pageMayConnectTo`), and which
    other apps it may open (`otherApps`). The code reads it (`app_config.py`); the code itself
    is the same where possible.
  - `config/limits.json`: the numbers that tune the app (warning lines, how often to ask, how
    much to keep...), each explained in its `"_about"`. The server reads them with
    `get_limit('name')` (`app_config.py`), the pages with `limit('name')` (`web/js/config.js`, from
    `/api/config`). A name that is not there is an error, never a silent default.
  - `config/settings.json`: the user's choices (`settings.py`). Not in Git.
  - Not in config, on purpose: the security rules (http_server.py, project_files.py...), and keys.
- **Some files are in several apps, as copies**: `start.sh`, `window.py`, `server.py`,
  `app_config.py`, `http_server.py`, `settings.py`, `model_files.py`, `engine.py`, `base.css`,
  `api.js`, `util.js`, `format.js` in every app; `model_runner.py`, `config.js` in Chat and Code;
  `markdown.css`, `markdown.js` in Chat and Explore. Change every copy the same way and run
  `.claude/skills/how-to-write-code/compare_copies.py` (it has the list): it shows copies that differ.
- **The control server does what a page can't**: start llama-server, read and write files
  (chats, settings, the model's files), fetch web pages, download models, update llama.cpp.
- **Llama Chat's page chats with the model itself** (port 8080, OpenAI-style
  `/v1/chat/completions`, in `model-api.js`). Llama Code's page talks only to its control server;
  a coding agent (OpenCode, for example) talks to Llama Code's model on 8081.
- **Addresses**: each app lists its own `/api/...` addresses and the code that answers them in its
  `server/routes.py` (`ROUTES`). The few every app has (`/api/hello`, `/api/closing`,
  `/api/quit`) are in `server.py`.
- **window.py** is only a frame: it starts the app's control server if needed, shows its page,
  and sends web links to your normal browser. Llama Chat's Explore button opens
  `/open-app/explore`: the window sees that address and starts Llama Explore's own window.py
  (the folder comes from `otherApps` in config/app.json). Each app has one window at most: GTK
  allows one running copy for each `windowId`, and starting the app again brings its window to
  the front. `tools/make_shortcut.py` puts the apps into the desktop's menu.
- **When the control server stops**: the window (window.py, not the page) says hello every
  5 seconds (`/api/hello`) and says when it closes (`/api/closing`). Not the page, because a
  minimized page's timers are slowed down for so long that the server thought the app was closed.
  When the window is gone, the server runs `WHEN_CLOSING` from `routes.py` (Llama Chat and Llama Code eject the
  model; Llama Explore pauses downloads) and stops.
- **One model on the whole computer.** The graphics card and memory hold only one model. An
  app that has a model writes `bin/running-model.json` (which app, which model, which port);
  any other app refuses to load until that model is ejected, and never stops it. Each app runs
  its model on its own port. Details: "One model on the computer" in `Llama Chat/ARCHITECTURE.md`.
- **The apps never call each other's server.** Llama Explore learns which model runs (in any
  app) by looking at the running llama-server (`find_llama_servers` in `model_files.py`), so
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
├─ docs/                      guides for things around the apps
│   └─ agent-sandbox.md       coding with OpenCode in a sandbox (written for Windows with WSL)
├─ LLAMA-CODE-DESIGN.md       the plan for Llama Code, with the user's decisions
│
├─ Llama Chat/                load a model and chat with it
├─ Llama Explore/             find, download and delete models; install llama.cpp
├─ Llama Code/                run a model for coding agents; dashboard, connection
│   Each app folder has the same shape:
│   ├─ start.sh               starts it (window/window.py)
│   ├─ config/                app.json, limits.json, settings.json (the user's; not in Git): see above
│   ├─ <icon>.png
│   ├─ ARCHITECTURE.md        this app's map: its files, addresses, data files, tests
│   ├─ CLAUDE.md              this app's rules for AI assistants
│   ├─ server/                the control server (start with server.py; routes.py lists the addresses)
│   ├─ window/                window.py: the app's window
│   ├─ web/                   the page (.html), css/, js/ (start with main.js), vendor/ (libraries)
│   ├─ tests/                 tests for this app (see tests/README.md)
│   └─ data/                  the user's chats, logs, downloads (not in Git; never delete or rewrite)
│
├─ tests/                     tests for all the apps, test_helpers.py, run_all.py, README.md
├─ tools/                     scripts for people and AI helpers (project map, status, menu entries...),
│                             listed in tools/README.md
└─ .claude/skills/            how to write code, explain it, commit; compare_copies.py,
                              count_changes.py

models/<author>/<model>/     the models (.gguf), used by every app. Not in Git (too big)
models/<author>/helper/<model>/   helper files (speed-up models, engram, imatrix; see
                              is_helper_file): downloaded by Llama Explore, never listed as models
bin/llama-b<build>-bin-ubuntu-<kind>/   llama.cpp; the highest build number is used. Not in Git
                              (too big, and it changes daily): without one the apps still
                              start and Llama Explore offers to install it.
                              Both folders, and each build in bin, may be links to folders elsewhere.
bin/running-model.json        which app started the model that runs now (see above)
```

`tools/project_map.py` prints the whole tree with the first line of each file's header comment.

## Where to change things

| To change...                                  | look in                                                   |
|-----------------------------------------------|-----------------------------------------------------------|
| what an address like `/api/...` does          | the app's `server/routes.py`, then the function it calls |
| an app's title, icon, ports, folders | the app's `config/app.json`                       |
| a number that tunes an app (limits, intervals) | the app's `config/limits.json`                          |
| anything inside one app                       | "Where to change things" in that app's `ARCHITECTURE.md`  |
| how llama-server is started; the one-model rule | `server/model_runner.py` (Chat and Code: both copies)   |
| colors                                        | the variables at the top of `web/css/base.css` (every copy) |
| what may be loaded or called (security)       | `server/http_server.py` (every copy)                            |

## The data files

Each app's data files are described in its own ARCHITECTURE.md ("The data files", or the
`data/` lines of its file tree).

## Security

A model can be tricked by text it reads (a web page, a file, a model card) into trying to
send your data somewhere. The defenses, and where they are:

- **Only the app's pages may use `/api/`**: POST only, with the header `X-Llama-Studio: 1`,
  and no foreign Origin (`is_from_app` in `http_server.py`). Pictures, links and other web sites
  can't send that.
- **Content-Security-Policy on every page** (`security_policy` in `http_server.py`): pages may
  load only from this app and connect only to this app and the addresses in its
  `pageMayConnectTo` (Llama Chat: its model on 8080; the others: none).
- **Pictures in Markdown** load only if stored inside the text (`data:`); others become links
  (`keepPicturesFromLoading` in `web/js/markdown.js`). Links in model cards are made
  into full https addresses, so they open in the browser, never in the app.
- **Web on in a project chat** (Llama Chat): each web tool asks first and shows exactly what it would send
  (`Llama Chat/web/js/tools/permission.js`).
- **The calculator** runs in a Web Worker whose own policy blocks every network request
  (`calculator-worker.js`, policy in `http_server.py`), with a 10 second limit.
- **Files**: the model reads only the folder of its chat's project; the server checks every path
  against it, refuses links (symlinks) and never writes for the model
  (`Llama Chat/server/project_files.py`). Only a file the user adds to a message is written, into that
  project folder, under a safe name that never replaces a file (`projects.py`).
- **Web pages**: only public sites, never this computer or the home network; every redirect
  is checked (`Llama Chat/server/web_pages.py`). The ranges that are refused are listed in
  `NON_PUBLIC_NETWORKS` (also IPv4 written as IPv6, VPN ranges like Tailscale's, IPv6 home
  networks). The request goes to the IP address that was checked, so a site name that changes its
  address a moment later ("DNS rebinding") can't reach the home network; for https the
  certificate is still compared with the site's name. Test: `Llama Chat/tests/web_addresses_test.py`.
- **Loading a model**: only a `.gguf` file inside the models folder (`check_model_path`
  in `model_runner.py`), like the speed-up helper files (`check_speedup_path`).
- **Downloads and updates** only from huggingface.co and GitHub; names and paths are checked;
  llama.cpp updates must match GitHub's checksum and pass a test run before use.

## Conventions

- **English only** in code, comments and names. Comments explain *why*, in plain words, for
  readers who are not programmers.
- **One file, one job.** Each file starts with a comment saying what it does and which files
  it works with. Folder `main.js` / `server.py` files list the others.
- **Names say what things are**: `model_runner` runs a model, `model_downloads` downloads them,
  `model-picker.js` is the model list in Llama Chat's message box. "Hub" in function and address
  names means the Hugging Face Hub.
- **No build step, no packages.** The pages are plain ES modules loaded by the browser; the
  server is plain Python 3 with only what comes with Python. Libraries live in each app's `web/vendor/`.
- **Files are written whole and safely**: chats are written to a temporary file and then swapped
  in (`write_file_safely`), so a crash never leaves half a chat.
- **Talk honestly to other sites**: Hugging Face, GitHub and Wikipedia get the real User-Agent
  (`HONEST_AGENT` in `app_config.py`). Other web pages for the web tools are fetched with a normal
  browser User-Agent (`_user_agent` in `web_pages.py`).

## Linux and Python pitfalls (all met in this project)

- A file name may have 255 **bytes**, not characters, and one Chinese character takes 3 bytes
  (`make_safe_name` in `Llama Chat/server/file_names.py` cuts by bytes).
- File names are case-sensitive, and `\` is a normal character in them, not a separator.
- A folder may be a link. `rmtree` refuses to delete a link, and two paths can be the same file:
  compare `os.path.realpath(...)`.
- A program in a script's folder can't have the name of a Python module the script needs
  (`http.py`, `json.py`...): Python would import it instead. So the file is `http_server.py`.
- The same server answers several requests at once (threads). Only `SLOW_ROUTES` run next to
  other addresses; everything else waits for its turn (`one_at_a_time` in `http_server.py`).
- A stopped child process stays in `/proc` with an empty command line until its parent asks for
  its result (`poll()` or `wait()`). `find_llama_servers` skips those.
- In the WebKitGTK window, `alert`, `confirm` and `prompt` work; a page cannot open a second
  window (`on_new_window` in `window.py`).

## Testing

Tests are scripts in `tests/` (for all apps) and in each app's `tests/` folder. How to run and
write them: [tests/README.md](tests/README.md). In short:

- They work in a temporary copy of the apps, with other ports (10000 higher) and their own
  models, chats and settings. So the apps may be open, and nothing of the user's is touched.
- `python3 tests/run_all.py`: every test, about a minute. A pretend llama-server answers in
  place of a model, so no model and no graphics card are needed.
- After changing a copied file, run `compare_copies.py` (`tests/copies_test.py` does too).
- The page tests open the app's real window off the screen, click in it and can save a picture
  (`TestWindow.save_picture`).
- `python3 tools/llama_status.py` shows what runs now.
