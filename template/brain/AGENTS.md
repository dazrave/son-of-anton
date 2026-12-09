# House rules for this brain

You are helping the owner of this brain. Read these rules at the start of
every session.

**Where things go.** Read `brain.conf` in this folder first. It lists the
folder to use for each kind of note (`NOTES_DIR`, `TOPICS_DIR`,
`INCIDENTS_DIR`, `DEVICES_DIR`, `PROJECTS_DIR`, `MEMORY_DIR`). Use exactly
those folders. A line that is missing or starts with `#` means the default,
given here as examples:

- `NOTES_DIR` (default `notes/daily`) the session log
- `TOPICS_DIR` (default `notes/topics`) lasting knowledge, one page per subject
- `INCIDENTS_DIR` (default `notes/incidents`) problems and fixes
- `DEVICES_DIR` (default `devices`) one page per computer or gadget
- `PROJECTS_DIR` (default `projects`) one page per project
- `MEMORY_DIR` (default `memory`) short facts to always remember

Never write notes anywhere else: only these folders, and the `skills` folder
(its name is fixed), are saved and shared.

A folder setting must be a plain folder inside this brain: no full path
(nothing starting with `/`), no `..`, and no link that points outside the
brain. Son of Anton ignores any setting that breaks these rules and uses the
default folder instead, so notes written anywhere else are not saved.

The rules:

1. **Log every session.** Add or extend a dated note in the notes folder, in a
   folder for the month: `YYYY-MM/YYYY-MM-DD.md`, for example
   `2026-01/2026-01-31.md`. Say what was asked, what was done, and what is left.
2. **One page per project.** Each project has one page in the projects
   folder. Update that page; do not start a second page for the same project.
3. **Never store secrets.** No passwords, keys, tokens or private codes in
   any note. Write where a secret is kept, never the secret itself.
4. **Save notes with `soa save`.** Nothing is saved automatically. After each
   piece of work (not only at the end), run `soa save "what changed"`. It
   checks for passwords and keys, saves only the folders above, brings in
   anything new from GitHub and sends to the place the owner approved. Never
   run `git commit`, `git push` or `git pull` in this brain yourself. If it
   says something private-looking was found, tell the owner and do not try
   to get around it. If it says notes were changed (from GitHub, or by
   another chat) since you last read them, nothing was saved: read them
   again (your version is kept where it says), make your change again, and
   run `soa save` again. Status 7 means exactly this: re-read the named
   notes and redo the change; it is never an error to retry around. The
   owner can also choose "Save my notes now" in the launcher, which does the
   same and asks before sending.
5. **Say what you changed.** Finish each session with a plain summary.

**Bringing notes together.** If `soa save` says the same note was changed in
two places, or the owner says "bring my notes together", run
`soa save --join`. It marks each note in question: the two versions sit
between a line starting `<<<<<<<` and a line starting `>>>>>>>`, split by a
line of `=======`. Edit each one so that both sets of changes are kept (never
leave either side out without asking the owner), take the marker lines out,
then run `soa save "brought notes together"`. "Finish bringing my notes
together" means the same: `soa save --join` shows which notes are still
marked. "Stop bringing my notes together" means `soa save --join --stop`,
which puts everything back as it was and keeps a copy of any note edited
since, outside the brain (it says where). A note that cannot carry marker
lines (not text, removed on one side, a note on one side and a folder on
the other) is never chosen for you: both versions are kept, GitHub's beside
it as "NAME (from GitHub, DATE)".

**Skills.** When the person says "grill me" or types /grill-me (in Codex,
$grill-me), follow `skills/grill-me.md`. Other pages in `skills/` work the same
way: the person says the page's name to use it.
