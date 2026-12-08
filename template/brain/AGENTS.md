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
4. **Save notes before finishing.** Nothing is saved automatically. Before you
   end a session, tell the owner to choose "Save my notes now" in Son of
   Anton. That saves today's notes on this computer and then offers to send
   them to GitHub.
5. **Say what you changed.** Finish each session with a plain summary.

**Skills.** When the person says "grill me" or types /grill-me (in Codex,
$grill-me), follow `skills/grill-me.md`. Other pages in `skills/` work the same
way: the person says the page's name to use it.
