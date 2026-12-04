@echo off
setlocal
cd /d "%~dp0"
set "FLUTTER=C:\Users\user\develop\flutter\bin\flutter.bat"
if not exist "%FLUTTER%" (
  echo Flutter SDK not found. Check the path in start.bat.
  pause
  exit /b 1
)
if not exist "todo_app\pubspec.yaml" (
  call "%FLUTTER%" create --platforms=web --project-name todo_app todo_app
  if errorlevel 1 goto failed
)
copy /y "lib\main.dart" "todo_app\lib\main.dart" >nul
if errorlevel 1 goto failed
cd todo_app
call "%FLUTTER%" run -d chrome
if errorlevel 1 goto failed
exit /b 0
:failed
echo Startup failed. See the error above.
pause
exit /b 1
