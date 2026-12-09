# Windows 11 checks that need a clean machine

These cannot be proved on a developer PC or on the hosted CI runner. Do them on a fresh
Windows 11 VM with a snapshot to go back to. Each step says what to do and what must be seen.
Write down the result of each, and the exit codes where asked.

**Running the real thing.** The installer refuses to run as administrator, and an SSH session for an
administrator is always elevated, so do not edit the script to get past that: use a standard
(non-administrator) user and a desktop session, or a scheduled task started from a desktop logon of
that user. Checks marked **needs a person at the screen** cannot be done over SSH: a Terminal window,
the shortcut double-click, the ZIP opened in Explorer, Ctrl+C during a download, the system proxy, and
virtualization switched off.

## Step 0: catch slips before the real checks (about two minutes)

Do these first, in this order, in the project folder. All of them use stand-in programs only (never the real
`wsl.exe`, Windows Terminal or a permission prompt) and are safe to run on the VM. Stop and send the output to
the maintainers if any step does not end as described.

1. Does every PowerShell file parse? (also the fixed text the elevated step runs; needs nothing installed)
   `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\fixtures\windows\parse-all.ps1`
   All passed: one `parse-ok=FILE` line per file (including `parse-ok=elevated-script`), the last line
   `parse-all: checked N, failed 0`, and `echo %errorlevel%` says 0. A failure prints `FILE:LINE: message`.
2. The test scripts are bash scripts, so they need Git Bash. A fresh VM does not have it, and the VM must not
   download it. The cheaper way (nothing to port) is an offline install: copy the Git for Windows 64-bit
   installer (`Git-<version>-64-bit.exe`, fetched beforehand on another machine) into the VM, then in an
   administrator Command Prompt:
   `Git-<version>-64-bit.exe /VERYSILENT /NORESTART /NOCANCEL /SP- /COMPONENTS="icons,ext\reg\shellhere,assoc,assoc_sh"`
   Bash ends up at `C:\Program Files\Git\bin\bash.exe`. (A PowerShell-only way would mean rewriting every
   assertion, so it is not offered.) Then run the scripts from the project folder, for example
   `"C:\Program Files\Git\bin\bash.exe" -lc "cd /c/path/to/project && bash tests/test_install_windows_wsl.sh"`.
   All passed: the last line is `test_install_windows_wsl.sh: N passed, 0 failed`, with a note that the
   PowerShell checks were skipped.
3. The same with the PowerShell checks switched on (do NOT set `SOA_TEST_REAL_WSL`):
   `"C:\Program Files\Git\bin\bash.exe" -lc "cd /c/path/to/project && SOA_TEST_WINDOWS=1 bash tests/test_install_windows_wsl.sh"`
   All passed: a line `windows checks: ran N, passed P, failed 0, skipped S` and the last line
   `... passed, 0 failed`. A "skipped" count is fine; a failed check prints the whole output of its harness.
4. The older checks: the same command with `tests/test_install_windows.sh`. All passed: the last line says
   `0 failed`.
5. If Git cannot be put on the VM, run the harness scripts by hand in the order the test script runs them
   (`make-stubs.ps1`, `probe.ps1`, then the others) and compare each `key=value` line with the matching
   `assert_contains` text in `tests/test_install_windows_wsl.sh`.

## The minimum list that proves the three original problems fixed

Run on a clean Windows 11 VM with WSL off, in this order. **P** means a person must be at the screen.

1. **Space in an ADMINISTRATOR's profile (P).** An administrator account whose name has a space, signed in at
   the desktop. Run Setup-Windows.bat, click Yes at the real permission prompt. Must see: WSL switches on with
   no hang, then the restart message. While it runs: `dir C:\Windows\Temp\soa-*` shows one folder, `icacls` on
   it shows only SYSTEM and Administrators with nothing inherited, and `wsl-install-logs.txt` is inside it.
   Afterwards the folder is gone, and `C:\ProgramData\SonOfAnton-logs` does not exist (a good run keeps
   nothing). (Check 16.)
2. **A standard user with a space, approved by a different administrator (P).** Must also see no hang. (Check 16.)
3. **The restart request (P for the restart itself).** Straight after step 1, run setup again WITHOUT
   restarting: it must say Windows has not restarted and stop, and must not try Ubuntu. Do a shutdown and
   power-on (Fast Startup on), run again, and write down what it says. Do a real Restart, run again: it must
   go on to Ubuntu. (Checks 3 and 17.)
