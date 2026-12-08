@echo off
setlocal EnableExtensions
rem Double-click wrapper: runs install-windows.ps1 (next to this file).
rem You do not need to be an administrator; the script asks only when it must.
title Son of Anton setup
if not exist "%~dp0install-windows.ps1" (
    echo install-windows.ps1 must be in the same folder as this file.
    echo Please download the whole Son of Anton folder again.
    pause
    exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-windows.ps1" -UseLocalFiles %*
if errorlevel 1 (
    echo.
    echo Setup stopped. Read the message above, then double-click this file again.
)
pause
