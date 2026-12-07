# Son of Anton: contracts for every lane

Wave 1 ("Core") fixes the names below. Wave 2 lanes build against them and
may not change them; if a contract is wrong, raise it with the planner rather
than editing core files. Everything here is tested in `tests/`.

## 1. Ground rules (all code)

- bash 4.3 or later (`bin/soa` refuses older). Pure bash UI; no `gum`.
- Commands are **bash arrays end to end**. No `eval`, no `bash -c "$string"`,
  no command strings in config. The one place text is produced for another
  program to run is `cmd_to_text` (for an AI lead), and it quotes every word.
- Config and `brain.conf` are parsed as `KEY=value`, never `source`d.
- Functions under ~50 lines; files 200-400 lines typical.
- Wording shown to people: plain English, short lines, one question at a
  time, every prompt has a default on Enter and a way back (`0`, Esc, or end
  of input).
- Results come back in globals, never by printing and capturing, when a
  function reads the keyboard (capturing would hide the screen):
  `UI_CHOICE`, `UI_ANSWER`, `UI_KEY`, `SOA_AI`, `SOA_MODEL`, `SOA_ARGS`,
  `SOA_CMD`, `SOA_CMD_CWD`, `TSV_FIELDS`.
- Return codes for screen functions: `0` done, `1` not done / skipped /
  backed out, `SOA_BACK` (10) "go back one step" (wizard steps only), `75`
  lock busy, `124` time limit hit.
- Tests: `tests/test_<area>*.sh`, sourcing `tests/helpers.sh`; throwaway
  `HOME`; stub AIs in `tests/stubs/` (`claude`, `codex`) log `BIN=`, `CWD=`,
  one `ARG=` per argument, then `END` to `$STUB_LOG`. Never start a real AI,
  never run a real installer, never touch the network. `bash -n` and
  `shellcheck` clean (`tests/run.sh` runs both).

## 2. Loading and file ownership

`lib/load.sh` sources, in order: `config state ui ui-input ui-intro
providers sessions chats remote self-update setup menu`, then `stubs.sh`,
then each lane file **if it exists**: `setup-ai setup-github brain projects
pair setup-shortcut`. Lane files therefore replace the "coming soon" stubs
by defining the same function names. Lanes never edit `stubs.sh`; the
integrator deletes each stub after its lane merges. `lib/selftest.sh` is
loaded by `bin/soa` only.

| Lane | Owns (only these) |
|---|---|
| Core (wave 1) | `bin/soa`, every `lib/*.sh` not listed below, `providers/claude.sh`, `providers/codex.sh`, `briefs/solo.md`, `tests/run.sh`, `tests/helpers.sh`, `tests/stubs/`, core `tests/test_*.sh`, CI |
| 2a | `providers/gemini.sh`, `providers/grok.sh`, `lib/setup-ai.sh`, `tests/test_setup_ai*.sh`, `tests/test_provider_gemini*.sh`, `tests/test_provider_grok*.sh`, extra stubs `tests/stubs/gemini`, `tests/stubs/grok` |
| 2b | `lib/brain.sh`, `lib/setup-github.sh`, `template/brain/`, `tests/test_brain*.sh`, `tests/test_github*.sh`, stub `tests/stubs/gh` |
| 2c | `lib/projects.sh`, `lib/pair.sh`, `briefs/` (except `solo.md`), `tests/test_projects*.sh`, `tests/test_pair*.sh` (not `test_pair_proof.sh`) |
| 2d | `install.sh`, `install-windows.ps1`, `Setup-Windows.bat`, `windows/`, `linux/`, `README.md`, `lib/setup-shortcut.sh`, `tests/test_install*.sh` |

New core helpers a lane needs: ask the integrator; do not add them to core
files from a lane branch.

## 3. Providers (one file per AI)

`providers/<id>.sh`, where `<id>` matches `[a-z0-9-]+`. The file only
defines functions named `prov_<id>_<name>`; it must not run anything when
sourced. Adding an AI = adding one file. A second account of the same AI
later = a second file (for example `claude-work.sh`) whose functions set
that tool's own config-folder variable; nothing in core assumes one file
per binary.

### 3.1 Required functions (`SOA_PROVIDER_FUNCS`; `--selftest` checks them)

