# Coding in the sandbox: VSCodium + OpenCode + the local model

A copy of this guide is in the sandbox, at `/home/agent/projects/HOW-TO-USE.md`.
The full setup guide is `C:\Applications\Sandbox\README.md` (outside this project).

Four parts, each with one job:

| Part | Where | Job |
|---|---|---|
| Local model | Windows, Llama Code (port 8081) | Thinks and writes the code |
| OpenCode | The sandbox `agent-sandbox` (WSL2 Debian) | The agent: reads and writes files, runs commands |
| Sandbox | `C:\Applications\Sandbox\agent-sandbox\ext4.vhdx` | Keeps the agent away from your computer |
| VSCodium | Windows | You see the code's structure and check the changes |

## Every time

1. **Load a model:** open Llama Code, pick a model, press Load.
2. **Open the project:** in VSCodium, File > Open Folder, and type
   `\\wsl.localhost\agent-sandbox\home\agent\projects\todo`
   (put your project's name in place of `todo`). The first time, allow the host `wsl.localhost`.
   When VSCodium asks "Do you trust the authors?", choose **No (Restricted Mode)**: the agent
   can write `.vscode` files, and a trusted folder lets them run tasks on Windows.
3. **Start OpenCode:** press `` Ctrl+` `` to open the terminal below, then run these one by one.
   Enter the sandbox:
   ```
   wsl -d agent-sandbox
   ```
   Go to the project:
   ```
   cd ~/projects/todo
   ```
   Start OpenCode:
   ```
   opencode
   ```
4. **Ask:** say what you want, in any language. OpenCode changes files and runs commands
   without asking you each time. For one task only: `opencode run "Fix the counter in app.js"`
5. **Check the changes:** the editor updates by itself. You can also add and edit files
   yourself in VSCodium. To see what changed, run `git diff` in the sandbox terminal.
   Keep the changes with `git commit -am "..."`, or throw them away with `git checkout .`.
   VSCodium's Source Control panel stays empty for sandbox folders, on purpose: see "Rules".

## Watching Claude's assignments

Claude can give the local model small assignments and review them (the `local-model-helper`
skill, `tools\give-assignment.ps1`). They all happen in the sandbox folder
`~/projects/homework`, one folder per assignment: `task.md` (Claude's assignment),
`answer.md` (the model's homework), `review.md` (Claude's review). Git keeps each step.

- **See the files:** in VSCodium, open `\\wsl.localhost\agent-sandbox\home\agent\projects\homework`.
- **See the conversations:** in the sandbox terminal, go to the folder:
  ```
  cd ~/projects/homework
  ```
  Then start OpenCode, press `Ctrl+P` and choose "Switch session":
  each assignment is a session with its name.
  ```
  opencode
  ```
- **See the history:** `git log` in that folder.
- **See it work now:** Llama Code's Dashboard shows the model reading and writing.

## What OpenCode may do

- **Allowed:** read and write project files, run commands, install project packages
  (npm, pip, ...), download from the internet.
- **Asks you first:** `rm -rf`, `git reset --hard`.
- **Not allowed:** `git push`, `sudo`, web search.
- **Cannot reach:** your Windows files, Windows programs, your home network (router, other computers).
- **Sends nothing to OpenCode's makers:** model list download, auto update and free cloud models are off.

## Code in and out

Run these in a **Windows** terminal, not in the sandbox:

- **In:** `git clone C:\path\to\project \\wsl.localhost\agent-sandbox\home\agent\projects\project`
- **Out:** first pack the work into one file, in the sandbox:
  `cd ~/projects/project && git bundle create ../project.bundle --all`
  Then, in your Windows copy of the project:
  ```
  git fetch \\wsl.localhost\agent-sandbox\home\agent\projects\project.bundle main:sandbox
  git diff main sandbox
  ```
  Merge only what you checked (`git merge sandbox`). Push to GitHub only from Windows.
  A bundle is only data: Windows Git reads none of the sandbox's Git settings.

## Rules

- Keep no keys in the sandbox: no GitHub token, no SSH key, no API key.
- **Never run sandbox files on Windows.** VSCodium only shows them; the agent runs them in the
  sandbox. Do not double-click them in Explorer, and do not run them in a Windows terminal.
- **Never use Windows Git inside a sandbox folder,** and never add it to `safe.directory`
  when Git says "dubious ownership". The agent can write the repository's `.git` folder:
  its hooks and settings would run commands on Windows. Git and VSCodium refuse it by default.
  Use Git in the sandbox terminal, and the bundle to get code out.
- Servers you start in the sandbox (tests, a web page) must use a port from **39000 to 39999**.
  Other ports are blocked.
- System packages need root, which only Windows has:
  `wsl -d agent-sandbox -u root -- apt-get install -y <package>`

## When something is wrong

| You see | Do this |
|---|---|
| OpenCode spins, or says "retrying (attempt N): ETIMEDOUT" | No model is loaded. Press `Esc` to stop, load a model in Llama Code, and send the message again. |
| OpenCode says ECONNREFUSED or ETIMEDOUT | Check that Llama Code has a model loaded. Then run `opencode service status`; if it says "stopped", run `opencode service start`. |
| The sandbox reaches nothing | On Windows, run `wsl --shutdown`, then start the sandbox again. |
| The sandbox is broken beyond repair | Build it again (fetch your projects out first). Windows is not harmed. See `C:\Applications\Sandbox\README.md`. |
