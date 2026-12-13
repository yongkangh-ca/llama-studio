@echo off
rem ================================================================
rem  Starts Llama Explore: find, download and delete models, and
rem  install llama.cpp. Shared\window\Window.ps1 starts the control server
rem  too, if it is not running yet (Llama Chat may have started it).
rem ================================================================
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0..\Shared\window\Window.ps1" -App explore
