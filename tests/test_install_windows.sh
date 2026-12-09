#!/usr/bin/env bash
# Windows side: static checks on the files, plus (when powershell.exe is
# reachable, as on WSL) a -DryRun that proves the script parses and reports.
# Nothing here ever runs the setup for real.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"
# Found before the sandbox narrows PATH.
PSX="$(command -v powershell.exe || true)"
# Where this shell can see the Windows C: drive, and how to turn a Windows path
# into one this shell can open: WSL has /mnt/c and wslpath, Git Bash has /c and
# cygpath. WIN_CD stays empty when neither is there.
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
ELEV_BODY="$(sed -n '/^function Start-ElevatedWsl/,/^}/p' "$PS1")"
[ "${#ELEV_BODY}" -gt 300 ] && t_ok || t_bad "the elevated-step function was not found or is too short (${#ELEV_BODY} characters)"
assert_contains "$ELEV_BODY" "'elevated'"
assert_contains "$ELEV_BODY" 'Get-ElevatedSwitchOnArguments'
assert_contains "$(sed -n "/^function Get-ElevatedSwitchOnScript/,/^'@/p" "$PS1")" '--install --no-distribution'
assert_not_contains "$ELEV_BODY" 'Distro'
assert_contains "$(grep -B1 -- '-Verb RunAs' "$PS1")" "'elevated'"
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
t_case 'native programs run through Invoke-Native, which returns only an exit code'
[ "$(grep -c 'Invoke-Native ' "$PS1")" -ge 5 ] && t_ok || t_bad 'few uses'
t_case 'file operations that must work are terminating'
[ "$(grep -c 'ErrorAction Stop' "$PS1")" -ge 8 ] && t_ok || t_bad 'few Stop'
t_case 'the state file is written to a unique temp file and swapped in with File.Replace'
assert_contains "$(cat "$PS1")" '[IO.File]::Replace($Temp, $Target, [NullString]::Value)'
t_case 'the soa --setup-only flag is used when this version has it (install.sh decides)'
assert_contains "$(cat "$PS1")" '--setup-only'
t_case 'a downloaded installer is checked for its end marker before it is used'
assert_contains "$(cat "$PS1")" 'EndsWith'
t_case 'uses the public raw address'
assert_contains "$(cat "$PS1")" 'https://raw.githubusercontent.com/dazrave/son-of-anton/stable'

for f in "$LAUNCH" "$SETUP"; do
    t_case "$(basename "$f") has Windows (CRLF) line endings on every line"
    lines="$(wc -l <"$f")"
    crlf="$(grep -c $'\r$' "$f")"
    assert_eq "$crlf" "$lines"
done

t_case 'launch.bat runs wsl.exe with --exec and a login interactive bash'
assert_contains "$(tr -d '\r' <"$LAUNCH")" '-d Ubuntu --exec bash -lic "exec soa"'
t_case 'launch.bat opens a Windows Terminal tab titled with the brain name'
assert_contains "$(tr -d '\r' <"$LAUNCH")" 'new-tab --title "%BRAIN%"'
t_case 'launch.bat falls back to a plain console without Windows Terminal'
assert_contains "$(tr -d '\r' <"$LAUNCH")" 'if exist "%SOA_WT_EXE%"'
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
# These run real Windows PowerShell and keep their working files in the
# Windows temp folder, which is outside this test's own temporary folder (and
# File.Replace does not work on a Linux-side path). So they only run when asked
# for: SOA_TEST_WINDOWS=1. On a Linux CI machine there is no powershell.exe anyway.
if [ "${SOA_TEST_WINDOWS:-}" != 1 ]; then
    echo 'note: the real PowerShell checks are skipped (they write to the Windows temp folder); switch them on with SOA_TEST_WINDOWS=1'
else
    # Asked for, so every missing prerequisite is a failure with its reason.
    t_case 'Windows checks asked for: powershell.exe is on PATH'
    if [ -n "$PSX" ]; then t_ok; else t_bad 'powershell.exe was not found; run these on WSL, or leave SOA_TEST_WINDOWS unset'; fi
    t_case 'Windows checks asked for: the Windows drive can be reached (/mnt/c on WSL, /c in Git Bash)'
    if [ -n "$WIN_CD" ] && [ -d "$WIN_CD" ]; then t_ok; else t_bad 'no Windows drive found; run these on WSL or Git Bash on Windows, or leave SOA_TEST_WINDOWS unset'; fi
