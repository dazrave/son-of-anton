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
assert_contains "$CODE" '[System.Diagnostics.Stopwatch]::GetTimestamp()'
assert_not_contains "$CODE" 'TickCount'
t_case 'launch.bat never hands its own full path to cmd /c inside quotes'
assert_not_contains "$(tr -d '\r' <"$LAUNCH")" 'cmd /c "%~f0"'
t_case 'wsl.exe is started by one resolver, by its full path in the Windows folder'
assert_contains "$CODE" 'function Get-WslPath'
assert_contains "$CODE" 'Join-Path (Join-Path $root $folder) '"'"'wsl.exe'"'"
t_case 'no program is started by the bare name wsl.exe (the current folder is searched first)'
assert_not_contains "$CODE" "-FilePath 'wsl.exe'"
assert_not_contains "$CODE" "Invoke-Native 'wsl.exe'"
t_case 'the elevated step uses the same wsl.exe and refuses in test mode'
assert_contains "$(sed -n '/^function Start-ElevatedWsl/,/^}/p' "$PS1")" 'Get-PowerShellPath'
assert_contains "$(sed -n '/^function Start-ElevatedWsl/,/^}/p' "$PS1")" 'SOA_TEST_NO_ELEVATE'
t_case 'launch.bat starts wsl.exe and Windows Terminal by full path, with delayed expansion off'
LB="$(tr -d '\r' <"$LAUNCH")"
assert_contains "$LB" 'setlocal EnableExtensions DisableDelayedExpansion'
assert_contains "$LB" '"%SOA_WSL_EXE%" -d Ubuntu --exec bash -lic "exec soa"'
assert_contains "$LB" 'set "SOA_WSL_EXE=%SystemRoot%\System32\wsl.exe"'
assert_contains "$LB" 'set "SOA_WT_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe"'
assert_not_contains "$LB" 'where wt.exe'
t_case 'no environment variable can change which wsl.exe or wt.exe is run, in the setup script or in launch.bat'
assert_not_contains "$LB" 'if not defined SOA_WSL_EXE'; assert_not_contains "$LB" 'if not defined SOA_WT_EXE'
assert_not_contains "$CODE" 'env:SOA_WSL_EXE'; assert_not_contains "$CODE" 'env:SOA_WT_EXE'
t_case 'the setup script has one test seam, the -TestStubDir parameter, which needs the marker file and refuses any program outside that folder'
assert_contains "$CODE" '[string]$TestStubDir'; assert_contains "$CODE" 'soa-test-stubs.marker'
assert_contains "$CODE" 'function Assert-ProgramAllowed'
assert_contains "$(sed -n '/^function Invoke-Native/,/^}/p' "$PS1")" 'Start-Program'
assert_contains "$(sed -n '/^function Invoke-WslCapture/,/^}/p' "$PS1")" 'Start-Program'
assert_contains "$(sed -n '/^function Start-Program/,/^}/p' "$PS1")" 'Assert-ProgramAllowed'
t_case 'one function starts programs: Start-Program (guarded); nothing else in the setup script starts one'
SP_BODY="$(sed -n '/^function Start-Program/,/^}/p' "$PS1")"
assert_contains "$SP_BODY" 'Assert-ProgramAllowed $Program'
# outside Start-Program, and outside the fixed text the elevated PowerShell runs (a here-string, never run by this script)
OUTSIDE="$(awk '/^function Start-Program/{skip=1} /^    return @'"'"'$/{skip2=1} !skip&&!skip2{print} skip&&/^}/{skip=0} skip2&&/^'"'"'@$/{skip2=0}' "$PS1")"
[ "${#OUTSIDE}" -gt 20000 ] && t_ok || t_bad "the scan text looks too short (${#OUTSIDE} characters), so the scan would prove nothing"
for tok in 'Start-Process' 'Process]::Start' 'ProcessStartInfo' 'Invoke-Expression' 'Invoke-Item' 'Start-Job' 'Start-ThreadJob' 'cmd /c' 'cmd.exe' 'ShellExecute' '.Invoke(' 'iex ' '.Run(' '.Exec(' 'Win32_Process' 'Invoke-CimMethod' 'Invoke-WmiMethod' 'schtasks' 'wscript' 'cscript' 'rundll32' '.Start(' 'Add-Type' 'mshta' 'regsvr32' 'msiexec' 'ScriptBlock]::Create' 'New-ScheduledTask'; do
    assert_not_contains "$OUTSIDE" "$tok"
