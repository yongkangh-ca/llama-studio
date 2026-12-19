@echo off
rem ================================================================
rem  Starts Llama Explore: find, download and delete models, and
rem  install llama.cpp. ..\shared\window\Window.ps1 shows it and starts its
rem  control server (..\shared\server\Server.ps1); "%~dp0." tells them
rem  which app this is.
rem  "conhost --headless" runs PowerShell without any console window, so no
rem  terminal shows up. (This .bat file's own window still flashes for a moment;
rem  the desktop shortcut starts conhost directly and shows none.)
rem ================================================================
start "" conhost.exe --headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\shared\window\Window.ps1" -AppDir "%~dp0."
