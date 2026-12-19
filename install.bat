@echo off
cd /d "%~dp0"
echo Setting up Huck Companion...
echo.
py -3 -m companion --setup %*
if errorlevel 1 (
  echo.
  echo If that failed because py is not recognized, install Python 3.11+ from
  echo https://www.python.org/downloads/windows/ and tick "Add python.exe to PATH".
  echo Then double-click this file again.
  echo.
  pause
  exit /b 1
)
echo.
pause
