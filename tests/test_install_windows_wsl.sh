#!/usr/bin/env bash
# Windows side, part 2: how install-windows.ps1 talks to wsl.exe (paths with
# accents and symbols, UTF-16 and UTF-8 text), the WSL states and the restart
# check (no endless "please restart"), where install.sh comes from, and
# launch.bat under awkward folder names. The PowerShell parts run on the real
# Windows PowerShell only when asked for: SOA_TEST_WINDOWS=1 (see
# test_install_windows.sh). Nothing here runs the setup for real.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"
PSX="$(command -v powershell.exe || true)"
PWSH="$(command -v pwsh || true)"
# Where this shell sees the Windows C: drive and how to open a Windows path:
# WSL has /mnt/c and wslpath, Git Bash has /c and cygpath.
WIN_CD=''
win_unix() { printf '%s' "$1"; }
if command -v wslpath >/dev/null 2>&1 && [ -d /mnt/c ]; then
    WIN_CD=/mnt/c
    win_unix() { wslpath -u "$1" 2>/dev/null; }
elif command -v cygpath >/dev/null 2>&1; then
    WIN_CD="$(cygpath -u 'C:/' 2>/dev/null)"
    win_unix() { cygpath -u "$1" 2>/dev/null; }
fi
t_sandbox

SKIPPED=0
PS1="$SOA_ROOT/install-windows.ps1"
FIX="$SOA_ROOT/tests/fixtures/windows"
LAUNCH="$SOA_ROOT/windows/launch.bat"
SETUP="$SOA_ROOT/Setup-Windows.bat"
CODE="$(cat "$PS1")"

# ---- static checks (always run) ----
t_case 'no Windows path is handed to Ubuntu through captured text (no wslpath round trip)'
assert_not_contains "$CODE" "'wslpath', '-u'"
t_case 'the Windows path goes into Ubuntu as an argument and wslpath runs inside Ubuntu'
assert_contains "$CODE" 'p=$(wslpath -u "$1")'
t_case 'wsl.exe output is decoded from raw bytes, not through the console code page'
assert_contains "$CODE" 'ConvertFrom-ProgramBytes $outStream.ToArray()'
t_case 'nothing calls wsl.exe through the PowerShell call operator (its output would be code-page decoded)'
assert_not_contains "$CODE" '& wsl.exe'
t_case 'the download folder is created without -Force, so it must be new'
assert_contains "$(grep -n 'New-Item -ItemType Directory -Path \$script:FetchDir' "$PS1")" 'ErrorAction Stop'
t_case 'the download folder gets a random name'
assert_contains "$CODE" "'download-' + [guid]::NewGuid().ToString('N')"
t_case 'Setup-Windows.bat is the only thing that switches local files on'
assert_contains "$(tr -d '\r' <"$SETUP")" '-File "%~dp0install-windows.ps1" -UseLocalFiles'
t_case "the README's one-line install does not switch local files on"
assert_not_contains "$(cat "$SOA_ROOT/README.md")" 'UseLocalFiles'
t_case 'a restart is judged by two sources of the boot time'
assert_contains "$CODE" 'GetTickCount64'
t_case 'launch.bat never hands its own full path to cmd /c inside quotes'
assert_not_contains "$(tr -d '\r' <"$LAUNCH")" 'cmd /c "%~f0"'
t_case 'wsl.exe is started by one resolver, by its full path in the Windows folder'
assert_contains "$CODE" 'function Get-WslPath'
assert_contains "$CODE" 'Join-Path (Join-Path $root $folder) '"'"'wsl.exe'"'"
t_case 'no program is started by the bare name wsl.exe (the current folder is searched first)'
assert_not_contains "$CODE" "-FilePath 'wsl.exe'"
assert_not_contains "$CODE" "Invoke-Native 'wsl.exe'"
t_case 'the elevated step uses the same wsl.exe and refuses in test mode'
assert_contains "$(sed -n '/^function Start-ElevatedWsl/,/^}/p' "$PS1")" '$script:WslProgram'
assert_contains "$(sed -n '/^function Start-ElevatedWsl/,/^}/p' "$PS1")" 'SOA_TEST_NO_ELEVATE'
t_case 'launch.bat starts wsl.exe and Windows Terminal by full path, with delayed expansion off'
LB="$(tr -d '\r' <"$LAUNCH")"
assert_contains "$LB" 'setlocal EnableExtensions DisableDelayedExpansion'
assert_contains "$LB" '"%SOA_WSL_EXE%" -d Ubuntu --exec bash -lic "exec soa"'
assert_contains "$LB" 'set "SOA_WSL_EXE=%SystemRoot%\System32\wsl.exe"'
assert_contains "$LB" 'set "SOA_WT_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe"'
assert_not_contains "$LB" 'where wt.exe'
t_case 'N3/N4: no environment variable can change which wsl.exe or wt.exe is run, in the setup script or in launch.bat'
assert_not_contains "$LB" 'if not defined SOA_WSL_EXE'; assert_not_contains "$LB" 'if not defined SOA_WT_EXE'
assert_not_contains "$CODE" 'env:SOA_WSL_EXE'; assert_not_contains "$CODE" 'env:SOA_WT_EXE'
t_case 'N3: the setup script has one test seam, the -TestStubDir parameter, which needs the marker file and refuses any program outside that folder'
assert_contains "$CODE" '[string]$TestStubDir'; assert_contains "$CODE" 'soa-test-stubs.marker'
assert_contains "$CODE" 'function Assert-ProgramAllowed'
assert_contains "$(sed -n '/^function Invoke-Native/,/^}/p' "$PS1")" 'Start-Program'
assert_contains "$(sed -n '/^function Invoke-WslCapture/,/^}/p' "$PS1")" 'Start-Program'
assert_contains "$(sed -n '/^function Start-ElevatedWsl/,/^}/p' "$PS1")" 'Assert-ProgramAllowed'
t_case 'one function starts programs: Start-Program (guarded); nothing else in the setup script starts one'
SP_BODY="$(sed -n '/^function Start-Program/,/^}/p' "$PS1")"
assert_contains "$SP_BODY" 'Assert-ProgramAllowed $Program'
OUTSIDE="$(awk '/^function Start-Program/{skip=1} !skip{print} skip&&/^}/{skip=0}' "$PS1")"
for tok in 'Start-Process' 'Process]::Start' 'ProcessStartInfo' 'Invoke-Expression' 'Invoke-Item' 'Start-Job' 'cmd /c' 'cmd.exe' 'ShellExecute' '.Invoke(' 'iex '; do
    assert_not_contains "$OUTSIDE" "$tok"
