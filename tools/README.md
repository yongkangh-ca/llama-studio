# Tools

Small scripts for people and AI helpers working on Llama Studio. Run them from the
Llama Studio folder with `powershell -NoProfile -ExecutionPolicy Bypass -File tools\<name>.ps1`.
They are not part of any app. Tests are in `tests\` and in each app's `tests\` (see
[../tests/README.md](../tests/README.md)).

| Script | What it does | Changes anything? |
|---|---|---|
| `project-map.ps1` | The folders and files as a tree, with the first line of each file's header comment. `-Folder 'Llama Code'` for one app, `-NoNotes` for names only. | No |
| `llama-status.ps1` | Which apps are open, which model runs on which port and for which app (`bin\running-model.json`), graphics memory, free memory. Run it before and after a test. | No |
| `give-assignment.ps1` | Gives an assignment to the model loaded in Llama Code, through OpenCode in the sandbox, where the user can watch: `-Check`; `-Name x -TaskFile task.md`; `-Folder <name> -ReviewFile review.md`. For the `local-model-helper` skill. Never loads or ejects a model. | Writes `~/projects/homework/` in the sandbox, and commits there |
| `call-api.ps1` | Calls an app's `/api/...` address as its page does (POST, header, UTF-8). `-App Chat -Path /api/status`. | Depends on the address: read the app's `server\Routes.ps1` first |
| `page-devtools.ps1` | Looks into an open app window: `-Run "<JavaScript>"` (or `-RunFile x.js`, for code with double quotes) runs code in the page, `-Screenshot x.png` saves a picture. The app must be started with DevTools on port 9334 (see the script's header). | Only what your JavaScript does |
| `make-shortcut.ps1` | Makes an app's desktop shortcut (hidden console, the app's icon). `-App Code`. | Writes `<Desktop>\Llama <App>.lnk` |
| `make-app-icon.ps1` | Makes an app icon: the llama with a round badge and a short text. Made `Llama Code\code.ico`. Run it from PowerShell, not Git Bash (Git Bash turns `</>` into a path). | Writes the `.ico` (and a `.preview.png` to delete) |

Also useful, kept with the skills that use them:

- `.claude\skills\how-to-write-code\compare-copies.ps1`: are the files copied into several apps
  still the same?
- `.claude\skills\github\count-changes.ps1`: how many lines changed since the last commit.

A new tool: one job per script, a header comment that says how to run it, and a line in the
table above. A tool only looks, unless its name says it changes something.
