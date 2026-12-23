@echo off
cd /d "%~dp0"
where python >nul 2>nul
if errorlevel 1 (
  echo Python 3 is required. Install it from https://www.python.org/downloads/
  pause
  exit /b 1
)
echo GORENIE EXAM is starting at http://localhost:8000
echo Keep this window open while using the site.
python -m http.server 8000
pause
