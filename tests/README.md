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
- Never write into an app's `data\` files (the user's chats and settings). Read them only.
- Never keep a process object of llama-server (`Get-Process`): use `Get-LlamaServers`.
- Don't call `/api/hello` on a test server: after a hello it stops 30 seconds after the last one.
