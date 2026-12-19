# Llama Code: design (draft)

> Written for the Windows version. On Linux the server is Python: `ModelRunner.ps1` is now
> `model_runner.py`, and so on. The decisions below still hold.

A third app in Llama Studio. It runs a model for coding helpers in VS Code (Cline), and shows
on one page what the model, the coding helper and the computer are doing.

Status: the user's decisions are in (section 9). All 6 steps are built (section 10): the Model,
Dashboard, Cline and Connection parts. What is built is described in Llama Code/ARCHITECTURE.md.
Changed on 2026-12-13, after it was built: the Cline part only checks the connection and shows how to set Cline up by hand; the Set up button and the task list were taken out (see 4.3 and ROADMAP.md).

**Changed on 2026-12-15: Cline is gone.** The user moved to OpenCode in a WSL sandbox, watched
in VSCodium (`docs/agent-sandbox.md`), and removed Cline and the Cline part. The page now has
three parts: Model, Dashboard and Connection. Below, Cline is kept only as the history of the plan.

---

## 1. Why

Llama Chat is made for people who chat. A coding helper such as Cline needs other things:

- **A big context.** Cline sends its instructions, the files it read and all earlier steps every
  time. In the trial (2026-12-13) one small task used 7,500 tokens, two tasks 11,800. A real
  project needs much more. Llama Chat starts with 32,768.
- **The model must stay loaded** while VS Code works, not only while a chat window is open.
- **You want to see what happens:** is the model working, how full is the context, how fast is
  it, how much memory is left, what is Cline doing right now.

The trial showed that this works: Cline with Qwen4-35B-A3B found and fixed a bug and added a
small feature, 3 to 21 seconds per step. It also showed the limits: memory (once only 330 MB
was left) and small mistakes that Cline sometimes catches itself.

## 2. What it is, and what it is not

**It is:** the place to run the coding model, a dashboard, and a helper that sets up Cline.

**It is not an editor.** VS Code and Cline do the coding: reading and changing files, running
commands, asking before each step, going back to a checkpoint. Building our own editor would be
many times more work than Llama Chat and Llama Explore together, and still be far behind. An
agent that can write files and run commands also needs years of testing to be safe.

## 3. The app

Like the other two apps (see ARCHITECTURE.md): its own folder `Llama Code` with `app.json`,
`server`, `window`, `web` and `data`. It works alone.

| | |
|---|---|
| Window title | Llama Code |
| Control server port | 8789 |
| Model port | **8081**, not Llama Chat's 8080, so it is always clear which app's model a tool talks to. Cline uses `http://127.0.0.1:8081/v1` |
| Start | `Llama Code.bat` and a desktop shortcut (hidden console, like the others) |
| When closing | eject the model it started, like Llama Chat (same heartbeat as the other apps, so a minimized window is fine) |

Shared files are copied in, as today (`compare-copies.ps1` checks them): `Server.ps1`,
`Http.ps1`, `Settings.ps1`, `ModelFiles.ps1`, `Engine.ps1`, `Window.ps1`, the base CSS and JS
files. **New shared file:** `ModelRunner.ps1` moves from "Chat only" to "shared", so both apps
start llama-server the same way (speed-up files included: MTP made code about 21% faster). The
model port becomes an app difference: `"modelPort"` in `app.json` (8080 for Llama Chat, 8081 for
Llama Code).

## 4. The page

One page, four parts.

### 4.1 Model

- **No model is picked at first.** The user picks one by hand in Llama Code (the same list as
  Llama Chat); after that the choice is remembered in `data\settings.json`, like Llama Chat.
  Nothing loads by itself: the user presses Load.
- Context length (default 131,072), GPU layers ("auto"), speed-up file (if the model has one).
- Load / Eject, and the state: loading, ready, working, stopped by a crash (with the log).
- A hint before loading: the model file size compared with free memory. In the trial, a 31.8 GB
  model on a 31.6 GB computer left almost nothing for VS Code.

### 4.2 Dashboard

Updated every 2 seconds while the window is open.