| Function | Arguments | Does |
|---|---|---|
| `label` | | Prints the short name, e.g. `Claude`. |
| `about` | | Prints one line, e.g. `Claude Code by Anthropic`. |
| `caps` | | Prints the supported capabilities, space separated, from: `new carry_on older_chats one_shot careful remote`. Only list what was verified. The menu hides what is missing. |
| `process_names` | | Prints process names (`/proc/*/comm`) the tool runs as; used by `ai_active_in`. |
| `installed` | | Status 0 if the command is on `PATH`. No output. |
| `install` | | Installs with the vendor's official method. Interactive output allowed. Status 0 on success. |
| `signed_in` | | Status 0 if signed in. Must not open a browser or prompt. |
| `sign_in` | | Starts the vendor's sign-in (may open a browser). Status 0 on success. |
| `update` | | Updates the tool. Status 0 on success. Called with a 300 s limit. |
| `models` | | Prints `id\|Label\|note` lines. First line is the default. An empty id means "no model flag" (the account's usual model). |
| `builder_model` | | Prints the cheaper model id used for one-shot builders. |
| `careful_args` | `MODE USE` | Sets `SOA_ARGS` (array). `MODE` = `ask`\|`go`; `USE` = `new`\|`resume`\|`carry_on`\|`one_shot`. Status 1 on anything else. |
| `command` | `ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]` | Sets `SOA_CMD` (array, first word is the executable) and `SOA_CMD_CWD` (folder to run in). See 3.3. |
| `new_chat_id` | | Prints an id to pass as `CHAT_ID` for a new chat if the tool lets the caller choose one; prints an empty line if the tool picks its own. |
| `list_chats` | `DIR` | Prints `id<TAB>epoch<TAB>title`, newest first, for chats the tool kept for `DIR`. Titles: one line, no tab or `\|`, at most 60 characters. |
| `chat_since` | `DIR EPOCH` | Prints the id of the newest chat in `DIR` changed at or after `EPOCH` (empty if none). Lets the launcher learn ids the tool chose. |

Optional:

| Function | Arguments | Does |
|---|---|---|
| `remote_args` | `NAME` | Only with capability `remote`. Sets `SOA_ARGS` to the flags that let a phone follow the chat. |
| `available` | | Lane 2a may add this to a provider whose official CLI could not be verified: status 1 = "not available yet" (shown greyed in Add an AI, never installed). Absent = available. |

### 3.2 `command` actions

| `ACTION` | Meaning | `CHAT_ID` | `PROMPT` |
|---|---|---|---|
| `new` | new interactive chat | optional preset id (from `new_chat_id`) | optional opening brief |
| `carry_on` | the tool's own "continue the latest chat in this folder" | ignored | optional |
| `resume` | reopen chat `CHAT_ID` | **required** | optional |
| `one_shot` | non-interactive run that exits when done | ignored | **required**; `-` = read the instructions from standard input |

`CAREFUL` is `ask` or `go`. `MODEL` may be empty. `EXTRA_DIR`s are extra
folders the AI may use (amendment A4); empty strings are skipped. Bad input
(unknown action, careful mode, missing id or prompt) = status 1, message on
stderr. Every argument containing spaces, quotes, `$`, `&`, `;`, `*` stays
one array element (tested).

### 3.3 Verified argument sets (wave 1)

Checked against `claude --help` 2.1.339, `codex --help`, `codex resume
--help`, `codex exec --help`, `codex login --help` (0.174.0), and the vendor
docs (code.claude.com setup / permission-modes / model-config pages; the
openai/codex README).

Parser checks without starting a chat: every Codex argument set above was
run through the real parser with `-V` appended (clap rejects unknown or
invalid arguments first; `codex exec` rejects `--ask-for-approval`, which is
why it is absent there). For Claude, `--permission-mode default|manual|
acceptEdits` were run with `--version` (an invalid mode is rejected); Claude
does not reject unknown flags that way, so its other flags rest on
`claude --help` and the docs.

Careful mode (`careful_args MODE USE`):

| AI | `ask` + `new`/`resume`/`carry_on` | `ask` + `one_shot` | `go` (any use) |
|---|---|---|---|
| claude | `(--permission-mode default)` | `(--permission-mode acceptEdits)` | `(--dangerously-skip-permissions)` |
| codex | `(--sandbox workspace-write --ask-for-approval on-request)` | `(--sandbox workspace-write)` | `(--dangerously-bypass-approvals-and-sandbox)` |

Notes: Claude's `default` mode asks before edits, commands and network
use (the docs call it Manual; the CLI also accepts `manual`). In `-p` mode
nobody can answer a question, so `ask` one-shots use `acceptEdits`: file
edits inside the working folder go ahead, anything else that would ask is
refused. `codex exec` never stops to ask, so its `ask` is the sandbox only.

Commands (`SOA_CMD`; `[ ]` = only when given):

| AI | new | carry_on | resume | one_shot |
|---|---|---|---|---|
| claude | `claude [--model M] [--session-id ID] CAREFUL... [PROMPT] [--add-dir D]...` | `claude --continue [--model M] CAREFUL... [PROMPT] [--add-dir D]...` | `claude --resume ID [--model M] CAREFUL... [PROMPT] [--add-dir D]...` | `claude -p [--model M] CAREFUL... [PROMPT] [--add-dir D]...` (no PROMPT when `-`: it reads stdin) |
| codex | `codex [--model M] CAREFUL... --cd CWD [--add-dir D]... [PROMPT]` | `codex resume --last [--model M] CAREFUL... --cd CWD [--add-dir D]... [PROMPT]` | `codex resume [--model M] CAREFUL... --cd CWD [--add-dir D]... ID [PROMPT]` | `codex exec [--model M] CAREFUL... --cd CWD [--add-dir D]... PROMPT` (`-` reads stdin) |

`SOA_CMD_CWD` is always `CWD`. Claude has no folder flag, so the caller
runs the command from `SOA_CMD_CWD` (`session_run`, `ai_run_one_shot` and
`cmd_to_text` all do). Claude's prompt goes before `--add-dir` because
`--add-dir` takes several values. Phone remote (claude only):
`remote_args NAME` -> `(--remote-control NAME)`, appended last.

Sign-in checks: `claude auth status` and `codex login status` both exit 0
only when signed in (checked signed in and signed out). Install: Claude's
official native installer `https://claude.ai/install.sh` (downloaded to a
temp file, then `bash` it); Codex `npm install -g @openai/codex@latest`.
Update: `claude update`, `codex update`.

Past chats: Claude keeps `~/.claude/projects/<DIR with every
non-alphanumeric changed to ->/<id>.jsonl` (honours `CLAUDE_CONFIG_DIR`).
Codex keeps `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` whose first line
is `session_meta` with `payload.id` and `payload.cwd` (honours `CODEX_HOME`;
looks back 90 days).

### 3.4 Dispatcher (`lib/providers.sh`)

| Function | Does |
|---|---|
| `providers_load` | Sources `providers/*.sh`; fills `PROVIDER_IDS` and `SOA_AI_PROCESS_NAMES`. |
| `provider_known ID` | Status 0 if loaded. |
| `provider_has ID FN` | Status 0 if `prov_ID_FN` exists. |
| `provider_call ID FN [ARGS...]` | Calls it; status 2 if unknown AI or missing function. |
| `provider_can ID CAP` | Status 0 if `CAP` is in `caps`. |
| `providers_installed` | Prints ids of installed AIs. |
| `providers_ready` | Prints ids installed **and** signed in (the only AIs menus offer). |
| `provider_check_command ACTION CAREFUL CHAT_ID PROMPT` | Shared validation for `command`. |
| `file_mtime FILE`, `new_uuid`, `json_str LINE KEY`, `short_title TEXT` | Helpers for provider files. |

## 4. UI helpers lanes may call (`lib/ui.sh`, `lib/ui-input.sh`, `lib/ui-intro.sh`)

Call `ui_init` once (bin/soa does). Colour is off when `NO_COLOR` is set,
`TERM=dumb`, or output is not a terminal (`SOA_FORCE_COLOR=1` forces it on).
Unicode is used only in a UTF-8 locale and when `SOA_ASCII` is not `1`;
otherwise boxes are `+-|` and the tick is `[ok]`. `SOA_FAST=1` turns off
every animation and pause.

Input (all read from standard input; end of input always means back/no):

| Function | Result |
|---|---|
| `ui_menu TITLE ITEM...` | `ITEM` = `key\|Label\|note`, `-\|Heading\|` or `""` (blank row). Single key, no Enter. Sets `UI_CHOICE` (letters upper-case). Enter = `UI_MENU_DEFAULT` (else first key); Esc = `UI_MENU_BACK` (else `0`). Unknown keys are ignored. Status 1 at end of input (`UI_CHOICE` = back key). |
| `ui_pick QUESTION DEFAULT_INDEX "Label\|note"...` | Numbered list (1-9, then a-z; at most 35) plus `0 Back`. Sets `UI_CHOICE` to the 1-based index, `0` for back. |
| `ui_ask QUESTION DEFAULT` | One line into `UI_ANSWER`; Enter keeps `DEFAULT`. Status 1 at end of input. |
| `ui_confirm QUESTION y\|n` | Single key. Status 0 = yes. Enter = default, Esc and end of input = no. |
| `ui_pause [TEXT]` | Waits for any key; never blocks at end of input. |
| `ui_read_key` | One key into `UI_KEY` (`ENTER`, `ESC`, `SEQ` for arrows, or the character). |

Output and rewards:

| Function | Shows |
|---|---|
| `ui_tick TEXT` | `✓ TEXT` (green) / `[ok] TEXT`. Use after every finished step. |
| `ui_warn TEXT` | amber `! TEXT` / `[!] TEXT`. |
| `ui_say TEXT`, `ui_note TEXT` | bright line / dim line. |
| `ui_coming_soon WHAT` | `WHAT is coming soon.` |
| `ui_progress N TOTAL LABEL` | `Step N of TOTAL  ■■■□□  LABEL`. |
| `ui_flourish LABEL` | `······ link established LABEL` in under 0.3 s (instant with `SOA_FAST=1`). Use when an AI has just been added. |
| `ui_banner NAME` | brain name boxed, `son of anton` beneath. |
| `ui_box_top`, `ui_box_split`, `ui_box_bottom`, `ui_box_row CONTENT`, `ui_heading TEXT`, `ui_item KEY LABEL NOTE` | the boxed panel pieces (width `UI_INNER` = 64). |
| `ui_greeting NAME` | `Good morning/afternoon/evening, NAME.` (`SOA_HOUR` overrides the clock). |
| `ui_ago EPOCH` | `just now`, `5 min ago`, `2 h ago`, `yesterday`, `3 days ago`. |
| `ui_clear`, `ui_intro`, `ui_visible_len TEXT` | clear screen (colour terminals only), the falling-code intro, length without colour codes. |

## 5. Config (`lib/config.sh`)

File: `${SOA_CONFIG_DIR:-${XDG_CONFIG_HOME:-~/.config}/son-of-anton}/config`,
`KEY=value` lines, `#` comments. Unknown keys and invalid values are ignored
on read (the default is used).

| Key | Default | Values |
|---|---|---|
| `BRAIN_DIR` | empty = `PROJECTS_HOME/brain` | absolute path |
| `BRAIN_NAME` | `my brain` | any one line |
| `PROJECTS_HOME` | `~/Work` | absolute path |
| `DEFAULT_AI` | empty | provider id |
| `CAREFUL` | `ask` | `ask` \| `go` (go only via Settings, after a plain warning and a yes) |
| `PHONE_REMOTE` | `off` | `on` \| `off` |
| `SETUP_DONE` | `no` | `yes` \| `no` (wizard runs until `yes`) |

| Function | Does |
|---|---|
| `config_get KEY` | value or default. |
| `config_set KEY VALUE` | validates (known key, no line breaks, enums), writes a new file and moves it into place. Status 1 if refused. |
| `config_dir`, `config_file`, `projects_tsv` | paths. |
| `brain_dir` | the brain folder (`BRAIN_DIR` or the default). |
| `slug_ok TEXT` | `[a-z0-9-]+`. |
| `tsv_field_ok TEXT` | no tab, CR or LF. |
| `tsv_split LINE` | `TSV_FIELDS` array, **keeping empty fields** (`IFS=$'\t' read` drops them; do not use it for TSV). |

`projects.tsv` (same folder): `slug<TAB>absolute local path`, one per line,
both fields checked with `slug_ok` / `tsv_field_ok`. Owned by lane 2c.

## 6. State, locks and activity (`lib/state.sh`)

State folder: `${SOA_STATE_DIR:-${XDG_STATE_HOME:-~/.local/state}/son-of-anton}`.

| Function | Does |
|---|---|
| `state_dir` | path. |
| `soa_with_lock NAME WAIT_SECONDS CMD [ARGS...]` | runs `CMD` holding lock `NAME` (`flock`, or a lock folder where `flock` is missing). Status of `CMD`, or 75 if still busy after the wait. **Lock names:** `install` (launcher copy), `tools` (AI updates), `brain` (every change the launcher makes to a brain: fetch/fast-forward, Save my notes, scaffolding). |
| `chat_register PID DIR AI` / `chat_unregister PID` / `chat_reap` | records of chats this launcher started (`running/<pid>` = `DIR<TAB>AI`). `session_run` does this for you. |
| `ai_active_in DIR` | status 0 if a recorded live chat, or any process named in `SOA_AI_PROCESS_NAMES`, has its working folder at or below `DIR`. Lane 2b must not pull a brain while this is true. |
| `path_inside PATH ROOT` | equal or below (not just a shared prefix). |
| `run_limited SECONDS CMD [ARGS...]` | like `timeout` but works for shell functions; 124 when time ran out. |

## 7. Chats and history (`lib/sessions.sh`, `lib/chats.sh`)

History file `state_dir/history.tsv`, one chat per line, tab separated, no
header:

```
started(epoch)  ai  project  role  chat_id  model
```

`project` is a slug or empty (a plain brain chat); `role` is `solo`, `lead`
or `builder`; `chat_id` empty = not known yet; `model` empty = usual model.

| Function | Does |
|---|---|
| `history_add STARTED AI PROJECT ROLE CHAT_ID MODEL` | appends after checking every field. Status 1 if refused. |
| `history_last [AI] [PROJECT]` | newest matching line; `PROJECT` = `-` means "no project". |
| `history_set_chat_id STARTED AI CHAT_ID` | fills in an id learned after the chat. |
| `brief_render FILE KEY=VALUE...` | replaces `{{KEY}}` literally (no expansion of the value). |
| `session_build ACTION AI MODEL CHAT_ID PROMPT [EXTRA_DIR...]` | `command` for a chat **in the brain folder**, with `CAREFUL` from config and phone-remote flags when on. |
| `session_run` | runs `SOA_CMD` in `SOA_CMD_CWD` in the foreground (creates the folder if missing), records it while it runs, returns its status. Ctrl-C reaches the AI, not the launcher. |
| `session_after AI STARTED CHAT_ID` | saves an id found with `chat_since`, then prints the one-line summary ("Nice work. 3 notes changed in your brain."). |
| `changed_files_since DIR EPOCH` | count, ignoring `.git`. |
| `choose_ai CAP` | "Which AI?" over ready AIs that have `CAP`; skipped when only one; `DEFAULT_AI` is the Enter choice. Sets `SOA_AI`; status 1 = back or none ready (it says so). |
| `choose_model AI` | "Which model?"; Enter = first. Sets `SOA_MODEL`; status 1 = back. |
| `careful_ok AI` | in `ask` mode, warns and asks before starting an AI without `careful`. |
| `ai_one_shot_build AI MODEL PROJECT_DIR INSTRUCTIONS` | builder command (A5): runs in `PROJECT_DIR`, **no extra folders**, `INSTRUCTIONS` is the plan text or `-` (stdin). Status 1 if the AI lacks `one_shot`. |
| `cmd_to_text [STDIN_FILE]` | prints `cd <dir> && <cmd> [< file]`, every word `printf %q`-quoted (bash syntax), for a lead AI to run in its shell. |
| `ai_run_one_shot [STDIN_FILE]` | runs the builder directly. |

Menu items 1-3 (`chat_new`, `chat_carry_on`, `chat_older`) are wave 1.
Carry on reopens the **last brain chat this launcher started** (history,
`project` empty): by id when known; otherwise it says "This reopens the most
recent <AI> chat in your brain" and asks first. With no history it says so
and offers the AI's latest chat in the brain, again asking first.

## 8. Self-update (`lib/self-update.sh`, `lib/selftest.sh`)

| Function | Does |
|---|---|
| `selfupdate_launcher` | under lock `install` (no wait): if the installed copy tracks an upstream, `git fetch` with a 20 s limit (`SOA_NET_TIMEOUT`); offline = silent. Fast-forward only, and only if the copy has no local edits. Then runs the new `bin/soa --selftest`; on failure `git reset --keep` back, remembers the bad commit (not retried), says "Update skipped". Status `SOA_UPDATE_RESTART` (10) = updated; `bin/soa` then restarts itself. |
| `soa_version` | short commit id. |
| `tools_update_due` / `tools_update_background` / `tools_update_now` | AI tool updates at most every 20 h, in the background at launch (log in `state_dir/tools-update.log`), or now from Settings. A failure is a plain warning, never a stop. |
| `soa_selftest` | syntax of every file, every provider function present, config/history/menu round trip in a throwaway folder. |

`bin/soa` options: `--help`, `--selftest`, `--version`, `--no-update`.
Without a terminal (and without `SOA_INPUT=pipe`, which tests use to feed
keys) it updates, then prints how to open it and exits 0.

## 9. Start-up order (`lib/menu.sh: soa_start`)

1. `selfupdate_launcher` (bin/soa) and restart if updated.
2. `tools_update_background` (skipped with `--no-update`).
3. `brain_update_at_launch` (lane 2b).
4. `ui_intro`.
5. If `SETUP_DONE` is not `yes`: `setup_wizard`. Else if no AI is ready:
   "You have no AI set up yet. Which would you like?" then
   `setup_ai_first_run` (lane 2a).
6. Main menu: `1 chat_new`, `2 chat_carry_on`, `3 chat_older`,
   `4 projects_menu` (2c), `5 pair_menu` (2c), `S settings_menu`, `0` close.

Wizard (`lib/setup.sh`), shown as `Step N of 5`, in this order:
`setup_git_name_step` (2b), `setup_github_step` (2b), `brain_link_step`
(2b), `setup_wizard_ai_step` (core: ticks off a ready AI, else calls
`setup_ai_first_run` from 2a), `setup_shortcut_step` (2d). Each returns 0
done, `SOA_BACK` to go back a step, anything else = skipped ("You can do
this later in Settings").

Settings (`settings_menu`): `1 Add an AI` -> `setup_ai_add` (2a) ·
`2 GitHub sign-in` -> `setup_github_settings` (2b) · `3 Brain` ->
`brain_settings` (2b) · `4 Projects folder` (core) · `5 Careful mode`
(core) · `6 Phone remote` (core) · `7 Save my notes now` ->
`brain_save_notes` (2b) · `8 Update now` (core) · `0 Back`.

## 10. Lane contracts and acceptance cases

Every lane: tests first; stub executables for every outside tool (`gh`,
`git` remotes as local bare repos, `npm`, `curl` replaced by stubs);
throwaway `HOME`; `tests/run.sh` green including shellcheck; back works at
every question; no jargon on screen; no `eval`; no personal data.

### Lane 2a: more AIs and "Add an AI"

Files: `providers/gemini.sh`, `providers/grok.sh`, `lib/setup-ai.sh`.

Functions:
- every function in section 3.1 for `gemini` and `grok`, plus `available`
  where the official CLI cannot be confirmed.
- `setup_ai_add` -> 0 if an AI became ready, 1 otherwise.
- `setup_ai_first_run` -> 0 if an AI is ready afterwards, 1 if "not now".

Acceptance cases:
1. `soa --selftest` passes with the new provider files present.
2. Each new provider's `careful_args` returns the exact verified arrays for
   `ask`/`go` x `new`/`resume`/`carry_on`/`one_shot` (tested element by
   element); `caps` lists only verified capabilities.
3. Each new provider's `command` builds exact arrays for all four actions,
   with spaces, quotes, `$`, `&`, `;` in folders and prompts kept intact.
4. A provider whose official CLI could not be confirmed reports
   `available` = 1 and is shown as "not available yet", never installed.
5. Add an AI lists every provider with its state: ready / installed but
   not signed in / not installed / not available yet.
6. Choosing a not-installed AI says what will be installed, asks, runs
   `install` (stubbed), then `sign_in`, then confirms with `signed_in`.
7. On success: `ui_flourish LABEL`, a tick, and `DEFAULT_AI` set if empty.
8. Install or sign-in failure: a plain message, back to the list, no exit.
9. An installed-but-signed-out AI skips install and goes straight to sign in.
10. `setup_ai_first_run` with no AI: "You have no AI set up yet. Which would
    you like?", Enter = first suggestion, 0 = not now (status 1).
11. Every install/sign-in command has its official source URL in a comment.

### Lane 2b: brain, GitHub, Save my notes

Files: `lib/brain.sh`, `lib/setup-github.sh`, `template/brain/`.

Functions:
- `setup_git_name_step`, `setup_github_step`, `brain_link_step` (wizard
  steps: 0 / `SOA_BACK` / 1).
- `setup_github_settings`, `brain_settings`, `brain_save_notes` (0/1).
- `brain_update_at_launch` (always returns 0; prints only warnings).
- `brain_conf_get KEY` -> relative folder for `NOTES_DIR TOPICS_DIR
  INCIDENTS_DIR DEVICES_DIR PROJECTS_DIR MEMORY_DIR` (status 1 for other
  keys). Lane 2c depends on this exact name.

Acceptance cases:
1. `brain_conf_get` returns the defaults with no `brain.conf`.
2. `brain.conf` is parsed, never sourced (a `$(...)` value is not run).
3. Values that are absolute, contain `..`, or resolve (through symlinks)
   outside the brain are rejected and the default is used.
4. Values with spaces work.
5. Link an existing GitHub repo (stub `gh repo list`, or a pasted address):
   cloned into `PROJECTS_HOME`, `BRAIN_DIR` and `BRAIN_NAME` set.
6. Point at a folder already on this machine: used as is.
7. Make a new brain: template copied adding only missing files; an
   existing file is never overwritten (tested); offer to create a private
   GitHub repo and push (stubbed `gh`).
8. Not now: local brain in `PROJECTS_HOME/<name>`.
9. A linked brain missing folders: lists them, adds only the missing ones
   after a yes.
10. Launch update: uses the branch's configured upstream; no remote, no
    commits, or detached HEAD = nothing done, nothing alarming said.
11. Fast-forward only, with `--no-overwrite-ignore`, under `soa_with_lock
    brain`, 20 s network limit, offline silent.
12. No pull while `ai_active_in "$(brain_dir)"` is true (tested with a
    recorded chat and with a process named `claude`).
13. Plain warnings for: behind, half-finished merge or rebase, notes not
    saved, notes not sent to GitHub. Never commits on its own.
14. Save my notes (A1): refuses, explaining, if anything outside the note
    folders is already staged; that staged change survives untouched
    (tested).
15. Shows the exact files; skips git-ignored files and files matching the
    secret patterns below; commits only those paths with
    `git commit --only -- <paths>`.
16. Shows where it will be sent and how many commits, asks before pushing.
17. Never `reset --hard`, `stash`, `clean`, or a forced push (grep test).
18. GitHub step: `gh auth login` web flow then `gh auth setup-git`;
    skippable; `setup_git_name_step` sets `git config --global user.name`
    only when missing, with the current value as the Enter default.

Secret patterns (from the old launcher's note backup, extended-regex,
case-insensitive for the first):
`(password|passwd|secret|api[_-]?key|access[_-]?key|token|bearer)[[:space:]]*[:=][[:space:]]*[^[:space:]]{4,}`
and `sk-[A-Za-z0-9]{16,}|ghp_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{12,}|eyJ[A-Za-z0-9_-]{20,}|BEGIN [A-Z ]*PRIVATE KEY`;
placeholders such as `<...>`, `$VAR`, `{{`, `xxx`, `YOUR_`, `CHANGEME`,
`REDACTED`, `TODO` or a path do not count. Also skip file names `.env*`,
`*.pem`, `*.key`, `id_rsa*`, `*credentials*`.

### Lane 2c: projects and pair up

Files: `lib/projects.sh`, `lib/pair.sh`, `briefs/` (lead, builder,
project, common; `solo.md` stays core).

Functions:
- `projects_menu` (menu item 4), `projects_add`, `pair_menu` (item 5): 0/1.
- `project_brief SLUG` prints the opening brief for a project chat.

Acceptance cases:
1. Projects are listed from `PROJECTS_DIR/<slug>/README.md` in the brain
   (`brain_conf_get PROJECTS_DIR`); the header (`name`, `repo`, `summary`,
   `status`) is parsed, never sourced.
2. Slugs must match `slug_ok`; `projects.tsv` fields pass `tsv_field_ok`;
   paths with spaces and quotes work.
3. A project not on this machine: offers to download it into
   `PROJECTS_HOME` (clone as an array), then records it in `projects.tsv`.
4. Work on a project: `choose_ai new`, `choose_model`, `careful_ok`, then
   `session_build new AI MODEL ID BRIEF "$project_dir"`; the AI starts in
   the brain with the project as its one extra folder (stub log shows
   `CWD=<brain>` and the add-dir / `--add-dir` flag).
5. The brief holds the project README and latest notes, the folder, branch,
   unsaved changes and recent commits, and tells the AI to read the
   project's own instruction files and to keep code commits in the project
   and notes in the brain (A4).
6. History records the chat with the project slug.
7. Add a project: paste a GitHub address, or pick from folders found on this
   machine; one line on what it is; creates `README.md` and `notes.md`
   only if missing (never overwrites).
8. Pair up: asks who leads (`choose_ai new`) and who builds
   (`choose_ai one_shot`; the same AI twice is allowed), then the project.
9. The lead brief names `handoff/PLAN-<slug>.md` and
   `handoff/REVIEW-<slug>.md` in the brain and carries the builder command
   from `ai_one_shot_build BUILDER "$(provider_call BUILDER builder_model)"
   "$project_dir" -` + `cmd_to_text "$brain/handoff/PLAN-<slug>.md"`.
10. The builder runs in the project folder with no extra folders, one at a
    time; the lead reads the real diff and writes the review; repeat until
    signed off. History: lead role `lead`.
11. Claude-leads/Codex-builds and Codex-leads/Claude-builds both produce
    correct commands (the Claude/Claude case is proven in
    `tests/test_pair_proof.sh`).

### Lane 2d: installers, shortcut, README

Files: `install.sh`, `install-windows.ps1`, `Setup-Windows.bat`,
`windows/`, `linux/`, `README.md`, `lib/setup-shortcut.sh`.

Functions:
- `setup_shortcut_step` (wizard step 5: 0 / `SOA_BACK` / 1). On WSL it says
  the Windows setup makes the shortcut and returns 0.

Acceptance cases:
1. `install.sh` is safe to re-run: second run changes nothing and says so.
2. Says what it will install (git, curl, GitHub CLI, Node when an npm-based
   AI needs it) before installing, using the system package manager; tested
   with stub package managers.
3. Clones the launcher to `~/.local/share/son-of-anton` (plain clone) and
   links `~/.local/bin/soa` to `bin/soa`; an existing different file there is
   not overwritten without asking.
4. Then starts the wizard (`soa`).
5. Linux shortcut: a `.desktop` entry named after `BRAIN_NAME` with the icon.
6. Windows bootstrap is staged and resumable (A6) with progress in
   `%LOCALAPPDATA%\SonOfAnton\setup-state.txt`; has `-DryRun`; WSL feature is
   the only elevated step; Ubuntu first run as the original user; a non-root
   default Linux user is verified.
7. `launch.bat` opens Windows Terminal with
   `wsl.exe -d Ubuntu --exec bash -lic "exec soa"`, and works without
   Windows Terminal (plain console).
8. README (A11): two-sentence intro, 3-step install per system, text
   mock-ups of the real menu, each menu item explained, adding an AI,
   linking or making a brain, adding a project, five likely problems, and a
   step-by-step "Setting this up with an AI helper" section with commands,
   expected output and checks.
9. No personal names (beyond credits), emails, IPs, hostnames or private
   paths anywhere (grep test).
