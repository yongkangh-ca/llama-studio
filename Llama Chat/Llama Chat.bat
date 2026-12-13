@echo off
rem ================================================================
rem  Starts Llama Chat: load a model and chat with it.
rem  window\Window.ps1 also starts its control server (server\Server.ps1).
rem ================================================================
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0window\Window.ps1"
