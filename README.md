# Son of Anton

Son of Anton is a friendly menu for AI helpers such as Claude and Codex. You pick a chat, it starts the AI inside your **brain**: a folder of your notes, kept safe with git (a tool that remembers every version of your files).

You do not need to know how to use a terminal. This page walks you through it, one step at a time.

**An early version.** This is an early first version of Son of Anton. It has automated tests, but most of them use stand-ins for the real AI tools and for Windows, so it has not yet been proven on many real computers or with every kind of account. It has not been tried on a Mac at all. If something breaks, please tell us on the [Issues page](https://github.com/dazrave/son-of-anton/issues).

This is version 0.1.0. For you, that means two things. First, menus, wording and steps may change between versions, and an update can bring changes you notice. Second, your notes are always kept: updating Son of Anton does not change your notes, and [Your notes are safe](#your-notes-are-safe) says what is kept and where. [Known limits](#known-limits) lists what has not been proved yet.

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
  ║   [6]  Helpers                 AIs that wait for your messages ║
  ║                                                                ║
  ║   [S]  Settings                                                ║
  ║   [0]  Close                                                   ║
  ╚════════════════════════════════════════════════════════════════╝
```

That is the real menu (your brain's name is at the top). On this menu you press one key. You do not press Enter.

## Contents

1. [Install in 3 steps](#install-in-3-steps)
2. [Running the installer again](#running-the-installer-again)
3. [The first time you open it](#the-first-time-you-open-it)
4. [What each menu item does](#what-each-menu-item-does)
5. [Adding an AI](#adding-an-ai)
6. [Your brain](#your-brain)
7. [More than one brain](#more-than-one-brain)
8. [Saving your notes](#saving-your-notes)
9. [Your notes are safe](#your-notes-are-safe)
10. [Adding a project](#adding-a-project)
11. [Pair up: a second opinion](#pair-up-a-second-opinion)
12. [How your AI talks](#how-your-ai-talks)
13. [Giving it your own name](#giving-it-your-own-name)
14. [Keeping your computer tidy](#keeping-your-computer-tidy)
15. [Helpers and messages](#helpers-and-messages)
16. [Careful mode, honestly](#careful-mode-honestly)
17. [Sign-in sets (advanced, not in the menu yet)](#sign-in-sets-advanced-not-in-the-menu-yet)
18. [The grill-me skill](#the-grill-me-skill)
19. [If something goes wrong](#if-something-goes-wrong)
20. [Known limits](#known-limits)
21. [Setting this up with an AI helper](#setting-this-up-with-an-ai-helper)
22. [Updating and removing](#updating-and-removing)

## Install in 3 steps

### On Windows

Son of Anton runs inside Ubuntu (a free version of Linux that Windows can run for you). The setup does all of that for you. You need 64-bit Windows 11, or Windows 10 version 2004 or newer, and an internet connection.

**Step 1. Open PowerShell.**
Press the Windows key, type `PowerShell`, press Enter.
You should see a window with a blinking cursor. Do not choose "Run as administrator". The setup asks for permission itself, only when it needs it.

**Step 2. Paste this line and press Enter.**
(In PowerShell, right-click inside the window to paste.)

```powershell
$f = Join-Path $env:TEMP ("soa-setup-" + [guid]::NewGuid().ToString("N") + ".ps1"); try { Invoke-WebRequest -UseBasicParsing -ErrorAction Stop https://raw.githubusercontent.com/dazrave/son-of-anton/stable/install-windows.ps1 -OutFile $f; $e = $null; [void][Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e); if ($e.Count -gt 0) { throw "The download looks cut off." }; powershell -NoProfile -ExecutionPolicy Bypass -File $f } catch { Write-Host "Setup could not start: $_" }
```

It downloads the setup and checks it before running it. If the download fails, you see `Setup could not start` and nothing is changed. Just run the line again.

You should see `Son of Anton: setup for Windows` and `Step 1 of 6`, with green `[ok]` lines as each part finishes.

**Step 3. Follow the screens. This is what to expect.**
- **"Switch on WSL now?"** Press Enter for yes. WSL is the Windows feature that runs Linux. Switching it on can take several minutes.
- **A permission prompt.** Windows then asks "Do you want to allow this app to make changes to your device?". Choose **Yes**. It is the only time the setup needs it. If you choose No, nothing is changed and the setup stops. Run it again when you are ready.
- **One restart.** On a PC that has never used WSL, the setup then asks you to **restart your PC**. Choose Restart, not Shut down. Windows may show "Working on updates" for 10 minutes or more. That is normal. Then do Step 1 and Step 2 again. It remembers where it stopped and carries on. Most computers need this restart only once.
- **A "Welcome to WSL" window.** Windows may open a window with that title while Ubuntu starts for the first time. You can close it. The setup carries on in the first window.
- **A Linux user name and password.** The setup asks you to choose a user name for Ubuntu (small letters and numbers; press Enter to take the one it suggests), then a password. Pick ones you will remember. When you type the password, nothing shows on screen. That is normal.
- **The Son of Anton installer.** It lists a few small helpers it wants to install and asks `Go ahead? [Y/n]`. Press Enter. When it asks for your password, type the Ubuntu password you just chose, not your Windows password.
- **The first-time setup.** Son of Anton then opens by itself and walks you through [the first-time setup](#the-first-time-you-open-it). It counts its own steps (`Step 1 of 8` and so on). When it is done, the Windows setup carries on by itself. (If you land on the main menu instead, press `0` to close it.)
- **"Install Windows Terminal now?"** Press Enter for yes. It only makes the window look nicer. Without it a plain window is used.
- **Your shortcut.** The setup finishes with `All done.` and a shortcut on your Desktop, named after your brain. Double-click it any time to open Son of Anton. Characters that Windows does not allow in file names are left out of the shortcut's name.

Prefer to click? Download https://github.com/dazrave/son-of-anton/archive/refs/heads/stable.zip, unzip it, and double-click `Setup-Windows.bat`. It does the same thing, using the files in the folder you unzipped. An old download gives you an old setup, so download it again if you are not sure.

Your Windows user name can have spaces, accents or symbols in it. That is meant to work, but see [Known limits](#known-limits) for the case that has not been tried on a real PC.

### On Linux

The installer has been tested on these systems, in fresh test copies on GitHub's own machines rather than on real computers: Debian 12, Ubuntu 22.04, Ubuntu 24.04, Fedora (the current release), openSUSE Tumbleweed and Arch Linux. The last of those runs was a little before this release, and the small installer fixes made since then have not been run there yet. On Debian and Fedora it is also tested for a person who has no `sudo` (the tool that asks for administrator rights): it says so plainly and changes nothing. On a system with none of the program installers it knows (`apt`, `dnf`, `zypper`, `pacman`; Alpine, for example) it stops and says it could not find one, and changes nothing. Other Linux systems that use one of those should work, but have not been tried.

**Step 1. Open a terminal.**
Press `Ctrl+Alt+T`, or find "Terminal" in your apps.

**Step 2. Paste this line and press Enter.**
(In most terminals, paste with `Ctrl+Shift+V`.)

```bash
f="$(mktemp)" && curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/stable/install.sh -o "$f" && bash -n "$f" && bash "$f"; rm -f "$f"
```

You should see `Son of Anton: installer`, then a list of small helpers it wants to install, then `Go ahead? [Y/n]`.

**Step 3. Press Enter to say yes, then follow the screens.**
- If it asks for your password, type it and press Enter. Nothing shows while you type. That is normal.
- When it finishes it opens Son of Anton and starts [the first-time setup](#the-first-time-you-open-it).

The line checks the download before it runs anything, so a broken download never half-installs Son of Anton. If nothing seems to happen, or it says the file looks cut off, run the line again.

If `curl` is not found, run `sudo apt install curl` (or the same with your system's installer) and try Step 2 again.

### On a Mac

The same one line as Linux works in the Terminal app. It needs [Homebrew](https://brew.sh) (the Mac app installer) and will add a newer `bash`, because the one that comes with a Mac is too old. It is meant to work on a Mac, but it has not been tested on one yet. The installer and the launcher have code for the Mac, and their tests use stand-ins for the Mac's tools.

What is different on a Mac: no test folders are made (the safety checks need things a Mac does not have), so there is nothing to tidy, and the AIs are told they have no test folder. No shortcut is made either: to open Son of Anton, open the Terminal app and type `soa`. Everything else is meant to work the same way. If something does not, please tell us on the Issues page.

### What the installer does

It tells you what it will install, and asks first. Only what is missing is installed: git, curl, jq (a small helper that reads the AI's replies) and the GitHub tool. It downloads Son of Anton into `~/.local/share/son-of-anton` and makes the `soa` command.

**The GitHub tool.** On a fresh Debian, Ubuntu, Fedora or openSUSE system the installer follows GitHub's own instructions for it. On Arch it comes from Arch's community-supported package, and on a Mac from Homebrew. The installer never changes a set-up that is already there: if it finds any trace of one at all, even one left by an earlier run that was cut short, it leaves it alone, tells you, and points you to GitHub's own instructions. Everything else still installs; only linking GitHub waits until the tool is added.

**Node.** Some AIs also need Node (a program that runs them). Son of Anton checks for it when you add such an AI, and offers to install Node then (asking first). See [Adding an AI](#adding-an-ai).

You can run it again at any time. If everything is already in place it says `Nothing needed changing.` If something is broken (a missing file, or an update that stopped), running it again checks the installed copy, moves a broken one aside to a folder named `son-of-anton.backup-<date>` (nothing is deleted) and fetches a fresh one.

To see what it would do without changing anything, add `--dry-run`:

```bash
f="$(mktemp)" && curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/stable/install.sh -o "$f" && bash -n "$f" && bash "$f" --dry-run; rm -f "$f"
```

## Running the installer again

Son of Anton sometimes says "Please run the Son of Anton installer again." This is how. It is safe to do at any time. It only fixes what is missing or broken, and it never touches your brain or your notes.

- **On Linux:** open a terminal and paste the same line as in [Install, Step 2, On Linux](#on-linux). Press Enter and follow the screens.
- **On Windows:** open PowerShell and paste the same line as in [Install, Step 2, On Windows](#on-windows). Press Enter and follow the screens. It checks the copy of Son of Anton inside Ubuntu and repairs it if it needs to.

## The first time you open it

Eight short steps, shown as `Step 1 of 8` and so on. Most can be skipped and done later in Settings. Each step says how, and these are the controls:

- **Your name:** Enter takes the name shown. Esc skips it.
- **GitHub:** choose `Not now` to skip it, or `0` to go back to the previous step.
- **Your brain:** `Not now` keeps your notes on this computer only. It still makes a brain here, so the next steps can work. `0` goes back to the previous step.
- **What to call it:** Enter keeps the name shown. Esc goes back to the previous step. Any other text becomes the name. It waits by itself if you have no brain yet.
- **How your AI talks:** Enter saves what is shown and carries on. `0` goes back to the previous step. It has no skip choice, but it waits by itself if you have no brain yet.
- **Your first AI:** pick one, or press `0` to say not now.
- **How careful:** Enter keeps `Ask first`, the safe choice. Choose `Just go` and it warns you and asks for a yes. Anything but yes leaves it on `Ask first`. Esc goes back to the previous step.
- **A shortcut:** Enter says yes, `n` says no.

1. **Your name.** Used to label the notes you save. If it also asks for an email address, any address will do. It is never checked.
2. **GitHub.** A website that keeps a safe copy of your notes. A browser window opens for you to sign in. Skip it if you do not want that yet.
3. **Your brain.** Link one you already have, or make a new one. See [Your brain](#your-brain).
4. **What to call it.** Give your assistant a name of your own, or keep Son of Anton. Press Enter to keep it. You can change it later. See [Giving it your own name](#giving-it-your-own-name).
5. **How your AI talks.** Choose how your AI speaks to you: plain, short, in detail and so on. "Plain English" starts switched on. Press Enter when you are happy. If you have no brain yet, this step waits and you can do it later in Settings. See [How your AI talks](#how-your-ai-talks).
6. **Your first AI.** Install one and sign in. See [Adding an AI](#adding-an-ai).
7. **How careful.** Choose whether the AI asks before it acts. There are two choices, in plain words:
   - **Ask first** is the safe choice. The AI asks you before it changes a file or runs a command that could change something. (Some AIs read files and run commands that only look at things without asking, and none of them asks again about something you have told it to always allow.) This is what you get if you just press Enter. Antigravity cannot be made to ask; see [Careful mode, honestly](#careful-mode-honestly).
   - **Just go** is the other mode. The AI does not ask. It can change or delete files and run commands on its own. It shows a warning first and only switches on if you say yes.

   The screen also says, for each AI you have, what it may do without asking. Pick Ask first if you are not sure. You can change your mind any time in Settings. See [Careful mode, honestly](#careful-mode-honestly).
8. **A shortcut.** On Linux, an entry in your apps menu named after your brain. It uses your desktop's chosen terminal if `xdg-terminal-exec` is installed, then tries the program in `$TERMINAL`, then looks for supported terminals such as Foot, Ghostty or WezTerm. The Windows setup makes your Desktop shortcut after this first-time setup finishes. On a Mac, open Terminal and type `soa`.

**If setup is interrupted.** You can close the window, lose the connection or restart the computer part way. Nothing done so far is lost. Next time you open Son of Anton, setup starts again from step 1 and carries on where it left off: a step you already finished shows a tick and moves on (a saved name, a signed-in GitHub, an AI that is set up; for a brain that already exists it asks you to keep it, and Enter keeps it), and it only asks about what is still open. If you linked or made a brain, setup keeps it and carries on with what had not finished, such as making the online copy. Setup counts as done only when you reach "All set." On Windows, the installer has its own saved progress too, so a restart or a stopped run carries on from the last finished stage.

Once it says "All set.", you do not see these steps again.

## What each menu item does

| Key | Name | What happens |
|---|---|---|
| `1` | New chat | Starts a fresh chat with your AI, inside your brain. |
| `2` | Carry on | Reopens the last chat. It tells you which one before it starts. |
| `3` | Older chats | Pick any earlier chat to reopen. Only some AIs can do this (see [Adding an AI](#adding-an-ai)). |
| `4` | Work on a project | Choose one of your projects. The AI reads up on it first. |
| `5` | Pair up | Your main AI works as usual and a second AI checks the work. |
| `6` | Helpers | Start an AI that waits for messages from another app, read the messages, add a helper. See [Helpers and messages](#helpers-and-messages). |
| `S` | Settings | Add an AI, GitHub sign-in, brain, careful mode and more. |
| `0` | Close | Leaves the menu. |

What each item asks you first:

- **1 New chat:** which AI (skipped if only one can do it), then which model (skipped if the AI offers only one).
- **2 Carry on:** neither. It names the last chat and reopens it with the AI and model it used, once you say yes to "Open it?". Only if there is no record of a last chat does it ask which AI.
- **3 Older chats:** which AI (skipped if only one can do it), then which chat. It does not ask for a model.
- **4 Work on a project:** which project, then which AI and model.
- **5 Pair up:** your main AI and a second AI, then (if you have projects) which project or none, then the model for the main one.
- **6 Helpers:** see [Helpers and messages](#helpers-and-messages).

Press Enter to take the suggestion. Every question can be backed out of with `0` or Esc.

**Settings** (press `S`) has these rows:

| Key | Name | What happens |
|---|---|---|
| `1` | Add an AI | Install an AI and sign in. See [Adding an AI](#adding-an-ai). |
| `2` | GitHub sign-in | Sign in to GitHub, which keeps your notes online. |
| `3` | Brain | Link, make or check your brain. |
| `4` | Projects folder | Where your projects are kept. |
| `5` | Careful mode | Whether the AI asks before it acts. See [Careful mode, honestly](#careful-mode-honestly). |
| `6` | Phone remote | Follow and reply to a chat from the AI app on your phone. Works with Claude only. Shows `on` or `off`. |
| `7` | Save my notes now | Save your notes, and offer to send them to GitHub. |
| `8` | Update now | Update the launcher and your AIs. |
| `9` | Remove a saved key | Forget a key you pasted. |
| `V` | How your AI talks | Choose the tone of voice. See [How your AI talks](#how-your-ai-talks). |
| `N` | Name | What you call it. See [Giving it your own name](#giving-it-your-own-name). |
| `T` | Tidy up | Free some space. See [Keeping your computer tidy](#keeping-your-computer-tidy). |
| `0` | Back | Back to the main menu. |

Every row is always shown. None of them comes and goes.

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

If you already have Claude, Codex, Gemini or Grok installed with mise, Son of Anton can use that copy. See [Updating and removing](#updating-and-removing).

1. Open **Settings**, then **Add an AI** (press `S`, then `1`).
2. You see each AI with its state: ready, installed but not signed in, installed but needing a newer Node, not installed, or not available yet.
3. Choose one. It tells you what it will install and asks first. Some AIs need Node (a program that runs them). If yours does and it is missing, Son of Anton offers to install it and asks first. If Node is there but too old (Gemini needs Node 20 or newer and Codex needs Node 16 or newer, and the Node that some systems offer is older than that), Son of Anton says so and does not install anything that cannot work. It points you to https://nodejs.org or nvm. Get a newer Node, open a new window, then choose the AI again.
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

**Saving as you go.** Every AI is told to save its notes after each piece of work, not only at the end of the chat, using a command called `soa save`. That is an instruction to the AI, and Son of Anton cannot make it obey. Use **Save my notes now** if you want to be sure. See [Saving your notes](#saving-your-notes).

When you reach the "Your brain" step you can:

1. **Use one I already have on GitHub.** It lists your projects on GitHub, or you paste an address. It downloads the one you choose. Or point it at a folder already on your computer.
2. **Make me a new one.** It asks for a name, makes a fresh brain from a template, and offers to make a private copy on GitHub.
3. **Not now.** A brain is made on this computer only. You can link one later in Settings, then **Brain**.

The name you give is shown at the top of the menu and on your shortcut.

**Save my notes now** (in Settings) saves your notes. See [Saving your notes](#saving-your-notes).

**Is a brain broken or missing a folder?** Open **Settings, Brain, Check my folders**. It lists any starter folders or files your brain does not have yet and asks one yes or no before adding them. It never overwrites a file, and it only adds what is missing.

## More than one brain

You can have several brains on one computer, for example Work, Home and a small one you share with a friend. There is still one Son of Anton. Each brain has its own notes, its own name for your assistant, its own tone of voice, its own messages, helpers and chat history. If you have only one brain, you see nothing new on the main menu.

**Adding one.** Open **Settings, Brain, Add another brain** (press `S`, then `3`, then `4`). It asks what to call the brain (one line, up to 30 characters, different from your other brains), then runs the same link-or-make steps as in [Your brain](#your-brain). The usual folder for it is inside your projects folder. It is all or nothing: if you back out, or something fails, your list of brains stays as it was. A folder that was already made is left alone, and the screen says where it is. A new brain cannot go inside, around or on top of another one.

**Switching.** With two or more brains, the main menu gets a row `B`, **Switch brain**, and the Tab key jumps straight to the next brain. **Settings, Brain, Switch brain** does the same. Each window you open is in one brain. A chat that is already open is never stopped or moved: it carries on in the brain it started in, and Son of Anton tells you how many are still open there.

**Taking one off.** **Settings, Brain, Take a brain off this computer** only takes it off the list. Its folder and everything in it stay where they are, and the screen tells you the folder. It will not take off the brain you are in, or one with a chat running. If you later add a brain with the same name, it does not inherit the old one's project list.

**A folder that has gone.** If a listed brain's folder has been deleted or moved, asking for it says "That brain's folder is gone". You can make a fresh brain there, download the one you already have on GitHub into that same folder, or go back. Nothing changes until it has worked.

**What is shared by every brain.** These are per computer, not per brain: your AI sign-ins and saved keys, the GitHub sign-in, Careful mode, the phone setting, the tidy-up settings, your default AI and the projects folder. "Carry on", "Last time" and "Older chats" only show the brain you are in.

**Sharing one brain between two people or computers.** If two computers link the same brain on GitHub, notes saved on either one reach the other when it next opens or saves. If you both change the same note, nothing is lost and nothing is overwritten. See [Saving your notes](#saving-your-notes).

## Saving your notes

Nothing is saved by magic. Your notes are saved when you choose **Save my notes now** (Settings, then `7`), or when an AI runs `soa save "what changed"` after a piece of work.

**Save my notes now.** It shows you exactly which files it is about to save and asks "Save these N file(s)?". It saves them, with the date, in your brain on this computer. If it can, it then asks before sending them to GitHub, with a question that ends "save(s) to that address now?". Say no and nothing is sent. The saved notes stay safe on this computer, and the next save offers again. It also skips files that look like they hold a password or key, but it only catches common patterns and cannot catch everything. So never keep passwords or secret keys in your notes.

**Where your notes are sent.** The first time you say yes to a send, Son of Anton remembers that place for that brain on this computer. From then on, an AI that runs `soa save` may send to that same place without asking you again. Until you have said yes once, `soa save` keeps your notes on this computer only, and says so. If the place changes, it asks again. If GitHub cannot be reached, your notes are kept here and go with the next save.

**`soa save`.** It does the same checks as Save my notes now, and it is made for AIs. You do not need to type it. It can run from several chats at once. If it finds something that looks private, nothing is saved, and the AI is told to tell you.

**Bringing notes together.** If another computer, or a message from another app, added notes to your GitHub copy, Son of Anton joins them with yours when you open it, or when you save, and tells you how many came in. When you open Son of Anton it does not do this while an AI is working in your brain, and it tells you so. Save my notes now and `soa save` can. It never overwrites a note you have not saved yet.

**If you and GitHub changed the same note.** Son of Anton changes nothing, tells you which notes, and sends nothing. Start a chat and say **bring my notes together**. Your AI then lists the notes, marks both versions in each, and edits each so that both sets of changes are kept. You can say **stop bringing my notes together** at any time. That puts everything back, and copies anything you edited since. For files that cannot be joined line by line (not plain text, or a note removed on one side), both versions are kept side by side, and the one from GitHub gets a name such as `name (from GitHub, 2026-12-01).md`. If a join is cut short by a crash or a closed window, the next time you open Son of Anton it puts things back as they were, or leaves them as they are and says so.

**"Nothing was saved: ... Read it again, make your change again."** An AI can see this message while it saves, and you may see it in the chat. It is normal and safe. It is not an error. It means the note the AI was about to save was changed by something else after the AI last read it: another chat, Save my notes now, an update from GitHub, another save, or a change to the saved history. If the AI had saved its older copy, it would have undone that change. So Son of Anton saved nothing, put the newer note back in place, and kept the AI's version in a folder (the message names it). The AI then reads the note again, makes its change again, and saves again. This usually works the second time. You do not need to do anything. If it keeps happening on the same note, ask the AI to read it again and tell you what it changed.

## Your notes are safe

What Son of Anton promises: **when Son of Anton itself saves, joins or puts notes back, nothing you or an AI wrote is thrown away without a copy being kept.** When a save, a join or a stop would put something else in place of what is in a note, it first copies your version into a folder called `kept`, checks that the copy is there, and only then goes on. If it cannot make a copy, it does nothing and says so. It also only says "Nothing was lost" or "nothing here was changed" right after it has checked that that is true.

**Where kept copies go.** In your settings folder, under `~/.config/son-of-anton/brains/`, in a folder for that brain, then `kept`, then a folder named by date and time. (If your brain is not on the list of brains, they are under `~/.local/state/son-of-anton/brain/` instead.) These folders are private to you. Son of Anton never deletes a kept folder. If you take a brain off the list, its kept folders move with it to a folder named `.removed-` followed by its name and the date, in the same place. Every message that mentions one names its exact place.

**What these promises do not cover.** These are the accepted limits:
- **What an AI does on its own.** An AI can change or delete a note itself, especially in Just go mode. Son of Anton does not stop that, but any version you saved can be brought back.
- **A re-ordering can be undone.** When two saves only change the order of lines in a note, an out-of-date copy can undo the new order. No text is lost, only the order.
- **Chats started outside Son of Anton.** The check for out-of-date copies only works for chats Son of Anton started, because it keeps a note of what each one last read. A chat started some other way skips the check.
- **Only notes.** Saving covers your note folders. Other files in the brain folder are not sent by `soa save`. They are left for you to look at.
- **Passwords.** The private-text check cannot catch everything. Never keep passwords or secret keys in your notes.
- **GitHub only has what you have sent.** Notes kept only on this computer are only as safe as this computer.
- **Advanced: your own `info/attributes` file.** Most people never have one. If you had your own file at that place in the brain's hidden git folder, Son of Anton replaces it with its own before joining notes, and keeps a copy of yours first.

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

## How your AI talks

You can tell your AI how you like to be spoken to. You are asked once, in step 5 of [the first-time setup](#the-first-time-you-open-it). You can change it any time: press `S`, then `V` (How your AI talks).

The screen lists these switches. Press a number to switch one on or off. Press Enter to save. Press `0` to go back and save nothing.

| Switch | What it means |
|---|---|
| Plain English | no jargon, words explained |
| Extra detail | what it does, and why |
| Just get on with it | less talk, a summary at the end |
| Keep it short | brief answers, no preamble |
| Give me choices | one question, 2 to 4 options |
| Teach me as I go | a short why, so you learn |
| Tell me straight | no flattery, bad news plainly |

Some switches are opposites and cannot both be on:

- Extra detail and Just get on with it
- Extra detail and Keep it short

When you switch one on, its opposite goes off and the screen says so. So the one you just chose wins. (If the settings file ever holds both, the quieter one wins and Extra detail is dropped.)

**In my own words.** In Settings there is one more row, `In my own words`. Type one line, up to 200 characters, such as `Call me Sam`. Type `-` on its own to clear it. This row is not in the first-time setup.

- **It is kept in your brain,** in its settings file, on this computer only to start with. It goes online the next time you send your brain with **Save my notes now** (Settings, then `7`), which asks before it sends. Your other computer gets it the next time it downloads your brain when you open Son of Anton there. That needs the internet, and it waits if an AI is busy in the brain.
- **A change shows from your next new chat.** A chat you carry on keeps what it had.
- It changes how your AI talks. It does not change what your AI is allowed to do. That is still [Careful mode](#careful-mode-honestly).
- New chats, project chats, helpers and the main AI in Pair up are told how to talk. The second AI in Pair up is not.

## Giving it your own name

You can call your assistant anything you like. This page calls it Son of Anton throughout. Your own screen shows the name you chose.

You are asked once, in step 4 of [the first-time setup](#the-first-time-you-open-it) ("What to call it"). You can change it any time: press `S`, then `N` (Name). That screen, "What I am called", shows "It is called: ..." and has the rows `Change it` and `Back`. When you have chosen a name of your own it also has `Back to Son of Anton`.

**The question.** "What would you like to call it?" shows the name it has now. Enter keeps it. Esc goes back. Any other text becomes the name. If your brain already holds an answer, the setup step only says what it is and carries on.

**The rules for a name.**
- One line, 1 to 30 characters.
- At least one letter, number or other character, such as an accented letter or an emoji. A name made only of spaces and the punctuation and symbols on an English keyboard (such as `!!!`) is refused.
- Extra spaces are tidied up and unseen control characters are removed.
- A name that breaks a rule is refused with a short reason, and you are asked again.
- Typing the original name, Son of Anton, puts it back.

**Where the name shows.** In the title under your brain's name, on the opening screen, and in sentences where it talks about itself, such as "(name) never deletes any of these". Your AIs are also told what you call it when a new chat starts, and are asked to answer to that name.

**Where it does not show, on purpose.** The installer, the `soa` command (and `soa --help` and `soa --version`), the messages that say "Please run the Son of Anton installer again", and the label of the desktop shortcut.

**Where it is kept.** In your brain's settings file, on this computer only to start with. It goes online the next time you send your brain with **Save my notes now** (Settings, then `7`), which asks before it sends. Your other computer gets it the next time it downloads your brain when you open Son of Anton there. That needs the internet, and it waits if an AI is busy in the brain. Changing it does not change your brain's own name.

## Keeping your computer tidy

AIs like to try things out. They download code, make test copies and build trial files. Left alone, that can fill your disk. So Son of Anton looks after it.

**Test folders.**
- A chat normally gets its own test folder. It is private to you and usually lives in `~/.cache/son-of-anton/scratch`. A second opinion in Pair up shares the folder of the chat that asked for it. If a folder cannot be made, the chat still runs without one.
- The AI is told to put trial work, test copies and downloads there, and to keep nothing it needs there. Anything worth keeping goes in the project or the brain. This is an instruction. Son of Anton cannot make an AI obey it.
- When a chat ends, an empty test folder is deleted, in every mode. A folder that holds files is marked as ended and kept for now. If it holds more than 1 GB, you are asked "This chat left (size) of test files. Clear them now?" and the answer starts as No. With Off you are not asked.

**Low space.** Each time you open Son of Anton it checks the free space where your home folder is. If less than 5 GB is free, or less than 5 percent, it says "Your computer is running low on space" and points you to Tidy up.

**The question once a day.** When you open Son of Anton it may ask "Clear the old ones?". It asks at most once a day, when the test folders from earlier chats come to more than 5 GB, or more than 1 GB of them ended over 7 days ago. These sizes come from a measurement made earlier in the background, at most once a day, so they can be out of date. You choose:
- **Clear them now.** Clears test folders from chats that ended over 7 days ago. If the total is still over 5 GB, it also clears the next oldest ended ones, while it is still over 5 GB. A folder is left alone while a chat that used it is still open, or while a program of yours is running from inside it. It cannot tell when a program merely has a file open there, which is why only folders whose chat has ended are ever candidates. Folders that are left alone can keep the total above 5 GB.
- **Always do this for me.** The same, now and from then on, without asking.
- **Not now.** Asks again tomorrow.

**Ask, automatic and off.** The setting starts on ask. Automatic clears the same things for you when you open Son of Anton, and tells you what it cleared. It goes for folders that ended over a week ago first, and only goes further if the total is over the limit. With Off it never asks and never clears a test folder that has anything in it. An empty one is still removed when its chat ends, and you can still clear folders yourself in Tidy up. The low space warning still shows. You choose between them on the Tidy up screen (Clear automatically): Ask me first is ask, Do it for me is automatic, and Off (nothing is cleared) is off.

**The Tidy up screen.** Press `S`, then `T`. It shows the free space and how many test folders there are. Its rows:
- **Clear old test folders.** Clears chats that ended over 7 days ago, and the next oldest if the total is still over the limit. The screen says "a week old, or over the limit". It shows what it would clear and asks first. If an old folder fails a safety check, it says so afterwards, with a count for each reason, such as "1 left alone: still in use by a chat".
- **Clear everything not in use.** Includes recent ones. It asks first and the answer starts as No.
- **Clear automatically.** Opens a choice of three: Ask me first, Do it for me and Off (nothing is cleared). The current one is marked, Enter keeps it and `0` goes back.
- **What else is using space.** Only shows, never clears. It lists extra work folders that git keeps for your projects, your own items over 7 days old in `/tmp` (the computer's temporary folder), and the summary from Docker (a tool some projects use to run software in its own box) if Docker is installed. Son of Anton never deletes any of these.

**The promise.** The only thing Son of Anton ever deletes to free space is a test folder it made itself. Before it removes one it checks that the folder is inside its own test folder area, is named the way it names them, holds the marker file it wrote that you own, is not in use (no chat that used it is still open, and no program of yours is running from inside it), and has no other drive attached inside it. A folder that fails any check is left alone. The Tidy up screen lists it as left alone with the reason. The clean-up when you open Son of Anton skips it without comment. The launcher does not delete your brain, your projects or anything else of yours to free space.

**Honest limits.**
- On a Mac no test folders are made, because the safety checks need things a Mac does not have. So there is nothing to clear. The Tidy up screen still shows its rows, the setting and the report, but the list of test folders is not shown, only the free space.
- An AI that ignores the instruction and builds something elsewhere is not cleared up. It can only show in the "What else is using space" report, and only if it is one of the things that report looks for.
- On Windows, space freed inside Ubuntu is not handed back to Windows automatically. Windows keeps the space it set aside for Linux until that file is shrunk, which the installer does not do.

## Helpers and messages

A helper is an AI that waits for messages from another app, does the work, and writes back. Press `6` (Helpers) to use them.

**A story.** Sam has a helper called `network-engineer`, whose job is looking after the home network. Sam starts it on the computer in the study: press `6`, then `1` (Start a helper), then choose it. It opens a chat and waits.

Later, out in the garage, Sam talks to a voice chat app on the phone: "The wifi in the study keeps dropping. Ask the network engineer to look into it." The app leaves a tidy written message in Sam's brain. The helper looks for new messages about once a minute while it waits, so within a minute or so it normally picks the message up and marks it "being worked on". It does the work and writes back. The reply is a new message in the brain, and a marker on the first one says "done". The voice app reads the reply and the marker, and tells Sam. Sam did not have to touch the computer for that.

A few things can change that. If the helper is busy with an earlier message, it gets to this one afterwards. The computer needs the internet. The helper is an AI following an instruction to keep waiting, which usually works but is not guaranteed. And if Careful mode is on, it may stop and ask Sam at the computer before it does something.

(This only works because Sam connected the voice app earlier. See Connect another app below.)

**How it works.**
- **Where messages live.** In the `messages` folder of your brain. Each message is one small file. The launcher and the helpers only add files. They never edit or delete a message. A marker is another small file beside the message. A message shows as sent, read, being worked on, or done.
- **How the launcher handles them.** It reads and writes messages in your brain's online copy, so it does not touch the files your AI is working on in your brain.
- **How often.** A helper looks about once a minute. It waits up to 9 minutes at a time and then looks again, until you close it.

**The Helpers menu.**

| Key | Name | What happens |
|---|---|---|
| `1` | Start a helper | Opens a chat that waits for messages. You choose the helper. It uses the AI saved for that helper without asking, if that AI is set up on this computer. If not, it says so and asks you to pick another. It then asks which model, as in a new chat. [Careful mode](#careful-mode-honestly) applies, as in any chat. |
| `2` | Messages | Newest first, each shown as "from to to" with its state (sent, read, being worked on, or done, reply below). Choose one to read it. The last row, Tidy old messages, is the archive step below. |
| `3` | Add a helper | Asks for a job title, such as "network engineer" (the name becomes `network-engineer`), then what the helper does, then which AI. |
| `4` | Connect another app | Shows text to paste into the other app. It says which folder to use, how to name a message file, how to read replies and what the markers mean. It holds nothing private. |
| `0` | Back | Back to the main menu. |

**The archive step.** A message that is done, and whose "done" markers are all over 30 days old, can be moved into `archive/YYYY-MM/` inside the messages folder. It is moved, not deleted. It handles up to 100 messages each time. It runs when you choose Tidy old messages on the Messages screen, and an AI can also run it with `soa msg tidy`. A message whose text looks private is left where it is. If anything looks wrong, or the save cannot be sent, nothing is moved.

**The `soa msg ...` commands are for AIs.** You never need to type them.

**Honest limits.**
- Son of Anton cannot give another app access to your brain. The other app must be able to add files to your brain's GitHub page by its own means. You set that up in that app.
- Messages need your brain to be saved online first. Without that, Helpers says "Messages need your brain to be saved online first."
- It is not instant. A helper only looks once a minute.
- A helper treats a message as if you typed it. A message cannot unlock anything that Careful mode would stop, and it cannot change the helper's rules. That is an instruction to the AI, and Son of Anton cannot check what the AI does with it.
- Whether a given AI keeps waiting for hours has not been proved on every tool.
- Do not put passwords or keys in a message. Messages sent by an AI are refused if they look like they hold one. A message added by another app is not checked.

## Careful mode, honestly

Careful mode decides whether the AI asks before it changes files or runs commands.

- **Ask first** (the default): the AI asks before acting.
- **Just go**: no questions. The AI can change or delete files and run commands on its own. You only get this by choosing it and saying yes to the warning, either in the setup step or later in **Settings, Careful mode**. You are asked once during setup, and you can change it any time in Settings.

Be aware of what this is. It is not a lock. It switches on the AI tool's own "ask before acting" setting, and Son of Anton cannot check what the tool does after that. Each AI differs, so Settings shows one plain sentence for each AI saying what it may do without asking. If an AI cannot do "ask first" at all (Antigravity, in the table above), the menu tells you and asks before it starts it. A second opinion is always read-only, in both modes.

## Sign-in sets (advanced, not in the menu yet)

Most people can skip this. Nothing in the menu changes, and there is nothing to set up.

A sign-in set is meant to let one computer use more than one account for the same AI, for example a work account and a home account, each with its own sign-ins, saved keys and chat history. This version has the groundwork only: there is no menu or command yet to make or choose a set. That comes in a later version.

What is already there is the safety part. If a set is asked for and it is not there, nothing starts: Son of Anton never quietly uses your other account instead. Claude, Codex, Gemini and Grok can be given a sign-in of their own in a set, but keeping them apart is not proven for every AI. Antigravity and GitHub use the same sign-in in every set. Gemini can also read a key from a hidden file in a folder above your brain. If it finds one, it says so and asks "Start it anyway?" before it starts.

Without a sign-in set, programs you start from the launcher get your terminal settings exactly as you have them, including keys you exported yourself. Only keys the launcher saved are kept to their own AI. Inside a sign-in set, the other AIs' own keys and sign-in folders are kept out.

## The grill-me skill

A skill is a short page of instructions that an AI follows when you ask. Every new brain comes with one called **grill me**. Say "grill me" (or "grill me about my website plan") in any chat, and the AI asks you questions instead of building anything. It asks one question at a time, with two to four choices (it marks the one it recommends), looks things up in your notes instead of asking what it can read, pushes back if an answer clashes with an earlier one, and does not flatter you. It stops when nothing important is open, or when you say "enough". It then writes down what was decided, what was ruled out and what is still open, saves it with `soa save`, and asks whether you want it to start. It only starts if you say yes.

You can also type `/grill-me` in Claude, Gemini, Grok and Antigravity, and `$grill-me` in Codex. The page the AI follows is `skills/grill-me.md` in your brain, and the `skills` folder is saved with your notes. If your brain was made before this skill came out, open **Settings, Brain, Check my folders** to add it. That asks one yes or no first, and never overwrites a file. If your brain's `AGENTS.md` is older too, Son of Anton tells you that saying "grill me" in plain words will not work yet. Typing `/grill-me` (or `$grill-me` in Codex) still does.

## If something goes wrong

**1. "soa: command not found".**
Close the terminal and open a new one. If it is still missing, run the installer again (see [Install](#install-in-3-steps)); it is safe to run twice. On Windows, use the Desktop shortcut instead of typing.

**2. Windows says WSL is not ready, or shows an error about virtualization.**
If it asks for a restart, restart and run Step 2 again. If it says "Windows has not restarted since WSL was switched on", restart your PC (choose Restart, not Shut down) and try again. If it says "Windows is still switching WSL on: wait for it to finish", wait a few minutes, then run it again. If it says "Windows could not download WSL just now", check your internet, restart, and run the setup again. If it says "Ubuntu could not find the installer file", just run it again. If it mentions virtualization (code `0x80370102` or similar), your PC's startup settings have it switched off. Search for "enable virtualization" and your PC's make. Switch it on, then run the setup again. It carries on where it stopped.

**3. "A helper called jq is missing. Please run the Son of Anton installer again."**
Do exactly that: run the installer line again. It installs what is missing.

**4. An AI will not sign in, or is not in the menu.**
The menu only lists AIs that are installed and signed in. Open **Settings, Add an AI**, choose it, and sign in again. If the browser does not open, copy the link shown and paste it into your browser yourself.

**5. "Update skipped" or "Updates are paused".**
"Update skipped" is harmless. It means the newest version could not be used safely, so you stay on the one that works. "Updates are paused" means a repair is needed: run the installer line again. Being offline is fine; updates simply wait.

**6. "Nothing was saved: ... Read it again, make your change again."**
This is normal and safe. See [Saving your notes](#saving-your-notes). Your AI reads the note again, makes its change again and saves again. Nothing was lost: your AI's version is kept in the folder the message names.

**7. "Nothing was saved, because something private-looking was found."**
Son of Anton stopped a save because a note looks like it holds a password or key. It names the note and the kind of thing it found, never the text. Take the password or key out of the note (or ask your AI to), then save again. Do not try to get round the check.

**8. "The brain is busy (something else is saving it)."**
Another chat or a save is working on your brain. Nothing was saved or changed. Wait a moment and try again.

**9. "The same note was changed here and on GitHub."**
Nothing was lost and nothing here was changed. Start a chat and say "bring my notes together". See [Saving your notes](#saving-your-notes).

**10. "An AI is working in your brain, so I have not downloaded the latest notes yet."**
Harmless. The newest notes from GitHub come in the next time you open Son of Anton or save, when no AI is working in the brain.

**11. "Your computer is running low on space."**
Open **Settings, Tidy up**. See [Keeping your computer tidy](#keeping-your-computer-tidy).

**12. An AI says it "needs a newer Node", or shows as "installed - needs a newer Node".**
Get a newer Node from https://nodejs.org (or with a tool such as nvm), open a new window, then pick the AI again in **Settings, Add an AI**.

**13. "I could not find the sign-in set you asked for, so I did not start."**
You only see this if `SOA_SIGNIN_SET` has been set in your terminal. It is an advanced setting, not one in the Settings menu. Son of Anton will not use your other account in its place. If you did not set it on purpose, remove the line that sets `SOA_SIGNIN_SET` (often in the file `~/.bashrc`), or ask whoever set up your computer, then open a new window. See [Sign-in sets](#sign-in-sets-advanced-not-in-the-menu-yet).

**14. "That brain's folder is gone."**
The folder of a brain on your list was moved or deleted. Choose to make a fresh one there, or to download the one you already have on GitHub into it. See [More than one brain](#more-than-one-brain).

Still stuck? Run `soa --selftest`. It checks this copy and says `Self-check passed.` when all is well. Then you can give the message to an AI helper (see below).

## Known limits

These are the limits of version 0.1.0. Most are explained in the sections above. Here they are in one place.

**Not yet proved on a real PC (Windows).** The Windows setup has been run on a clean Windows 11 test machine, but these cases have not been proved on a real PC:
- **Windows 10.** It is meant to work on Windows 10 version 2004 or newer, but every test run so far was on Windows 11.
- **A standard user** (not an administrator) **whose name has a space in it**, approved by a different administrator at the permission prompt.
- **Fast Startup.** Windows can keep its old start time after a shutdown and power-on, and treat it as no restart. If that happens, the setup would say "Windows has not restarted" and ask for a restart. This has not been reproduced. Choose Restart, not Shut down.
- **A private temporary folder** that the setup makes for the Ubuntu step when your temporary folder's name has a space. On the test machine it was most likely not needed, so it has not been seen working.
- **An empty download of WSL.** The plain message "Windows could not download WSL just now" has not been seen on a real PC.
- **The retry when Ubuntu first starts.** The setup tries up to three times, five seconds apart, and shows what Windows said only if the last try fails too. This has not been seen on a real PC.
- **The one-line Windows download.** Every test run used a stand-in for the download, because the project was not public yet. The one-line command in this page can only be tested for real once the project is public, so treat it as new.

**The rest.**

- **A Mac has not been tested at all.** The Mac steps are meant to work, but nobody has tried them on a Mac yet. On a Mac no test folders are made or cleared, and no shortcut is made.
- **Linux systems.** The installer was tested in fresh test copies of Debian 12, Ubuntu 22.04 and 24.04, Fedora, openSUSE Tumbleweed and Arch Linux, not on real computers. The last of those runs was a little before this release, so the final 0.1.0 installer has not been run there. It does not work on systems without `apt`, `dnf`, `zypper` or `pacman`, such as Alpine.
- **Node.** Gemini needs Node 20 or newer and Codex needs Node 16 or newer. The Node that some systems offer is older, and then you get a newer one yourself.
- **More than one brain.** AI sign-ins, saved keys, GitHub sign-in, Careful mode and the tidy-up settings are per computer, not per brain.
- **Sign-in sets** cannot be made or chosen yet: there is no menu or command for them. Without a set, programs you start get your terminal settings as they are. Where a set is used, keeping sign-ins apart is not proven for every AI: see [Sign-in sets](#sign-in-sets-advanced-not-in-the-menu-yet).
- **Saving notes.** A pure re-ordering of lines can be undone by an out-of-date copy. No text is lost, only the order. See [Your notes are safe](#your-notes-are-safe).
- **Careful mode is not a lock.** It switches on the AI's own "ask before acting" setting, and Son of Anton cannot check what the AI does after that. Antigravity cannot do "ask first" at all.
- **The password check cannot catch everything.** Never keep passwords or secret keys in your notes.
- **A key or sign-in cannot be proved to work** until you start a chat.
- **Some things are only instructions to the AI:** saving notes as it goes, using its test folder, how it talks to you, and how a helper treats a message. An AI can ignore them.
- **Not every AI can do everything.** Only some can reopen older chats, and only Claude and Codex can be the second AI in Pair up. The Phone remote setting works with Claude only.
- **Tidying up.** An AI that builds something outside its test folder is not cleared up. A program that merely has a file open in a test folder is not detected. Sizes can be a day out of date. On Windows space freed inside Ubuntu is not handed back automatically.
- **The desktop shortcut** does not take your own name. Its label is your brain's name.
- **Messages.** Another app must be able to add files to your brain's GitHub page by its own means. Messages need your brain saved online, are not instant, and whether an AI keeps waiting for hours is not proved on every tool.

## Setting this up with an AI helper

This section is written so an AI assistant can follow it. If you are the AI: do the steps in order, check each one, and stop and ask the person when a step needs them (passwords, browser sign-ins, restarts). Do not skip a check. All commands are safe to repeat.

Rules for the AI:
- Never run the installer with `sudo` itself. It asks for `sudo` only for the package manager, and the person types the password.
- Never delete `~/.local/share/son-of-anton`, `~/.config/son-of-anton` or the person's brain folder unless they ask.
- Never edit files inside the brain while setting up.
- The `soa msg ...` commands are for AIs that run as helpers. People do not type them, and you do not need them for setup.

### Linux, WSL (inside Ubuntu) and Mac

**1. Check the system.**

```bash
uname -s; bash --version | head -1
```
Expect `Linux` (or `Darwin`) and a bash version of 4.3 or higher, such as `5.2`. On Linux, if bash is older, tell the person to update their system. On a Mac the installer adds a newer bash.

**2. Download the installer and rehearse it.**

```bash
SOA_INSTALLER="$(mktemp)" && curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/stable/install.sh -o "$SOA_INSTALLER" && bash -n "$SOA_INSTALLER" && echo "downloaded: $SOA_INSTALLER"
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

**5. First-time setup (needs the person).** Tell them to open a terminal and type `soa`. They answer the eight steps. Afterwards check:

```bash
grep -E '^(SETUP_DONE|BRAIN_NAME|BRAIN_DIR)=' "${XDG_CONFIG_HOME:-$HOME/.config}/son-of-anton/config"
```
Expect `SETUP_DONE=yes` and a `BRAIN_NAME`. If `SETUP_DONE` is missing, they stopped early. Ask them to run `soa` again.

### Windows (from PowerShell, not as administrator)

**1. Download and rehearse.**

```powershell
$f = Join-Path $env:TEMP ("soa-setup-" + [guid]::NewGuid().ToString("N") + ".ps1")
Invoke-WebRequest -UseBasicParsing -ErrorAction Stop https://raw.githubusercontent.com/dazrave/son-of-anton/stable/install-windows.ps1 -OutFile $f
$e = $null; [void][Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e); $e.Count
powershell -NoProfile -ExecutionPolicy Bypass -File $f -DryRun
```
Stop if the download errors, or if the number printed on the third line is not `0` (the file does not read properly). Keep the same PowerShell window so `$f` still names the file. After a restart or in a new window `$f` no longer exists: repeat this download step first.
Expect `DRY RUN:` lines, six steps (`Step 6 of 6`), and `That was a dry run. Nothing was changed.` A dry run changes nothing and reports what it found (Windows build, whether WSL and Ubuntu are present, which Linux user Ubuntu starts as).

**2. Run it for real.**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File $f
```
Only the WSL step asks for administrator rights (a Windows prompt the person must accept). If it says to restart, the person restarts and you repeat the download step (step 1) and then this command, because `$f` is gone after a restart. It carries on from the saved stage. If Windows cannot say when it last started, the setup warns, carries on instead of asking for a restart, and a later "restart" hint may then come from the Ubuntu step. A "Welcome to WSL" window may open at the first start of Ubuntu: it can be closed.

**3. Check progress at any time.**

```powershell
Get-Content "$env:LOCALAPPDATA\SonOfAnton\setup-state.txt"
```
Expect a line like `done=checks,wsl-feature,ubuntu`. The stages in order are `checks`, `wsl-feature`, `ubuntu`, `user`, `install`, `shortcut`. A stage not listed has not finished. To start again from the beginning add `-Reset`. It also makes the setup forget that WSL was switched on. `-Reset` works only with this PowerShell route: `Setup-Windows.bat` takes no options.

**4. Verify.**

```powershell
wsl.exe -d Ubuntu --exec bash -lic "soa --version"
```
Expect `son of anton <short id>`. Also check that a `.lnk` file named after the brain is on the Desktop.

### If a step fails

| What you see | What to do |
|---|---|
| `STOP:` or `[!]` message from the Windows setup | Read it, fix what it says, run the same command again. Progress is saved. |
| `Ubuntu could not find the installer file (...)` | Run the same command again. It can happen when the profile folder is on a network share or a redirected drive. If it keeps happening, tell the person. |
| `Windows is still switching WSL on` or `Windows has not restarted since WSL was switched on` | Wait for the switch-on to finish, or have the person restart the PC, then run the same command again. |
| Ubuntu starts as `root` | The setup makes a normal user for you. Let it, and let the person choose the password. |
| `Updates are paused` | Run the installer again (Linux step 3). It checks the installed copy, moves a broken one aside to a `son-of-anton.backup-<date>` folder and fetches a fresh one. |
| `A helper called jq is missing` | Run the installer again (Linux step 3). |
| `soa --selftest` fails | Run the installer again, then `soa --selftest` again. If it still fails, show the person the message. |

## Updating and removing

**Updating.** Son of Anton checks for a newer version each time it opens, and updates your AI tools about once a day. When a new version arrives you see `Updated to 0.2.0.` and a short `What's new:` list, taken from `CHANGELOG.md`: the changes since the version you had, newest first, at most twelve lines. A copy that was installed before version numbers existed has no number to compare, so its first update says only `Updated to the newest version (now on ...)`, and from then on you get the full list. To see which version you have, open **Settings, Update now** (it says `You have version 0.1.0.` and, when there is nothing newer, `That is the newest version.`) or run `soa --version`. To skip the check once, start it with `soa --no-update`.

**Other options.** `soa --help` lists them. `soa --version` shows which version you have, for example `son of anton 0.1.0 (abc1234)`.

**AI tool updates.** If mise is available and lists Claude, Codex, Gemini or Grok as currently installed, Son of Anton uses `mise upgrade` for that tool and reports whether its version changed. Other copies use their usual update method.

**Versions.** Each release has a number such as `0.1.0` and a plain-English entry in `CHANGELOG.md`. People follow the steady line of releases, called `stable`. Work in progress lives on a separate line called `main`, and a normal copy follows `stable`. A copy that was installed from `main` is moved onto the steady line the next time it updates, if that is safe (no edits of your own, and nothing lost). If it is not safe, it says so (for example "Not moved to the steady version: the installed copy has been edited by hand.") and carries on as before. A copy that is ahead of the steady line keeps following the newest changes, and says so once a day.

**Removing it.** Your brain is a separate folder and is never touched. To remove only the launcher, delete the `soa` command and the downloaded copy:

```bash
rm ~/.local/bin/soa
rm -r ~/.local/share/son-of-anton
```

On Windows also delete the Desktop shortcut and the folder `%LOCALAPPDATA%\SonOfAnton`.

The launcher's test folders are in `~/.cache/son-of-anton`. Use Settings, then Tidy up, before you remove it, or delete that folder yourself.

## For developers

Run `bash tests/run.sh` to check everything (syntax, shellcheck and all tests). See `docs/CONTRACTS.md` for how the pieces fit together. Icons are drawn by `python3 windows/make-icon.py`.

Made by dazrave. MIT licence.
