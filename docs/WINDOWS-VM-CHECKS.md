# Windows 11 checks that need a clean machine

These cannot be proved on a developer PC or on the hosted CI runner. Do them on a fresh
Windows 11 VM with a snapshot to go back to. Each step says what to do and what must be seen.
Write down the result of each, and the exit codes where asked.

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