| Shows | Comes from |
|---|---|
| Working or idle, and on which step (reading the question or writing) | llama-server `/slots` (`is_processing`) |
| **Context used**: tokens now / context length, as a bar | `/slots` (`n_prompt_tokens`, `n_ctx`) |
| Writing speed and reading speed of the last answers | llama-server log (`print_timing` lines) |
| How much was taken from the cache (not read again) | log (`f_keep`, tokens read per step) |
| Graphics memory used / total | `nvidia-smi` |
| llama-server memory, and **free memory** on the computer | Windows (`Available MBytes`) |
| A warning when free memory is low (yellow under 3 GB, red under 1 GB) | the numbers above |
| History: the last 50 requests with time, tokens read, tokens written, seconds | log, kept in `data\requests.json` |

Llama Code adds `--metrics` when it starts llama-server, so later versions can also use the
`/metrics` numbers (today they answer 501 without it).

### 4.3 Cline (removed on 2026-12-15)

Cline keeps everything in files under `C:\Users\<you>\.cline\data` (found on 2026-12-13,
Cline 4.1.28):

| File | What is in it |
|---|---|
| `globalState.json` | which provider plan mode and act mode use, the model, the context window, the welcome page, telemetry |
| `settings\providers.json` | address, key and model of each provider |
| `settings\global-settings.json` | `telemetryOptOut` |
| `sessions\<id>\<id>.json` | one task: title, status, model, tokens in/out, tokens from the cache |
| `sessions\<id>\<id>.messages.json` | the steps: what Cline said, which tools it used, on which files |