fi
if [ "${SOA_TEST_WINDOWS:-}" = 1 ] && [ -n "$PSX" ] && [ -n "$WIN_CD" ] && [ -d "$WIN_CD" ]; then
    base="$(cd "$WIN_CD" && "$PSX" -NoProfile -Command '$env:TEMP' 2>/dev/null | tr -d '\r')"
    wbase="$(win_unix "$base")"
    t_case 'Windows checks asked for: the Windows temp folder could be found'
    if [ -n "$base" ] && [ -d "$wbase" ]; then t_ok; else t_bad 'asking PowerShell for $env:TEMP gave no usable folder'; fi
    if [ -d "$wbase" ]; then
        work="$wbase/soa-dryrun-$$"
        mkdir -p "$work" && cp "$PS1" "$work/"
        winwork="$base\\soa-dryrun-$$"
        # wsl.exe is only ever the stand-in here. Everything that makes it so is set INSIDE
        # PowerShell (the -TestStubDir parameter, the guard, the log variable), never by
        # exporting variables from this shell: on WSL those do not reach powershell.exe.
        # So first: the stand-in must exist and must answer its own probe, or the whole
        # file stops here with one line, before anything else is started.
        for f in make-stubs guard probe dryrun; do cp "$SOA_ROOT/tests/fixtures/windows/$f.ps1" "$work/"; done
        (cd "$WIN_CD" && "$PSX" -NoProfile -ExecutionPolicy Bypass -File "$winwork\\make-stubs.ps1" -Dir "$winwork" >/dev/null 2>&1)
        probe="$(cd "$WIN_CD" && "$PSX" -NoProfile -ExecutionPolicy Bypass -File "$winwork\\probe.ps1" -Dir "$winwork" 2>&1 | tr -d '\r')"
        t_case 'safety: the stand-in wsl.exe exists, has its marker file and answers its own probe'
        if [ "$probe" = 'stand-in=ok' ]; then t_ok; else
            t_bad "no safe stand-in wsl.exe, so no Windows test was run ($probe)"
            (cd "$WIN_CD" && "$PSX" -NoProfile -Command "Remove-Item -LiteralPath '$winwork' -Recurse -Force -ErrorAction SilentlyContinue" >/dev/null 2>&1)
            t_finish; exit
        fi
        out="$(set -o pipefail; cd "$WIN_CD" && "$PSX" -NoProfile -ExecutionPolicy Bypass -File "$winwork\\dryrun.ps1" -Dir "$winwork" 2>&1 | tr -d '\r')"
        rc=$?
        # The script refuses to run as administrator (by design), and the hosted
        # Windows runner's user is one. Then the run stops at the identity check:
        # that refusal is what is proved, and the full dry run needs a normal user.
        elev="$("$PSX" -NoProfile -Command '([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)' 2>/dev/null | tr -d '\r')"
        if [ "$elev" = True ]; then
            echo 'note: this Windows shell is elevated, so the dry run stops at the administrator check; the full dry run needs a normal user'
            t_case 'dry run (elevated shell): nothing but the stand-in was started'
            assert_contains "$out" 'stub-foreign-starts=0'
            t_case 'dry run (elevated shell): the script refuses to run as administrator'
            assert_contains "$out" 'not as administrator'
            t_case 'dry run (elevated shell): it still reported the Windows build check first'
            assert_contains "$out" 'Windows build'
            t_case 'dry run (elevated shell): it stopped with a non-zero status'
            [ "$rc" -ne 0 ] && t_ok || t_bad 'exit status 0'
        else
            t_case 'dry run: the script parses and finishes'
            assert_contains "$out" 'That was a dry run. Nothing was changed.'
            t_case 'dry run: reports the Windows build check'
            assert_contains "$out" 'Windows build'
            t_case 'dry run: shows all six steps'
            assert_contains "$out" 'Step 6 of 6'
            t_case 'dry run: detection reports WSL and Ubuntu state'
            assert_contains "$out" 'Ubuntu'
            t_case 'dry run: the stand-in wsl.exe answered (read from its own call log), and nothing else was started'
            assert_not_contains "$out" 'stub-calls=0'; assert_contains "$out" 'stub-foreign-starts=0'
            t_case 'dry run: prints the shortcut it would make'
            assert_contains "$out" 'DRY RUN: create shortcut'
            t_case 'dry run: exit status is 0'
            assert_rc "$rc" 0
        fi
        t_case 'dry run: no state folder, shortcut folder or launcher files were created'
        [ ! -e "$work/state" ] && [ ! -e "$work/desk" ] && t_ok || t_bad "$(ls "$work")"
        # ---- the pure functions, loaded without running anything ----
        cat >"$work/harness.ps1" <<'PSH'
