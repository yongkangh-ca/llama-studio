@echo off
rem ================================================================
rem  Starts Llama Chat: load a model and chat with it.
rem  Shared\window\Window.ps1 starts the control server too, if it is not
rem  running yet (Llama Explore may have started it already).
rem ================================================================
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0..\Shared\window\Window.ps1" -App chat
