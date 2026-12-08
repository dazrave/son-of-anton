# Son of Anton

Son of Anton is a friendly menu for AI helpers such as Claude and Codex. You pick a chat, it starts the AI inside your **brain**: a folder of your notes, kept safe with git (a tool that remembers every version of your files).

You do not need to know how to use a terminal. This page walks you through it, one step at a time.

```
  ╔════════════════════════════════════════════════════════════════╗
  ║                            My Notes                            ║
  ╚════════════════════════════════════════════════════════════════╝
                             son of anton

  Good morning, Sam.
  Last time: Claude · website · 2 h ago

  ╔════════════════════════════════════════════════════════════════╗
  ║  What would you like to do?                                    ║
  ╠════════════════════════════════════════════════════════════════╣
  ║   [1]  New chat                start fresh                     ║
  ║   [2]  Carry on                pick up the last chat           ║
  ║   [3]  Older chats             open any earlier chat           ║
  ║   [4]  Work on a project       the AI reads up first           ║
  ║   [5]  Pair up                 a second AI checks the work     ║
  ║                                                                ║
  ║   [S]  Settings                                                ║
  ║   [0]  Close                                                   ║
  ╚════════════════════════════════════════════════════════════════╝
```

That is the real menu (your brain's name is at the top). You press one key. You never press Enter.

## Contents

1. [Install in 3 steps](#install-in-3-steps)
2. [Running the installer again](#running-the-installer-again)
3. [The first time you open it](#the-first-time-you-open-it)
4. [What each menu item does](#what-each-menu-item-does)
5. [Adding an AI](#adding-an-ai)
6. [Your brain](#your-brain)
7. [Adding a project](#adding-a-project)
8. [Pair up: a second opinion](#pair-up-a-second-opinion)
9. [Careful mode, honestly](#careful-mode-honestly)
10. [If something goes wrong](#if-something-goes-wrong)
11. [Setting this up with an AI helper](#setting-this-up-with-an-ai-helper)
12. [Updating and removing](#updating-and-removing)

## Install in 3 steps

### On Windows

Son of Anton runs inside Ubuntu (a free version of Linux that Windows can run for you). The setup does all of that for you. You need Windows 10 or 11 and an internet connection.

**Step 1. Open PowerShell.**
Press the Windows key, type `PowerShell`, press Enter.
You should see a window with a blinking cursor. Do not choose "Run as administrator". The setup asks for permission itself, only when it needs it.

**Step 2. Paste this line and press Enter.**
(In PowerShell, right-click inside the window to paste.)

```powershell
$f = Join-Path $env:TEMP ("soa-setup-" + [guid]::NewGuid().ToString("N") + ".ps1"); try { Invoke-WebRequest -UseBasicParsing -ErrorAction Stop https://raw.githubusercontent.com/dazrave/son-of-anton/main/install-windows.ps1 -OutFile $f; $e = $null; [void][Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e); if ($e.Count -gt 0) { throw "The download looks cut off." }; powershell -NoProfile -ExecutionPolicy Bypass -File $f } catch { Write-Host "Setup could not start: $_" }
```

It downloads the setup to a fresh file, checks it is complete, and only then runs it. If the download fails you see `Setup could not start` and nothing runs.

You should see `Son of Anton: setup for Windows` and `Step 1 of 6`, with green `[ok]` lines as each part finishes.

**Step 3. Follow the screens.**
- If Windows asks "Do you want to allow this app to make changes?", choose **Yes**. That happens once, to switch on WSL (the Windows feature that runs Linux).
- If it says **restart your PC**, restart, then do Step 1 and Step 2 again. It remembers where it stopped and carries on.
- When Ubuntu asks you to choose a user name and password, pick ones you will remember. (When you type a password, nothing shows on screen. That is normal.)
- Son of Anton then opens by itself and walks you through [the first-time setup](#the-first-time-you-open-it). When it is done the setup carries on by itself. (If you land on the main menu instead, press `0` to close it.)
- The setup finishes by putting a shortcut on your Desktop, named after your brain. Double-click it any time to open Son of Anton.

Prefer to click? Download this project as a ZIP from https://github.com/dazrave/son-of-anton (green **Code** button, then **Download ZIP**), unzip it, and double-click `Setup-Windows.bat`. It does the same thing.

### On Linux

**Step 1. Open a terminal.**
Press `Ctrl+Alt+T`, or find "Terminal" in your apps.

**Step 2. Paste this line and press Enter.**
(In most terminals, paste with `Ctrl+Shift+V`.)

```bash
f="$(mktemp)" && curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/main/install.sh -o "$f" && bash -n "$f" && bash "$f"; rm -f "$f"
```

You should see `Son of Anton: installer`, then a list of small helpers it wants to install, then `Go ahead? [Y/n]`.

**Step 3. Press Enter to say yes, then follow the screens.**
- If it asks for your password, type it and press Enter. Nothing shows while you type. That is normal.
- When it finishes it opens Son of Anton and starts [the first-time setup](#the-first-time-you-open-it).

The line downloads the installer to a fresh file, checks it is complete, and only then runs it.

If `curl` is not found, run `sudo apt install curl` (or the same with your system's installer) and try Step 2 again.

### On a Mac

The same one line as Linux works in the Terminal app. It needs [Homebrew](https://brew.sh) (the Mac app installer) and will add a newer `bash`, because the one that comes with a Mac is too old. This path has had less testing than Windows and Linux.

### What the installer does

It tells you what it will install, and asks first. Only what is missing is installed: git, curl, jq (a small helper that reads the AI's replies) and the GitHub tool. On a fresh Debian, Ubuntu, Fedora or openSUSE system the installer follows GitHub's own instructions for the GitHub tool. It never changes a set-up that is already there: if it finds any trace of one at all, even one left by an earlier run that was cut short, it changes nothing, tells you, and points you to GitHub's own instructions (everything else still installs; linking GitHub just will not work until you add the tool). Looking for a trace only reads files. On Arch the GitHub tool comes from Arch's community-supported package, and on a Mac from Homebrew. Some AIs also need Node (a program that runs them). You do not need to think about that: when you add an AI that needs it, Son of Anton offers to install Node for you and asks first. It downloads Son of Anton into `~/.local/share/son-of-anton` and makes the `soa` command.

You can run it again at any time. If everything is already in place it says `Nothing needed changing.` If something is broken (a missing file, or an update that stopped), running it again checks the installed copy, moves a broken one aside to a folder named `son-of-anton.backup-<date>` (nothing is deleted) and fetches a fresh one.

To see what it would do without changing anything, add `--dry-run`:

```bash
f="$(mktemp)" && curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/main/install.sh -o "$f" && bash -n "$f" && bash "$f" --dry-run; rm -f "$f"
```

## Running the installer again

Son of Anton sometimes says "Please run the Son of Anton installer again." This is how. It is safe to do at any time. It only fixes what is missing or broken, and it never touches your brain or your notes.

- **On Linux:** open a terminal and paste the same line as in [Install, Step 2, On Linux](#on-linux). Press Enter and follow the screens.
- **On Windows:** open PowerShell and paste the same line as in [Install, Step 2, On Windows](#on-windows). Press Enter and follow the screens. It checks the copy of Son of Anton inside Ubuntu and repairs it if it needs to.

## The first time you open it

Five short steps, shown as `Step 1 of 5` and so on. Each one can be skipped and done later in Settings.

1. **Your name.** Used to label the notes you save.
2. **GitHub.** A website that keeps a safe copy of your notes. A browser window opens for you to sign in. Skip it if you do not want that yet.
3. **Your brain.** Link one you already have, or make a new one. See [Your brain](#your-brain).
4. **Your first AI.** Install one and sign in. See [Adding an AI](#adding-an-ai).
5. **A shortcut.** On Linux, an entry in your apps menu named after your brain. On Windows this step does nothing: the Windows setup makes your Desktop shortcut after this first-time setup finishes.

You only do this once.

## What each menu item does

| Key | Name | What happens |
|---|---|---|
| `1` | New chat | Starts a fresh chat with your AI, inside your brain. |
| `2` | Carry on | Reopens the last chat. It tells you which one before it starts. |
| `3` | Older chats | Pick any earlier chat to reopen. Only some AIs can do this (see [Adding an AI](#adding-an-ai)). |
| `4` | Work on a project | Choose one of your projects. The AI reads up on it first. |
| `5` | Pair up | Your main AI works as usual and a second AI checks the work. |
| `S` | Settings | Add an AI, GitHub sign-in, brain, careful mode and more. |
| `0` | Close | Leaves the menu. |

After 1 to 5 it asks which AI (skipped if you only have one) and which model. Press Enter to take the suggestion. Every question can be backed out of with `0` or Esc.

**Settings** has: Add an AI, GitHub sign-in, Brain, Projects folder, Careful mode, Phone remote, Save my notes now, Update now.

## Adding an AI

An AI here means a helper program. You can have several.

| AI | Made by | What it costs | Ways to sign in | Pair up (second AI) | Older chats | Careful mode |
|---|---|---|---|---|---|---|
| Claude | Anthropic | Paid plan, or pay as you go with a key | Account, key, already set up | Yes | Yes | Yes |
| Codex | OpenAI | Paid plan, or pay as you go with a key | Account, key, already set up | Yes | Yes | Yes |
| Gemini | Google | Paid business plan, or pay as you go with a key | Account, key, already set up | No | No | Yes |
| Grok | xAI | Paid plan, or pay as you go with a key | Account, key, already set up | No | No | Yes |
| Antigravity | Google | Free account, paid plan, or pay as you go with a key | Account, key, already set up | No | No | No |

How to read the table:
- **Ways to sign in** are explained in the steps below.
- **Pair up (second AI)** says whether it can be the second AI in [Pair up](#pair-up-a-second-opinion). Any AI can be the main one.
- **Older chats** says whether you can reopen an earlier chat from the menu. Every AI here can start a new chat and carry on the last one.
- **Careful mode** says whether Son of Anton can switch on the AI's own "ask before acting" setting. See [Careful mode, honestly](#careful-mode-honestly).
- Gemini is not for free personal Google accounts. Antigravity is Google's tool for those.

Which of these show up depends on what your copy of Son of Anton includes. Anything it cannot offer yet shows as "not available yet".

1. Open **Settings**, then **Add an AI** (press `S`, then `1`).
2. You see each AI with its state: ready, installed but not signed in, not installed, or not available yet.
3. Choose one. It tells you what it will install and asks first. Some AIs need Node (a program that runs them). If yours does and it is missing, Son of Anton offers to install it and asks first.
4. It installs. Then it asks **How do you want to sign in?** and says in one line who each way suits and whether it costs money. Each AI words the choices a little differently, but the three ways are:
   - **Sign in with my account** (a free account or a paid plan, depending on the AI). A browser window opens and you log in. No key to look after.
   - **Use a key** (pay as you go). A key is a long secret password that lets the AI bill your account for what you use. You type it in a hidden box, so nothing shows on screen, and it is never printed or put into your notes.
   - **Use what is already set up on this computer.** For a sign-in, key or company setup you added yourself. Son of Anton does not look at it or check it. If the AI asks you to sign in later, it was not set up.
5. When it finishes you see a tick. Son of Anton cannot prove a key or an account works until you start a chat, and it says so. Once the AI is ready it appears in the menu.

**Where a key is kept.** When the AI's own tool can store the key itself, that is used. Only when the tool can read nothing but an environment setting does Son of Anton keep the key, in a private file in your settings folder (`~/.config/son-of-anton/keys`, readable only by you). It is handed only to that AI.

**Taking a key away.** Open **Settings**, then **Remove a saved key**.

If nothing is set up yet, the menu asks "You have no AI set up yet. Which would you like?" and does the same thing.

## Your brain

Your brain is a folder of notes that every AI chat starts inside. It holds the house rules (for example "write a note after each chat") so every chat starts well and leaves notes behind. It is kept with git (a tool that remembers versions), so every version you have saved can be brought back. The copy on GitHub only has what you have sent there.

When you reach the "Your brain" step you can:

1. **Use one I already have on GitHub.** It lists your projects on GitHub, or you paste an address. It downloads the one you choose. Or point it at a folder already on your computer.
2. **Make me a new one.** It asks for a name, makes a fresh brain from a template, and offers to make a private copy on GitHub.
3. **Not now.** A brain is made on this computer only. You can link one later in Settings, then **Brain**.

The name you give is shown at the top of the menu and on your shortcut.

**Save my notes now** (in Settings) saves your notes. It shows you exactly which files, and asks before sending them to GitHub. It also skips files that look like they hold a password or key, but it only catches common patterns and cannot catch everything. So never keep passwords or secret keys in your notes.

## Adding a project

A project is something you are working on, such as a website. The brain keeps a short page about it. The project's own files stay in their own folder.

1. Press `4` (Work on a project).
2. To add one, paste its GitHub address, or pick a folder found on your computer.
3. Write one line on what it is.

Later, choosing it from the same menu starts a chat that has already read about it. If it is not on this computer yet, it offers to download it.

## Pair up: a second opinion

Press `5`. You choose your **main AI** and a **second AI** (they can be the same one). Then:

- The main AI works with you as normal.
- At sensible moments (before starting something big, after finishing, or when unsure) it asks the second AI what it thinks.
- The second AI can only read. It can never change a file.
- The main AI tells you in plain words what the second one said.

Behind the scenes the main AI asks with this command, which saves each answer in your brain under `handoff/`:

```bash
soa second-opinion --ai codex --ask handoff/ASK-website.md
```

You do not type that yourself. Only AIs that have a read-only mode can be the second one. Today that is Claude and Codex, as the table in [Adding an AI](#adding-an-ai) shows.

## Careful mode, honestly

Careful mode decides whether the AI asks before it changes files or runs commands.

- **Ask first** (the default): the AI asks before acting.
- **Just go**: no questions. The AI can change or delete files and run commands on its own. You only get this by choosing it in **Settings, Careful mode**, after it explains and you say yes.

Be aware of what this is. It is not a lock. It switches on the AI tool's own "ask before acting" setting, and Son of Anton cannot check what the tool does after that. Each AI differs, so Settings shows one plain sentence for each AI saying what it may do without asking. If an AI cannot do "ask first" at all (Antigravity, in the table above), the menu tells you and asks before it starts it. A second opinion is always read-only, in both modes.

## If something goes wrong

**1. "soa: command not found".**
Close the terminal and open a new one. If it is still missing, run the installer again (see [Install](#install-in-3-steps)); it is safe to run twice. On Windows, use the Desktop shortcut instead of typing.

**2. Windows says WSL is not ready, or shows an error about virtualization.**
If it asks for a restart, restart and run Step 2 again. If it mentions virtualization (code `0x80370102` or similar), your PC's startup settings have it switched off. Search for "enable virtualization" and your PC's make. Switch it on, then run the setup again. It carries on where it stopped.

**3. "A helper called jq is missing. Please run the Son of Anton installer again."**
Do exactly that: run the installer line again. It installs what is missing.

**4. An AI will not sign in, or is not in the menu.**
The menu only lists AIs that are installed and signed in. Open **Settings, Add an AI**, choose it, and sign in again. If the browser does not open, copy the link shown and paste it into your browser yourself.

**5. "Update skipped" or "Updates are paused".**
"Update skipped" is harmless. It means the newest version could not be used safely, so you stay on the one that works. "Updates are paused" means a repair is needed: run the installer line again. Being offline is fine; updates simply wait.

Still stuck? Run `soa --selftest`. It checks this copy and says `Self-check passed.` when all is well. Then you can give the message to an AI helper (see below).

## Setting this up with an AI helper

This section is written so an AI assistant can follow it. If you are the AI: do the steps in order, check each one, and stop and ask the person when a step needs them (passwords, browser sign-ins, restarts). Do not skip a check. All commands are safe to repeat.

Rules for the AI:
- Never run the installer with `sudo` itself. It asks for `sudo` only for the package manager, and the person types the password.
- Never delete `~/.local/share/son-of-anton`, `~/.config/son-of-anton` or the person's brain folder unless they ask.
- Never edit files inside the brain while setting up.

### Linux, WSL (inside Ubuntu) and Mac

**1. Check the system.**

```bash
uname -s; bash --version | head -1
```
Expect `Linux` (or `Darwin`) and a bash version of 4.3 or higher, such as `5.2`. On Linux, if bash is older, tell the person to update their system. On a Mac the installer adds a newer bash.

**2. Download the installer and rehearse it.**

```bash
SOA_INSTALLER="$(mktemp)" && curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/main/install.sh -o "$SOA_INSTALLER" && bash -n "$SOA_INSTALLER" && echo "downloaded: $SOA_INSTALLER"
bash "$SOA_INSTALLER" --dry-run
```
Use the same shell for the next steps (or type the printed path instead of `$SOA_INSTALLER`). The file name is new each time and is checked before it runs; never run a half-downloaded file. If the first line fails, stop and fix the download.
Expect lines starting `DRY RUN:` and the last line `That was a dry run. Nothing was changed.`
If curl fails: check the internet (`curl -I https://github.com`). If `curl` is missing: `sudo apt install curl`.

**3. Install for real.** The person must be at the keyboard for a password.

```bash
bash "$SOA_INSTALLER" --yes --no-start && rm -f "$SOA_INSTALLER"
```
The file is deleted only if the installer succeeded. If it failed, keep the file, fix the cause, then run the same command again; if you start a new shell or restart, repeat the download step above first (the variable `$SOA_INSTALLER` is gone then).
Expect `Son of Anton is installed.` (first run) or `Nothing needed changing.` (later runs).
On failure the message says which helper could not be installed. Fix that (for example run the package manager's update), then run the same command again.
If it says a different file already exists at `~/.local/bin/soa`, it did not replace it. Ask the person before replacing anything.

**4. Verify.**

```bash
command -v soa && soa --version && soa --selftest
jq --version && git --version
```
Expect a path ending `.local/bin/soa`, `son of anton <short id>`, and `Self-check passed.`
If `soa` is not found, run `export PATH="$HOME/.local/bin:$PATH"` and try again; new terminals pick it up automatically.
`bash ~/.local/share/son-of-anton/install.sh --check` should end with `Everything is healthy.` (the normal health check writes and removes a few temporary files; with `--dry-run` it only looks). `gh --version` should also work. If the GitHub tool could not be installed, setup still works; GitHub sign-in is skipped.

**5. First-time setup (needs the person).** Tell them to open a terminal and type `soa`. They answer the five steps. Afterwards check:

```bash
grep -E '^(SETUP_DONE|BRAIN_NAME|BRAIN_DIR)=' "${XDG_CONFIG_HOME:-$HOME/.config}/son-of-anton/config"
```
Expect `SETUP_DONE=yes` and a `BRAIN_NAME`. If `SETUP_DONE` is missing, they stopped early. Ask them to run `soa` again.

### Windows (from PowerShell, not as administrator)

**1. Download and rehearse.**

```powershell
$f = Join-Path $env:TEMP ("soa-setup-" + [guid]::NewGuid().ToString("N") + ".ps1")
Invoke-WebRequest -UseBasicParsing -ErrorAction Stop https://raw.githubusercontent.com/dazrave/son-of-anton/main/install-windows.ps1 -OutFile $f
$e = $null; [void][Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e); $e.Count
powershell -NoProfile -ExecutionPolicy Bypass -File $f -DryRun
```
Stop if the download errors, or if the number printed on the third line is not `0` (the file is cut off or damaged). Keep the same PowerShell window so `$f` still names the file. After a restart or in a new window `$f` no longer exists: repeat this download step first.
Expect `DRY RUN:` lines, six steps (`Step 6 of 6`), and `That was a dry run. Nothing was changed.` A dry run changes nothing and reports what it found (Windows build, whether WSL and Ubuntu are present, which Linux user Ubuntu starts as).

**2. Run it for real.**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File $f
```
Only the WSL step asks for administrator rights (a Windows prompt the person must accept). If it says to restart, the person restarts and you repeat the download step (step 1) and then this command, because `$f` is gone after a restart. It carries on from the saved stage.

**3. Check progress at any time.**

```powershell
Get-Content "$env:LOCALAPPDATA\SonOfAnton\setup-state.txt"
```
Expect a line like `done=checks,wsl-feature,ubuntu`. The stages in order are `checks`, `wsl-feature`, `ubuntu`, `user`, `install`, `shortcut`. A stage not listed has not finished. To start again from the beginning add `-Reset`.

**4. Verify.**

```powershell
wsl.exe -d Ubuntu --exec bash -lic "soa --version"
```
Expect `son of anton <short id>`. Also check that a `.lnk` file named after the brain is on the Desktop.

### If a step fails

| What you see | What to do |
|---|---|
| `STOP:` or `[!]` message from the Windows setup | Read it, fix what it says, run the same command again. Progress is saved. |
| Ubuntu starts as `root` | The setup makes a normal user for you. Let it, and let the person choose the password. |
| `Updates are paused` | Run the installer again (Linux step 3). It checks the installed copy, moves a broken one aside to a `son-of-anton.backup-<date>` folder and fetches a fresh one. |
| `A helper called jq is missing` | Run the installer again (Linux step 3). |
| `soa --selftest` fails | Run the installer again, then `soa --selftest` again. If it still fails, show the person the message. |

## Updating and removing

**Updating.** Son of Anton checks for a newer version each time it opens, and updates your AI tools about once a day. To check now, open **Settings, Update now**. To skip the check once, start it with `soa --no-update`.

**Other options.** `soa --help` lists them. `soa --version` shows which version you have.

**Removing it.** Your brain is a separate folder and is never touched. To remove only the launcher, delete the `soa` command and the downloaded copy:

```bash
rm ~/.local/bin/soa
rm -r ~/.local/share/son-of-anton
```

On Windows also delete the Desktop shortcut and the folder `%LOCALAPPDATA%\SonOfAnton`.

## For developers

Run `bash tests/run.sh` to check everything (syntax, shellcheck and all tests). See `docs/CONTRACTS.md` for how the pieces fit together. Icons are drawn by `python3 windows/make-icon.py`.

Made by dazrave. MIT licence.
