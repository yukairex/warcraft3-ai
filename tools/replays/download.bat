@echo off
rem Double-click: downloads the replays in urls.txt into tools\replays\replays\
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0download.ps1"
pause
