# Tests

Run them from the Llama Studio folder:

```
python3 tests/run_all.py              all tests (about a minute)
python3 tests/run_all.py projects     only tests with "projects" in their path
python3 tests/servers_test.py         one test
```

Each check prints PASS or FAIL. A test file that failed ends with exit code 1.

**The apps may be open while the tests run.** `TestStudio` in `test_helpers.py` copies the apps'
code into a temporary folder, with its own models, llama.cpp, chats, settings and trash, and with
ports that are 10000 higher. The test servers also don't see a model that the user runs
(`start_server.py`). So a test can't touch anything of the user's. Keep it that way.

**No model is needed.** `fake_llama_server.py` takes llama-server's place: it answers as the real
one does, with a short fixed text.

| Test | What it checks |
|---|---|
| `copies_test.py` | Copied files are the same in every app; no Chinese in the code |
| `servers_test.py` | Every server: its page, the security rules, its config, stopping |
| `settings_test.py` | Saving the user's choices; a damaged file |
| `one_model_test.py` | One model on the computer; what llama-server is started with; a model left behind, failing, or in two parts |
| `give_assignment_test.py` | `tools/give_assignment.py` |
| `Llama Chat/tests/` | The page, projects and chats, projects in the page, web addresses |
| `Llama Explore/tests/` | Deleting and downloading models, installing llama.cpp, the page |
| `Llama Code/tests/` | The server, the answers read from the log, the page |

The page tests (`*page_test.py`) need a desktop: they open the app's real window, off the screen.

## What the tests cannot check

The fake llama-server has no model. After changing how llama-server is started, load a real model
in the app too, and send it a message.

## Writing a test

Start from a short one, such as `settings_test.py`. The file's name ends in `_test.py`; then
`run_all.py` finds it. The list of helpers is at the top of `test_helpers.py`.