Changed on 2026-12-13 (the user's decision): the Cline part only shows whether Cline is
connected and the steps to set it up in Cline itself. The Set up button and the task list
below were built, then taken out. Llama Code no longer writes Cline's files.

The Cline part showed:

- **Installed?** Version of the Cline extension in VS Code.
- **Set up for Llama Code?** Provider, address `http://127.0.0.1:8081/v1`, model name, and
  whether its context window matches the loaded model. A red line for each thing that is wrong.
  (In the trial Cline was set to Llama Chat's 8080; the button below moves it to 8081.)
- **Privacy:** telemetry off in all three places (`telemetrySetting`, `telemetryOptOut`, the
  environment variable `CLINE_TELEMETRY_DISABLED`).
- **Set up Cline** button: does what was done by hand in the trial. Copies the files to a
  backup folder first, then writes the local model and turns telemetry off. Asks before writing,
  and says that VS Code must reload its window.
- **Tasks:** the current Cline task (title, status, steps so far, tools used, files changed,
  tokens) and the last 10 tasks. Read only.

`secrets.json` is never shown: Llama Code only checks that a key is there.

### 4.4 Connection

The address and model name for any other tool (Continue, Qwen Code, Aider), with Copy buttons.

## 5. Sharing the model with Llama Chat

Each app has its own model port (Llama Chat 8080, Llama Code 8081), so two llama-servers could
start at the same time. But there is one graphics card, and one model of this size fills it and
most of the memory. So the rule stays "one model at a time" on the computer:

- **Whoever loads first.** Before loading, each app looks for any running llama-server
  (`Assert-NoOtherModel` in ModelRunner.ps1 finds it on any port).
- If the other app has a model loaded, Load is not possible. The page says which model runs, in
  which app, and that it must be ejected there first. No app ever stops a llama-server it did
  not start.
- **Each app uses only its own model.** Llama Chat talks to 8080, Llama Code and Cline to 8081.
  Cline does not work with a model loaded in Llama Chat any more: load it in Llama Code.
- To say which app started it, the owner writes a small file `bin\running-model.json` (app,
  its control server's process id,
  model, port, llama-server's process id) and removes it when it ejects. If that app is no
  longer open (it crashed), its model is "left behind" and the next app to load stops it.
  Without the file (an older app, or started by hand), the model is never stopped, and the
  port in llama-server's command line tells whose it is: 8080 is Llama Chat, 8081 Llama Code.

Built in step 1 (`Assert-NoOtherModel` in ModelRunner.ps1); Llama Chat uses it already.

## 6. Data

`Llama Code\data\` (not in Git, like the other apps): `settings.json` (model, context, speed-up,
warnings on or off), `server.log` (llama-server's messages), `requests.json` (the history).

## 7. Security and privacy

- The control server listens on 127.0.0.1 only and needs the `X-Llama-Studio` header, like the
  other apps (`Http.ps1`).
- llama-server listens on 127.0.0.1 only: other computers cannot use the model.
- Llama Code does not write outside its folder: it only reads Cline's settings.
- It never sends anything to the internet.

## 8. Later (not in the first version)

1. **A door in the middle:** Cline talks to Llama Code (port 8790), and Llama Code passes each
   request on to llama-server. Then every request can be listed with the tool that sent it, its
   size, its time and the tools the model called. Harder: the answer comes word by word and must
   be passed on at once.
2. **Who VS Code talks to:** list the internet addresses VS Code connects to, to check privacy.
3. **Start Cline tasks from Llama Code**, with the Cline command-line tool (needs Node.js).
## 9. Decided by the user (2026-12-13)

1. **Model port 8081**, apart from Llama Chat's 8080.
2. **Closing the window stops the model**, like Llama Chat.
3. **No default model:** the user picks and loads one by hand in Llama Code.
4. **The name is Llama Code.**
5. (2026-12-15) **No Cline.** The coding agent is OpenCode, in the WSL sandbox `agent-sandbox`;
   it reaches only the model on 8081. Cline was uninstalled and its part removed.

## 10. Steps to build

1. Move `ModelRunner.ps1` to the shared files, with the model port from `app.json`
   (`"modelPort"`); add `--metrics`; add the "who has the model" file and check, and use it in
   Llama Chat. Test: Chat still works alone on 8080; Chat refuses to load while another app has
   a model loaded. **Done 2026-12-13** (ModelRunner.ps1 is still only in Llama Chat: it is
   copied into Llama Code in step 2; Llama Chat got its own ARCHITECTURE.md and CLAUDE.md).
2. Make the `Llama Code` folder from the shared files: window, server, empty page, launcher,
   shortcut, icon, and its own ARCHITECTURE.md and CLAUDE.md from the start. **Done 2026-12-13**,
   with tests in `Llama Code\tests` (the real servers of Chat and Code: one model on the computer).
   ModelRunner.ps1 is now a copy in both apps; the page has no model address of its own
   (`pageMayConnectTo` is empty), so `api.js` lost Llama Chat's model functions (now `model-api.js`).
3. Model part (4.1). Test: load, eject, crash message, close the window. **Done 2026-12-13**: tested
   through the server (`Llama Code\tests\model.model-test.ps1`) and by clicking in the real window
   (`page.model-test.ps1`). Also built for it: "working" and the context used (from `/slots`),
   and the page says which app has the model before Load is pressed.
4. Dashboard (4.2). Test with Cline doing a task in the trial project (`C:\Applications\llama\cline-trial`).
   **Done 2026-12-13**: tested with requests sent the way Cline sends them, through the server
   (`model.model-test.ps1`: tokens and cache match the model's own numbers) and in the real window
   (`page.model-test.ps1`). The answers are read from llama-server's log (`RequestLog.ps1`) and the
   last 50 kept in `data\requests.json`. Still to do: watch it with Cline itself, once step 5 has
   set Cline up for port 8081.
5. Cline part (4.3). Test the button on a copy of the Cline folder first (`CLINE_DIR` points
   Cline and our code to another folder), then for real.
   **Built 2026-12-13**: tested on a made-up Cline folder shaped like the real one
   (`Llama Code\tests\cline.test.ps1` through the server, `cline-page.test.ps1` in the real
   window); the real folder was only read. "For real" is the user's own press of the button.
6. Connection part (4.4), README, ARCHITECTURE, ROADMAP. **Done 2026-12-13**: address, model
   name, key and context length with Copy buttons, and settings for Continue, Aider and Qwen
   Code. Tested in the real window (`page.model-test.ps1`), and that llama-server answers any key
   and model name (`model.model-test.ps1`).
