# Tools

Small scripts for people and AI helpers working on Llama Studio. Run them from the
Llama Studio folder with `python3 tools/<name>.py`; `--help` lists the choices.
They are not part of any app. Tests are in `tests/` and in each app's `tests/` (see
[../tests/README.md](../tests/README.md)).

| Script | What it does | Changes anything? |
|---|---|---|
| `project_map.py` | The folders and files as a tree, with the first line of each file's header comment. `"Llama Code"` for one app, `--no-notes` for names only. | No |
| `llama_status.py` | Which apps are open, which models run on which port and for which app (`bin/running-model.json`), graphics memory, free memory. | No |
| `make_shortcut.py` | Puts the apps into the desktop's menu, with their icons. `Chat` for one app, `--desktop` for icons on the desktop instead, `--remove` to take them out. | Writes `LlamaStudio.*.desktop` in `~/.local/share/applications/`, or on the desktop |
| `give_assignment.py` | Gives an assignment to the model loaded in Llama Code and logs it for the user: `--check`; `--name x --task-file task.md`; `--log <name>.md --review-file review.md`. For the `local-model-helper` skill. Never loads or ejects a model. | Writes `Llama Code/logs/<date>-<name>.md` |
| `call_api.py` | Calls an app's `/api/...` address as its page does. `Chat /api/status`. | Depends on the address: read the app's `server/routes.py` first |

Also useful, kept with the skills that use them:

- `.claude/skills/how-to-write-code/compare_copies.py`: are the files copied into several apps
  still the same?
- `.claude/skills/github/count_changes.py`: how many lines changed since the last commit.

A new tool: one job per script, a header comment that says what it does, how to run it and what
it changes, and a line in this table.