done
assert_not_contains "$(printf '%s\n' "$OUTSIDE" | grep -E '^[[:space:]]*(\$[A-Za-z_:]+ *= *)?& ' | grep -v 'StageProof\|StageActions')" '&'
t_case 'N8: launch.bat quotes %ComSpec%'
assert_contains "$LB" '"%ComSpec%" /c %~nx0'
t_case 'N7: setup and launch.bat use the same test for Windows Terminal (the Store alias path)'
assert_not_contains "$CODE" 'Get-Command wt.exe'
assert_contains "$(sed -n '/^function Test-StoreTerminal/,/^}/p' "$PS1")" 'Microsoft\WindowsApps\wt.exe'
assert_contains "$LB" 'WindowsApps\wt.exe'
t_case 'the real-wsl harness refuses without SOA_TEST_REAL_WSL=1 and every harness goes through the guard'
assert_contains "$(cat "$FIX/real-wsl.ps1")" 'Initialize-Harness $Dir -RealWsl'
for f in wsl-io states fetch capture launch decoy real-wsl; do
    t_case "harness $f.ps1 starts with the guard"
    assert_contains "$(cat "$FIX/$f.ps1")" 'Initialize-Harness'
done
for f in "$FIX"/*.ps1; do
    t_case "$(basename "$f") is plain ASCII"
    LC_ALL=C grep -q -P '[^\x00-\x7F]' "$f" && t_bad 'has non-ASCII bytes' || t_ok
done

if [ "${SOA_TEST_WINDOWS:-}" != 1 ]; then
    echo 'note: the real PowerShell checks are skipped (they write to the Windows temp folder); switch them on with SOA_TEST_WINDOWS=1'
    t_finish
    exit
fi
t_case 'Windows checks asked for: powershell.exe is on PATH and the Windows drive can be reached'
if [ -n "$PSX" ] && [ -n "$WIN_CD" ] && [ -d "$WIN_CD" ]; then t_ok; else t_bad 'run these on WSL, or leave SOA_TEST_WINDOWS unset'; t_finish; exit; fi

# the temp folder by its long name (hosted runners give RUNNER~1)
base="$(cd "$WIN_CD" && "$PSX" -NoProfile -Command '(Get-Item -LiteralPath $env:TEMP).FullName' 2>/dev/null | tr -d '\r')"
wbase="$(win_unix "$base")"
t_case 'Windows checks asked for: the Windows temp folder could be found'
if [ -n "$base" ] && [ -d "$wbase" ]; then t_ok; else t_bad 'no usable temp folder'; t_finish; exit; fi
tag="soa-2n-test-$$"
work="$wbase/$tag"
winwork="$base\\$tag"
mkdir -p "$work" || { t_bad 'could not make the work folder'; t_finish; exit; }
cp "$PS1" "$work/new.ps1"
cp "$FIX"/*.ps1 "$FIX"/launch-before-2n.bat "$work/"
runps() { (cd "$WIN_CD" && "$PSX" -NoProfile -ExecutionPolicy Bypass -File "$winwork\\$1" -Dir "$winwork" "${@:2}" 2>&1 | tr -d '\r'); }

stubs_out="$(runps make-stubs.ps1 2>&1 | head -5)"
t_case 'the stand-in wsl.exe and wt.exe were built'
if [ -f "$work/stubs/wsl.exe" ] && [ -f "$work/stubs/wt.exe" ]; then t_ok; else
    t_bad "$stubs_out"
    # without the stand-ins nothing else may run: it could reach the real wt.exe and soa
    t_finish; exit
fi
# The stand-in must also be what it claims to be: it has its marker file and answers a
# self-identifying probe. Otherwise the whole file stops here, with one plain line, before
# any harness runs.
probe="$(runps probe.ps1)"
t_case 'safety: the stand-in wsl.exe has its marker file and answers its own probe'
if [ "$probe" = 'stand-in=ok' ]; then t_ok; else
    t_bad "no safe stand-in wsl.exe, so no other Windows test was run ($probe)"
    (cd "$WIN_CD" && "$PSX" -NoProfile -Command "Remove-Item -LiteralPath '$winwork' -Recurse -Force -ErrorAction SilentlyContinue" >/dev/null 2>&1)
    t_finish; exit
fi

# ---- B1: the safety rules themselves (a decoy wt.exe/wsl.exe is never reachable) ----
dc="$(runps decoy.ps1)"
t_case 'safety: a decoy wt.exe and wsl.exe on the inherited PATH are dropped when PATH is rebuilt'
assert_contains "$dc" 'decoy-init=[]'; assert_contains "$dc" 'decoy-not-on-path=True'
assert_contains "$dc" 'decoy-wt-resolves-to-stand-in=True'; assert_contains "$dc" 'decoy-wt-found-in-decoy=False'
t_case 'safety: a PATH or current folder that would reach a decoy is refused (wsl.exe and wt.exe)'
assert_contains "$dc" 'refuse-decoy-path=REFUSED: wsl.exe would resolve to'
assert_contains "$dc" 'refuse-decoy-cwd=REFUSED: wsl.exe would resolve to'
t_case 'safety: when there must be no Terminal at all, a findable wt.exe is refused'
assert_contains "$dc" 'refuse-wt-present=REFUSED: wt.exe must not be found at all'
t_case 'safety: a clean stand-in PATH is accepted'
assert_contains "$dc" 'clean-accepted=[]'
t_case 'safety: missing stand-ins are refused, and so is the real-wsl harness without its variable'
assert_contains "$dc" 'refuse-missing-stand-in=REFUSED: the stand-in wt.exe is missing'
assert_contains "$dc" 'refuse-real-wsl-without-allow=REFUSED: the real wsl.exe was not allowed'
assert_contains "$dc" 'real-wsl-allowed-when-asked=[]'
t_case 'safety: a stand-in folder without its marker file, or missing, is refused; the real stand-in is accepted'
assert_contains "$dc" 'refuse-no-marker=REFUSED: no soa-test-stubs.marker'; assert_contains "$dc" 'refuse-no-stubs-folder=REFUSED: the stand-in wsl.exe is missing'
assert_contains "$dc" 'stand-in-accepted=[]'

# ---- S1 S2 S3 M3 M7: what is read from wsl.exe, which wsl.exe, no UAC ----
cp_fail0=$T_FAIL
cp_="$(runps capture.ps1 -Script "$winwork\\new.ps1")"
printf '%s\n' "$cp_" >"${SOA_HOUT_DUMP6:-/dev/null}"
t_case 'S2: wsl.exe is one full path in the Windows folder'
assert_contains "$cp_" 'resolver-full-path=True'; assert_contains "$cp_" 'resolver-is-windows-folder=True'
t_case 'S2: a wsl.exe planted in the current folder is never chosen or started'
assert_contains "$cp_" 'decoy-cwd-not-chosen=True'; assert_contains "$cp_" 'decoy-cwd-resolver-still-windows-folder=True'
assert_contains "$cp_" 'decoy-cwd-started=exe DIR\stubs\wsl.exe'
t_case 'N3: test mode (-TestStubDir) makes the stand-in the only wsl.exe by itself; no marker, or a program outside the folder, is refused'
assert_contains "$cp_" 'test-mode-wsl-is-stand-in=True'
assert_contains "$cp_" 'no-marker-refused=TEST MODE refused:'
assert_contains "$cp_" 'outside-stubs-direct=True'; assert_contains "$cp_" 'outside-stubs-refused=True'; assert_contains "$cp_" 'outside-stubs-not-started=True'; assert_contains "$cp_" 'outside-stubs-native=True'
t_case 'N4: a planted SOA_WSL_EXE or SOA_WT_EXE changes nothing in a run that is not in test mode'
assert_contains "$cp_" 'planted-env-ignored=True'; assert_contains "$cp_" 'test-mode-restored=True'
t_case 'S2: with no wsl.exe in the Windows folder it says so'
assert_contains "$cp_" 'missing-wsl-says-so=wsl.exe was not found in the Windows folder.'
t_case 'S3: in test mode the administrator step refuses and starts nothing'
assert_contains "$cp_" 'elevate-in-test-mode=STOP: Test mode: not asking for administrator rights.'
assert_contains "$cp_" 'elevate-started-nothing=True'
for t in utf16 utf8; do
    t_case "S1: a warning on standard error ($t) never reaches the user name, user id, wsl.conf or brain name"
    assert_contains "$cp_" "s1-user-$t=[testuser]"; assert_contains "$cp_" "s1-uid-$t=[4242]"
    assert_contains "$cp_" "s1-conf-$t=[[user]|default=sam|]"; assert_contains "$cp_" "s1-brain-$t=[My Brain]"
done
t_case 'S1: a "wsl: ..." warning line on standard output is dropped too'
assert_contains "$cp_" 's1-user-warning-on-stdout=[testuser]'; assert_contains "$cp_" 's1-uid-warning-on-stdout=[4242]'
t_case 'S1: a failure message is taken from standard error'
assert_contains "$cp_" 's1-note-from-stderr= (code 1: The distribution could not be started.)'
t_case 'M3: a long wait says it is still working; a hung call is stopped at the limit'
assert_contains "$cp_" 'wait-code=0'; assert_contains "$cp_" 'wait-said-still-working=True'
assert_contains "$cp_" 'timeout-code=-2 quick=True says=It did not answer in time.'
t_case 'M7: shortcut names keep accents and symbols, drop only forbidden characters, avoid reserved names'
assert_contains "$cp_" 'name[Zo\u00e9 Brain]=Zo\u00e9 Brain'
assert_contains "$cp_" 'name[CON]=Son of Anton'; assert_contains "$cp_" 'name[nul.txt]=Son of Anton'; assert_contains "$cp_" 'name[Com1]=Son of Anton'
assert_contains "$cp_" 'name[COM10]=COM10'; assert_contains "$cp_" 'name[a/b:c*d?e]=abcde'; assert_contains "$cp_" 'name[Name. ]=Name'
assert_contains "$cp_" 'name[]=Son of Anton'; assert_contains "$cp_" 'name[Aux]=Son of Anton'; assert_contains "$cp_" 'name[x120]=x80'
t_case 'M7: the name the batch file reads stays plain ASCII'
assert_contains "$cp_" 'batch-name-accent=Zo Brain'; assert_contains "$cp_" 'batch-name-accent-only=Son of Anton'
assert_contains "$cp_" 'brain-shortcut-keeps-accent=True'

[ "$T_FAIL" -gt "$cp_fail0" ] && { echo '--- full output of the capture harness (a check above failed) ---'; printf '%s\n' "$cp_"; echo '--- end ---'; }

# ---- D1: text and paths to and from wsl.exe ----
io="$(runps wsl-io.ps1 -Script "$winwork\\new.ps1")"
printf '%s\n' "$io" >"${SOA_HOUT_DUMP3:-/dev/null}"
t_case 'decoding: UTF-16 with a byte order mark'
assert_contains "$io" 'dec-utf16-bom=Default Version: 2'
t_case 'decoding: UTF-16 without one (what wsl.exe prints)'
assert_contains "$io" 'dec-utf16-nobom=Default Distribution: Ubuntu'
t_case 'decoding: UTF-16 with an accented letter'
assert_contains "$io" 'dec-utf16-accent=True'
t_case 'decoding: UTF-16 of one letter'
assert_contains "$io" 'dec-utf16-short=A'
t_case 'decoding: UTF-8 with an accented letter (a Linux path)'
assert_contains "$io" 'dec-utf8-accent=True'
t_case 'decoding: UTF-8 with a byte order mark, plain ASCII and nothing at all'
assert_contains "$io" 'dec-utf8-bom=ok'; assert_contains "$io" 'dec-ascii=plain text'; assert_contains "$io" 'dec-empty=[]'
t_case 'decoding: bytes that are neither are still read, not lost'
assert_contains "$io" 'dec-oem-fallback-length=4'
t_case 'capture: UTF-16 output of a program is read as text with its exit code'
assert_contains "$io" 'cap-utf16-code=0'; assert_contains "$io" 'cap-utf16-text=Default Distribution: Ubuntu|Default Version: 2'
t_case 'capture: UTF-8 output with accents comes back unchanged'
assert_contains "$io" 'cap-utf8-same=True'
t_case 'capture: the exit code is kept, and a missing program is a failure, not a crash'
assert_contains "$io" 'cap-code=7'; assert_contains "$io" 'cap-missing-program=True'
for k in accent spaces amp parens quote percent otherdrv long mixed; do
    t_case "the install.sh path reaches wsl.exe as one unchanged argument: $k"
    assert_contains "$io" "path-$k=True code=0"
done
t_case 'the long path is over 120 characters'
len="$(printf '%s\n' "$io" | sed -n 's/^long-length=//p')"
[ "${len:-0}" -gt 120 ] && t_ok || t_bad "length $len"
t_case 'the handoff script asks Ubuntu to convert the path, and has no path of its own in it'
assert_contains "$io" 'handoff-script-has-wslpath=True'; assert_contains "$io" 'handoff-no-path-in-script=True'
t_case 'command line: only arguments that need quotes get them'
assert_contains "$io" 'quote-plain="a b" c'; assert_contains "$io" 'quote-inner="say \"hi\""'; assert_contains "$io" 'quote-trailing-backslash="C:\a b\\"'

# The real wsl.exe and a real Ubuntu: OFF unless SOA_TEST_REAL_WSL=1 (never set in CI).
# When on it starts the real wsl.exe and runs, as the default Linux user: `wsl -l -q`,
# one `bash -c printf`, nine `bash -l` login shells (their /etc/profile and ~/.profile
# run), each running a planted install.sh in this test's own Windows temp folder that
# only writes ran.txt beside itself, one call with a missing file, and one wslpath.
# On WSL a variable exported here never reaches powershell.exe, so the opt-in is passed
# as a PowerShell parameter (-AllowReal), only when SOA_TEST_REAL_WSL=1 is set in this shell.
REAL_CHECKS=11
if [ "${SOA_TEST_REAL_WSL:-}" != 1 ]; then
    echo "note: $REAL_CHECKS real wsl.exe checks skipped (counted as skipped): they start the real wsl.exe and a real Ubuntu; switch them on with SOA_TEST_REAL_WSL=1 (and never in CI)"
    SKIPPED=$((SKIPPED + REAL_CHECKS))
    real=''
else
    real="$(runps real-wsl.ps1 -Script "$winwork\\new.ps1" -AllowReal)"
fi
if printf '%s\n' "$real" | grep -q '^ubuntu=1'; then
    t_case 'real wsl.exe: quoted arguments with spaces, $HOME and an inner quote arrive intact'
    assert_contains "$real" 'cap-inner-quotes=a b|HOME|q"r|'
    for k in accent spaces amp parens quote percent mixed long; do
        t_case "real wsl.exe and Ubuntu run install.sh from a folder that has: $k"
        assert_contains "$real" "real-$k=0 ran --setup-only"
    done
    t_case 'real wsl.exe: a missing installer gives the "not found" code, not a crash'
    assert_contains "$real" 'real-missing=197'
    t_case 'real wsl.exe: a path read back from wslpath keeps its accent'
    assert_contains "$real" 'old-style-roundtrip-intact=True'
elif [ "${SOA_TEST_REAL_WSL:-}" = 1 ]; then
    echo "note: the real wsl.exe checks did not run ($REAL_CHECKS counted as skipped). The harness said: $(printf '%s' "$real" | head -c 300 | tr '\n' ' ')"
    SKIPPED=$((SKIPPED + REAL_CHECKS))
fi

# ---- U1, D14: states and restart ----
st="$(runps states.ps1 -Script "$winwork\\new.ps1")"
printf '%s\n' "$st" >"${SOA_HOUT_DUMP4:-/dev/null}"
t_case 'state: WSL feature absent: asks once, then wants one restart'
assert_contains "$st" 'A-run1=restart elevated=1'
t_case 'state: still the same boot: stops with "restart first" and does not ask again'
assert_contains "$st" 'A-same-boot=STOP: Windows still needs a restart to finish switching on WSL. Please restart, then run this again. elevated=1'
t_case 'state: after the restart, WSL answering: carries on'
assert_contains "$st" 'A-after-restart-ready=continued elevated=1'
t_case 'state: the marker holds the boot of the switch-on and is cleared once WSL answers'
assert_contains "$st" 'A-run1-marker-is-boot-stamp=True'; assert_contains "$st" 'A-marker-cleared-when-ready=[]'
t_case 'state U1: WSL on, no Linux, wsl --status failing: one restart, then carries on, never asked again within two boots'
assert_contains "$st" 'B-run1=restart elevated=1'
assert_contains "$st" 'B-later-runs=continued,continued,continued,continued elevated=1'
assert_contains "$st" 'B-marker-after-first-run=True'
t_case 'state U1: it still honestly reports WSL as not ready'
assert_contains "$st" 'B-still-unready=True'
t_case 'state S5: two boots later and still not ready: says plainly Windows did not switch WSL on, clears the marker'
assert_contains "$st" 'B-two-boots-later=STOP: Windows did not switch WSL on, even after a restart.'
assert_contains "$st" 'Virtual Machine Platform'; assert_contains "$st" "own start-up settings (BIOS or UEFI)"
assert_contains "$st" 'B-marker-cleared-after-two-boots=[]'
t_case 'state S5: the run after that asks for the switch-on again (once per two boots), with a fresh marker'
assert_contains "$st" 'B-asks-again-run=restart elevated=2'; assert_contains "$st" 'B-marker-is-new-stamp=True'
t_case 'state S5: marker set but Windows has not restarted: says restart first'
assert_contains "$st" 'R4-no-restart-since=STOP: Windows has not restarted since WSL was switched on. Please restart your PC, then run this again.'
t_case 'state S5: a boot time that cannot be read never stops and never asks again'
assert_contains "$st" 'R-unknown-boot=continued,continued,continued elevated=0'; assert_contains "$st" 'R-unknown-marker=after:'
t_case 'state: WSL answering but no Linux: feature stage is fine and asks nothing'
assert_contains "$st" 'C-run=continued elevated=0'; assert_contains "$st" 'C-distro-installed=False'
t_case 'state: a Debian-only list is not Ubuntu; Debian plus Ubuntu is; Ubuntu-22.04 alone is not'
assert_contains "$st" 'D-debian-only=False'; assert_contains "$st" 'D-debian-and-ubuntu=True'; assert_contains "$st" 'D-other-ubuntu-name-only=False'
t_case 'state: a UTF-8 list works too'
assert_contains "$st" 'D-utf8-list=True'
t_case 'state: wsl --status failing but the list working counts as ready; both failing does not'
assert_contains "$st" 'D-status-fails-list-works-is-ready=True'; assert_contains "$st" 'D-both-fail-not-ready=True'
t_case 'state: Ubuntu never opened starts as root'
assert_contains "$st" 'E-user=root'
t_case 'state: Ubuntu that cannot answer stops with what wsl.exe said and what to do'
assert_contains "$st" 'E-no-answer=STOP: Could not talk to Ubuntu (code 1: The distribution could not be started.). If Windows needs a restart, restart your PC.'
t_case 'state: a failed switch-on is a stop and is not remembered as done'
assert_contains "$st" 'F-failed=STOP: Switching on WSL did not work (code 1)'; assert_contains "$st" 'F-failed-marker=[]'
t_case 'restart: boot time unreadable from both sources reads as nothing'
assert_contains "$st" 'G-boot-stamp-unreadable=[]'
t_case 'restart: with no readable boot time one restart is asked for, then setup carries on, not forever'
assert_contains "$st" 'G-run1=restart'; assert_contains "$st" 'G-marker=unreadable'
assert_contains "$st" 'G-run2=continued elevated=1'; assert_contains "$st" 'G-run3=continued elevated=1'
assert_contains "$st" 'G-marker-cleared=[]'
t_case 'restart: the old saved value "unknown" no longer blocks'
assert_contains "$st" 'G-legacy-unknown=continued'
t_case 'restart: with WMI broken the uptime counter is used, and it still tells the same boot'
assert_contains "$st" 'G-wmi-broken-uses-uptime=True'; assert_contains "$st" 'G-up-marker-prefix=up:'
assert_contains "$st" 'G-up-same-boot=STOP: Windows still needs a restart'
t_case 'restart: uptime of an hour means a boot an hour ago'
assert_contains "$st" 'H-from-uptime-prefix=up:'; assert_contains "$st" 'H-from-uptime-about-1h-ago=True'
t_case 'restart: on this real Windows the uptime and a boot stamp can be read'
assert_contains "$st" 'H-real-uptime-positive=True'; assert_contains "$st" 'H-real-stamp=True'
t_case 'restart: comparing readings'
assert_contains "$st" 'I-same=same'; assert_contains "$st" 'I-mixed-sources-seconds-apart=same'; assert_contains "$st" 'I-different=different'
assert_contains "$st" 'I-unknown-saved=unknown'; assert_contains "$st" 'I-unknown-now=unknown'; assert_contains "$st" 'I-legacy=unknown'

# the same checks under PowerShell 7 (pwsh), when this PC has it: same answers
if [ -n "$PWSH" ]; then
    runpw() { (cd "$WIN_CD" && "$PWSH" -NoProfile -File "$winwork\\$1" -Dir "$winwork" "${@:2}" 2>&1 | tr -d '\r'); }
    for h in wsl-io states; do
        t_case "pwsh gives the same answers as Windows PowerShell 5.1: $h"
        a="$(runps "$h.ps1" -Script "$winwork\\new.ps1")"
        b="$(runpw "$h.ps1" -Script "$winwork\\new.ps1")"
        assert_eq "$b" "$a"
    done
else
    echo 'note: pwsh is not here, so the PowerShell 7 comparison was skipped'
fi

# ---- D13: where install.sh and windows\* come from ----
fe="$(runps fetch.ps1 -Script "$winwork\\new.ps1")"
printf '%s\n' "$fe" >"${SOA_HOUT_DUMP5:-/dev/null}"
for i in 1 2; do
    t_case "one-line install ($i): nothing planted in the Temp folder is used"
    assert_contains "$fe" "oneline$i-root=[]"
    assert_contains "$fe" "oneline$i-content=echo REMOTE"; assert_not_contains "$fe" 'PLANTED'
    assert_contains "$fe" "oneline$i-bat-content=REMOTE-BAT"
    t_case "one-line install ($i): files are fetched into one new, randomly named folder inside the state folder"
    assert_contains "$fe" "oneline$i-under-statedir=True"; assert_contains "$fe" "oneline$i-folder-name-random=True"
    assert_contains "$fe" "oneline$i-same-folder-for-both=True"; assert_contains "$fe" "oneline$i-folder-is-new=1"
    t_case "one-line install ($i): the installer copy is the downloaded one, and the folder is removed afterwards"
    assert_contains "$fe" "oneline$i-install-copy=echo REMOTE"; assert_contains "$fe" "oneline$i-removed=True"
done
t_case 'one-line install: each run uses a different folder'
assert_contains "$fe" 'oneline-folders-differ=True'
t_case 'Setup-Windows.bat route: the real downloaded copy beside the script is used, nothing is fetched'
assert_contains "$fe" 'local-root=[DIR\localcopy]'; assert_contains "$fe" 'local-file=DIR\localcopy\install.sh'
assert_contains "$fe" 'local-bat=DIR\localcopy\windows\launch.bat'; assert_contains "$fe" 'local-no-folder-made=True'
assert_contains "$fe" 'local-install-copy=echo LOCAL'
t_case 'the same folder started without the switch fetches instead'
assert_contains "$fe" 'noswitch-root-root=[]'
t_case 'a downloaded copy with a file missing is not used'
assert_contains "$fe" 'partial-root=[]'
t_case 'S6: no case reached the network, and the guard does trip if the real download function is used'
assert_contains "$fe" 'network-calls=0'; assert_contains "$fe" 'network-guard-trips=True'
t_case 'a cut-off local installer says to download the whole folder again'
assert_contains "$fe" 'cutoff-install-copy=STOP: The installer file next to this setup looks cut off. Download the whole Son of Anton folder again.'

# ---- U2: launch.bat under awkward folder names ----
# The stand-in wt.exe behaves like the real Windows Terminal (checked by hand
# for every one of these names); the old launch.bat is kept to show the check
# can fail.
cp "$LAUNCH" "$work/launch-new.bat"
lnew="$(runps launch.ps1 -Launch "$winwork\\launch-new.bat" -Tag new)"
lold="$(runps launch.ps1 -Launch "$winwork\\launch-before-2n.bat" -Tag old)"
t_case 'launch.bat: each test run used a copy with the two fixed "set" lines swapped for stand-ins (and the old launcher has none)'
for k in plain parens amp quote percent accent mixed semi semimix bang caret bangcaret; do assert_contains "$lnew" "launch-new-$k-substituted=True"; done
assert_contains "$lold" 'launch-old-plain-substituted=False'
for k in plain parens amp quote percent accent mixed semi semimix bang caret bangcaret nowt; do
    t_case "launch.bat reaches wsl.exe from a folder named: $k (with SOA_WSL_EXE and SOA_WT_EXE planted in the environment)"
    assert_contains "$lnew" "launch-new-$k=True"
done
t_case 'M1/S2: a wt.exe and wsl.exe planted in the launcher folder are never started; the stand-ins are'
assert_contains "$lnew" 'launch-new-planted-never-started=True'; assert_contains "$lnew" 'launch-new-planted-stand-in-was-started=True'
assert_contains "$lnew" 'launch-new-planted-reached=True'
# This proves the check can fail only where the stand-in Windows Terminal was really
# used by the old launcher. If it was not (the hosted runner's old launcher fell back to a
# plain console), each such check is skipped with a printed, counted reason.
for k in amp semi mixed; do
    t_case "the check can fail: the previous launch.bat did not start from a folder named: $k"
    if printf '%s\n' "$lold" | grep -q "^launch-old-$k-wt-used=True"; then
        assert_contains "$lold" "launch-old-$k=False"
    else
        # skipped, not passed: counted apart, and not given to t_ok
        SKIPPED=$((SKIPPED + 1))
        echo "skip $T_NAME: the old launch.bat did not use the stand-in Windows Terminal on this machine. $(printf '%s\n' "$lold" | grep "^launch-old-$k-diag=" | head -1)"
    fi
done

(cd "$WIN_CD" && "$PSX" -NoProfile -Command "Remove-Item -LiteralPath '$winwork' -Recurse -Force -ErrorAction SilentlyContinue" >/dev/null 2>&1)
t_case 'the test left no work folder behind'
[ ! -e "$work" ] && t_ok || t_bad "$work"
echo "windows checks: ran $((T_PASS + T_FAIL)), passed $T_PASS, failed $T_FAIL, skipped $SKIPPED (a skipped check is not counted as passed)"
t_finish
