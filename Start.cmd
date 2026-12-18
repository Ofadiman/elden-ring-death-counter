@echo off
rem Starts the death counter hidden in the background. It runs until you shut down Windows.
start "" conhost.exe --headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0DeathCounter.ps1" %*