param([string]$Dir, [string]$LinuxDir)
. "$Dir\install-windows.ps1" -NoRun -StateDir "$Dir\st"
# this one starts powershell.exe on purpose (Invoke-Native test), so it cannot use -TestStubDir;
# wsl.exe is the stand-in, never the real one.
$script:WslProgram = "$Dir\stubs\wsl.exe"
$env:SOA_TEST_NO_ELEVATE = '1'   # no administrator prompt, ever (lifted below only where Start-Process is a stub)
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

# ---- second review round: status, output pollution, write path, state ----
$c = Invoke-Native 'powershell.exe' @('-NoProfile', '-Command', 'Write-Output hello; exit 3')
"native-code=" + $c + " type=" + $c.GetType().Name
function Invoke-Native { Write-Output 'noise line'; Write-Output 'more noise'; return 3 }
$r = Invoke-AsRoot @('false')
"asroot-fail-with-output=" + $r + " type=" + $r.GetType().Name
function Invoke-Native { Write-Output 'noise'; return 0 }
$r = Invoke-AsRoot @('true')
"asroot-ok-with-output=" + $r + " type=" + $r.GetType().Name

# interrupted account creation: the account exists but has no password yet
$script:calls = @(); $script:pw = 0
function Read-LinuxUserName { 'sam' }
function Test-LinuxAccount([string]$Name) { $true }
function Test-LinuxPassword([string]$Name) { $script:pw++; return ($script:pw -gt 1) }
function Test-LinuxSudo([string]$Name) { $true }
function Get-LinuxUser { 'sam' }
function Get-LinuxUserId { 1000 }
function Invoke-AsRoot([string[]]$CommandArgs) { $script:calls += ($CommandArgs -join ' '); return $true }
function Write-WslConf([string]$User) { $script:calls += 'wslconf'; return $true }
function Invoke-Native([string]$Program, [string[]]$ProgramArgs) { $script:calls += 'terminate'; return 0 }
$u = New-LinuxUser
"resume-user=" + $u
"resume-calls=" + ($script:calls -join '|')
function Test-LinuxSudo([string]$Name) { $false }
try { $null = New-LinuxUser; "not-ready=accepted" } catch { "not-ready=" + $_.Exception.Message }

# wsl.conf: missing is not the same as unreadable
function Invoke-WslCapture([string[]]$WslArgs) {
    $j = $WslArgs -join ' '
    if ($j -match ' test ') { return [pscustomobject]@{ Code = $script:testCode; Text = '' } }
    return [pscustomobject]@{ Code = $script:catCode; Text = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("note=caf" + [char]0xE9)) }
}
$script:testCode = 1; $script:catCode = 0
"conf-read-missing=[" + (Read-WslConf) + "]"
$script:testCode = 0; $script:catCode = 5
try { $null = Read-WslConf; "conf-read-unreadable=accepted" } catch { "conf-read-unreadable=" + $_.Exception.Message }
$script:testCode = 4; $script:catCode = 0
try { $null = Read-WslConf; "conf-read-test-failed=accepted" } catch { "conf-read-test-failed=" + $_.Exception.Message }
$script:testCode = 0; $script:catCode = 0
$t = Read-WslConf
"conf-read-utf8-length=" + $t.Length + " last=" + [int][char]$t[$t.Length - 1]
$text = "[user]`nnote=caf" + [char]0xE9 + "`ndefault=sam`n"
$enc = New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText("$Dir\wslconf.sh", (Get-WslConfWriteScript $text 'sam' $LinuxDir) + "`n", $enc)
[IO.File]::WriteAllText("$Dir\wslconf-bad.sh", (Get-WslConfWriteScript $text 'zed' $LinuxDir) + "`n", $enc)

