@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup_updates.ps1"
set "RC=%ERRORLEVEL%"
pause
exit /b %RC%
