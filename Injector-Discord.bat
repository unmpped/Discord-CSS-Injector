@echo off
setlocal

if "%~1"=="" (
    echo Drop a CSS file onto this launcher.
    pause
    exit /b 1
)

if not exist "%~dp0inject.ps1" (
    echo inject.ps1 was not found in the same folder.
    pause
    exit /b 1
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0inject.ps1" -CssFile "%~f1"
set "RESULT=%ERRORLEVEL%"

echo.
pause
exit /b %RESULT%
