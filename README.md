# Son of Anton

Son of Anton is a friendly menu for AI helpers such as Claude and Codex. You pick a chat, it starts the AI inside your **brain**: a folder of your notes, kept safe with git (a tool that remembers every version of your files).

You do not need to know how to use a terminal. This page walks you through it, one step at a time.

**An early version.** This is an early first version of Son of Anton. It has automated tests, but most of them use stand-ins for the real AI tools and for Windows, so it has not yet been proven on many real computers or with every kind of account. It has not been tried on a Mac at all. If something breaks, please tell us on the [Issues page](https://github.com/dazrave/son-of-anton/issues).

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
7. [Adding a project](#adding-a-project)
8. [Pair up: a second opinion](#pair-up-a-second-opinion)
9. [How your AI talks](#how-your-ai-talks)
10. [Giving it your own name](#giving-it-your-own-name)
11. [Keeping your computer tidy](#keeping-your-computer-tidy)
12. [Helpers and messages](#helpers-and-messages)
13. [Careful mode, honestly](#careful-mode-honestly)
14. [If something goes wrong](#if-something-goes-wrong)
15. [Known limits](#known-limits)
16. [Setting this up with an AI helper](#setting-this-up-with-an-ai-helper)
17. [Updating and removing](#updating-and-removing)

## Install in 3 steps

### On Windows

Son of Anton runs inside Ubuntu (a free version of Linux that Windows can run for you). The setup does all of that for you. You need Windows 10 or 11 and an internet connection.

**Step 1. Open PowerShell.**
Press the Windows key, type `PowerShell`, press Enter.
You should see a window with a blinking cursor. Do not choose "Run as administrator". The setup asks for permission itself, only when it needs it.

**Step 2. Paste this line and press Enter.**
(In PowerShell, right-click inside the window to paste.)

```powershell
$f = Join-Path $env:TEMP ("soa-setup-" + [guid]::NewGuid().ToString("N") + ".ps1"); try { Invoke-WebRequest -UseBasicParsing -ErrorAction Stop https://raw.githubusercontent.com/dazrave/son-of-anton/stable/install-windows.ps1 -OutFile $f; $e = $null; [void][Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e); if ($e.Count -gt 0) { throw "The download looks cut off." }; powershell -NoProfile -ExecutionPolicy Bypass -File $f } catch { Write-Host "Setup could not start: $_" }
```

It downloads the setup to a fresh file and checks that the file reads properly before it runs it. That check cannot tell if the last few lines are missing. Later, the Linux installer it fetches must end with its end marker, or the setup stops and says "The installer file looks cut off". If the download fails you see `Setup could not start` and nothing runs.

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
f="$(mktemp)" && curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/stable/install.sh -o "$f" && bash -n "$f" && bash "$f"; rm -f "$f"
```

You should see `Son of Anton: installer`, then a list of small helpers it wants to install, then `Go ahead? [Y/n]`.

**Step 3. Press Enter to say yes, then follow the screens.**
- If it asks for your password, type it and press Enter. Nothing shows while you type. That is normal.
- When it finishes it opens Son of Anton and starts [the first-time setup](#the-first-time-you-open-it).

The line downloads the installer to a fresh file and checks that the file reads properly before it runs it. A download that was cut short never runs a partial install. Depending on where it was cut, the installer either stops and says it looks cut off, or does nothing at all and says nothing. If nothing seems to happen, download it again.

If `curl` is not found, run `sudo apt install curl` (or the same with your system's installer) and try Step 2 again.

### On a Mac

The same one line as Linux works in the Terminal app. It needs [Homebrew](https://brew.sh) (the Mac app installer) and will add a newer `bash`, because the one that comes with a Mac is too old. It is meant to work on a Mac, but it has not been tested on one yet.

### What the installer does

It tells you what it will install, and asks first. Only what is missing is installed: git, curl, jq (a small helper that reads the AI's replies) and the GitHub tool. On a fresh Debian, Ubuntu, Fedora or openSUSE system the installer follows GitHub's own instructions for the GitHub tool. It never changes a set-up that is already there: if it finds any trace of one at all, even one left by an earlier run that was cut short, it changes nothing, tells you, and points you to GitHub's own instructions (everything else still installs; linking GitHub just will not work until you add the tool). Looking for a trace only reads files. On Arch the GitHub tool comes from Arch's community-supported package, and on a Mac from Homebrew. Some AIs also need Node (a program that runs them). You do not need to think about that: when you add an AI that needs it, Son of Anton offers to install Node for you and asks first. It downloads Son of Anton into `~/.local/share/son-of-anton` and makes the `soa` command.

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

1. **Your name.** Used to label the notes you save.
2. **GitHub.** A website that keeps a safe copy of your notes. A browser window opens for you to sign in. Skip it if you do not want that yet.
3. **Your brain.** Link one you already have, or make a new one. See [Your brain](#your-brain).
4. **What to call it.** Give your assistant a name of your own, or keep Son of Anton. See [Giving it your own name](#giving-it-your-own-name).
5. **How your AI talks.** Choose how your AI speaks to you: plain, short, in detail and so on. "Plain English" starts switched on. Press Enter when you are happy. If you have no brain yet, this step waits and you can do it later in Settings. See [How your AI talks](#how-your-ai-talks).
6. **Your first AI.** Install one and sign in. See [Adding an AI](#adding-an-ai).
7. **How careful.** Choose whether the AI asks before it acts. See [Careful mode, honestly](#careful-mode-honestly).
8. **A shortcut.** On Linux, an entry in your apps menu named after your brain. On Windows this step does nothing: the Windows setup makes your Desktop shortcut after this first-time setup finishes.

You only do this once.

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

**Saving as you go.** Every AI is told to save its notes and send them online after each piece of work, not only at the end of the chat. That is an instruction to the AI, and Son of Anton cannot make it obey. Use **Save my notes now** if you want to be sure.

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

## Known limits

All of these are explained in the sections above. Here they are in one place.

- **A Mac has not been tested at all.** The Mac steps are meant to work, but nobody has tried them on a Mac yet. On a Mac no test folders are made or cleared.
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

**Updating.** Son of Anton checks for a newer version each time it opens, and updates your AI tools about once a day. When a new version arrives you see `Updated to 0.2.0.` and a short `What's new:` list. To see which version you have, open **Settings, Update now** (it says `You have version 0.1.0.` and, when there is nothing newer, `That is the newest version.`) or run `soa --version`. To skip the check once, start it with `soa --no-update`.

**Other options.** `soa --help` lists them. `soa --version` shows which version you have, for example `son of anton 0.1.0 (abc1234)`.

**Versions.** Each release has a number such as `0.1.0` and a plain-English entry in `CHANGELOG.md`. People follow the steady line of releases, called `stable`. Work in progress lives on a separate line called `main`, and a normal copy only gets it once it has been released. A copy that was installed from `main` is moved onto the steady line the next time it updates, if that is safe (no edits of your own, and nothing lost). If it is not safe, it says so. A copy that is ahead of the steady line keeps following the newest changes, and says so once a day.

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
