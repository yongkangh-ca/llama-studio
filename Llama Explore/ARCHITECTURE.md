# How Llama Explore is built

Llama Explore finds models on Hugging Face, downloads them, deletes them, and installs and
updates llama.cpp (the engine that runs the models). It never runs a model itself. This file is
the map of this app only, for people and AI assistants who change it. The map of all of Llama
Studio (the apps, the shared folders, security, Linux and Python pitfalls) is
[../ARCHITECTURE.md](../ARCHITECTURE.md): read that first.

## The big picture

```
 start.sh ──► window/window.py       the window (GTK and WebKitGTK), shows web/explore.html
                │ starts it if it is not running yet
                ▼
              server/server.py       control server, http://127.0.0.1:8788
                │ asks huggingface.co and GitHub (honest User-Agent)
                │ starts in the background, one program each:
                ├─► server/jobs/download_model.py   one model download (curl, resumable)
                └─► server/jobs/update_engine.py    one llama.cpp install or update

 writes into the shared folders:  models/   (downloads, deletes)
                                  bin/      (llama.cpp builds)
```

- **The page only shows things and sends clicks.** Every tab asks the control server
  (`POST /api/...`); the page itself never talks to the internet (its Content-Security-Policy
  allows only this app).
- **Background jobs** run as a program of their own (`background_job.py`), so the window keeps working.
  They do not report progress: the server looks at how big the files on disk are. A job only
  writes its state (`downloading`, `done`, `failed` with a message) into `data/`.
- **Downloads continue where they stopped**: each file is saved as `<name>.part` first and
  renamed when complete; curl continues a `.part` file next time. Closing the window pauses
  them (`WHEN_CLOSING`: `pause_all_downloads`, `pause_update`).
- **llama.cpp updates**: the server asks GitHub at most once a day (`/api/engine/due`, asked
  when the page opens and every hour). A new build is downloaded, its checksum checked,
  unpacked into `<folder>.partial`, test-started, and only then renamed so it is used. The
  newest two builds are kept. On a new computer the kind (CUDA, Vulkan, CPU) is chosen from
  the graphics card.
- **The model in use is never deleted**, and neither is the llama.cpp build it runs from.
  Explore finds them by looking at the running llama-server (`find_llama_servers` in
  `model_files.py`), whichever app started it (Llama Chat on 8080, Llama Code on 8081). It
  never calls another app's server.
- **Helper files** (speed-up models, imatrix, engram) go to `models/<author>/helper/<model>/`,
  never listed as models (`is_helper_file`).

## Files

```
Llama Explore/
├─ ARCHITECTURE.md        this file
├─ CLAUDE.md              short rules for AI assistants working here
├─ start.sh               (copy) starts the app (window/window.py)
├─ config/
│   ├─ app.json           title, port 8788, paths, the icon
│   ├─ limits.json        numbers that tune the app, explained in "_about": hubPageSize
│   └─ settings.json      the user's (not in Git): engine (latest build found, checkedAt),
│                         engineOptions (autoCheck, autoInstall)
├─ explore.png            the llama with a magnifying glass
├─ server/                the control server (Python). Start with server.py.
│   ├─ server.py, app_config.py, http_server.py, settings.py, model_files.py, engine.py   (copies)
│   ├─ routes.py         this app's addresses (/api/...) and the function behind each
│   ├─ hugging_face.py    search, versions, model cards, "fits this PC?" (get_fit), hardware
│   ├─ model_downloads.py downloads: start, pause, resume, cancel, list; deleting models
│   ├─ engine_updates.py  llama.cpp: is there a newer build, install it, the first install
│   ├─ background_job.py  starting and stopping a job; its state file and progress
│   └─ jobs/
│       ├─ curl_download.py    one file with curl: continues, checks size and checksum
│       ├─ job_tools.py        what both jobs share
│       ├─ download_model.py   downloads one model's files with curl
│       └─ update_engine.py    downloads, checks and installs one llama.cpp build
├─ window/                window.py (copy): the app's window
├─ web/
│   ├─ explore.html       the page: four tabs
│   ├─ css/               base.css, markdown.css (copies), explore.css
│   ├─ js/                start with main.js: it lists every file and its job
│   │   ├─ discover.js    Discover tab: model list, the chosen model, its versions, model card
│   │   ├─ downloads.js   Downloads tab (+ progress on the version buttons)
│   │   ├─ local-models.js  "On this computer" tab: models and helper files, Delete
│   │   ├─ llama-cpp.js   llama.cpp tab: the build in use, install, update, options
│   │   └─ common.js      small pieces used by more than one tab
│   └─ vendor/            libraries, never edited: marked, DOMPurify, KaTeX, highlight.js
├─ tests/                 see "Testing" below
└─ data/                  the user's (not in Git; never delete or rewrite)
    ├─ downloads/         one download each: <id>.json (+ .state.json)
    ├─ engine/            a llama.cpp install in progress: update.json, update.state.json
    └─ window.json        the window's size and place
```

## Addresses (server/routes.py)

| Address | What it does |
|---|---|
| `/api/models` | The models and helper files on this computer |
| `/api/hub/search`, `/versions`, `/card` | Hugging Face: search, a model's versions with "fits?", its card |
| `/api/hub/hardware` | Graphics card, memory, free space on the models drive (no internet) |
| `/api/downloads` | All downloads and their progress |
| `/api/downloads/start`, `/pause`, `/resume`, `/cancel`, `/clear` | One download |
| `/api/models/delete` | Delete a model (refused if it is loaded) |
| `/api/engine` | The llama.cpp in use, the newest found, the build a model uses now, options |
| `/api/engine/check` | Ask GitHub now |
| `/api/engine/due` | Ask GitHub if a day has passed; install if the user chose that |
| `/api/engine/options`, `/update`, `/cancel`, `/clear` | Choices, install, stop, forget a failed install |

All need POST and the header `X-Llama-Studio: 1` (see Security in ../ARCHITECTURE.md).

## Where to change things

| To change... | look in |
|---|---|
| Hugging Face search and model facts | `server/hugging_face.py`, `web/js/discover.js` |
| "fits this PC?" | `get_fit` in `server/hugging_face.py`; n-gram tables stay on the drive and don't count (`find_shared_tables`) |
| how downloads work | `server/model_downloads.py`, `server/jobs/download_model.py`, `web/js/downloads.js` |
| deleting models | `delete_model` in `server/model_downloads.py`, `web/js/local-models.js` |
| llama.cpp updates and the first install | `server/engine_updates.py`, `server/jobs/update_engine.py`, `web/js/llama-cpp.js` |
| which files are helpers, not models | `is_helper_file` in `server/model_files.py` (a copy: change it in every app) |

## Testing

`python3 tests/run_all.py explore` from the Llama Studio folder. The tests work in a temporary
copy, without the internet: [../tests/README.md](../tests/README.md).

- `tests/models_test.py`: deleting (all parts of a model, never the n-gram table other versions
  need, never outside the models folder), the checks before a download, downloading, pausing,
  continuing, cancelling.
- `tests/fit_test.py`: "fits this PC?" for models with an n-gram table, without the internet.
- `tests/engine_test.py`: picking a build from GitHub's list, installing, keeping two builds, and
  a wrong checksum, a build that does not start or a tricky archive that change nothing.
- `tests/page_test.py`: the tabs and Delete in the real window.
- Don't test downloads, deleting or llama.cpp installs on the user's real files without being
  asked: they change `models/` and `bin/`, which every app uses.
