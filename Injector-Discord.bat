@echo off
chcp 65001 >nul 2>&1
title Discord CSS Injector
color 0B

echo ============================================
echo   Discord CSS Injector - Stable
echo   Fully automatic mode
echo ============================================
echo.

if "%~1"=="" (
  echo [ERROR] No file provided.
  echo.
  echo Usage:
  echo   Drag your .css file onto Injector-Discord.bat
  echo   or run: Injector-Discord.bat "C:\path\to\your-file.css"
  echo.
  pause
  exit /b 1
)

if not exist "%~1" (
  echo [ERROR] File not found: "%~1"
  pause
  exit /b 1
)

for %%X in ("%~1") do set EXT=%%~xX
if /I not "%EXT%"==".css" (
  echo [ERROR] File must be a .css file - got: "%~1"
  pause
  exit /b 1
)

echo CSS file: "%~nx1"
echo.
echo Fully automatic: finding Discord, closing it,
echo relaunching it and injecting your CSS.
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0inject.ps1" -CssPath "%~1"
set EXITCODE=%ERRORLEVEL%

echo.
if "%EXITCODE%"=="0" (
  echo ============================================
  echo   OK! CSS injected into Discord.
  echo   Discord stays open with your style.
  echo   CSS will disappear on next normal Discord
  echo   restart: run this .bat again to re-inject.
  echo ============================================
) else (
  echo ============================================
  echo   Injection failed (code %EXITCODE%).
  echo   Run the .bat again, and if it still fails,
  echo   copy the error message shown above.
  echo ============================================
)
echo.
pause
exit /b %EXITCODE%
