# How Llama Code is built

Llama Code runs a model for coding helpers in VS Code (Cline), on its own port, and shows what
the model, the coding helper and the computer are doing. It is not an editor: VS Code and Cline
do the coding. This file is the map of this app only, for people and AI assistants who change
it. The map of all of Llama Studio is [../ARCHITECTURE.md](../ARCHITECTURE.md): read that first.
The plan, and the user's decisions, are in [../LLAMA-CODE-DESIGN.md](../LLAMA-CODE-DESIGN.md).

**State (2026-12-13): all 6 steps of the design are built.** The page has four parts: Model
(pick a model, Load, Eject, see what it does), Dashboard (context, speeds, memory, the last 50
answers), Cline (checks Cline's settings, sets Cline up after asking, shows its tasks) and
Connection (address, model name, key and context length for other tools). Still to do: watch
the dashboard while Cline itself works, once the user pressed "Set up Cline" for real.

## The big picture

```
 Llama Code.bat ──► window\Window.ps1          the window (WebView2), shows web\code.html
 (or the desktop     │ starts it if it is not running yet
  shortcut)          ▼
                   server\Server.ps1           control server, http://127.0.0.1:8789
                     │ starts and stops
                     ▼
                   llama-server.exe            the model, http://127.0.0.1:8081 ("modelPort")
                     ▲
 VS Code + Cline ────┘ OpenAI-style address http://127.0.0.1:8081/v1
```

- **Llama Code's model runs on 8081**, Llama Chat's on 8080, so it is always clear which app's
  model a tool talks to. Cline uses `http://127.0.0.1:8081/v1`.
- **No model at first.** The user picks one in Llama Code; the choice is remembered in
  `config\settings.json` for next time. Nothing loads by itself: only the Load button loads.
- **One model on the computer.** If Llama Chat has a model loaded, Llama Code can't load one, and
  the other way round. The same `ModelRunner.ps1` (a copy shared with Llama Chat) does this:
  "One model on the computer" in [../Llama Chat/ARCHITECTURE.md](../Llama%20Chat/ARCHITECTURE.md).
- **Closing the window ejects the model** (`whenClosing`: `Stop-Model`), like Llama Chat. The
  window says hello every 5 seconds, so a minimized window keeps the model loaded.
- **Llama Code writes outside its folder only with "Set up Cline"**, after the user said yes,
  and after copying Cline's files. It never reads out a key: only "is a key there".
- **The page talks only to its control server.** `pageMayConnectTo` is empty: the page never
  calls the model itself. What the model is doing comes through the control server too
  (`/api/status` and `/api/dashboard` ask llama-server's `/slots`, and read its log).

## Files

```
Llama Code/
├─ ARCHITECTURE.md        this file
├─ CLAUDE.md              short rules for AI assistants working here
├─ Llama Code.bat         starts the app (window\Window.ps1, through conhost --headless)
├─ config/
│   ├─ app.json           title, port 8789, modelPort 8081, paths, server files, whenClosing
│   ├─ limits.json        numbers that tune the app, each explained in "_about" (see below)
│   └─ settings.json      the page's choices (not in Git): model, contextSize, gpuLayers,
│                         flashAttention, speedups
├─ code.ico               the llama with a green "</>" badge (made by tools\make-app-icon.ps1)
├─ server/                the control server (PowerShell 5.1). Start with Server.ps1.
│   ├─ Server.ps1, Http.ps1, Settings.ps1, ModelFiles.ps1, Engine.ps1   (copies, every app)
│   ├─ ModelRunner.ps1    (copy, shared with Llama Chat) starting and stopping llama-server
│   ├─ ModelActivity.ps1  what the model is doing: working, reading or writing, context used (/slots)
│   ├─ RequestLog.ps1     the answers, read from llama-server's log, kept in data\requests.json
│   ├─ Computer.ps1       free memory and graphics memory now (CIM, nvidia-smi)
│   ├─ Cline.ps1          Cline: is it set up for this model, Set up Cline (with a backup), its tasks
│   └─ Routes.ps1         this app's addresses (/api/...)
├─ window/                Window.ps1 and the WebView2 files (copies), webview-data (not in Git)
├─ web/
│   ├─ code.html          the page: the Model, Dashboard, Cline and Connection parts
│   ├─ css/               base.css (copy), code.css
│   └─ js/                start with main.js; api.js, util.js, format.js are copies
│       ├─ config.js      (copy, with Llama Chat) ports and limits from config\ (/api/config)
│       ├─ settings.js    the page's choices, kept in config\settings.json
│       ├─ model-part.js  the Model part: pick, Load / Eject / Cancel, state, memory hint, log
│       ├─ dashboard.js   the Dashboard: state, context, memory bars; last answer; last 50 answers
│       ├─ cline-part.js  the Cline part: the checks, "Set up Cline…" (asks first), the tasks
│       └─ connection-part.js  the Connection part: values with Copy buttons, settings for other tools
├─ tests/                 see "Testing" below
└─ data/                  created by the app (not in Git): window.json,
                          requests.json (the last 50 answers, for the dashboard),
                          server.log and server.out.log (llama-server's messages)
```

The shared files are checked by `.claude\skills\how-to-write-code\compare-copies.ps1`.

## The Model part (web/js/model-part.js)

- **Choices**: the model ("Pick a model…" until the user picks one), the speed-up file (shown
  only if the model has one in `models\<author>\helper\<model>`), context length (default
  131,072), GPU layers (empty = auto), flash attention (on). Each change is saved at once.
  While a model runs, the choices are locked: llama-server takes them only when it starts.
- **The button**: Load (off until a model is picked, and while another app has a model),
  Cancel while loading, Eject when loaded.
- **The state** (asked every 2 seconds): no model; loading (with seconds); ready or working,
  with the context used; "<model> is loaded in Llama Chat ... eject it there"; the model
  stopped (then the end of its log is shown below, asked once). A load refused by the server
  shows its message in red under the button.
- **The dot**: grey none, yellow loading, green ready, blue (blinking) working, red stopped.
- **Memory hint** (memory asked every 10 seconds; `nvidia-smi` is slow): before loading, the
  model's size against free graphics memory; what does not fit runs from memory, and the hint
  says about how much memory stays free while the model works (yellow under 3 GB, red under
  1 GB). A rough guess: the context needs more. In the hard test of 2026-12-13 it was close
  (guess 5.9 GB free, lowest seen 7.0 GB for IQ3_XXS). While a model runs here or in another
  app, it shows only the numbers now.
- **New models** from Llama Explore show up when the window gets the focus, or with Refresh.

## The Dashboard (web/js/dashboard.js)

Asks `/api/dashboard` every 2 seconds and shows:

- **Model**: no model, loading, idle, "Reading the request" or "Writing the answer" (with the
  tokens written so far). From `/slots` (`ModelActivity.ps1`): all 4 slots are looked at
  (llama-server opens 4; they share the context), the one working, or else the newest.
- **Context**: tokens used of the context length, as a bar. Yellow from 80%, red from 95%
  ("Cline must shorten the conversation").
- **Graphics memory**: used of total (nvidia-smi). Yellow from 95%: more of the model then runs
  from the computer's slower memory.
- **Memory**: used of total, the free memory, and llama-server's own memory (its working set).
  Yellow under 3 GB free, red under 1 GB (the same limits as the Model part's hint).
- All these limits (and how often each part asks) are in `config/limits.json`: the numbers
  here are what it holds now.
- **Last answer**: writing and reading speed (tokens per second, llama-server's own numbers),
  the share taken from the cache, seconds.
- **Last 50 answers**, newest first: time, tokens read, from the cache, written, speeds,
  seconds. Hover a row for the date, model and context after it.

Every color has words next to it (the note under each bar), so it is never color alone.

**Where the answers come from** (`server/RequestLog.ps1`): llama-server writes lines like these
into `data\server.log` for every answer (the time is minutes.seconds.ms.µs since it started):

```
0.22.116.819 I slot launch_slot_: id  0 | task 604 | processing task, is_child = 0
0.22.570.044 I slot print_timing: id  0 | task 604 | prompt eval time =  82.86 ms /  4 tokens (... 48.27 tokens per second)
0.22.570.050 I slot print_timing: id  0 | task 604 |        eval time = 370.33 ms / 20 tokens (... 51.31 tokens per second)
0.22.570.051 I slot print_timing: id  0 | task 604 |       total time = 453.19 ms / 24 tokens
0.22.570.068 I slot      release: id  0 | task 604 | stop processing: n_tokens = 58, truncated = 0
```

- "prompt eval" is reading (only the tokens not in the cache), "eval" is writing.
- `Update-RequestLog` reads only the bytes added since last time (it keeps its place, and a
  line cut in half), and starts again at 0 for a new llama-server. A record is made at the
  "release" line. The time is llama-server's start time plus the log time.
- **From the cache** has no exact number in the log: it is `n_tokens - read - written + 1`
  (the last written token is usually not in the context yet). It can be off by one token;
  the test compares it with the `cached_tokens` the model reports.
- The log is started again with each model, so `Update-RequestLog` runs before a model is
  stopped: in `/api/unload`, `/api/load`, and first in `whenClosing`.
- Only the last 50 are kept in `data\requests.json`. They stay after an eject.

## The Cline part (web/js/cline-part.js, server/Cline.ps1)

Cline is an extension for VS Code. It keeps its settings and tasks in files under
`%USERPROFILE%\.cline\data` (Cline 4.1.28):

| File | What Llama Code does with it |
|---|---|
| `globalState.json` | reads and (Set up) writes: `planModeApiProvider`/`actModeApiProvider` (`openai` = OpenAI Compatible), `openAiBaseUrl`, `planModeOpenAiModelId`/`actModeOpenAiModelId`, `...OpenAiModelInfo` (`contextWindow`, `maxTokens`), `telemetrySetting` |
| `settings\providers.json` | reads and writes `providers."openai-compatible".settings` `baseUrl` and `model`; keeps `apiKey` and the other providers |
| `settings\models.json` | writes the model with its `contextWindow` |
| `settings\global-settings.json` | reads and writes `telemetryOptOut` |
| `secrets.json` | only checks that `openAiApiKey` is there. Never sent to the page, never written |
| `sessions\<id>\<id>.json` | reads: title, status, model, folder, `tokensIn`, `tokensOut`, `cacheReads` |
| `sessions\<id>\<id>.messages.json` | reads the newest task's steps: answers, tools used (`tool_use` parts), files changed (`input.path` of tools named edit/write/replace/patch/create) |

- **The checks** (asked every 5 seconds), each with a word and a color (OK, Check, Wrong): Cline
  installed (VS Code's `extensions\extensions.json`), provider, address
  (`http://127.0.0.1:8081/v1`), model name and context window against the model loaded here
  (else the one picked on the page), a key typed in, telemetry off in all three places
  (`telemetrySetting`, `telemetryOptOut`, the user's environment variable
  `CLINE_TELEMETRY_DISABLED`). A context window bigger than the model's is Wrong (long tasks
  fail); smaller is Check.
- **Set up Cline…**: asks `/api/cline/plan` and shows the changes in a box; only "Yes, set up
  Cline" calls `/api/cline/setup` with `{ confirm: true }`. The server copies the 4 settings files
  to `backup-before-llama-code-<time>` next to them, then writes. Keys, tasks and every other
  value stay. It also sets `CLINE_TELEMETRY_DISABLED=1` for the user if it is not set. VS Code
  must reload its window ("Developer: Reload Window") before Cline uses the new settings.
- **Tasks**: the newest (title, status, steps, tools, files changed, tokens) and the 9 before it.
  Read only. Cline's states in words (`STATUS_WORDS` in cline-part.js): `running` Working,
  `pending` Waiting for your OK (Cline asks to approve a step: look at VS Code), `idle` Waiting
  for you (answered; also at the end of a task), `completed` Done, `failed` Stopped (also when
  VS Code was closed during a task). The steps are read again only when the file changed (`$ClineStepsCache`).
- **For tests**: the environment variable `CLINE_DIR` points the server to another Cline folder
  (instead of `%USERPROFILE%\.cline`), and `VSCODE_EXTENSIONS` (as in VS Code) to another
  extensions folder. `tests\FakeCline.ps1` makes made-up ones.

## The Connection part (web/js/connection-part.js)

What any other tool needs to use the model, each with a Copy button (`copyText` in util.js):
the address `http://127.0.0.1:8081/v1`, the model name (the loaded model's file name without
`.gguf` and the part number), an API key (`local`: llama-server checks no key, but some tools
want one), and the context length. Below, in a closed `<details>`: settings for Continue
(`config.yaml`), Aider (a command line) and Qwen Code (environment variables), with the address
and model filled in. It needs no address of its own: `main.js` gives it each new model state
(`showConnection`). llama-server answers with the model it has, whatever name a tool sends.

## Addresses (server/Routes.ps1)

The model addresses are the same as Llama Chat's, so the model part can work the same way.

| Address | What it does |
|---|---|
| `/api/models` | The models and helper files on this computer |
| `/api/status` | The model: running, ready, crashed, name, vision, speed-up file; `modelPort` (8081); `activity` (`working`, `contextUsed`, `contextSize`, while ready); `otherModel` (`app`, `model`: another app's model, which blocks Load) |
| `/api/load` | Load a model: `{ model, ctx, ngl, flashAttn, draft }`. Refused with `{ error }` while another app has a model |
| `/api/unload` | Eject the model (reads its last answers from the log first) |
| `/api/log` | The last 60 lines of llama-server's messages |
| `/api/computer` | Free and total memory; graphics card name, total and used memory (bytes) |
| `/api/dashboard` | All the dashboard shows: `running`, `ready`, `model`, `activity` (`working`, `phase` reading/writing, `written`, `contextUsed`, `contextSize`), `computer` (as `/api/computer`), `modelMemory` (llama-server's, bytes), `requests` (the last 50, oldest first) |
| `/api/cline` | `setup` (the checks: `checks` of `{ name, level, text }`, `ready`, `version`, `address`, `target` model, `current` values, `telemetry`) and `tasks` (newest first; the first with `steps`) |
| `/api/cline/plan` | What Set up would change, in words: `{ changes, folder, target }`, or `{ error }` when no model is picked |
| `/api/cline/setup` | Set up Cline. Only with `{ confirm: true }`; answers `{ backup, changed }` |
| `/api/pagesettings` | Read and save the page's choices: `model`, `contextSize`, `gpuLayers`, `flashAttention`, `speedups` (per model path) |

All need POST and the header `X-Llama-Studio: 1` (see Security in ../ARCHITECTURE.md).

## What llama-server offers

Found on 2026-12-13 (build b13171): `/health`, `/props`, `/slots` (a list of 4 slots: `n_ctx`,
`n_prompt_tokens`, `is_processing`, `id_task`, `next_token[0].n_decoded`), `/v1/models`, and
`/metrics` (totals only; ModelRunner starts llama-server with `--metrics`). The log
`data\server.log` has the lines per answer shown in "The Dashboard". While writing a long
answer it also writes `n_gen = ..., tg = ... t/s` every 3 seconds (not used yet).

## Where to change things

| To change... | look in |
|---|---|
| the ports | `config/app.json`: `port` (the window) and `modelPort` (the model) |
| warning lines, intervals, default context, how much to keep | `config/limits.json` (each explained in `"_about"`); the server reads them with `Get-Limit`, the page with `limit()` |
| how llama-server is started | `Start-Model` in `server/ModelRunner.ps1` (a copy: change Llama Chat's too) |
| what an address does | `server/Routes.ps1` |
| the page | `web/code.html`, `web/css/code.css`, `web/js/main.js` |
| the Model part (choices, states, memory hint) | `web/js/model-part.js`; default context: `defaultContext` in `config/limits.json` |
| "working", reading/writing and context numbers | `server/ModelActivity.ps1` |
| the answers read from the log, how many are kept | `server/RequestLog.ps1` (how many: `keepRequests` in `config/limits.json`) |
| the dashboard (bars, warning limits, the table) | `web/js/dashboard.js`, `code.html`, `code.css` |
| what is checked in Cline, what Set up writes | `server/Cline.ps1` (`Get-ClineSetup`, `Set-ClineForLlamaCode`) |
| the Cline part of the page | `web/js/cline-part.js` |
| the Connection part, the settings for other tools | `web/js/connection-part.js` |
| which other app has the model | `Find-OtherModels` in `server/ModelRunner.ps1` (a copy) |
| the icon | `tools\make-app-icon.ps1` (run from PowerShell, not Git Bash) |
| the desktop shortcut | `tools\make-shortcut.ps1 -App Code` |

## Testing

Close Llama Code (and Llama Chat, for the model test) first. Tests: [../tests/README.md](../tests/README.md).

- `tests\server.test.ps1`: the server alone: model port 8081, no model at start, no activity,
  `otherModel`, `/api/computer`, the page, the page may not talk to port 8080, settings and log
  answer. No model.
- `tests\cline.test.ps1`: the Cline part through the server, on the made-up Cline folder of
  `tests\FakeCline.ps1`: the checks, no key or secret sent, the tasks and their steps, Set up
  refused without a yes, the backup, what is written and what is kept. No model.
- `tests\cline-page.test.ps1`: the same in the real window, clicked: Wrong shows, the question,
  Cancel writes nothing, Yes sets up, all OK. No model.
- Both check that the real Cline folder did not change, and need `CLINE_TELEMETRY_DISABLED=1`
  for the user already (so that Set up does not change the user's environment).
- `tests\request-log.test.ps1`: `RequestLog.ps1` alone, with made-up log lines in a temporary
  folder: tokens, speeds, cache, time, a line cut in half, only 50 kept, a new model. No model.
- `tests\model.model-test.ps1`: through the server: load, `activity` (context size, working and
  "writing" while a request runs, context used after it), `/api/dashboard` (the answer's tokens
  match the model's `usage`, the second answer's cache matches `cached_tokens`, the history
  stays after the eject), any key and model name are answered (as the Connection part says),
  eject, and a file that is not a model (crashed, the log says why).
  Loads the smallest model once.
- `tests\page.model-test.ps1`: the real window, clicked: nothing picked at first, pick, Load,
  Ready, choices locked and saved, an answer shows on the dashboard, the Connection part's
  values, Eject, the crash log shows, closing the window ejects. It does not press Copy (that
  would replace what the user has on the clipboard).
- The tests that use the real server keep the user's `config\settings.json` and
  `data\requests.json` and put them back (`Save-AppSettings 'Llama Code' 'data\requests.json'`).
- `tests\chat-and-code.model-test.ps1`: the real servers of both apps: Chat loads, Code is
  refused, Chat ejects, Code loads on 8081 (`/health` and `/metrics` answer), Chat is refused,
  closing Code ejects. Loads the smallest model twice.
- To look at the real window yourself: `Start-TestWindow 'Llama Code'` (tests\TestHelpers.ps1),
  or start it with DevTools (`$env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS='--remote-debugging-port=9334'`,
  then `cmd /c "Llama Code\Llama Code.bat"`), and use `tools\page-devtools.ps1 -App Code`
  (`-Screenshot` to see it).
