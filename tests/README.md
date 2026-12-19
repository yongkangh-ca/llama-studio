# Tests

Scripts that start the apps' control servers and check what they answer. There is no test
framework: each test is a plain PowerShell script that prints `PASS` or `FAIL` lines and ends
with exit code 1 when something failed.

## Where they are

- `tests\` (this folder): tests about all the apps, and the helpers every test uses.
- `<app>\tests\`: tests about one app (`Llama Chat\tests`, `Llama Explore\tests`,
  `Llama Code\tests`).

Two kinds, by file name:

| Name | What it does | Time |
|---|---|---|
| `*.test.ps1` | No model. Starts control servers, asks them things, stops them. | Seconds |
| `*.model-test.ps1` | Loads the smallest model in `models\` (uses the graphics card). | Minutes |

## Running them

Close Llama Chat, Llama Explore and Llama Code first: a test refuses to start an app that is
open. `tools\llama-status.ps1` shows what is open.

```
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-all.ps1              (quick tests)
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-all.ps1 -WithModel   (all)
powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Code\tests\server.test.ps1"   (one)
```

## Writing a test

Start with `. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')` (from `tests\` itself:
`'TestHelpers.ps1'`). `TestHelpers.ps1` lists its functions at the top. The rules they keep:

- Start servers with `Start-TestServer`, and stop them in `finally` with `Stop-TestServer`:
  it ejects the model, so nothing is left running.
- Stop only what the test started. Never close the user's windows.
- Leave an app's `data\` files as they were (the user's chats and settings). A test that clicks
  in a real window makes the page save its choices: keep the file with `Save-AppSettings` and put
  it back in `finally` with `Restore-AppSettings`. Other data files the test changes are kept the
  same way: `Save-AppSettings 'Llama Code' 'data\requests.json'` (Llama Code's dashboard history,
  written whenever its model answers or is ejected).
- Never keep a process object of llama-server (`Get-Process`): use `Get-LlamaServers`.
- Don't call `/api/hello` on a test server: after a hello it stops 30 seconds after the last one.

## Tests that click in the real window

`Start-TestWindow 'Llama Code'` opens the app's window with DevTools on port 9334, as a user
would see it. `Invoke-PageScript` runs JavaScript in the page (click a button, read a text) and
`Wait-PageValue` asks again until the page shows what you wait for. `Stop-TestWindow` closes it
as the X button does: the app then ejects its model and stops by itself. If the window does not
close within 10 seconds, it stops the window by force and tells its server to quit, so the next
test never finds the app still open.
Example: `Llama Code\tests\page.model-test.ps1`.

- Put a PowerShell value into the JavaScript with `ConvertTo-Json $value` (paths have `\`).
- Read the page again after a click: the page changes a moment later, and the old text may
  still be there the first time you ask.
