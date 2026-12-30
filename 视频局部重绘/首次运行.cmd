@echo off
setlocal
title VideoRemoval First Run

set "PS1=%~dp0VideoRemoval_Installer.ps1"
if not exist "%PS1%" (
    echo [ERROR] Missing VideoRemoval_Installer.ps1 in the same folder.
    echo         Keep the .cmd and .ps1 files together.
    pause
    exit /b 1
)
if not exist "%~dp0ModelDownloader.py" (
    echo [ERROR] Missing ModelDownloader.py in the same folder.
    echo         Keep the installer files and ModelDownloader.py together.
    pause
    exit /b 1
)

start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%PS1%"
exit /b 0