done
t_case 'no call operator (&, or . followed by a variable) anywhere outside the stage tables, and no dot-sourcing of anything but the folder of a test'
assert_eq "$(printf '%s\n' "$OUTSIDE" | grep -vE '^[[:space:]]*#' | grep -E '(^|[^&])&[[:space:]]*[$"'"'"'(.{]' | grep -v 'StageProof\|StageActions' | grep -c '')" 0
assert_eq "$(printf '%s\n' "$OUTSIDE" | grep -vE '^[[:space:]]*#' | grep -cE '(^|[;({[:space:]])\.[[:space:]]+[$"'"'"'(]')" 0
t_case 'the elevated step: a fixed script run by an elevated PowerShell by full path, which makes its own temp folder in one call, every time'
EL="$(sed -n '/^function Get-ElevatedSwitchOnScript/,/^'"'"'@$/p' "$PS1")"
assert_contains "$EL" "return @'"
for tok in 'CreateDirectory($folder, (New-ProtectedSecurity))' '$p.WaitForExit()' '$null = $p.Handle' 'soa-test-stubs.marker' 'SonOfAnton-logs' 'IsInRole' 'wsl-install-logs.txt' 'SetAccessRuleProtection($true, $false)' "'S-1-5-18'" "'S-1-5-32-544'" '$env:TEMP = $folder' '$env:TMP = $folder' '--install --no-distribution' 'ReparsePoint' 'Remove-Item -LiteralPath $folder' 'exit $code' 'AreAccessRulesProtected'; do
    assert_contains "$EL" "$tok"