4. **Linux user creation.** After step 3 the Ubuntu step must make the Linux user with no `execvpe(adduser)`
   error. `wsl -d Ubuntu --exec id -un` prints that user and `id` shows the `sudo` group. Run setup once more:
   it says the user exists and makes no second one. (Check 18.)
5. **The WSL package present, Virtual Machine Platform off (P to change the feature or firmware).** Check 22,
   once: no "already on", no loop. Write down whether the feature query works without administrator rights and
   how long it takes.
6. **Record for the maintainers:** did the elevated window close by itself as soon as WSL said it was done? If a
   switch-on failed, what is in `C:\ProgramData\SonOfAnton-logs\switch-on-*.log` (read it as an administrator),
   and what exit code and words did setup print? Did Windows Defender (default settings) say anything about the
   elevated `powershell -EncodedCommand`?

## The full list

1. **Accented profile, both routes.**
   Make a local user called `José Café` (profile `C:\Users\José Café`). Sign in as that user.
   Run the README one-line install from PowerShell. Then, on a second snapshot, unzip the
   project into `C:\Users\José Café\Downloads\a&b (1)` and double-click `Setup-Windows.bat`.
   Must see: setup reaches "All done" both times, never "No such file or directory", and a
   shortcut on the Desktop that opens Son of Anton.

2. **A warning from wsl.exe.**
   Turn on a manual system proxy (Settings, Network, Proxy, `127.0.0.1:8080`) with WSL in its
   default NAT mode. In PowerShell run `wsl -d Ubuntu --exec id -un 1> out.txt 2> err.txt`.
   Note which file the "localhost proxy" warning lands in. Then run setup on a fresh Ubuntu.
   Must see: the user step makes a normal user, the shortcut has the brain's own name, and no
   Linux warning text appears in either.

3. **Arguments reach Linux unchanged.**
   Open PowerShell in the unzipped project folder. Run
   `Set-ExecutionPolicy -Scope Process Bypass` first (a clean Windows blocks scripts, and this
   only changes this one window). Then `. .\install-windows.ps1 -NoRun`, then
   `(Invoke-WslCapture @('-d','Ubuntu','--exec','bash','-c','printf "%s|" "$@"','x','a b','q"r','C:\x\','é&%^!')).Text`.
   Must see: `a b|q"r|C:\x\|é&%^!|`.

4. **The WSL states, fresh VM with WSL off.**
   Run setup (Yes to the permission prompt, it asks for a restart). Run it again WITHOUT
   restarting: it must stop with "needs a restart". Restart, run again: it carries on. Then,
   with WSL on and no Linux installed, run `wsl --status; $LASTEXITCODE` and
   `wsl -l -q; $LASTEXITCODE` and write the exit codes down (the script treats either being 0 as
   "WSL answers").

