@echo off
setlocal EnableExtensions
rem Son of Anton shortcut. Keep this file tiny: everything else lives in the
rem Linux copy of Son of Anton, which updates itself each time it starts.
rem The shortcut name comes from brain-name.txt, written by the Windows setup.
rem Opens in Windows Terminal when that is installed, else a plain console.
rem "--exec" matters: without it the outer shell would eat the $ in the command.

set "BRAIN=Son of Anton"
if exist "%~dp0brain-name.txt" set /p BRAIN=<"%~dp0brain-name.txt"

if not defined WT_SESSION if not defined SOA_PLAIN (
    where wt.exe >nul 2>nul && (
        set "SOA_PLAIN=1"
        start "" wt.exe -w soa new-tab --title "%BRAIN%" -d "%~dp0." cmd /c "%~f0"
        exit /b
    )
)

title %BRAIN%
wsl.exe -d Ubuntu --exec bash -lic "exec soa"
if errorlevel 1 pause
