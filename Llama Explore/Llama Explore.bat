@echo off
rem ================================================================
rem  Starts Llama Explore: find, download and delete models, and
rem  install llama.cpp. window\Window.ps1 also starts its control
rem  server (server\Server.ps1).
rem ================================================================
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0window\Window.ps1"
