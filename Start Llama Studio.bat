@echo off
rem ================================================================
rem  Starts Llama Studio:
rem    1. runs the control server (server\Server.ps1) hidden in the background
rem    2. opens the app window (window\Window.ps1)
rem  Closing the window also stops the server and the model.
rem ================================================================
cd /d "%~dp0"

start "" /min powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0server\Server.ps1"

rem Wait until the server answers (at most about 10 seconds)
for /l %%i in (1,1,20) do (
  curl -s -f -o nul http://127.0.0.1:8787/index.html && goto open
  timeout /t 1 /nobreak >nul
)

:open
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0window\Window.ps1"
