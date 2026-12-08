#!/usr/bin/env bash
# Windows side: static checks on the files, plus (when powershell.exe is
# reachable, as on WSL) a -DryRun that proves the script parses and reports.
# Nothing here ever runs the setup for real.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"
t_sandbox

PS1="$SOA_ROOT/install-windows.ps1"
LAUNCH="$SOA_ROOT/windows/launch.bat"
SETUP="$SOA_ROOT/Setup-Windows.bat"

t_case 'install-windows.ps1 is plain ASCII (safe for Windows PowerShell 5.1)'
LC_ALL=C grep -q -P '[^\x00-\x7F]' "$PS1" && t_bad 'has non-ASCII bytes' || t_ok

t_case 'it has a -DryRun switch'
assert_contains "$(cat "$PS1")" '[switch]$DryRun'
t_case 'progress is kept in setup-state.txt under LocalAppData\SonOfAnton'
assert_contains "$(cat "$PS1")" "'setup-state.txt'"
t_case 'the state folder defaults to LOCALAPPDATA\SonOfAnton and can be overridden'
assert_contains "$(grep -F 'StateDir' "$PS1" | head -3)" 'LOCALAPPDATA'
t_case 'only one place asks for administrator rights'
assert_eq "$(grep -c -- '-Verb RunAs' "$PS1")" 1
t_case 'the elevated step is the WSL feature, without installing a distro'
assert_contains "$(grep -B2 -- '-Verb RunAs' "$PS1")" '--no-distribution'
t_case 'Ubuntu is installed without elevation and first run is as the person'
assert_contains "$(cat "$PS1")" '--install -d $Distro --no-launch'
t_case 'a non-root default user is verified'
assert_contains "$(cat "$PS1")" "'root'"
t_case 'install.sh runs inside Ubuntu'
assert_contains "$(cat "$PS1")" 'install.sh'
t_case 'the stages are in the documented order'
assert_contains "$(grep -F '$Stages =' "$PS1")" "'checks', 'wsl-feature', 'ubuntu', 'user', 'install', 'shortcut'"
t_case 'refuses to run as administrator'
assert_contains "$(cat "$PS1")" 'not as administrator'
t_case 'uses the public raw address'
assert_contains "$(cat "$PS1")" 'https://raw.githubusercontent.com/dazrave/son-of-anton/main'

for f in "$LAUNCH" "$SETUP"; do
    t_case "$(basename "$f") has Windows (CRLF) line endings on every line"
    lines="$(wc -l <"$f")"
    crlf="$(grep -c $'\r$' "$f")"
    assert_eq "$crlf" "$lines"
done

t_case 'launch.bat runs wsl.exe with --exec and a login interactive bash'
assert_contains "$(tr -d '\r' <"$LAUNCH")" 'wsl.exe -d Ubuntu --exec bash -lic "exec soa"'
t_case 'launch.bat opens a Windows Terminal tab titled with the brain name'
assert_contains "$(tr -d '\r' <"$LAUNCH")" 'new-tab --title "%BRAIN%"'
t_case 'launch.bat falls back to a plain console without Windows Terminal'
assert_contains "$(tr -d '\r' <"$LAUNCH")" 'where wt.exe'
t_case 'launch.bat does not loop when Windows Terminal starts it again'
assert_contains "$(tr -d '\r' <"$LAUNCH")" 'SOA_PLAIN'
t_case 'launch.bat waits on an error so a message can be read'
assert_contains "$(tr -d '\r' <"$LAUNCH")" 'pause'
t_case 'Setup-Windows.bat runs the script with the execution policy bypassed for this run only'
assert_contains "$(tr -d '\r' <"$SETUP")" '-ExecutionPolicy Bypass -File "%~dp0install-windows.ps1"'

t_case 'icon.ico is a real icon file'
assert_eq "$(head -c 4 "$SOA_ROOT/windows/icon.ico" | od -An -tx1 | tr -d ' ')" '00000100'
t_case 'the Linux icon is a PNG'
assert_eq "$(head -c 4 "$SOA_ROOT/linux/son-of-anton.png" | od -An -tx1 | tr -d ' ')" '89504e47'
t_case 'the icon script is kept in the repo'
assert_file "$SOA_ROOT/windows/make-icon.py"

# ---- dry run through the real Windows PowerShell, when it is there ----------
if command -v powershell.exe >/dev/null 2>&1 && [ -d /mnt/c ]; then
    base="$(cd /mnt/c && powershell.exe -NoProfile -Command '$env:TEMP' 2>/dev/null | tr -d '\r')"
    wbase="$(wslpath -u "$base" 2>/dev/null)"
    if [ -d "$wbase" ]; then
        work="$wbase/soa-dryrun-$$"
        mkdir -p "$work" && cp "$PS1" "$work/"
        winwork="$base\\soa-dryrun-$$"
        out="$(set -o pipefail; cd /mnt/c && powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$winwork\\install-windows.ps1" \
            -DryRun -StateDir "$winwork\\state" -ShortcutDir "$winwork\\desk" 2>&1 | tr -d '\r')"
        rc=$?
        t_case 'dry run: the script parses and finishes'
        assert_contains "$out" 'That was a dry run. Nothing was changed.'
        t_case 'dry run: reports the Windows build check'
        assert_contains "$out" 'Windows build'
        t_case 'dry run: shows all six steps'
        assert_contains "$out" 'Step 6 of 6'
        t_case 'dry run: detection reports WSL and Ubuntu state'
        assert_contains "$out" 'Ubuntu'
        t_case 'dry run: prints the shortcut it would make'
        assert_contains "$out" 'DRY RUN: create shortcut'
        t_case 'dry run: exit status is 0'
        assert_rc "$rc" 0
        t_case 'dry run: no state folder, shortcut folder or launcher files were created'
        [ ! -e "$work/state" ] && [ ! -e "$work/desk" ] && t_ok || t_bad "$(ls "$work")"
        rm -rf "$work"
    fi
fi

t_finish