done
assert_not_contains "$EL" '$script:'
assert_not_contains "$EL" '-Wait'
assert_contains "$CODE" '-OperationTimeoutSec 15'
assert_contains "$(sed -n '/^function Get-ElevatedSwitchOnArguments/,/^}/p' "$PS1")" '-EncodedCommand'
assert_contains "$(sed -n '/^function Start-ElevatedWsl/,/^}/p' "$PS1")" "'elevated'"
assert_not_contains "$CODE" 'Invoke-WithSafeTemp { Start-ElevatedWsl }'
assert_not_contains "$CODE" 'function New-PrivateTempFolder { New-Item'
t_case 'only Virtual Machine Platform decides readiness; the optional Windows Subsystem for Linux feature is not asked (a healthy modern install has it off)'
assert_not_contains "$CODE" "'Microsoft-Windows-Subsystem-Linux'"
assert_contains "$(sed -n '/^function Test-WslFeaturesOn/,/^}/p' "$PS1")" "'VirtualMachinePlatform'"
t_case 'the Ubuntu step says a "Welcome to WSL" window may open and can be closed'
assert_contains "$(sed -n '/^function Invoke-UbuntuInstall/,/^}/p' "$PS1")" "A 'Welcome to WSL' window may open. You can close it; setup carries on here."
t_case 'the elevated script treats 3010 and -2147023278 as success, matches 1619 only on the installer status lines, and the switch-on note lasts 75 minutes'
assert_contains "$(sed -n '/^function Get-ElevatedSwitchOnScript/,/^'"'"'@$/p' "$PS1")" '-2147023278'
assert_contains "$(sed -n '/^function Get-ElevatedSwitchOnScript/,/^'"'"'@$/p' "$PS1")" 'MainEngineThread is returning'
assert_contains "$CODE" '$script:SwitchOnRecordLimitMs = 75 * 60 * 1000'
t_case 'the first start of Ubuntu is captured and retried (3 tries, 5 seconds apart), not run on the console'
assert_not_contains "$(sed -n '/^function Invoke-UbuntuInstall/,/^}/p' "$PS1")" "'--exec', 'true')"
assert_contains "$(sed -n '/^function Start-DistroFirstTime/,/^}/p' "$PS1")" 'Invoke-WslCapture'
assert_contains "$CODE" '$script:StartRetryWaitSec = 5'
t_case 'an empty download has its own exit code and plain words'
assert_contains "$(sed -n '/^function Get-ElevatedSwitchOnScript/,/^'"'"'@$/p' "$PS1")" '$code = 93'
assert_contains "$(sed -n '/^function Get-SwitchOnFailureText/,/^}/p' "$PS1")" 'Windows could not download WSL just now (the download came back empty).'
t_case 'Start-Program refuses the elevated mode whenever test mode is on'
assert_contains "$SP_BODY" "-eq 'elevated' -and \$script:StubFolder"
t_case 'files dropped on Setup-Windows.bat set no parameter: no positional binding in the script, nothing passed on by the batch file'
assert_contains "$CODE" 'PositionalBinding = $false'
assert_not_contains "$(tr -d '\r' <"$SETUP")" '%*'
t_case 'setup compiles nothing and the windows files carry no review labels or planning words'
assert_eq "$(grep -cE '\b[A-Z][0-9]{1,2}:|\b(lane|wave|round) [0-9]' "$PS1" "$LAUNCH" "$SETUP" "$SOA_ROOT/docs/WINDOWS-VM-CHECKS.md" "$SOA_ROOT/tests/test_install_windows.sh" "$SOA_ROOT/tests/test_install_windows_wsl.sh" "$FIX"/*.ps1 | awk -F: '{s+=$2} END {print s+0}')" 0
CT="$(sed -n '/^12\. Windows setup and awkward names/,/^### How your AI talks/p' "$SOA_ROOT/docs/CONTRACTS.md")"
[ "${#CT}" -gt 3000 ] && t_ok || t_bad "the Windows part of the contracts file was not found (${#CT} characters)"
assert_eq "$(printf '%s\n' "$CT" | grep -cE '\b[A-Z][0-9]{1,2}:|\b(lane|wave|round) [0-9]|\b[NVSMBUD][0-9]{1,2}\b')" 0
t_case 'programs in /usr/sbin are run by full path, and no bare adduser/usermod is left'
assert_contains "$CODE" "'/usr/sbin/adduser'"; assert_contains "$CODE" "'/usr/sbin/usermod'"
assert_not_contains "$CODE" "@('adduser'"; assert_not_contains "$CODE" "@('usermod'"; assert_not_contains "$CODE" "'chpasswd'"; assert_not_contains "$CODE" "'visudo'"
t_case 'the Ubuntu install runs through the safe temp folder; the switch-on has a 60 minute limit, a still-working line, and remembers its process'
assert_contains "$CODE" 'Invoke-WithSafeTemp { Invoke-Native $script:WslProgram @('"'"'--install'"'"', '"'"'-d'"'"''
assert_contains "$(sed -n '/^function Start-ElevatedWsl/,/^}/p' "$PS1")" 'Wait-ForOurProcess'
assert_contains "$(sed -n '/^function Start-ElevatedWsl/,/^}/p' "$PS1")" 'Save-SwitchOnProcess'
assert_contains "$CODE" '$script:ElevatedLimitMs = 60 * 60 * 1000'
assert_contains "$(sed -n '/^function Invoke-WslFeature/,/^}/p' "$PS1")" 'Test-SwitchOnRunning'
assert_not_contains "$(sed -n '/^function Wait-ForOurProcess/,/^}/p' "$PS1")" 'taskkill'
assert_not_contains "$(sed -n '/^function Wait-ForOurProcess/,/^}/p' "$PS1")" 'Stop-Process'
t_case 'after the switch-on step setup always asks for a restart (no Test-WslReady shortcut) and the Ubuntu step checks for a pending restart'
assert_not_contains "$(sed -n '/^function Invoke-WslFeature/,/^}/p' "$PS1")" "-not (Test-WslReady)) { Stop-ForRestart"
assert_contains "$CODE" 'function Stop-IfRestartStillPending'
t_case 'Setup-Windows.bat passes on the installer exit code after its pause'
assert_contains "$(tr -d '\r' <"$SETUP")" 'set "SOA_SETUP_RC=%errorlevel%"'
assert_contains "$(tr -d '\r' <"$SETUP")" 'exit /b %SOA_SETUP_RC%'
t_case 'launch.bat quotes %ComSpec%'
assert_contains "$LB" '"%ComSpec%" /c %~nx0'
t_case 'setup and launch.bat use the same test for Windows Terminal (the Store alias path)'
assert_not_contains "$CODE" 'Get-Command wt.exe'
assert_contains "$(sed -n '/^function Test-StoreTerminal/,/^}/p' "$PS1")" 'Microsoft\WindowsApps\wt.exe'
assert_contains "$LB" 'WindowsApps\wt.exe'
t_case 'the real-wsl harness refuses without SOA_TEST_REAL_WSL=1 and every harness goes through the guard'
assert_contains "$(cat "$FIX/real-wsl.ps1")" 'Initialize-Harness $Dir -RealWsl'
for f in wsl-io states fetch capture launch decoy real-wsl vm batexit; do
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
cp "$FIX"/*.ps1 "$FIX"/launch-before-2n.bat "$SETUP" "$work/"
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

# ---- the safety rules themselves (a decoy wt.exe/wsl.exe is never reachable) ----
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

# ---- what is read from wsl.exe, which wsl.exe, no UAC ----
cp_fail0=$T_FAIL
cp_="$(runps capture.ps1 -Script "$winwork\\new.ps1")"
printf '%s\n' "$cp_" >"${SOA_HOUT_DUMP6:-/dev/null}"
t_case 'wsl.exe is one full path in the Windows folder'
assert_contains "$cp_" 'resolver-full-path=True'; assert_contains "$cp_" 'resolver-is-windows-folder=True'
t_case 'a wsl.exe planted in the current folder is never chosen or started'
assert_contains "$cp_" 'decoy-cwd-not-chosen=True'; assert_contains "$cp_" 'decoy-cwd-resolver-still-windows-folder=True'
assert_contains "$cp_" 'decoy-cwd-started=exe DIR\stubs\wsl.exe'
t_case 'test mode (-TestStubDir) makes the stand-in the only wsl.exe by itself; no marker, or a program outside the folder, is refused'
assert_contains "$cp_" 'test-mode-wsl-is-stand-in=True'
assert_contains "$cp_" 'no-marker-refused=TEST MODE refused:'
assert_contains "$cp_" 'outside-stubs-direct=True'; assert_contains "$cp_" 'outside-stubs-refused=True'; assert_contains "$cp_" 'outside-stubs-not-started=True'; assert_contains "$cp_" 'outside-stubs-native=True'
t_case 'a planted SOA_WSL_EXE or SOA_WT_EXE changes nothing in a run that is not in test mode'
assert_contains "$cp_" 'planted-env-ignored=True'; assert_contains "$cp_" 'test-mode-restored=True'
t_case 'with no wsl.exe in the Windows folder it says so'
assert_contains "$cp_" 'missing-wsl-says-so=wsl.exe was not found in the Windows folder.'
t_case 'in test mode the administrator step refuses and starts nothing'
assert_contains "$cp_" 'elevate-in-test-mode=STOP: Test mode: not asking for administrator rights.'
assert_contains "$cp_" 'elevate-started-nothing=True'
for t in utf16 utf8; do
    t_case "a warning on standard error ($t) never reaches the user name, user id, wsl.conf or brain name"
    assert_contains "$cp_" "capture-user-$t=[testuser]"; assert_contains "$cp_" "capture-uid-$t=[4242]"
    assert_contains "$cp_" "capture-conf-$t=[[user]|default=sam|]"; assert_contains "$cp_" "capture-brain-$t=[My Brain]"
done
t_case 'a "wsl: ..." warning line on standard output is dropped too'
assert_contains "$cp_" 'capture-user-warning-on-stdout=[testuser]'; assert_contains "$cp_" 'capture-uid-warning-on-stdout=[4242]'
t_case 'a failure message is taken from standard error'
assert_contains "$cp_" 'capture-note-from-stderr= (code 1: The distribution could not be started.)'
t_case 'a long wait says it is still working; a hung call is stopped at the limit'
assert_contains "$cp_" 'wait-code=0'; assert_contains "$cp_" 'wait-said-still-working=True'
assert_contains "$cp_" 'timeout-code=-2 quick=True says=It did not answer in time.'
t_case 'shortcut names keep accents and symbols, drop only forbidden characters, avoid reserved names'
assert_contains "$cp_" 'name[Zo\u00e9 Brain]=Zo\u00e9 Brain'
assert_contains "$cp_" 'name[CON]=Son of Anton'; assert_contains "$cp_" 'name[nul.txt]=Son of Anton'; assert_contains "$cp_" 'name[Com1]=Son of Anton'
assert_contains "$cp_" 'name[COM10]=COM10'; assert_contains "$cp_" 'name[a/b:c*d?e]=abcde'; assert_contains "$cp_" 'name[Name. ]=Name'
assert_contains "$cp_" 'name[]=Son of Anton'; assert_contains "$cp_" 'name[Aux]=Son of Anton'; assert_contains "$cp_" 'name[x120]=x80'
t_case 'the name the batch file reads stays plain ASCII'
assert_contains "$cp_" 'batch-name-accent=Zo Brain'; assert_contains "$cp_" 'batch-name-accent-only=Son of Anton'
assert_contains "$cp_" 'brain-shortcut-keeps-accent=True'

[ "$T_FAIL" -gt "$cp_fail0" ] && { echo '--- full output of the capture harness (a check above failed) ---'; printf '%s\n' "$cp_"; echo '--- end ---'; }

# ---- what a real Windows 11 VM showed ----
vm="$(runps vm.ps1 -Script "$winwork\\new.ps1")"
printf '%s\n' "$vm" >"${SOA_HOUT_DUMP7:-/dev/null}"
vm_fail0=$T_FAIL
t_case 'baseline: with WSL not installed the stand-in answers like the real one (exit 50 / 1, UTF-16 message on standard error), and setup says not ready'
assert_contains "$vm" 'base-notinst-status-code=50'; assert_contains "$vm" 'base-notinst-text-empty=True'; assert_contains "$vm" 'base-notinst-err-is-readable-utf16=True'
assert_contains "$vm" 'base-notinst-list-code=1'; assert_contains "$vm" 'base-notinst-ready=False'
t_case 'baseline: installed but not restarted, "wsl --status" exits 0 (so exit 0 is not proof), -l -v exits -1, a distro start says WSL_E_DISTRO_NOT_FOUND'
assert_contains "$vm" 'base-unable-status-code=0'; assert_contains "$vm" 'base-unable-says=True'; assert_contains "$vm" 'base-unable-list-v-code=-1'
assert_contains "$vm" 'base-unable-looks-ready=True'; assert_contains "$vm" 'base-unable-distro-code=-1 names-the-error=True'
t_case 'the stand-in fails a bare adduser/usermod like the real wsl.exe, and the installer makes the user by full path'
assert_contains "$vm" 'sbin-bare-adduser-fails=True'; assert_contains "$vm" 'sbin-bare-usermod-fails=True'; assert_contains "$vm" 'sbin-full-adduser-works=True'
assert_contains "$vm" 'sbin-new-user=zed'; assert_contains "$vm" 'sbin-adduser-by-full-path=True'; assert_contains "$vm" 'sbin-usermod-by-full-path=True'
t_case 'WSL answering "fine" right after the switch-on still means restart: marker saved, Ubuntu not tried, same boot says restart first'
assert_contains "$vm" 'restart-after-switch-on-after-switch-on=restart elevated=1'; assert_contains "$vm" 'restart-after-switch-on-status-now-says-ready=True'
assert_contains "$vm" 'restart-after-switch-on-restart-marker-saved=True'; assert_contains "$vm" 'restart-after-switch-on-feature-marker-saved=True'
assert_contains "$vm" 'restart-after-switch-on-rerun-same-boot=STOP: Windows still needs a restart to finish switching on WSL. Please restart, then run this again. elevated=1'
t_case 'after the restart setup carries on and does not ask for the switch-on again'
assert_contains "$vm" 'restart-after-switch-on-after-restart=continued elevated=1'; assert_contains "$vm" 'restart-after-switch-on-after-restart-marker-cleared=[]'
t_case 'Ubuntu failing in the boot of the switch-on is "restart" (marker saved); after a restart or with no marker it is the plain install message'
assert_contains "$vm" 'restart-after-switch-on-ubuntu-same-boot=restart marker-saved=True'
assert_contains "$vm" 'restart-after-switch-on-ubuntu-after-restart=STOP: Installing Ubuntu did not work (code -1)'
assert_contains "$vm" 'restart-after-switch-on-ubuntu-later-boot=STOP: Installing Ubuntu did not work (code -1)'
assert_contains "$vm" 'restart-after-switch-on-ubuntu-no-marker=STOP: Installing Ubuntu did not work (code -1)'
t_case 'a space in the temp folder is detected; one without is left alone'
assert_contains "$vm" 'safe-temp-space-detected=True plain=False'; assert_contains "$vm" 'safe-temp-no-space-left-alone=C:\Temp'
t_case 'the step gets a private folder with no space (real folder, not a link, access rules protected), TEMP and TMP restored, folder removed, also when the step fails'
assert_contains "$vm" 'safe-temp-private-folder-under-base=True'; assert_contains "$vm" 'safe-temp-private-folder-no-space=True'; assert_contains "$vm" 'safe-temp-tmp-too=True'
assert_contains "$vm" 'safe-temp-not-a-link=False acl-protected=True'; assert_contains "$vm" 'safe-temp-env-restored=True'; assert_contains "$vm" 'safe-temp-folder-removed=True'
assert_contains "$vm" 'safe-temp-failing-step=boom env-restored=True left=0'
t_case 'a pre-planted link where the private folder should be is refused and nothing is made through it'
assert_contains "$vm" 'safe-temp-planted-link-refused=True'; assert_contains "$vm" 'safe-temp-nothing-made-in-link-target=True'
t_case 'the time limit stops our own process object with a plain message; a quick step is fine'
assert_contains "$vm" 'safe-temp-limit-message=Windows is taking too long to switch WSL on (more than 1 minute), so setup stopped waiting. That step was stopped.'
assert_contains "$vm" 'safe-temp-our-process-stopped=True'; assert_contains "$vm" 'safe-temp-quick-step-fine=ok'; assert_contains "$vm" 'safe-temp-test-folders-removed=True'
t_case 'a read-only progress file gives a plain message naming the file, keeps the old state, leaves no temp file'
assert_contains "$vm" 'progress-file-message=STOP: Setup could not save its progress to'; assert_contains "$vm" 'progress-file-no-dotnet-text=True'; assert_contains "$vm" 'progress-file-names-the-file=True'
assert_contains "$vm" 'uptime-100-days-ms=True'; assert_contains "$vm" 'uptime-bad-input=-1 -1'; assert_contains "$vm" 'uptime-real-positive=True'
assert_contains "$vm" 'progress-file-state-unchanged=True'; assert_contains "$vm" 'progress-file-no-temp-left=True'
t_case 'the elevated switch-on makes its own temp folder (a fresh environment with a space in TEMP is not inherited): own random folder, no space, TEMP and TMP the same, folder there during the call and removed after, wsl.exe called by the full path with the right arguments, exit code passed on'
assert_contains "$vm" 'elevated-powershell-found-by-full-path=True'; assert_contains "$vm" 'elevated-arguments-encoded=True'; assert_contains "$vm" 'elevated-arguments-paste-no-path=True'
assert_contains "$vm" 'elevated-exit-code-passed-on=5'; assert_contains "$vm" 'elevated-wsl-called-with=True'; assert_contains "$vm" 'elevated-temp-is-its-own-folder=True'
assert_contains "$vm" 'elevated-temp-no-space=True'; assert_contains "$vm" 'elevated-temp-tmp-same=True'; assert_contains "$vm" 'elevated-temp-existed-during-call=True'
assert_contains "$vm" 'elevated-temp-removed-after=True'; assert_contains "$vm" 'elevated-zero-exit=0'
t_case 'a failed switch-on keeps what Windows said in an administrator-only folder (one log, protected folder); a good one keeps nothing; each failure has its own code and plain words'
assert_contains "$vm" 'elevated-failure-keeps-one-log=True'; assert_contains "$vm" 'elevated-failure-log-says-code=True'; assert_contains "$vm" 'elevated-log-folder-protected=True rules=2'
assert_contains "$vm" 'elevated-success-keeps-nothing=True'; assert_contains "$vm" 'elevated-wsl-code-in-90-range=99'
assert_contains "$vm" 'elevated-unusable-base-keeps-a-log=True'; assert_contains "$vm" 'elevated-missing-wsl-code=91'; assert_contains "$vm" 'elevated-log-cannot-be-kept-code=92'
assert_not_contains "$vm" 'elevated-unmarked-test-values=False'
assert_contains "$vm" 'failure-text-90=Windows would not let setup make a safe working folder'; assert_contains "$vm" 'failure-text-91=Setup could not start wsl.exe'
assert_contains "$vm" 'failure-text-92=Switching on WSL did not work, and setup could not keep the record'; assert_contains "$vm" 'failure-text-1=Switching on WSL did not work (wsl.exe exited with code 1). An administrator can read what Windows said in the newest switch-on file in '
t_case 'the elevated step that cannot make its folder safely gives code 90 and never calls wsl.exe; in test mode nothing can be elevated'
assert_contains "$vm" 'elevated-unusable-base-code=90'; assert_contains "$vm" 'elevated-unusable-base-wsl-not-called=True'
assert_contains "$vm" 'elevated-refused-in-test-mode=TEST MODE: refusing to elevate anything.'
t_case 'only Virtual Machine Platform decides readiness; the optional Windows Subsystem for Linux feature is not asked (a healthy modern install has it off)'
assert_not_contains "$CODE" "'Microsoft-Windows-Subsystem-Linux'"
assert_contains "$(sed -n '/^function Test-WslFeaturesOn/,/^}/p' "$PS1")" "'VirtualMachinePlatform'"
t_case 'WSL package present with Virtual Machine Platform off: not ready, the switch-on is offered, at most once in two boots, never a loop'
assert_contains "$vm" 'no-vmp-wsl-answers=True list=True'; assert_contains "$vm" 'no-vmp-ready=False'; assert_contains "$vm" 'no-vmp-both-on-ready=True'
assert_contains "$vm" 'wsl-feature-off-vmp-on-ready=True'; assert_contains "$vm" 'no-vmp-cannot-tell-ready=True'
assert_contains "$vm" 'no-vmp-run-1-same-boot=restart elevated=1'
assert_contains "$vm" 'no-vmp-run-2-same-boot=STOP: Windows still needs a restart to finish switching on WSL. Please restart, then run this again. elevated=1'
assert_contains "$vm" 'no-vmp-after-restart=continued elevated=1'; assert_contains "$vm" 'no-vmp-after-restart-again=continued elevated=1'
assert_contains "$vm" 'no-vmp-second-restart=STOP: Windows did not switch WSL on, even after a restart. T elevated=1 marker=[]'
assert_contains "$vm" 'no-vmp-then-asks-again=restart elevated=2'
t_case 'the switch-on waits up to 60 minutes and says it is still working; a switch-on still going is not started twice'
assert_contains "$vm" 'still-working-line-said=True'; assert_contains "$vm" 'still-working-limit-message=Windows is taking too long to switch WSL on (more than 1 minute)'
assert_contains "$vm" 'switch-on-limit-minutes=60'; assert_contains "$vm" 'switch-on-running-nothing-saved=False'; assert_contains "$vm" 'switch-on-running-same-process-alive=True'
assert_contains "$vm" 'switch-on-running-run-says=STOP: Windows is still switching WSL on: wait for it to finish, then run this again. elevated=0'
assert_contains "$vm" 'switch-on-running-other-start-time-not-ours=False record-dropped=True'; assert_contains "$vm" 'switch-on-running-other-boot=False record-dropped=True'
assert_contains "$vm" 'switch-on-start-time-unreadable-note-says=True'
assert_contains "$vm" 'switch-on-unreadable-start-same-name-recent=True'; assert_contains "$vm" 'switch-on-unreadable-start-other-name=False'
assert_contains "$vm" 'switch-on-note-without-start-time-readable-now-other-name=False'; assert_contains "$vm" 'switch-on-note-without-start-time-readable-now-same-name=True'
assert_contains "$vm" 'switch-on-unreadable-start-old-record=False dropped=True said=True'
assert_contains "$vm" 'switch-on-running-other-start-time-not-ours=False'; assert_contains "$vm" 'switch-on-running-after-exit=False'; assert_contains "$vm" 'switch-on-running-garbage-value=False'
t_case 'an empty download (an installer of 0 bytes, or error 1619) has its own code and plain words; any other failure keeps its code'
assert_contains "$vm" 'empty-msi-code=93'; assert_contains "$vm" 'empty-msi-log-says=True'; assert_contains "$vm" 'error-1619-code=93'; assert_contains "$vm" 'other-failure-keeps-its-code=1603'
assert_contains "$vm" 'error-1619-status-line-code=93'; assert_contains "$vm" 'error-1619-elsewhere-in-log-keeps-code=1'
t_case 'a restart-needed code (3010 and -2147023278) is a success: passed on, no failure branch, no stray log, seen as a restart'
assert_contains "$vm" 'reboot-required-code-passed-on=-2147023278'; assert_contains "$vm" 'reboot-required-keeps-no-log=True'; assert_contains "$vm" 'reboot-required-3010-keeps-no-log=True'
assert_contains "$vm" 'reboot-required-seen-as-restart=restart 3010=restart'
t_case 'the stop after a restart: with Virtual Machine Platform on it points at the firmware, with it off or unknown it asks to tick it'
assert_contains "$vm" 'stop-vmp-on-says-firmware=STOP: Windows says Virtual Machine Platform is on, but WSL still does not start. Virtualization may be switched off in the computer'"'"'s firmware (BIOS/UEFI) settings; see aka.ms/wsl for help.'
assert_contains "$vm" 'stop-vmp-off-says-tick=STOP: Windows did not switch WSL on, even after a restart. Two things to check. First, open "Turn Windows features on or off", tick "Virtual Machine Platform", and restart.'
assert_contains "$vm" 'stop-vmp-unknown-says-tick=STOP: Windows did not switch WSL on, even after a restart. Two things to check. First, open "Turn Windows features on or off", tick "Virtual Machine Platform", and restart.'
assert_contains "$vm" 'failure-text-93=Windows could not download WSL just now (the download came back empty). Check the internet connection, restart the computer, then run Setup again. What Windows said is kept in the newest switch-on file in '
t_case 'after a failed switch-on a re-run leaves no stale note or restart marker, asks again, and a good run then asks for the restart'
assert_contains "$vm" 'failed-switch-on-first-run=STOP: Windows could not download WSL just now (the elevated=1'; assert_contains "$vm" 'failed-switch-on-leaves-no-markers=True'
assert_contains "$vm" 'failed-switch-on-no-note-of-running=True'; assert_contains "$vm" 'failed-switch-on-second-run-asks-again=STOP: Windows could not download WSL just now (the elevated=2'
assert_contains "$vm" 'failed-switch-on-then-good-run=restart elevated=3'
t_case 'the Ubuntu step says a "Welcome to WSL" window may open and can be closed'
assert_contains "$(sed -n '/^function Invoke-UbuntuInstall/,/^}/p' "$PS1")" "A 'Welcome to WSL' window may open. You can close it; setup carries on here."
t_case 'the first start of Ubuntu: output captured; one failure that goes away shows nothing, says "still starting" once and ends with one [ok]; a lasting failure stops with wsl.exe text after 3 tries'
assert_contains "$vm" 'first-start-clean=continued starts=1 still-starting-lines=0 ok-lines=1'
assert_contains "$vm" 'first-start-fails-once=continued starts=2 still-starting-lines=1 ok-lines=1 error-text-shown=False'
assert_contains "$vm" 'first-start-fails-twice=continued starts=3 still-starting-lines=1 ok-lines=1'
assert_contains "$vm" 'first-start-always-fails=STOP: Ubuntu did not start (code 1: The distribution failed to start. Error code: 17, failure step: 3). If Windows needs a restart'
assert_contains "$vm" ' starts=3 still-starting-lines=1 ok-lines=0'
[ "$T_FAIL" -gt "$vm_fail0" ] && { echo '--- full output of the vm harness (a check above failed) ---'; printf '%s\n' "$vm"; echo '--- end ---'; }
be="$(runps batexit.ps1 -Bat "$winwork\\Setup-Windows.bat")"
t_case 'Setup-Windows.bat exits with the installer exit code (0, 1, 7), and says "Setup stopped" only for a non-zero one'
assert_contains "$be" 'bat-one-powershell-line=True'
assert_contains "$be" 'bat-exit-0=0 said-stopped=False'; assert_contains "$be" 'bat-exit-1=1 said-stopped=True'; assert_contains "$be" 'bat-exit-7=7 said-stopped=True'

# ---- text and paths to and from wsl.exe ----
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

# ---- states and restart ----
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
t_case 'state: WSL on, no Linux, wsl --status failing: one restart, then carries on, never asked again within two boots'
assert_contains "$st" 'B-run1=restart elevated=1'
assert_contains "$st" 'B-later-runs=continued,continued,continued,continued elevated=1'
assert_contains "$st" 'B-marker-after-first-run=True'
t_case 'state: it still honestly reports WSL as not ready'
assert_contains "$st" 'B-still-unready=True'
t_case 'state: two boots later and still not ready: says plainly Windows did not switch WSL on, clears the marker'
assert_contains "$st" 'B-two-boots-later=STOP: Windows did not switch WSL on, even after a restart.'
assert_contains "$st" 'Virtual Machine Platform'; assert_contains "$st" "own start-up settings (BIOS or UEFI)"
assert_contains "$st" 'B-marker-cleared-after-two-boots=[]'
t_case 'state: the run after that asks for the switch-on again (once per two boots), with a fresh marker'
assert_contains "$st" 'B-asks-again-run=restart elevated=2'; assert_contains "$st" 'B-marker-is-new-stamp=True'
t_case 'state: marker set but Windows has not restarted: says restart first'
assert_contains "$st" 'no-restart-since=STOP: Windows has not restarted since WSL was switched on. Please restart your PC, then run this again.'
t_case 'state: a boot time that cannot be read never stops and never asks again'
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
assert_contains "$st" 'F-failed=STOP: Switching on WSL did not work (wsl.exe exited with code 1)'; assert_contains "$st" 'F-failed-marker=[]'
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

# ---- where install.sh and windows\* come from ----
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
t_case 'no case reached the network, and the guard does trip if the real download function is used'
assert_contains "$fe" 'network-calls=0'; assert_contains "$fe" 'network-guard-trips=True'
t_case 'a cut-off local installer says to download the whole folder again'
assert_contains "$fe" 'cutoff-install-copy=STOP: The installer file next to this setup looks cut off. Download the whole Son of Anton folder again.'

# ---- launch.bat under awkward folder names ----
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
t_case 'launch.bat gives Windows Terminal -d "<folder>" (; written \;) and "<cmd.exe>" /c launch.bat by plain name, for every folder name'
for k in plain parens amp quote percent accent mixed semi semimix bang caret bangcaret; do assert_contains "$lnew" "launch-new-$k-wt-cmdline-form=True"; done
t_case 'the Desktop shortcut points straight at launch.bat (Windows quotes it itself): no cmd /c string and no arguments are built'
assert_contains "$CODE" '$lnk.TargetPath = Join-Path $StateDir '"'"'launch.bat'"'"
assert_not_contains "$CODE" '$lnk.Arguments'
t_case 'a wt.exe and wsl.exe planted in the launcher folder are never started; the stand-ins are'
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