# state: one setup at a time; a failed replacement keeps the old state
Enter-SetupLock
try { Enter-SetupLock; "lock-second=allowed" } catch { "lock-second=" + $_.Exception.Message }
Exit-SetupLock
Enter-SetupLock; Exit-SetupLock; "lock-again=ok"
Save-Value 'keep' 'one'
$before = (Get-Content -LiteralPath $StateFile) -join ','
$held = [IO.File]::Open($StateFile, 'Open', 'Read', 'Read')
try { Save-Value 'other' 'two'; "replace-failure=not-failed" } catch { "replace-failure=failed" }
$held.Dispose()
"state-after-failure-same=" + ((((Get-Content -LiteralPath $StateFile) -join ',') -eq $before))
"temp-files-left=" + @(Get-ChildItem -LiteralPath $StateDir -Filter '*.tmp').Count

# pending restart is checked before any stage is skipped; a cancelled prompt is not a restart
function Get-BootStamp { 'cim:2026-01-01T10:00:00.0000000Z' }
Save-Value 'restart-after' 'cim:2026-01-01T10:00:00.0000000Z'
try { Assert-NoPendingRestart; "pending-same-boot=passed" } catch { "pending-same-boot=" + $_.Exception.Message }
function Get-BootStamp { 'cim:2026-01-02T08:00:00.0000000Z' }
Assert-NoPendingRestart
"pending-after-boot-marker=[" + (Get-Saved)['restart-after'] + "]"
"resolve-null=" + (Resolve-FeatureExit $null)
# Start-Process is replaced by a function here, so nothing can really ask for rights;
# the refuse-to-ask marker is lifted only for these two cases.
$savedNoElevate = $env:SOA_TEST_NO_ELEVATE; Remove-Item Env:SOA_TEST_NO_ELEVATE -ErrorAction SilentlyContinue
function Start-Process { throw 'user said no' }
try { $null = Start-ElevatedWsl; "elevate-cancel=accepted" } catch { "elevate-cancel=" + $_.Exception.Message }
function Start-Process { return $null }
try { $null = Start-ElevatedWsl; "elevate-null=accepted" } catch { "elevate-null=" + $_.Exception.Message }
$env:SOA_TEST_NO_ELEVATE = $savedNoElevate

