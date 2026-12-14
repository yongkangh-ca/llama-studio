# How Llama Code is built

Llama Code runs a model for coding helpers in VS Code (Cline), on its own port, and shows what
the model, the coding helper and the computer are doing. It is not an editor: VS Code and Cline
do the coding. This file is the map of this app only, for people and AI assistants who change
it. The map of all of Llama Studio is [../ARCHITECTURE.md](../ARCHITECTURE.md): read that first.
The plan, and the user's decisions, are in [../LLAMA-CODE-DESIGN.md](../LLAMA-CODE-DESIGN.md).

**State (2026-12-13): step 2 of the design is built.** The app starts, has its window, icon,
desktop shortcut, its server with the model addresses, and a page with four empty parts. The
model part, the dashboard, the Cline part and the connection part come next (design, section 10).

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
- **No model at first.** The user picks one in Llama Code (later: remembered in
  `data\settings.json`). Nothing loads by itself.
- **One model on the computer.** If Llama Chat has a model loaded, Llama Code can't load one, and
  the other way round. The same `ModelRunner.ps1` (a copy shared with Llama Chat) does this:
  "One model on the computer" in [../Llama Chat/ARCHITECTURE.md](../Llama%20Chat/ARCHITECTURE.md).
- **Closing the window ejects the model** (`whenClosing`: `Stop-Model`), like Llama Chat. The
  window says hello every 5 seconds, so a minimized window keeps the model loaded.
- **The page talks only to its control server.** `pageMayConnectTo` is empty: the page never
  calls the model itself. The dashboard (later) gets its numbers through the control server.

## Files

```
Llama Code/
├─ ARCHITECTURE.md        this file
├─ CLAUDE.md              short rules for AI assistants working here
├─ Llama Code.bat         starts the app (window\Window.ps1, through conhost --headless)
├─ app.json               title, port 8789, modelPort 8081, server files, whenClosing
├─ code.ico               the llama with a green "</>" badge (made by tools\make-app-icon.ps1)
├─ server/                the control server (PowerShell 5.1). Start with Server.ps1.
│   ├─ Server.ps1, Http.ps1, Settings.ps1, ModelFiles.ps1, Engine.ps1   (copies, every app)
│   ├─ ModelRunner.ps1    (copy, shared with Llama Chat) starting and stopping llama-server
│   └─ Routes.ps1         this app's addresses (/api/...)
├─ window/                Window.ps1 and the WebView2 files (copies), webview-data (not in Git)
├─ web/
│   ├─ code.html          the page: the model, dashboard, Cline and connection parts
│   ├─ css/               base.css (copy), code.css
│   └─ js/                start with main.js; api.js, util.js, format.js are copies
├─ tests/                 see "Testing" below
└─ data/                  created by the app (not in Git): settings.json, window.json,
                          server.log and server.out.log (llama-server's messages)
```

The shared files are checked by `.claude\skills\how-to-write-code\compare-copies.ps1`.

## Addresses (server/Routes.ps1)

The model addresses are the same as Llama Chat's, so the model part can work the same way.

| Address | What it does |
|---|---|
| `/api/models` | The models and helper files on this computer |
| `/api/status` | The model: running, ready, crashed, name, vision, speed-up file, and `modelPort` (8081) |
| `/api/load` | Load a model: `{ model, ctx, ngl, flashAttn, draft }`. Refused with `{ error }` while another app has a model |
| `/api/unload` | Eject the model |
| `/api/log` | The last 60 lines of llama-server's messages |
| `/api/pagesettings` | Read and save the page's choices |

All need POST and the header `X-Llama-Studio: 1` (see Security in ../ARCHITECTURE.md).

## What llama-server offers for the dashboard

Found on 2026-12-13 (build b13171): `/health`, `/props`, `/slots` (`n_ctx`, `n_prompt_tokens`,
`is_processing`), `/v1/models`, and `/metrics` (ModelRunner starts llama-server with
`--metrics`). The log `data\server.log` has a `print_timing` line per answer (reading and
writing speed) and `f_keep` (how much was taken from the cache).

## Where to change things

| To change... | look in |
|---|---|
| the ports | `app.json`: `port` (the window) and `modelPort` (the model) |
| how llama-server is started | `Start-Model` in `server/ModelRunner.ps1` (a copy: change Llama Chat's too) |
| what an address does | `server/Routes.ps1` |
| the page | `web/code.html`, `web/css/code.css`, `web/js/main.js` |
| the icon | `tools\make-app-icon.ps1` (run from PowerShell, not Git Bash) |
| the desktop shortcut | `tools\make-shortcut.ps1 -App Code` |

## Testing

Close Llama Code (and Llama Chat, for the model test) first. Tests: [../tests/README.md](../tests/README.md).

- `tests\server.test.ps1`: the server alone: model port 8081, no model at start, the page,
  the page may not talk to port 8080, settings and log answer. No model.
- `tests\chat-and-code.model-test.ps1`: the real servers of both apps: Chat loads, Code is
  refused, Chat ejects, Code loads on 8081 (`/health` and `/metrics` answer), Chat is refused,
  closing Code ejects. Loads the smallest model twice.
- To look at the real window: start it with DevTools
  (`$env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS='--remote-debugging-port=9334'`, then
  `cmd /c "Llama Code\Llama Code.bat"`) and use `tools\page-devtools.ps1 -App Code`.
