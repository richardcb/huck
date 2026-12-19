@echo off
cd /d "%~dp0"
echo Removing Huck watcher from Windows login...
echo.
py -3 -m companion --uninstall
if errorlevel 1 (
  echo.
  echo Uninstall failed. If py is not recognized, install Python 3 from
  echo https://www.python.org/downloads/windows/ and tick "Add python.exe to PATH".
  echo.
  pause
  exit /b 1
)
echo.
pause