# a launcher that merely answers --version, with updates paused, is repaired
$script:checks = 0; $script:ran = @()
function Invoke-WslCapture([string[]]$WslArgs) {
    $j = $WslArgs -join ' '
    if ($j -match 'install.sh --check') { $script:checks++; if ($script:checks -ge 2) { return [pscustomobject]@{ Code = 0; Text = 'healthy' } }; return [pscustomobject]@{ Code = 1; Text = 'Updates are paused.' } }
    if ($j -match '--version') { return [pscustomobject]@{ Code = 0; Text = 'son of anton abc1234' } }
    if ($j -match 'wslpath') { return [pscustomobject]@{ Code = 0; Text = '/mnt/c/x/install.sh' } }
    return [pscustomobject]@{ Code = 1; Text = '' }
}
function Get-InstallScript { 'C:\x\install.sh' }
function Invoke-Native([string]$Program, [string[]]$ProgramArgs) { $script:ran += ($ProgramArgs -join ' '); return 0 }
"proof-version-only=" + (Test-LauncherInstalled)
$script:checks = 0
Invoke-InstallInside | Out-Null
"orchestration-ran-installer=" + ((($script:ran -join '|') -match '--setup-only') -and (($script:ran -join '|') -match 'soa C:\\x\\install.sh'))
$script:checks = 5; $script:ran = @()
Invoke-InstallInside | Out-Null
"orchestration-healthy-skips=" + ($script:ran.Count -eq 0)
PSH
        ldir="$(mktemp -d)"
        hout="$(cd "$WIN_CD" && "$PSX" -NoProfile -ExecutionPolicy Bypass -File "$winwork\\harness.ps1" -Dir "$winwork" -LinuxDir "$ldir" 2>&1 | tr -d '\r')"
        printf '%s\n' "$hout" >"${SOA_HOUT_DUMP:-/dev/null}"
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

        t_case 'Invoke-Native returns one number (the exit code) even though the program prints'
        assert_contains "$hout" 'native-code=3 type=Int32'
        t_case 'a failing command that prints output counts as FAILED (one Boolean False)'
        assert_contains "$hout" 'asroot-fail-with-output=False type=Boolean'
        t_case 'a succeeding command that prints output counts as success (one Boolean True)'
        assert_contains "$hout" 'asroot-ok-with-output=True type=Boolean'
        t_case 'interrupted account creation: carries on with the existing account, no second adduser'
        assert_contains "$hout" 'resume-calls=passwd sam|/usr/sbin/usermod -aG sudo sam|wslconf|terminate'
        t_case 'interrupted account creation: returns the name'
        assert_contains "$hout" 'resume-user=sam'
        t_case 'a user that is not fully ready is not accepted'
        assert_contains "$hout" 'not-ready=STOP: The user '"'"'sam'"'"' is not ready'
        t_case 'wsl.conf: a missing file reads as empty'
        assert_contains "$hout" 'conf-read-missing=[]'
        t_case 'wsl.conf: an unreadable file stops (it is not treated as missing)'
        assert_contains "$hout" 'conf-read-unreadable=STOP: Could not read /etc/wsl.conf'
        t_case 'wsl.conf: a failed existence check stops too'
        assert_contains "$hout" 'conf-read-test-failed=STOP: Could not look at /etc/wsl.conf'
        t_case 'wsl.conf: non-ASCII text survives reading (UTF-8)'
        assert_contains "$hout" 'conf-read-utf8-length=9 last=233'
        # the write path itself, run by a real shell on a throwaway folder
        wd="$ldir"; printf '[boot]\nsystemd=true\n' >"$wd/wsl.conf"
        sh "$work/wslconf.sh" >/dev/null 2>&1; wrc=$?
        t_case 'wsl.conf write path: the script succeeds'
        assert_rc "$wrc" 0
        t_case 'wsl.conf write path: the new file has the default user and keeps non-ASCII bytes'
        assert_eq "$(od -An -c "$wd/wsl.conf" | tr -d ' \n')" "$(printf '[user]\nnote=caf\303\251\ndefault=sam\n' | od -An -c | tr -d ' \n')"
        t_case 'wsl.conf write path: the old file is kept as a backup'
        assert_eq "$(cat "$wd"/wsl.conf.soa-backup-* | tr '\n' '|')" '[boot]|systemd=true|'
        t_case 'wsl.conf write path: no half-written sibling file is left'
        [ ! -e "$wd/wsl.conf.soa-new" ] && t_ok || t_bad 'temp left'
        printf 'precious=1\n' >"$wd/wsl.conf"; rm -f "$wd"/wsl.conf.soa-backup-*
        sh "$work/wslconf-bad.sh" >/dev/null 2>&1; wrc=$?
        t_case 'wsl.conf write path: a file that fails its check is never moved into place'
        [ "$wrc" -ne 0 ] && assert_eq "$(cat "$wd/wsl.conf")" 'precious=1'
        t_case 'state: a second setup at the same time is refused'
        assert_contains "$hout" 'lock-second=STOP: Another Son of Anton setup window is already running'
        t_case 'state: the lock can be taken again after release'
        assert_contains "$hout" 'lock-again=ok'
        t_case 'state: a failed replacement is reported'
        assert_contains "$hout" 'replace-failure=failed'
        t_case 'state: a failed replacement keeps the previous state'
        assert_contains "$hout" 'state-after-failure-same=True'
        t_case 'state: a failed replacement leaves no temp file'
        assert_contains "$hout" 'temp-files-left=0'
        t_case 'pending restart on the same boot stops, whatever was saved as done'
        assert_contains "$hout" 'pending-same-boot=STOP: Windows still needs a restart'
        t_case 'after a reboot the pending marker is cleared'
        assert_contains "$hout" 'pending-after-boot-marker=[]'
        t_case 'a missing exit code is a failure, not a restart'
        assert_contains "$hout" 'resolve-null=fail'
        t_case 'cancelling the permission prompt is reported as cancelled'
        assert_contains "$hout" 'elevate-cancel=STOP: The permission prompt was cancelled'
        t_case 'a null result from the elevation is also reported as cancelled'
        assert_contains "$hout" 'elevate-null=STOP: The permission prompt was cancelled'
        t_case 'a launcher that only answers --version is not accepted as installed'
        assert_contains "$hout" 'proof-version-only=False'
        t_case 'rerun with paused updates runs the Linux installer (repair)'
        assert_contains "$hout" 'orchestration-ran-installer=True'
        t_case 'rerun with a healthy install does not run it again'
        assert_contains "$hout" 'orchestration-healthy-skips=True'
        t_case 'the pending-restart check runs before any stage can be skipped'
        body="$(sed -n '/^function Invoke-Setup/,/^}/p' "$PS1")"
        a="${body%%Assert-NoPendingRestart*}"; b="${body%%Test-CanSkip*}"
        [ "${#a}" -lt "${#b}" ] && t_ok || t_bad 'wrong order'
        t_case 'the setup lock is taken for real runs'
        assert_contains "$body" 'Enter-SetupLock'
        # ---- reset order, state read failure, dry-run probe ----
        cat >"$work/harness2.ps1" <<'PSH'
