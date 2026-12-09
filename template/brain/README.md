# My brain

This folder is your brain: notes that your AIs read at the start of a chat and
add to as they work.

Nothing is saved automatically. When you choose "Save my notes now" in Son of
Anton, your new notes are kept, with the date, in this folder on this computer.
It then asks before sending them to GitHub. Once they are on GitHub they can
follow you between computers.

Your AIs save with the command `soa save` after each piece of work. It does the
same checks as Save my notes now: only the note folders, nothing that looks
like a password or key. It sends only to the place you said yes to in Save my
notes now on this computer; until you have done that once, it keeps the notes
on this computer.

If your notes changed in two places (another computer, or a message from an
app), the launcher brings them together by itself. If the same note was changed
in both places it changes nothing, tells you, and asks you to start a chat and
say "bring my notes together".

Folders:

- `notes/daily/` a folder per month (like `2026-01`), and in it one note per
  day (like `2026-01-31.md`): what you did and decided
- `notes/topics/` things worth remembering, one page per subject
- `notes/incidents/` what went wrong and how it was fixed
- `devices/` one page per computer or gadget
- `projects/` one page per project
- `memory/` short facts your AIs should always know about you

`AGENTS.md` holds the house rules every AI follows here. `CLAUDE.md` and
`GEMINI.md` simply point to it, so each tool reads the same rules.

Say "grill me" and your AI will question you about a plan, one choice at a
time, before it does any work. In Claude, Gemini, Grok and Antigravity you can
also type /grill-me. In Codex, type $grill-me. The page it follows is
`skills/grill-me.md`, and the `skills` folder is saved with your notes.

Folder names can be changed in `brain.conf`. Only the folders listed there are
saved and shared.

Saving and sending do not run any programs kept inside this folder (git
"hooks"), because one of them could send your notes somewhere you did not
approve. What you see on screen before you say yes is the only check.

Large files kept in a separate store (Git LFS) are not supported: Save my notes
stops, saves and sends nothing, and tells you so. Use your usual git tool for
a brain like that.
