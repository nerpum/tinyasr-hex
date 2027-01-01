@echo off
rem Starts the native Windows tinyasr-server on http://127.0.0.1:8765 and the live overlay (hidden, no console window).
cd /d "%~dp0"
wscript.exe "%~dp0launch-hidden.vbs"