param([string]$Dir)
# the stand-in folder is one the test made inside its own work folder (never tests/stubs)
$standIns = Join-Path $Dir 'stubs'
. "$Dir\install-windows.ps1" -NoRun -Reset -StateDir "$Dir\st2" -TestStubDir $standIns
$Stages = @()
function Seed { Remove-Item -LiteralPath $StateDir -Recurse -Force -ErrorAction SilentlyContinue; Save-Value 'done' 'checks,ubuntu'; Save-Value 'note' 'keep'; Save-Value 'restart-after' 'cim:2026-01-01T10:00:00.0000000Z' }
function Dump { ((Get-Content -LiteralPath $StateFile) -join ',') }

# a second window is already running: the reset is refused, the state is intact
Seed
function Get-BootStamp { 'cim:2026-01-02T08:00:00.0000000Z' }
Enter-SetupLock
$before = Dump
try { Invoke-Setup; "reset-concurrent=ran" } catch { "reset-concurrent=" + $_.Exception.Message }
Exit-SetupLock
"reset-concurrent-state-same=" + ((Dump) -eq $before)

# a restart is still pending: the reset says restart first, the state is intact
Seed
function Get-BootStamp { 'cim:2026-01-01T10:00:00.0000000Z' }
$before = Dump
try { Invoke-Setup; "reset-pending=ran" } catch { "reset-pending=" + $_.Exception.Message }
Exit-SetupLock
"reset-pending-state-same=" + ((Dump) -eq $before)

# no restart pending: only the stage list is forgotten
Seed
function Get-BootStamp { 'cim:2026-01-02T08:00:00.0000000Z' }
Invoke-Setup | Out-Null
Exit-SetupLock
$s = Get-Saved
"reset-ok-done=[" + $s['done'] + "] note=" + $s['note']
"reset-ok-file-kept=" + (Test-Path -LiteralPath $StateFile)

# a state file that cannot be read stops everything and is never overwritten
Seed
$before = Dump
$held = [IO.File]::Open($StateFile, 'Open', 'ReadWrite', 'None')
try { $null = Get-Saved; "read-fail-get=accepted" } catch { "read-fail-get=" + $_.Exception.Message }
try { Save-Value 'other' 'two'; "read-fail-save=accepted" } catch { "read-fail-save=" + $_.Exception.Message }
try { Invoke-Setup; "read-fail-setup=ran" } catch { "read-fail-setup=" + $_.Exception.Message }
$held.Dispose()
Exit-SetupLock
"read-fail-state-same=" + ((Dump) -eq $before)
"read-fail-temp-left=" + @(Get-ChildItem -LiteralPath $StateDir -Filter '*.tmp').Count
Remove-Item -LiteralPath $StateDir -Recurse -Force -ErrorAction SilentlyContinue
"state-missing-is-empty=" + ((Get-Saved).Count -eq 0)
PSH
        cat >"$work/harness3.ps1" <<'PSH'
