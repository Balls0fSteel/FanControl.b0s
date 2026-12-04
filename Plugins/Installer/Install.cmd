@echo off
rem Double-click to install or remove FanControl.b0s plugins.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install.ps1" %*
if errorlevel 1 pause
