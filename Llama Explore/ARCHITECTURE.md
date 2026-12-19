# How Llama Explore is built

Llama Explore finds models on Hugging Face, downloads them, deletes them, and installs and
updates llama.cpp (the engine that runs the models). It never runs a model itself. This file is
the map of this app only, for people and AI assistants who change it. The map of all of Llama
Studio (the apps, the shared folders, security, PowerShell 5.1 pitfalls) is
[../ARCHITECTURE.md](../ARCHITECTURE.md): read that first.

## The big picture

```
 Llama Explore.bat ──► shared\window\Window.ps1 the window (WebView2), shows web\explore.html
                         │ starts it if it is not running yet
                         ▼
                       shared\server\Server.ps1 control server, http://127.0.0.1:8788
                         │ asks huggingface.co and GitHub (honest User-Agent)
                         │ starts in the background, one hidden PowerShell each:
                         ├─► server\jobs\DownloadModel.ps1   one model download (curl, resumable)
                         └─► server\jobs\UpdateEngine.ps1    one llama.cpp install or update

 writes into the shared folders:  models\   (downloads, deletes)
                                  bin\      (llama.cpp builds)
```

- **The page only shows things and sends clicks.** Every tab asks the control server
  (`POST /api/...`); the page itself never talks to the internet (its Content-Security-Policy
  allows only this app).
- **Background jobs** run as their own hidden PowerShell process, so the window keeps working.
  They do not report progress: the server looks at how big the files on disk are. A job only
  writes its state (`downloading`, `done`, `failed` with a message) into `data\`.
- **Downloads continue where they stopped**: each file is saved as `<name>.part` first and
  renamed when complete; curl continues a `.part` file next time. Closing the window pauses
  them (`whenClosing`: `Suspend-AllDownloads`, `Suspend-EngineUpdate`).
- **llama.cpp updates**: the server asks GitHub at most once a day (`/api/engine/due`, asked
  when the page opens and every hour). A new build is downloaded, its checksum checked,
  unpacked into `<folder>.partial`, test-started, and only then renamed so it is used. The
  newest two builds are kept. On a new computer the kind (CUDA, Vulkan, CPU) is chosen from
  the graphics card.
- **The model in use is never deleted**, and neither is the llama.cpp build it runs from.
  Explore finds them by looking at the running llama-server.exe (`Get-RunningModel` in
  `shared/server/ModelFiles.ps1`), whichever app started it (Llama Chat on 8080, Llama Code on 8081). It
  never calls another app's server.
- **Helper files** (speed-up models, imatrix, engram) go to `models\<author>\helper\<model>\`,
  never listed as models (`Test-HelperFile`).

## Files

```
Llama Explore/
├─ ARCHITECTURE.md        this file
├─ CLAUDE.md              short rules for AI assistants working here
├─ Llama Explore.bat      starts the app (..\shared\window\Window.ps1 -AppDir, through conhost --headless)
├─ config/
│   ├─ app.json           title, port 8788, paths, server files, whenClosing
│   ├─ limits.json        numbers that tune the app, explained in "_about": hubPageSize
│   └─ settings.json      the user's (not in Git): engine (latest build found, checkedAt),
│                         engineOptions (autoCheck, autoInstall)
├─ explore.ico            the llama with a magnifying glass
├─ server/                this app's parts of the control server (PowerShell 5.1). The control
│   │                     server itself and the parts every app uses are in ..\shared\server:
│   │                     Server.ps1, Http.ps1, Settings.ps1, ModelFiles.ps1, Engine.ps1
│   ├─ Routes.ps1         this app's addresses (/api/...) and the function behind each
│   ├─ HuggingFace.ps1    search, versions, model cards, "fits this PC?" (Get-Fit), hardware
│   ├─ ModelDownloads.ps1 downloads: start, pause, resume, cancel, list; deleting models
│   ├─ EngineUpdates.ps1  llama.cpp: is there a newer build, install it, the first install
│   └─ jobs/
│       ├─ DownloadModel.ps1   downloads one model's files with curl
│       └─ UpdateEngine.ps1    downloads, checks and installs one llama.cpp build
├─ window/webview-data/   the window's browser cache (not in Git); the window is ..\shared\window\Window.ps1
├─ web/
│   ├─ explore.html       the page: four tabs
│   ├─ css/               explore.css (base.css and markdown.css: ..\shared\web\css)
│   ├─ js/                start with main.js: it lists every file and its job
│   │   │                 (api.js, util.js, format.js, markdown.js: ..\shared\web\js)
│   │   ├─ discover.js    Discover tab: model list, the chosen model, its versions, model card
│   │   ├─ downloads.js   Downloads tab (+ progress on the version buttons)
│   │   ├─ local-models.js  "On this computer" tab: models and helper files, Delete
│   │   ├─ llama-cpp.js   llama.cpp tab: the build in use, install, update, options
│   │   └─ common.js      small pieces used by more than one tab
├─ tests/                 see "Testing" below
└─ data/                  the user's (not in Git; never delete or rewrite)
    ├─ downloads/         one download each: <id>.json (+ .state.json, .curl.log)
    ├─ engine/            a llama.cpp install in progress: update.json, update.state.json
    └─ window.json        the window's size and place
```

## Addresses (server/Routes.ps1)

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
| Hugging Face search and model facts | `server/HuggingFace.ps1`, `web/js/discover.js` |
| "fits this PC?" | `Get-Fit` in `server/HuggingFace.ps1` |
| how downloads work | `server/ModelDownloads.ps1`, `server/jobs/DownloadModel.ps1`, `web/js/downloads.js` |
| deleting models | `Remove-LocalModel` in `server/ModelDownloads.ps1`, `web/js/local-models.js` |
| llama.cpp updates and the first install | `server/EngineUpdates.ps1`, `server/jobs/UpdateEngine.ps1`, `web/js/llama-cpp.js` |
| which files are helpers, not models | `Test-HelperFile` in `shared/server/ModelFiles.ps1` (used by every app) |

## Testing

Close Llama Explore first (port 8788). Tests: [../tests/README.md](../tests/README.md).

- `tests\server.test.ps1`: the server without the internet (llama.cpp found, hardware,
  downloads list, models list). Starts nothing, downloads nothing.
- `tests\model-in-use.model-test.ps1`: Explore sees the build of a model that Llama Code runs.
- Don't test downloads, deleting or llama.cpp installs on the user's real files without being
  asked: they change `models\` and `bin\`, which every app uses.