param([string]$Dir)
# the stand-in folder is one the test made inside its own work folder (never tests/stubs)
$standIns = Join-Path $Dir 'stubs'
. "$Dir\install-windows.ps1" -NoRun -DryRun -StateDir "$Dir\st3" -TestStubDir $standIns
$script:seen = ''
function Invoke-WslCapture([string[]]$WslArgs) { $script:seen = ($WslArgs -join ' '); return [pscustomobject]@{ Code = 0; Text = '' } }
$null = Test-LauncherInstalled
"dry-probe=" + $script:seen
PSH
        cat >"$work/harness4.ps1" <<'PSH'
param([string]$Dir)
# the stand-in folder is one the test made inside its own work folder (never tests/stubs)
$standIns = Join-Path $Dir 'stubs'
. "$Dir\install-windows.ps1" -NoRun -StateDir "$Dir\st4" -TestStubDir $standIns
$script:seen = ''
function Invoke-WslCapture([string[]]$WslArgs) { $script:seen = ($WslArgs -join ' '); return [pscustomobject]@{ Code = 0; Text = '' } }
$null = Test-LauncherInstalled
"real-probe=" + $script:seen
PSH
        h2="$(cd "$WIN_CD" && "$PSX" -NoProfile -ExecutionPolicy Bypass -File "$winwork\\harness2.ps1" -Dir "$winwork" 2>&1 | tr -d '\r')"
        h3="$(cd "$WIN_CD" && "$PSX" -NoProfile -ExecutionPolicy Bypass -File "$winwork\\harness3.ps1" -Dir "$winwork" 2>&1 | tr -d '\r')"
        h4="$(cd "$WIN_CD" && "$PSX" -NoProfile -ExecutionPolicy Bypass -File "$winwork\\harness4.ps1" -Dir "$winwork" 2>&1 | tr -d '\r')"
        printf '%s\n%s\n%s\n' "$h2" "$h3" "$h4" >"${SOA_HOUT_DUMP2:-/dev/null}"
        t_case 'reset: a concurrent reset is refused'
        assert_contains "$h2" 'reset-concurrent=STOP: Another Son of Anton setup window is already running'
        t_case 'reset: a refused concurrent reset leaves the state intact'
        assert_contains "$h2" 'reset-concurrent-state-same=True'
        t_case 'reset: before the restart it still says restart first'
        assert_contains "$h2" 'reset-pending=STOP: Windows still needs a restart'
        t_case 'reset: before the restart the state is left intact'
        assert_contains "$h2" 'reset-pending-state-same=True'
        t_case 'reset: with the lock held and no restart pending, only the done list is forgotten'
        assert_contains "$h2" 'reset-ok-done=[] note=keep'
        t_case 'reset: the state file is kept, not deleted'
        assert_contains "$h2" 'reset-ok-file-kept=True'
        t_case 'state read failure: Get-Saved stops instead of returning empty'
        assert_contains "$h2" 'read-fail-get=STOP: Could not read your saved progress'
        t_case 'state read failure: Save-Value stops instead of writing over it'
        assert_contains "$h2" 'read-fail-save=STOP: Could not read your saved progress'
        t_case 'state read failure: a whole setup run stops'
        assert_contains "$h2" 'read-fail-setup=STOP: Could not read your saved progress'
        t_case 'state read failure: the file is kept exactly as it was'
        assert_contains "$h2" 'read-fail-state-same=True'
        t_case 'state read failure: no temp file is left'
        assert_contains "$h2" 'read-fail-temp-left=0'
        t_case 'a state file that is simply missing still reads as empty'
        assert_contains "$h2" 'state-missing-is-empty=True'
        t_case 'dry run: the launcher probe is the read-only one'
        assert_contains "$h3" 'install.sh --check --dry-run'
        t_case 'real run: the launcher probe is the normal health check'
        assert_contains "$h4" 'install.sh --check'
        assert_not_contains "$h4" '--dry-run'
        t_case 'the reset happens after the lock and the restart check'
        body="$(sed -n '/^function Invoke-Setup/,/^}/p' "$PS1")"
        a="${body%%Enter-SetupLock*}"; b="${body%%Assert-NoPendingRestart*}"; c="${body%%\$Reset)*}"
        [ "${#a}" -lt "${#b}" ] && [ "${#b}" -lt "${#c}" ] && t_ok || t_bad 'wrong order'
        rm -rf "$work" "$ldir"
    fi
fi

t_finish