5. **WSL does not switch on.**
   Block the switch-on (for example run on a VM where the "Virtual Machine Platform" feature
   is blocked by policy, or answer the prompt with Yes while the Store is blocked). Run setup,
   restart, run it, restart, run it. Must see: after the second restart a plain message
   "Windows did not switch WSL on, even after a restart" with two things to try (Windows
   features, and virtualization in the computer's own start-up settings), and no endless
   restart requests (at most one switch-on per two boots).

6. **Virtualization off.**
   Turn off nested virtualization in the VM settings and run through. Must see: one restart
   request, then a clear failure at the Ubuntu step each run with a restart hint, and no loop.
   Write down whether the "Windows did not switch WSL on, even after a restart" message
   appears after the second restart, and whether its second point (virtualization in the
   computer's own start-up settings, BIOS or UEFI) is the one that fixes it. It must not send
   the person only to "Windows features".

7. **Damaged progress file.**
   Part way through, delete `%LOCALAPPDATA%\SonOfAnton\setup-state.txt`; then make it read-only;
   then put garbage lines in it. Run setup each time and write down the message. Nothing may be
   deleted or overwritten silently.

8. **Awkward folder names with the real Windows Terminal.**
   For each profile or state folder name `semi;colon`, `x (a) & (b)`, `50%off`, `a%USERNAME%b`,
   `bang!`, `care^t`: run setup, then double-click the Desktop shortcut with the real Windows
   Terminal installed (Store version). Must see: a Terminal tab opens in the right folder and
   Son of Anton starts. Repeat with the registry value
   `HKCU\Software\Microsoft\Command Processor\DelayedExpansion` set to 1. Also check the
   shortcut still works when `launch.bat` now starts Terminal by its full path
   (`%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe`). On a PC where Terminal is installed another
   way (scoop, winget portable) a plain console must open instead.

9. **A planted wsl.exe.**
   Copy any harmless program (for example `whoami.exe`) to a file named `wsl.exe` in the folder
   `Setup-Windows.bat` runs from, and also in the folder of the Desktop shortcut's `launch.bat`.
   Run setup and the shortcut. Must see: the planted file never runs (the one in the Windows
   folder does).

10. **Run from inside the ZIP.**
    Open the ZIP in Explorer (without extracting) and double-click `Setup-Windows.bat` there.
    Write down which folder it runs from and what happens (Windows normally copies the files to
    a Temp folder). It must either work or stop with a plain message, never use a half-copied
    installer.

11. **Interrupted download.**
    Start the one-line route, block `raw.githubusercontent.com` (or unplug the network) and press
    Ctrl+C during a download. Must see: no `download-*` folder is left in
    `%LOCALAPPDATA%\SonOfAnton`, and the next run uses a new one.

12. **Odd shortcut names.**
    In the brain settings give the brain the names `Zoë`, `CON`, and a name with emoji. Run
    setup. Must see: the Desktop shortcut is `Zoë`, `Son of Anton`, and the name with its letters
    (or `Son of Anton` if nothing is left) and every one opens Son of Anton.

13. **32-bit PowerShell.**
    Run setup from `C:\Windows\SysWOW64\WindowsPowerShell\v1.0\powershell.exe` on 64-bit Windows.
    Must see: it still finds and uses `wsl.exe` (it takes the `Sysnative` folder) and gets as far
    as it does from 64-bit PowerShell. In that window `. .\install-windows.ps1 -NoRun` then
    `Get-WslPath` must print a path under `...\Sysnative\wsl.exe`.

14. **The Store Terminal alias, as `launch.bat` and setup both see it.**
    With the Store Windows Terminal installed, run in `cmd.exe`:
    `if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe" (echo yes) else (echo no)` and in
    PowerShell `Test-Path "$env:LOCALAPPDATA\Microsoft\WindowsApps\wt.exe"`. Both must say yes
    (if they disagree, setup and the shortcut will disagree). Then turn the alias off under
    Settings, Apps, Advanced app settings, App execution aliases, and run both again: both must
    say no, setup must offer to install Terminal, and the shortcut must open a plain console. A
    portable or scoop copy of Windows Terminal must count as "not installed" in both places.

15. **A redirected or network profile.**
    Sign in with `LOCALAPPDATA` redirected to another drive, then to a UNC share
    (`\\server\share\AppData\Local`), and run setup and the shortcut. Write down what the
    person sees at each step (a plain message is fine; a crash or a half-made state is not).

16. **A space in the Windows user name (needs a person at the screen for the permission prompt).**
    Elevation gives the elevated step a fresh environment, so the check is about the account that
    answers the permission prompt. Use an ADMINISTRATOR account whose name has a space (for example
    `John Smith`, profile `C:\Users\John Smith`), signed in at the desktop (not over SSH), WSL
    off. Run Setup-Windows.bat and answer Yes to the real consent prompt. Must see: WSL switches
    on in a few minutes, no hang, then the restart message. While it runs, in a second window run
    `dir C:\Windows\Temp\soa-*` and `icacls` on that folder (only SYSTEM and Administrators, nothing
    inherited), and look for `wsl-install-logs.txt` inside it: the installer log must be written
    there (proof the elevated step used the private folder; this is NOT proved by the stand-in
    tests). Afterwards the folder must be gone. Variant: a standard user with a space in the name
    approving with a different administrator, whose name has no space, and again with one whose
    name has a space: no hang in either case. Variant: pre-create `C:\Windows\Temp\soa-x` and
    confirm setup still works (it uses a new random name). The Ubuntu install step for a user
    folder with a space says "Using a private temporary folder for this step" and uses a folder
    under `C:\ProgramData\SonOfAnton\tmp\`; also try with `C:\ProgramData\SonOfAnton` made
    beforehand as a junction: setup must refuse with a plain message.

17. **The restart after switching WSL on.**
    On a clean VM, run setup, answer Yes, wait. Must see: setup asks for a restart straight away
    (even though `wsl --status` now exits 0), does not try Ubuntu, and a re-run before restarting
    says "Windows still needs a restart". After the restart it carries on and installs Ubuntu. Repeat
    by restarting NOT at all and running `wsl -d Ubuntu --exec true`: note the exact text and code
    (`WSL_E_DISTRO_NOT_FOUND`, -1).

18. **Making the Linux user.**
    On a fresh Ubuntu run setup through step 4. Must see: the user is made by setup itself (no manual
    adduser); then `wsl -d Ubuntu -u root --exec adduser x` (bare name) must fail and
    `--exec /usr/sbin/adduser x` must work, to confirm the stand-in copies the real behaviour.

19. **Read-only progress file.**
    Make `%LOCALAPPDATA%\SonOfAnton\setup-state.txt` read-only and run setup. Must see a plain
    message naming the file and what to do, not a .NET error, and the file unchanged.

20. **Exit code of Setup-Windows.bat.**
    From `cmd.exe`: run `Setup-Windows.bat`, let it stop at an error (for example answer No to the
    first question), press a key at "pause", then `echo %errorlevel%`. Must print the installer's
    code (non-zero after a stop), not 0.

21. **How launch.bat is started (needs a person at the screen).**
    For folders named `semi;colon`, `x (a) & (b)`, `50%off`, `bang!`: double-click the Desktop
    shortcut (it points straight at launch.bat, so Windows quotes the path) and, with Terminal
    installed, check the Terminal tab opens in that folder. Run by hand from cmd the form that
    works is `cmd /c ""<folder>\launch.bat""` (doubled outer quotes); single outer quotes fail for
    `;` and `&`, but nothing in setup builds such a string.

22. **WSL package installed, Virtual Machine Platform off.**
    Install the WSL package only (for example from the Store) with Virtual Machine Platform off
    (or switch virtualization off in the firmware). Run setup twice, then restart and run it
    again. Write down: does it say WSL is already on (it must not), does it offer "Switch on WSL
    now?", and does it ever loop. After the switch-on and a restart the third run must carry on
    or give the "Windows did not switch WSL on" message, once. Also write down whether the Windows
    feature query (`Get-CimInstance Win32_OptionalFeature -Filter "Name='VirtualMachinePlatform'"`)
    works from a normal (not administrator) PowerShell and what `InstallState` it gives.

23. **Files dropped on Setup-Windows.bat.**
    Drag one folder, then four files, onto Setup-Windows.bat. Nothing may change: no state, shortcut
    or download folder moves, and setup runs as if it had been double-clicked.

24. **A slow switch-on.**
    Limit the network to about 1 Mbit/s while WSL switches on. Must see: a "Still working" line
    every minute, no stop before 60 minutes. Close the setup window while the elevated step is
    still running, run setup again: it must say "Windows is still switching WSL on: wait for it
    to finish" and start nothing. Once the step has finished, a run carries on normally. If it
    runs past 60 minutes, setup says the step may still be running; write down whether the
    elevated process could be stopped.

## Not yet proved on a real PC

For the release notes, as untested:

- A standard user whose name has a space, approved by a different administrator at the permission prompt.
- Fast Startup keeping the old boot time (a shutdown and power-on that Windows treats as no restart): the
  setup would then say "Windows has not restarted" and ask for a Restart; this was not reproduced.
- The private temporary folder for the Ubuntu step. On run 2 the profile had a space but the line "Using a
  private temporary folder for this step" did not appear. The step only acts when the running session's
  `TEMP` or `TMP` itself contains a space; Windows often sets `TEMP` to the short form (`TESTUS~1`), which has
  none, so it was most likely not needed. Next run: record `echo %TEMP% %TMP%` in the session before setup.
- The plain words for an empty WSL download (the download worked first time on run 3), so the "Windows could
  not download WSL just now" text has not been seen on a real PC.
- The retry of the first start of Ubuntu (up to 3 tries, 5 seconds apart, one "still starting" line, wsl.exe
  text shown only if the last try fails too).
- The real one-line download route. Every VM run used the test hooks because the repository is private; it
  will be tested once the repository is public.
