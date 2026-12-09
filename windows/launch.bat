@echo off
setlocal EnableExtensions DisableDelayedExpansion
rem Son of Anton shortcut. Keep this file tiny: everything else lives in the
rem Linux copy of Son of Anton, which updates itself each time it starts.
rem The shortcut name comes from brain-name.txt, written by the Windows setup.
rem Opens in Windows Terminal when that is installed, else a plain console.
rem "--exec" matters: without it the outer shell would eat the $ in the command.
rem Programs are started by their full path, never found by name, because a name
rem is looked for in the current folder first. wsl.exe is the one in the Windows
rem folder; Windows Terminal is the one the Store puts in your own WindowsApps
rem folder. These two lines are fixed on purpose: nothing from the environment
rem can change which program runs. (The tests run a copy with the two lines
rem swapped for stand-ins.)

set "BRAIN=Son of Anton"
if exist "%~dp0brain-name.txt" set /p BRAIN=<"%~dp0brain-name.txt"

set "SOA_WSL_EXE=%SystemRoot%\System32\wsl.exe"
set "SOA_WT_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe"

rem Windows Terminal takes the folder with -d and then runs this file by its
rem plain name from there, so no path is ever re-quoted by Terminal or cmd (that
rem broke on a folder name with & or ;). A ; in the folder is escaped for Terminal.
set "WTDIR=%~dp0."
if not defined WT_SESSION if not defined SOA_PLAIN (
    if exist "%SOA_WT_EXE%" (
        set "SOA_PLAIN=1"
        start "" "%SOA_WT_EXE%" -w soa new-tab --title "%BRAIN%" -d "%WTDIR:;=\;%" "%ComSpec%" /c %~nx0
        exit /b
    )
)

title %BRAIN%
"%SOA_WSL_EXE%" -d Ubuntu --exec bash -lic "exec soa"
if errorlevel 1 pause
