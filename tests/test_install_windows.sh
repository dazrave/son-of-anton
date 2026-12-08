#!/usr/bin/env bash
# Windows side: static checks on the files, plus (when powershell.exe is
# reachable, as on WSL) a -DryRun that proves the script parses and reports.
# Nothing here ever runs the setup for real.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"
# Found before the sandbox narrows PATH.
PSX="$(command -v powershell.exe || true)"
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
t_case 'the identity check runs on every start: the checks stage is never skipped (no proof entry)'
assert_not_contains "$(sed -n '/^\$StageProof = @{/,/^}/p' "$PS1")" "'checks'"
t_case 'there is no -Distro parameter that the shortcut would ignore'
assert_not_contains "$(sed -n '/^param(/,/^)/p' "$PS1")" 'Distro'
t_case 'native results are checked (LASTEXITCODE) after the install steps'
[ "$(grep -c 'LASTEXITCODE' "$PS1")" -ge 4 ] && t_ok || t_bad 'few checks'
t_case 'file operations that must work are terminating'
[ "$(grep -c 'ErrorAction Stop' "$PS1")" -ge 8 ] && t_ok || t_bad 'few Stop'
t_case 'the state file is written to a temp file and moved into place'
assert_contains "$(cat "$PS1")" 'Move-Item -LiteralPath $temp -Destination $StateFile'
t_case 'the soa --setup-only flag is used when this version has it (install.sh decides)'
assert_contains "$(cat "$PS1")" '--setup-only'
t_case 'a downloaded installer is checked for its end marker before it is used'
assert_contains "$(cat "$PS1")" 'EndsWith'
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
if [ -n "$PSX" ] && [ -d /mnt/c ]; then
    base="$(cd /mnt/c && "$PSX" -NoProfile -Command '$env:TEMP' 2>/dev/null | tr -d '\r')"
    wbase="$(wslpath -u "$base" 2>/dev/null)"
    if [ -d "$wbase" ]; then
        work="$wbase/soa-dryrun-$$"
        mkdir -p "$work" && cp "$PS1" "$work/"
        winwork="$base\\soa-dryrun-$$"
        out="$(set -o pipefail; cd /mnt/c && "$PSX" -NoProfile -ExecutionPolicy Bypass -File "$winwork\\install-windows.ps1" \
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
        # ---- the pure functions, loaded without running anything ----
        cat >"$work/harness.ps1" <<'PSH'
param([string]$Dir)
. "$Dir\install-windows.ps1" -NoRun -StateDir "$Dir\st"
"feature0=" + (Resolve-FeatureExit 0)
"feature3010=" + (Resolve-FeatureExit 3010)
"feature1=" + (Resolve-FeatureExit 1)
"conf-empty=" + ((Set-WslConfDefaultUser '' 'sam') -replace "`n", '|')
"conf-none=" + ((Set-WslConfDefaultUser "[boot]`nsystemd=true`n" 'sam') -replace "`n", '|')
"conf-root=" + ((Set-WslConfDefaultUser "[user]`ndefault=root`n[boot]`nsystemd=true`n" 'sam') -replace "`n", '|')
"conf-usernodefault=" + ((Set-WslConfDefaultUser "[user]`n[network]`nhostname=x`n" 'sam') -replace "`n", '|')
"conf-userlast=" + ((Set-WslConfDefaultUser "[boot]`nsystemd=true`n[user]`nfoo=1" 'sam') -replace "`n", '|')
"conf-crlf=" + ((Set-WslConfDefaultUser "[user]`r`ndefault = root`r`n" 'sam') -replace "`n", '|')
"conf-twice=" + ((Set-WslConfDefaultUser (Set-WslConfDefaultUser "[boot]`nsystemd=true`n" 'sam') 'sam') -replace "`n", '|')
Save-Value 'restart-after' 'T1'
Save-Done 'checks'; Save-Done 'ubuntu'; Save-Done 'ubuntu'
$s = Get-Saved
"state-done=" + $s['done']
"state-restart=" + $s['restart-after']
"state-tmp-left=" + (Test-Path -LiteralPath "$StateFile.tmp")
"skip-checks=" + (Test-CanSkip @{ done = 'checks,ubuntu' } 'checks')
$StageProof['ubuntu'] = { $false }
"skip-ubuntu-false-proof=" + (Test-CanSkip @{ done = 'checks,ubuntu' } 'ubuntu')
$StageProof['ubuntu'] = { $true }
"skip-ubuntu-true-proof=" + (Test-CanSkip @{ done = 'checks,ubuntu' } 'ubuntu')
"skip-not-done=" + (Test-CanSkip @{ done = 'checks' } 'ubuntu')
PSH
        hout="$(cd /mnt/c && "$PSX" -NoProfile -ExecutionPolicy Bypass -File "$winwork\\harness.ps1" -Dir "$winwork" 2>&1 | tr -d '\r')"
        t_case 'exit 3010 is recognised as success needing a restart'
        assert_contains "$hout" 'feature3010=restart'
        t_case 'exit 0 is ok and exit 1 is a failure'
        assert_contains "$hout" 'feature0=ok'
t_case 'exit 1 is a failure'
assert_contains "$hout" 'feature1=fail'
        t_case 'wsl.conf: empty file gets a [user] section'
        assert_contains "$hout" 'conf-empty=[user]|default=sam|'
        t_case 'wsl.conf: other sections are kept and [user] is added'
        assert_contains "$hout" 'conf-none=[boot]|systemd=true||[user]|default=sam|'
        t_case 'wsl.conf: an existing default=root is changed, the rest kept'
        assert_contains "$hout" 'conf-root=[user]|default=sam|[boot]|systemd=true|'
        t_case 'wsl.conf: a [user] section with no default gets one'
        assert_contains "$hout" 'conf-usernodefault=[user]|default=sam|[network]|hostname=x|'
        t_case 'wsl.conf: [user] last with other keys keeps them'
        assert_contains "$hout" 'conf-userlast=[boot]|systemd=true|[user]|foo=1|default=sam|'
        t_case 'wsl.conf: Windows line endings and spaces are handled'
        assert_contains "$hout" 'conf-crlf=[user]|default=sam|'
        t_case 'wsl.conf: doing it twice gives the same text'
        assert_contains "$hout" 'conf-twice=[boot]|systemd=true||[user]|default=sam|'
        t_case 'state: done list has each stage once, in order'
        assert_contains "$hout" 'state-done=checks,ubuntu'
        t_case 'state: other keys survive a write'
        assert_contains "$hout" 'state-restart=T1'
        t_case 'state: no half-written temp file is left behind'
        assert_contains "$hout" 'state-tmp-left=False'
        t_case 'resume: the checks stage is never skipped'
        assert_contains "$hout" 'skip-checks=False'
        t_case 'resume: a stage saved as done but no longer true is run again'
        assert_contains "$hout" 'skip-ubuntu-false-proof=False'
        t_case 'resume: a stage saved as done and still true is skipped'
        assert_contains "$hout" 'skip-ubuntu-true-proof=True'
        t_case 'resume: a stage never saved is not skipped'
        assert_contains "$hout" 'skip-not-done=False'
        rm -rf "$work"
    fi
fi

t_finish
