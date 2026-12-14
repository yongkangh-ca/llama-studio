@echo off
rem ================================================================
rem  Starts Llama Code: runs a model for coding helpers in VS Code (Cline),
rem  and shows what the model and the computer are doing.
rem  window\Window.ps1 also starts its control server (server\Server.ps1).
rem  "conhost --headless" runs PowerShell without any console window, so no
rem  terminal shows up. (This .bat file's own window still flashes for a moment;
rem  the desktop shortcut starts conhost directly and shows none.)
rem ================================================================
start "" conhost.exe --headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0window\Window.ps1"
