# Son of Anton: contracts

This document lists the names and rules that the launcher's parts agree on:
the functions, files and settings each part may rely on. A part is built
against these names and does not change them on its own; if one is wrong,
change it here and in the code together. Everything here is tested in `tests/`.

## 1. Ground rules (all code)

- bash 4.3 or later (`bin/soa` refuses older). Pure bash UI; no `gum`.
- Commands are **bash arrays end to end**. No `eval`, no `bash -c "$string"`,
  no command strings in config. In a pair-up the main AI asks the second AI by
  running `soa second-opinion ...` (section 7.1), never a raw AI command.
- No value from a person or a file can become a flag: options come first,
  then `--`, then prompts and ids; chat ids must look like a uuid, models
  must be in the provider's `models` list, folders must be absolute.
- Needs `jq` (JSON is decoded with it, never with sed or grep). When it is
  missing: "A helper called jq is missing. Please run the Son of Anton
  installer again."
- Git commits in this repo carry no trailers (no `Co-Authored-By`, no
  session links).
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
  `HOME`; stub AIs in `tests/stubs/` (`claude`, `codex`, `gemini`, `grok`, `agy`) and the GitHub tool (`gh`) log `BIN=`, `CWD=`,
  one `ARG=` per argument, then `END` to `$STUB_LOG`. `t_sandbox` points
  `SOA_PROVIDERS_DIR` at copies of the two core providers and
  `SOA_EXTRA_LIB` at `tests/fixtures/lanes.sh` (stand-in functions that
  print `FIXTURE ...`), so core tests never depend on the optional library files or the real
  provider list. Tests of those files may unset both to test their own files. Never start a real AI,
  never run a real installer, never touch the network. `bash -n` and
  `shellcheck` clean (`tests/run.sh` runs both).

## 2. Loading and file ownership

`lib/load.sh` sources, in order: `config brains brains-win state ui ui-input ui-intro node
providers sessions opinion chats remote self-update setup menu` (`brains` and
`brains-win` are described in section 22; they hold `brain_dir`, `brain_name` and
`projects_tsv`, which used to be in `config`), then
each optional-feature file (all required): `keys setup-ai setup-github
brain projects pair setup-shortcut` (and, last, `brains-ui`) (`keys` first, so `keys_run_with` and
the key store exist before `setup-ai`), then (tests only) `SOA_EXTRA_LIB`. There are no stand-ins left: every library is real and `lib/stubs.sh` is gone, so every file named above is required. If one is missing, `soa_load_libs` prints `Part of Son of Anton is missing. Please run the Son of Anton installer again.` to standard error and returns 1, `bin/soa` exits 1 (so `soa --selftest` fails and `install.sh --check` reports a damaged copy), and a re-run of the installer repairs it. `lib/selftest.sh` is
loaded by `bin/soa` only.

| Area | Owns (only these) |
|---|---|
| Core | `bin/soa`, every `lib/*.sh` not listed below, `providers/claude.sh`, `providers/codex.sh`, `briefs/solo.md`, `tests/run.sh`, `tests/helpers.sh`, `tests/stubs/`, core `tests/test_*.sh`, CI |
| More AIs and keys | `providers/gemini.sh`, `providers/grok.sh`, `providers/antigravity.sh`, `lib/keys.sh`, `lib/setup-ai.sh`, `tests/test_setup_ai*.sh`, `tests/test_provider_gemini*.sh`, `tests/test_provider_grok*.sh`, `tests/test_provider_antigravity*.sh`, `tests/test_vendor_flags.sh`, `tests/fixtures/vendor-help/`, extra stubs `tests/stubs/gemini`, `tests/stubs/grok`, `tests/stubs/agy` |
| Brain and GitHub | `lib/brain.sh`, `lib/brain-send.sh`, `lib/setup-github.sh`, `template/brain/`, `tests/test_brain*.sh`, `tests/test_github*.sh`, stub `tests/stubs/gh` |
| Projects and pair up | `lib/projects.sh`, `lib/pair.sh`, `briefs/` (`common.md`, `pair.md`, `project.md`, `project-part.md`; `solo.md` stays core), `tests/test_projects*.sh`, `tests/test_pair*.sh` (not `test_pair_proof.sh`) |
| More than one brain | `lib/brains.sh`, `lib/brains-win.sh`, `lib/brains-ui.sh`, `tests/test_brains*.sh`, `tests/brains_lib.sh`, `tests/fixtures/one-brain/` |
| Installers and README | `install.sh`, `install-windows.ps1`, `Setup-Windows.bat`, `windows/`, `linux/`, `README.md`, `lib/setup-shortcut.sh`, `tests/test_install*.sh` |

Integration tests that cross areas (`tests/test_integration_*.sh`,
`tests/test_gemini_copy.sh`) are owned jointly. New core helpers an area
needs: ask the maintainers; do not add them to core files from a feature branch.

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
| `caps` | | Prints the supported capabilities, space separated, from: `new carry_on older_chats second_opinion careful remote`. Only list what was verified. The menu hides what is missing. `careful` only if the interactive `ask` setting truly asks before edits; without it `careful_ok` warns before starting. `older_chats` covers the `resume` action. `second_opinion` only if the provider has a **verified read-only** argument set; without one it cannot be chosen as the second AI. |
| `process_names` | | Prints process names (`/proc/*/comm`) the tool runs as; used by `ai_active_in`. Never list a bare name that other programs share (such as `node`): use `process_rules`. |
| `process_rules` (optional) | | Prints one rule per line, `NAME`, a tab, then `ENDING`: a process called `NAME` counts as this AI only when one word of its command line (after the program itself) ENDS with `ENDING`, so a folder that merely holds the AI's name never matches. Gemini: `node` with `/bin/gemini`, `/@google/gemini-cli/dist/index.js` (older packages) or `/@google/gemini-cli/bundle/gemini.js` (current). `providers_load` fills `SOA_AI_PROCESS_RULES`; `provider_rule_matches COMM CMDLINE_FILE` decides (an unreadable file is no match, silently); `ai_active_in` (`_ai_process_in` in `lib/state.sh`) uses it for any process that is not in `SOA_AI_PROCESS_NAMES`. |
| `node_min` (optional) | | Prints the least Node version (a whole number) an AI installed with npm runs on, taken from the package's published `engines` field. Codex 16, Gemini 20. `installed` is then false for the launcher's own npm copy while Node is older (or missing, or unreadable), so such an AI is never shown as set up. A copy installed another way is not judged. |
| `installed` | | Status 0 if the command is on `PATH`. No output. |
| `install` | | Installs with the vendor's official method. Interactive output allowed. Status 0 on success. |
| `signed_in` | | Status 0 if signed in. Must not open a browser or prompt. |
| `sign_in` | | Starts the vendor's sign-in (may open a browser). Status 0 on success. |
| `update` | | Updates the tool. Status 0 on success. Called with a 300 s limit. Set `SOA_AI_UPDATED=1` when a version change is verified. |
| `models` | | Prints `id\|Label\|note` lines. First line is the default. An empty id means "no model flag" (the account's usual model). |
| `opinion_model` | | Prints the model id used for second opinions (empty = the provider's usual model, the default). |
| `careful_args` | `MODE USE` | Sets `SOA_ARGS` (array). `MODE` = `ask`\|`go`; `USE` = `new`\|`resume`\|`carry_on`\|`second_opinion`. Status 1 on anything else. `ask` must be the strictest setting that is verified to work for that use. `second_opinion` gives the same verified read-only set in **both** modes. The set may include `-c` settings (Codex does), but anything that needs to look at the machine (Codex's add-on list) belongs in `command`, not here. |
| `careful_note` | `MODE USE` | Prints ONE plain sentence saying honestly what the AI may do without asking with those settings. Shown in Settings -> Careful mode, before a pair-up starts (`pair_notes`) and by `soa second-opinion`. Where asking before edits could not be verified, the sentence must not claim it, and it must not overpromise: if the tool honours things the user already chose to allow (Claude's "always allow", Codex rules), the sentence says so ("... except for things you have already told it to always allow"). For `second_opinion` it says the AI can read but never change files. |
| `command` | `ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]` | Sets `SOA_CMD` (array, first word is the executable) and `SOA_CMD_CWD` (folder to run in). See 3.3. |
| `new_chat_id` | | Prints an id to pass as `CHAT_ID` for a new chat if the tool lets the caller choose one; prints an empty line if the tool picks its own. |
| `list_chats` | `DIR` | Prints `id<TAB>epoch<TAB>title`, newest first, for chats the tool kept for `DIR`. A brain reached through a link is looked up both as given and with its links resolved (an AI records the folder it really ran in), by Claude and Codex. Ids must pass `chat_id_ok`; titles are decoded with `jq`: one line, no tab or `\|`, at most 60 characters. |
| `chat_since` | `DIR EPOCH` | Prints the id of the chat in `DIR` changed at or after `EPOCH` **only when exactly one qualifies** (use `only_chat_since`); otherwise nothing. Never guess. |

Optional:

| Function | Arguments | Does |
|---|---|---|
| `remote_args` | `NAME` | Only with capability `remote`. Sets `SOA_ARGS` to the flags that let a phone follow the chat. |
| `sign_in_methods` | | Prints `id\|Label\|note` lines for the ways to sign in (`account`, `key`, `existing`). Add an AI asks which one when there is more than one, remembers the choice (`routes_set`) and calls `sign_in ROUTE`. |
| `key_env` | | Prints the names of the variables that hold this AI's key (for example `GEMINI_API_KEY`). The saved key is handed to the AI as one of these, only on the `key` route (9.2). |
| `ambient_key_env` | | Prints every variable that could make the AI sign in differently from the chosen route; they are removed from its environment on the `key` and `account` routes. Defaults to `key_env`. |
| `sign_in_replaces` | | Status 0 when a sign-in attempt can sign the person out first. Add an AI then checks the real state after a failed attempt (see the sign-in routes part of section 3.3). |
| `refresh_signin` | | Re-checks a sign-in that is expensive to look at (Antigravity). Run only when a person picks that AI in Add an AI, never while a menu is drawn. |
| `signin_unchecked` | | Status 0 when `signed_in` said yes only because the check could not be made (Antigravity's cached "unknown"). Used by `provider_state` (3.4) so screens say "not checked yet". Never means signed out. |
| `signin_vars`, `signin_env FOLDER`, `signin_clear` | | OPTIONAL, one feature (sign-in sets, section 24). A provider that has both `signin_vars` and `signin_env` keeps a sign-in of its own per set. `signin_vars` prints the only variable names `signin_env` may set. `signin_env FOLDER` prints `NAME=value` lines (the value must be FOLDER or inside it). `signin_clear` (optional) prints variables removed in a set so no other account comes in (it defaults to nothing). A provider without the pair is "shared only". |
| `available` | | A provider may add this when its official CLI could not be verified: status 1 = "not available yet" (shown greyed in Add an AI, never installed). Absent = available. For an unavailable AI `provider_call` refuses `install sign_in update command careful_args careful_note new_chat_id list_chats chat_since remote_args` with "<Label> is not available yet." (status 1), answers `installed`/`signed_in` with a quiet no, `provider_can` is always no, and `--selftest` builds no commands for it. |

### 3.2 `command` actions

| `ACTION` | Meaning | `CHAT_ID` | `PROMPT` |
|---|---|---|---|
| `new` | new interactive chat | optional preset id (from `new_chat_id`) | optional opening brief |
| `carry_on` | the tool's own "continue the latest chat in this folder" | ignored | optional |
| `resume` | reopen chat `CHAT_ID` | **required** | optional |
| `second_opinion` | non-interactive, read-only run that prints its answer on standard output and exits; **no extra folders** (refused). A provider may refuse (status 1, plain message on stderr) when it cannot make the run read-only: Codex does when `codex mcp list --json` cannot be read | ignored | **required**; `-` = read the question from standard input |

`CAREFUL` is `ask` or `go`. `MODEL` may be empty. `EXTRA_DIR`s are extra
folders the AI may use; empty strings are skipped. Every
provider starts `command` with `provider_check_command ID ACTION CAREFUL
MODEL CWD CHAT_ID PROMPT [DIRS]`, which refuses (status 1, plain message on
stderr): an unknown careful mode; a model not in `models`; a `CWD` or
`EXTRA_DIR` that is not absolute or holds a line break; a `CHAT_ID` that is
not a uuid; `resume` without an id ("No saved chat was chosen."); `second_opinion`
without a question ("A second opinion needs a question.") or with extra
folders ("A second opinion works in one folder only."); an action the
AI's `caps` lack. A provider may also refuse at start (status 1, plain message
on stderr) when the chosen sign-in route disagrees with the tool's own settings
(Gemini's saved sign-in type, for example); nothing is started. `session_build`
shows that message once, as it is, and callers add nothing (section 7).
Options go first, then anything in the global array
`SOA_EXTRA_OPTS` (callers set it, e.g. phone-remote flags), then `--`, then
the id and/or prompt. Every argument containing spaces, quotes, `$`, `&`,
`;`, `*` stays one array element; a prompt such as
`--dangerously-skip-permissions` stays a prompt (tested for every action of
both providers).

### 3.3 Verified argument sets

Checked against `claude --help` 2.1.339, `codex --help`, `codex resume
--help`, `codex exec --help`, `codex login --help` (0.174.0), and the vendor
docs (code.claude.com setup / permission-modes / model-config pages; the
openai/codex README).

Parser checks without starting a chat: every Codex argument set below was
run through the real parser with `-V` appended (clap checks every argument
first; `codex exec` rejects `--ask-for-approval`, which is why it is absent
there). After `--`, codex takes `--dangerously-bypass-approvals-and-sandbox`
as prompt text (a signed-out `codex exec` showed it as the user message with
`approval: on-request, sandbox: workspace-write`). For Claude, with a
signed-out `HOME`, each layout below (with `--` and a dangerous-looking
prompt after it) reached "Not logged in" instead of a parse error, `--add-dir`
stops at `--`, and `claude -p` with no prompt reads standard input. An
invalid `--permission-mode` is rejected.

Careful mode (`careful_args MODE USE`):

| AI | `ask` + `new`/`resume`/`carry_on` | `go` + `new`/`resume`/`carry_on` | `second_opinion` (`ask` or `go`) |
|---|---|---|---|
| claude | `(--permission-mode default)` | `(--dangerously-skip-permissions)` | `(--permission-mode plan --restricted --tools Read,Grep,Glob --strict-mcp-config)` |
| codex | `(--sandbox read-only --ask-for-approval on-request -c approvals_reviewer="user")` | `(--dangerously-bypass-approvals-and-sandbox)` | `(--sandbox read-only --skip-git-repo-check -c approval_policy="never" -c web_search="disabled")` plus `-c mcp_servers.<id>.enabled=false` for every configured add-on (added by `command`) |

Why: Claude's `default` mode asks before edits and commands (docs:
permission modes; "Manual"). Codex's docs ("Agent approvals & security")
say read-only + on-request "requires approval to make edits, run commands,
or access network"; workspace-write + on-request (the "Auto" preset) edits
inside the folder without asking, so it is not used for `ask`. `approvals_reviewer="user"`
makes sure the yes comes from a person, not an automatic reviewer from the
user's own Codex settings (the key and its value were checked with
`codex -c ... features list`: a wrong value is rejected). Neither was
exercised in a real chat (no real chats in tests): both rest on the vendor
docs.

Read-only second opinions, from `claude --help` 2.1.339 and `codex
exec --help` 0.174.0: Claude `plan` permission mode; `--restricted` removes
the command-running tools and WebFetch and ignores user/project/local
settings files (so no settings hooks); `--tools Read,Grep,Glob` leaves only
read tools; `--strict-mcp-config` with no `--mcp-config` loads no MCP
servers. Codex `exec --sandbox read-only` (exec never stops to ask, so
anything outside read-only is refused); `--skip-git-repo-check` only lets it
start outside a git folder. The read-only sandbox does **not** cover web
search or tools from the user's own Codex add-ons (MCP servers), so Codex
also gets `approval_policy="never"`, `web_search="disabled"` and one
`-c mcp_servers.<id>.enabled=false` per add-on. The add-ons come from
`codex mcp list --json` (run in the working folder, 20 s limit; checked: it
prints a JSON array of objects with a `name`, and `-c
mcp_servers.<id>.enabled=false` makes it list the server as disabled;
`-c mcp_servers={}` does not work and `--disable mcp` is refused). If the
list cannot be read (no `jq`, error, time-out, not an array, or a name
that is empty or not `[A-Za-z0-9_-]+`) `command` refuses with "I could not
check which Codex add-ons you have, so Codex cannot give a second opinion
safely right now." rather than run unprotected. `--selftest` only builds
the `second_opinion` command for an AI that is installed. Parser checks with a signed-out `HOME`: both
full layouts reach "Not logged in" / the version line, and Claude now
rejects an unknown option (`--bogus-flag`), so the check is meaningful. Not
exercised in a real chat; Codex printing only its final answer on standard
output is from its docs, not tested here.

`careful_note MODE USE` (exact text is the provider's; summary):

| AI | `ask` chat | `go` chat | `second_opinion` (both modes) |
|---|---|---|---|
| claude | reads freely, asks before changing a file or running a command, except for things already always allowed | acts without asking anywhere the account reaches | can only read files; cannot change files or run commands |
| codex | reads and runs read-only commands freely, asks you before changing a file or using the internet, except for anything already allowed | acts without asking, outside its safe area | can read and run read-only commands; cannot change files, use the internet or use Codex add-ons |

Commands (`SOA_CMD`; `[ ]` = only when given; `X...` = `SOA_EXTRA_OPTS`):

| AI | new | carry_on | resume | second_opinion |
|---|---|---|---|---|
| claude | `claude [--model M] [--session-id ID] CAREFUL... [--add-dir D]... X... [-- PROMPT]` | `claude --continue [--model M] CAREFUL... [--add-dir D]... X... [-- PROMPT]` | `claude --resume ID [--model M] CAREFUL... [--add-dir D]... X... [-- PROMPT]` | `claude -p [--model M] READONLY... X... [-- PROMPT]` (nothing after the options when `-`: it reads stdin) |
| codex | `codex [--model M] CAREFUL... --cd CWD X... -- [PROMPT]` | `codex resume --last [--model M] CAREFUL... --cd CWD X... -- [PROMPT]` | `codex resume [--model M] CAREFUL... --cd CWD X... -- ID [PROMPT]` | `codex exec [--model M] READONLY... --cd CWD X... -- PROMPT` (`-` reads stdin) |

`SOA_CMD_CWD` is always `CWD`. Claude has no folder flag, so the caller
runs the command from `SOA_CMD_CWD` (`session_run` does). Codex extra
folders are checked but not passed: in `ask` it may read anywhere and asks
before any write; in `go` nothing is fenced. Phone remote (claude only):
`remote_args NAME` -> `(--remote-control=NAME)` (one argument, so a name that starts with `-` can never become an option; checked with `claude --remote-control=--x --bogus`, which reports only `--bogus`), placed by `session_build`
through `SOA_EXTRA_OPTS`.

Sign-in checks: `claude auth status` and `codex login status` both exit 0
only when signed in (checked signed in and signed out). Install: Claude's
official native installer `https://claude.ai/install.sh` (downloaded to a
temp file, then `bash` it); Codex `npm install -g @openai/codex@latest`.
Update: `claude update`, `codex update`.

Sign-in routes for Claude and Codex, evidence in the header of each
provider and in `tests/fixtures/vendor-help/claude-2.1.339-help.txt` and
`codex-0.174.0-help.txt` (a test checks that every action on every route
builds and that every emitted flag is in a capture). Both declare
`sign_in_methods` (`account`, `key`, `existing`), `ambient_key_env`,
`sign_in [METHOD]` and `sign_in_replaces`. **With no route recorded nothing
changes** in any flow that starts or lists AIs (first run, main menu, New chat,
Carry on, project chat, Pair up, second opinion, Settings): `signed_in` is
still `claude auth status` / `codex login status`, the command and the
environment are the same, and there is no question or refusal
(`tests/test_no_route_flows.sh`). The one place a no-route person may be asked
is Add an AI, after picking an AI that is already set up: "Change how you sign
in?", default No; No, Enter, or Yes then backing out records no route.

The launcher does three things and no more for these two AIs: it runs the
tool's own sign-in for the chosen route; on the key route it keeps the key safely;
and on the account and key routes it removes the documented sign-in variables
from the child's environment. **It does not read, parse or judge the tools' own
settings** (Claude's settings files, Codex's `config.toml`), so no file content
is ever read into a shell variable by these providers. Stated limit, said once
when account or key is chosen: "If you have changed <AI>'s own settings to sign
in a different way, those settings still apply. Choose 'Use what is already set
up on this computer' if that is what you want."

| | Claude | Codex |
|---|---|---|
| account | `claude auth login`, the plain vendor sign-in as before routes ("uses your Claude subscription; Anthropic lists paid plans for this") | `codex login` ("uses your ChatGPT plan; how much you can use depends on the plan"); asks first when Codex is signed in, because its browser sign-in signs the current login out first |
| key | the launcher keeps `ANTHROPIC_API_KEY` (`key_env`), handed over by `keys_run_with`; Claude has no standard-input or prompt way to take a key | `codex login --with-api-key`, key on standard input, kept by Codex itself (no `key_env`; one login, so it asks before replacing an existing one) |
| existing | counts as signed in without checking; environment untouched | the same |
| `signed_in` | key: a key of plain shape in the environment or saved; account / none: `claude auth status` | account / key / none: `codex login status`. Codex's status command can tell an account sign-in from a key sign-in (read in the 0.174.0 source); the launcher does not rely on that |
| removed from the child on `account` and `key` (nothing on `existing` or no route) | exactly: `ANTHROPIC_API_KEY` (kept on `key`, where the saved key is handed over), `ANTHROPIC_AUTH_TOKEN`, `CLAUDE_CODE_OAUTH_TOKEN`, `CLAUDE_CODE_OAUTH_REFRESH_TOKEN`, `CLAUDE_CODE_OAUTH_SCOPES`, `CLAUDE_CODE_USE_BEDROCK`, `CLAUDE_CODE_USE_VERTEX`, `CLAUDE_CODE_USE_FOUNDRY`, `CLAUDE_CODE_USE_ANTHROPIC_AWS`, `CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD`, `CLAUDE_CODE_USE_MANTLE`, `ANTHROPIC_PROFILE`, `ANTHROPIC_FEDERATION_RULE_ID`, `ANTHROPIC_ORGANIZATION_ID`, `ANTHROPIC_IDENTITY_TOKEN_FILE`, `ANTHROPIC_AWS_API_KEY`, `AWS_BEARER_TOKEN_BEDROCK`, `ANTHROPIC_FOUNDRY_API_KEY`, `ANTHROPIC_FOUNDRY_AUTH_TOKEN` (code.claude.com/docs/en/authentication and /env-vars). Other names, such as `CLAUDE_CODE_USE_POWERSHELL_TOOL`, are not sign-in and are left alone | exactly: `OPENAI_API_KEY`, `CODEX_API_KEY`, `CODEX_ACCESS_TOKEN`, `OPENAI_FEDERATION_RULE_ID`, `OPENAI_IDENTITY_TOKEN_FILE` (learn.chatgpt.com/docs/config-file/environment-variables and /docs/auth). `OPENAI_WORKLOAD_IDENTITY_CONTEXT` is audit attribution only and is left alone |

The sign-in command itself and the status checks around it run with the same
route environment as a chat (`keys_run_with`), so a stray variable cannot satisfy or
redirect a sign-in; with no route or `existing` they are untouched.

People who are signed OUT: an installed but signed-out Claude or Codex, when a
sign-in is started (first run or Add an AI), IS asked "How do you want to sign
in?" - that is the feature, not a compatibility break. The backward-compatibility
rule protects people who are already signed in. Choosing the account route runs
the same vendor command as before routes existed (`claude auth login`, `codex
login`); tested in `tests/test_no_route_flows.sh`.

`signed_in_plain` (optional): the plain credential check that ignores the
recorded route (the "existing" route always counts as signed in, so after a
failed attempt from it Add an AI uses this to see the real state).

`sign_in_replaces` (optional, no arguments; its status is honoured): status 0 when a sign-in attempt can
leave the AI signed out. Add an AI then records whether it was signed in before;
after a failed or cancelled attempt it checks `signed_in` for real. Still signed
in: the earlier route is restored. Signed out: the route is cleared and it says
"<AI> is now signed out. Open Add an AI to sign in again." It never reports an
old route as restored when the credentials are gone.

The route applies to second opinions too (they start through `keys_run_with`).
Not verified, so not relied on: what Claude does after a declined "use this
key?" answer, a key saved by Claude's own `/login`, an active profile or gateway
session that outranks the choice, which Codex credential wins when a login and
a variable are both present, and whether a free plan is enough for either.

Past chats: Claude keeps `~/.claude/projects/<DIR with every
non-alphanumeric changed to ->/<id>.jsonl` (honours `CLAUDE_CONFIG_DIR`).
Codex keeps `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` whose first line
is `session_meta` with `payload.id` and `payload.cwd` (honours `CODEX_HOME`;
looks back 90 days). Both are read with `jq`; folder names with `"`, `\`,
spaces and unusual JSON spacing are tested.

### 3.4 Dispatcher (`lib/providers.sh`)

| Function | Does |
|---|---|
| `providers_load` | Sources `$SOA_PROVIDERS_DIR` (default `providers/`)`/*.sh`; fills `PROVIDER_IDS` and `SOA_AI_PROCESS_NAMES`. |
| `provider_known ID` | Status 0 if loaded. |
| `provider_has ID FN` | Status 0 if `prov_ID_FN` exists. |
| `provider_available ID` | Status 0 unless `available` exists and fails. |
| `provider_call ID FN [ARGS...]` | Calls it; status 2 if unknown AI or missing function; refuses gated functions for unavailable AIs (section 3.1). |
| `signin_call ID FN ARGS...` (lib/signin-sets.sh) | `provider_call` runs `signed_in signed_in_plain signin_unchecked sign_in sign_in_methods sign_in_replaces list_chats chat_since new_chat_id` through it when `SOA_SIGNIN_SET` is set: a subshell with the set applied (section 24). With no set it is the plain call. `installed install update` never see a set. |
| `provider_can ID CAP` | Status 0 if available and `CAP` is in `caps`. |
| `provider_ready ID` | Installed and signed in. An Antigravity whose account check is unknown counts (it is never treated as signed out). |
| `provider_state ID` | Prints one of `set_up`, `needs_signin`, `not_checked`, `needs_node`, `not_installed`, `not_available`. The one source of the words on screen: "set up", "installed - needs sign-in", "installed - not checked yet". |
| `providers_installed`, `providers_ready`, `first_ready_ai` | Print ids (ready = the only AIs menus offer). |
| `provider_check_command ID ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [DIRS]` | Shared validation for `command` (3.2). |
| `chat_id_ok ID`, `abs_path_ok PATH`, `provider_model_ok ID MODEL` | The checks it uses. |
| `file_mtime FILE`, `new_uuid`, `need_jq`, `short_title TEXT`, `only_chat_since EPOCH` | Helpers for provider files (`only_chat_since` reads `id<TAB>epoch` lines and prints the id only when exactly one is at or after `EPOCH`). |

## 4. UI helpers other files may call (`lib/ui.sh`, `lib/ui-input.sh`, `lib/ui-intro.sh`)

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
| `ui_ask QUESTION DEFAULT` | One line into `UI_ANSWER`, typed key by key (backspace works); shows "(Esc = back)". Enter keeps `DEFAULT` when nothing was typed. Status 1 = Esc or end of input. |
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
| `BRAIN_DIR` | empty = `PROJECTS_HOME/brain` | absolute path, no tab or line break (checked on read and write). The brain that opens when nobody says which (the "usual" brain), always written together with `BRAIN_NAME` |
| `BRAIN_NAME` | `my brain` | any one line. The name of the usual brain; code that means "the brain I am in" calls `brain_name`, not this |
| `PROJECTS_HOME` | `~/Work` | absolute path, no tab or line break (checked on read and write) |
| `DEFAULT_AI` | empty | provider id |
| `CAREFUL` | `ask` | `ask` \| `go` (go only via Settings, after a plain warning and a yes) |
| `PHONE_REMOTE` | `off` | `on` \| `off` |
| `SETUP_DONE` | `no` | `yes` \| `no` (wizard runs until `yes`) |

| Function | Does |
|---|---|
| `config_get KEY` | value or default. |
| `config_set KEY VALUE` | validates (known key, no line breaks, enums, absolute folders), then does the whole read-change-write under lock `config`, writing a new file and moving it into place. Status 1 if refused, 75 if the lock stayed busy for 10 s. |
| `config_set_many KEY VALUE...` | every pair is checked first, then all are written in ONE locked write (one new file, one move). Nothing is written if any pair is refused. `config_set` is the one-pair case. |
| `config_dir`, `config_file` | paths. |
| `projects_tsv`, `brain_dir`, `brain_name` | now in `lib/brains.sh` (section 22): the project list, folder and name of the brain THIS WINDOW is in; with no window brain settled they are the old single list, `BRAIN_DIR` (or the default) and `BRAIN_NAME`. `config_get BRAIN_DIR` is read only inside the brains code. |
| `slug_ok TEXT` | `[a-z0-9-]+`. |
| `tsv_field_ok TEXT` | no tab, CR or LF. |
| `tsv_split LINE` | `TSV_FIELDS` array, **keeping empty fields** (`IFS=$'\t' read` drops them; do not use it for TSV). |

`projects.tsv`: `slug<TAB>absolute local path`, one per line,
both fields checked with `slug_ok` / `tsv_field_ok`. There is one per brain, `<config folder>/brains/<id>/projects.tsv`; the old
`<config folder>/projects.tsv` is copied to the first brain on migration and
left in place (section 22). `brains.tsv` (same folder) is the list of brains.

## 6. State, locks and activity (`lib/state.sh`)

State folder: `${SOA_STATE_DIR:-${XDG_STATE_HOME:-~/.local/state}/son-of-anton}`.

| Function | Does |
|---|---|
| `state_dir` | path. |
| `soa_with_lock NAME WAIT_SECONDS CMD [ARGS...]` | runs `CMD` holding lock `NAME`. Status of `CMD`, or 75 if still busy after the wait. **Nothing `CMD` starts inherits the lock**: with `flock`, the lock is held by a small keeper process (`flock -o`, which ignores Ctrl+C and lets go within a second if the shell that took it dies; its pid is in `SOA_LOCK_KEEPERS` while `CMD` runs), never by the shell, so a git credential cache or a background tidy-up cannot keep it. Where `flock` is missing the lock is a link `NAME.lock.d` whose text is the holder's pid and start time (`ps -o lstart=`); a waiter takes it over when that holder is gone or the pid now belongs to another process, and only one waiter can take over a given holder (a `mkdir` named after it, and the link is removed only if it still names that holder) A real folder there (an older version's lock) is waited for as before. The deliberate shared test-folder lock in `lib/scratch.sh` is taken with its own handle and is not affected. **Lock names:** `install` (launcher copy), `tools` (AI updates), `brain` (every change the launcher makes to a brain: fetch/fast-forward, Save my notes, scaffolding; a chat registers itself under it before starting), `config` (settings file), `history` (history file), `second` (one second opinion at a time). **Lock order: `second` first, then `brain`; never hold `brain` while an AI runs and never take `second` while holding `brain`.** |
| `soa_locks_let_go` | lets go at once of every lock THIS shell holds through `soa_with_lock` (its own keepers, newest first; `SOA_LOCK_KEEPERS` and `SOA_LOCK_FDS` are then empty); other shells' locks are never touched. For a signal handler that is about to exit (second opinion, adding a brain), so a caller looking straight after finds the lock free instead of up to a second later. Bounded: about 2 s in all, however many keepers (one budget of 20 reads of 0.1 s on their pipes); past that it carries on to the exit regardless, so a handler never hangs. The normal release at the end of `soa_with_lock` has its own, longer bound (100 reads, about 10 s), so on a slow machine it returns only once the lock is really free and the next caller is not told "busy" by mistake, yet still never hangs. Always 0. |
| `chat_register PID DIR AI` / `chat_unregister PID` / `chat_reap` | records of chats this launcher started (`running/<pid>` = `DIR<TAB>AI`). `session_run` does this for you. |
| `ai_active_in DIR` | status 0 if a recorded live chat, or any process named in `SOA_AI_PROCESS_NAMES`, has its working folder at or below `DIR`. The silent start-up update never changes a brain while this is true; a save the person or an AI asked for may (section 23). |
| `path_inside PATH ROOT` | equal or below (not just a shared prefix). |
| `run_limited SECONDS CMD [ARGS...]` | like `timeout` but works for shell functions; the command runs in its own process group with no keyboard; on time-out the whole group gets TERM, then KILL after 2 s, and is reaped. 124 when time ran out. |
| `resolve_path PATH` | absolute path with links resolved, even when the end does not exist yet. |
| `brain_subdir_check REL` | absolute path of brain folder `REL`, or **status 2** ("no safe folder") when `REL` is absolute, has `.`/`..` parts, is the brain itself, or leads outside the brain once links are resolved (dangling links included). |

## 7. Chats and history (`lib/sessions.sh`, `lib/chats.sh`)

History file `state_dir/history.tsv`, one chat per line, tab separated, no
header:

```
entry_id  started(epoch)  brain  ai  project  role  chat_id  model  signin_set
```

`signin_set` (column 9) is the id of the sign-in set the chat
was started in. It is written ONLY when a set is in use: a line for this
computer's own sign-ins has exactly 8 columns, byte for byte as before, with no
trailing tab. A missing column 9 counts as the default (an awk read of `$9`
gives empty). Every reader after the merge with more-than-one-brain
(`history_last`, `history_second_since`, `history_in_other_set`,
`_history_set_locked`, `_history_drop_locked`, and the split-field readers in
`chats.sh` and `menu.sh`, which use fields 1 to 8) handles both 8 and 9
columns. It is the only change to the format from the sign-in sets feature, so it merges with
any other change that adds a field at the end. `history_last`,
`history_second_since` (and so "Carry on" and "Last time") only see lines of
the current set; `_chat_go resume` refuses an id that the history records under
another set (`history_in_other_set`), and Older chats come from the AI's own
list, which is per set already.

`entry_id` is a unique uuid per line; `brain` is the brain's full path with
links resolved (`brain_canonical`); `project` is a slug or empty (a plain
brain chat); `role` is `solo`, `pair` (the main AI in a pair-up) or
`second` (a second opinion); `chat_id` empty = not
known yet; `model` empty = usual model. All writes happen under lock
`history`.

| Function | Does |
|---|---|
| `history_add STARTED AI PROJECT ROLE CHAT_ID MODEL` | appends (current brain and current sign-in set added) after checking every field; prints the new entry id. Status 1 if refused. |
| `history_last [AI] [PROJECT]` | newest matching line **for the current brain only** and **never a second opinion** (role `second`); `PROJECT` = `-` means "no project". "Carry on" and "Last time" use it. Values reach `awk` through the environment (`ENVIRON`), never `awk -v`, so a backslash in a folder name is kept as it is. |
| `history_second_since AI STARTED` | the `second` lines for the current brain and AI with no project, started at or after `STARTED`. Used by Carry on. |
| `history_drop ENTRY_ID` | takes an entry back (a run that never started: second opinion refused because the brain was busy). |
| `history_set_chat_id ENTRY_ID CHAT_ID` | fills in an id learned after the chat (only if still empty). |
| `brief_render FILE KEY=VALUE...` | replaces `{{KEY}}` (KEY = letters, digits, `_`) literally, in ONE pass: text inserted for one key is never scanned again (a value may contain `{{OTHER}}`). Unknown, empty (`{{}}`), odd (`{{@}}`) or malformed placeholders (a span holding another opener, like `{{odd {{A}}}}`) stay exactly as written, their contents never rescanned, with no error output; the first of a repeated key wins. |
| `session_build ACTION AI MODEL CHAT_ID PROMPT [EXTRA_DIR...]` | `command` for a chat **in the brain folder**, with `CAREFUL` from config and phone-remote flags (via `SOA_EXTRA_OPTS`) when on. When the AI refuses, its own stderr message is shown once (first line a warning, further lines notes) and status 1 is returned; with no message of its own "Could not start that chat." is shown. Callers (`_chat_go`, `_project_chat_go`) only `return 1`, so a person never sees two stacked messages, and nothing is recorded in the history for a refused start. |
| `session_run [STDIN_FILE] [STDOUT_FILE]` | runs `SOA_CMD` in `SOA_CMD_CWD` in the foreground (creates the folder if missing). Before starting, the chat records itself while holding lock `brain` (waits `SOA_BRAIN_LOCK_WAIT`, default 30 s); if that fails it says "Your brain is being updated just now..." and returns 75 without starting. Returns the AI's status. Ctrl-C reaches the AI, not the launcher. **Keys hook:** when a function `keys_run_with` exists (`lib/keys.sh`), the AI is started as `keys_run_with AI_ID "${SOA_CMD[@]}"` instead of `exec`; core never exports or prints a key. `AI_ID` is `SOA_CMD_AI`, set in ONE place: `provider_call ID command ...` sets it to `ID` when the command was built successfully and clears it on every failure (and `session_run` clears it after every run or early failure). So it can never name a different AI than the command in `SOA_CMD`. Code that fills `SOA_CMD` by hand (not through `provider_call`) gets the executable name passed instead. |
| `_chat_go` / `_project_chat_go` (callers of `session_run`) | In this order, after `session_build`: `update_wait_for AI` (below); `_chat_can_start AI` (the working folder can be made and the AI program is on `PATH`, else a plain line and nothing recorded); `history_add`; `_chat_run_recorded ENTRY`, which runs `session_run` and takes the history line back (`_chat_unrecord`, under lock `history`) when the chat never started: brain busy (75), the program could not run (126, 127) or Ctrl-C (130, 143) before the chat registered itself. For every one of 126, 127, 130 and 143 the deciding fact is the start flag, so an AI that ran and itself exits 126 or 127 keeps its line. The flag is made by a watcher (`_chat_watch_start BASELINE FLAG`, pid in `_CHAT_WATCHER`, started in the launcher's own shell and waited for) when the first new record appears in `running/`; the watcher ends by itself when the flag is made, when the launcher is gone (it then removes the flag) or after the brain wait plus 5 s, and `start-flag.<pid>` is always removed. A chat that never started prints no "Back from" and leaves no Carry on line. |
| `update_wait_for AI` | Waits only while AI itself is the AI named in the update marker `state_dir/updating` (one line: AI id, updater pid, updater start time, tab separated) by a live updater (pid alive and start time equal; a dead or reused pid means the marker is ignored). One line ("Updating NAME, one moment...") when it has to wait, then polls each second until the marker is gone or names another AI; no wait at all for any other AI, and the `tools` lock is never consulted. Cap `update_wait_secs`: `SOA_UPDATE_WAIT` when it matches `^[0-9]{1,3}$` and is 5 to 900 (checked before any arithmetic), else 180. At the cap: "NAME is still being updated. Try again in a minute, or pick another AI." and status 1 (the caller starts and records nothing). Other files (a second opinion) call it with an AI id. |
| `update_mark_set AI [PID]` / `update_mark_clear [PID]` | Written by `_tools_update_each_marked` (run under lock `tools` by `tools_update_background` at launch AND by Settings, "Update now") through `_update_run_marked AI`, which runs the AI's update in its own process group (limit 300 s, its watcher ends with the update). The update process names ITSELF (pid and start time) in the marker as its very first act, before it replaces anything; until then the marker names the updater. The updater's traps never remove a marker, so there is no moment at which a running update is unmarked. If the updater itself is stopped (HUP, TERM, window closed) the update goes on and the marker stays true until that process ends, after which it is ignored as dead: a live update is never unmarked. Clear removes only a marker that holds the given pid. |
| `session_after AI ENTRY_ID STARTED CHAT_ID` | saves an id found with `chat_since` (only when exactly one fits), then prints the one-line summary ("Nice work. 3 notes changed in your brain."). |
| `changed_files_since DIR EPOCH` | count, ignoring `.git`. |
| `chat_carry_on` (menu 2) | reopens the newest non-second chat. A generic "most recent chat" could be a second opinion asked in the brain, so when one is recorded after that chat the launcher resumes the newest chat that is not a known second opinion, by id; if a second opinion's id is not known (or nothing else is left) it says it cannot tell and starts nothing ("Choose Older chats"). Same in the "no history yet" fallback. A chat is reopened **by id** only when its history line has a saved id AND the AI has `older_chats` (the `resume` mode). Every other route is the AI's "continue the latest" mode (`carry_on`), which cannot tell a second opinion from a chat, so it is **guarded** (`_carry_latest_ok`): if a second opinion for that AI and brain was recorded since the last chat, nothing is started and the line is "The last thing this AI did here was a second opinion, and it cannot reopen an earlier chat. Start a new chat instead." An AI without `carry_on` gets "Carry on is not available for NAME." |
| `choose_ai CAP` | "Which AI?" over ready AIs that have `CAP`; skipped when only one; `DEFAULT_AI` is the Enter choice. Sets `SOA_AI`; status 1 = back or none ready (it says so). |
| `choose_model AI` | "Which model?"; Enter = first. Sets `SOA_MODEL`; status 1 = back. |
| `careful_ok AI` | in `ask` mode, warns and asks before starting an AI without `careful`. |
| `pair_notes MAIN SECOND` | before a pair-up starts, shows the main AI's `careful_note CAREFUL new` and the second AI's `careful_note CAREFUL second_opinion`. `pair_menu` calls it. |

### 7.1 `soa second-opinion` (`lib/opinion.sh`)

The AI inherits no launcher descriptor: `_session_child` starts
the AI as a CHILD of the chat's own process (which keeps the launcher's locks,
for example the chat's test folder, and releases them when the AI ends) and
closes every inherited descriptor above 2 in that child first
(`_close_inherited_fds`, no `eval`: `{n}>&-`). A helper the AI leaves in a new
session therefore cannot hold the `second` lock, or any lock, open. Waits for a
lock use `_opinion_with_lock` (short steps) and the Codex add-ons check runs in
the shell itself, so a signal during either acts within about a second.
After a successful run only a group whose leader is really gone is stopped
(`_kill_group_if_gone`); a live process under that number is never signalled.

Stopping: when the second AI's main process ends, on
success as well as on time-out and signals, `run_limited` (with
`SOA_LIMITED_REAP=1`) stops its WHOLE process group (TERM, a short grace, KILL)
before the `second` lock is released, so a helper it left running (an add-on
server, a background shell) can never keep the lock open. The timer is frozen,
its `sleep` ended and then the timer itself killed, in that order
(`_stop_watcher`), so there is no race with the group stop. Lock functions are
not changed.

One limit means one limit: `OP_DEADLINE` is computed once; the wait for
the `second` lock, both `brain` waits, the Codex add-ons check
(`SOA_PROBE_LIMIT`), the AI's run and the kill grace all draw on what is left.
The AI needs at least `SOA_OPINION_MIN_RUN` seconds (20, or half of a limit
under 40); if less would remain it is not started and the busy line is given.
The whole command returns within `SOA_OPINION_LIMIT` plus about 3 seconds. The
answer is never started without a safe cache folder: "I have no safe place to
keep the answer while it is written. Nothing was asked." (status 2).
`briefs/pair.md` says to run it in the foreground and wait; INT is only
handled when the command is not started as a background job (a background job
ignores INT), TERM and HUP always.

Time limit and clean-up: the whole command, waiting for another
opinion included, has one limit, `SOA_OPINION_LIMIT` seconds (default 110;
only a whole number from 5 to 1800 is accepted, anything else means 110). The
second AI runs under `run_limited`, so on time-out its whole process group is
stopped. The command then prints exactly "The second AI did not answer in
time. Carry on without it, or ask again with a shorter question." and exits 124;
nothing is saved. TERM, INT and HUP stop the second AI's group, remove the
working files and the running-chat record, release the lock and exit 143, 130
or 129 (SIGKILL cannot be caught). `briefs/pair.md` tells the main AI the limit
(`{{OPINION_LIMIT}}`) and what that line means. Inside a sign-in set only
(section 24.2), the other AIs' key and sign-in folder variables are removed from
this process (`keys_scrub_foreign`) and by `keys_run_with`; with no
set nothing is removed.

```
soa second-opinion --ai ID [--project SLUG-OR-FULL-PATH] --ask FILE [--model ID]
```

The only way the main AI in a pair-up asks the second AI. It checks:
the AI is known, available, ready and has `second_opinion`; the model
(default `opinion_model`) is in `models`; the question is a readable file
(relative paths from the current folder); the project, when given, is a
full path to an existing folder or a slug passed to `project_path SLUG`
(`lib/pair.sh`); `handoff` in the brain passes `brain_subdir_check` (else status
2, nothing written). It prints `Asking <AI> for a second opinion.
<careful_note CAREFUL second_opinion>`, takes lock `second` (if busy:
"Another second opinion is still running; waiting for it to finish.", up to
`SOA_OPINION_WAIT`, default 900 s), runs the second AI **read-only** in the
project folder (or the brain), no extra folders, question on standard
input, standard output to a temporary file in the launcher's cache folder (`<cache>/son-of-anton/second-opinion/`, mode 700; never the brain). While it runs the
launcher records itself as a running chat **in the brain** (`chat_register`,
removed at the end), so a brain update sees the brain as busy for the whole
opinion even when the second AI works in a project folder. The folder and
answer-path checks, the temporary file and that record are made inside a
short `brain` lock section (busy for `SOA_BRAIN_LOCK_WAIT`: "Your brain is
being updated just now...", status 74); the save is a second short `brain`
section. The final path is checked: if it exists it must be a regular file
inside the brain once links are resolved (a folder, a dangling link or a
link to anywhere outside is refused with "I could not save the answer:
something is in the way ...", status 2, before the AI runs). On success the
answer is printed, then moved with `mv -T` (never into a folder) to
`handoff/OPINION-<name>.md` in the brain through a short-lived `.opinion.*` file in `handoff` that is removed on every exit path (`<name>` = the project slug,
the project folder's name made safe, or `brain`; the latest answer replaces
the previous one), followed by "(Saved in your brain:
handoff/OPINION-<name>.md)". History role `second` (with the slug when
given). If saving fails the answer is still shown, with "I could not save
the answer in your brain" and status 1. Exit status: the second AI's (no
answer saved on failure); 2 bad input; 74 brain busy; 75 another second
opinion still running after the wait ("Try again when it has finished.").

## 8. Self-update (`lib/self-update.sh`, `lib/selftest.sh`)

| Function | Does |
|---|---|
| `selfupdate_launcher` | under lock `install` (no wait): if the installed copy tracks an upstream, `git fetch` with a 20 s limit (`SOA_NET_TIMEOUT`); offline = silent. Skips if the copy has local edits. **Before switching**, the new commit is exported (`git archive \| tar`) to a temporary folder and its `bin/soa --selftest` run there; failure = bad commit remembered (not retried), "Update skipped". Then `merge --ff-only --no-overwrite-ignore` (an untracked or ignored file in the way = "Update skipped: some files in the installed copy are in the way."). Then the installed copy's own selftest; on failure `reset --keep` back, checking its status **and** that HEAD is the old commit. If that roll-back fails: a `updates-paused` marker in the state folder, "Updates are paused ... Please run the Son of Anton installer again.", and no further update attempts. Status `SOA_UPDATE_RESTART` (10) = updated; `bin/soa` then restarts itself. |
| `soa_version` | short commit id. |
| `soa_version_number` / `soa_version_line` | the number in `VERSION` (one line, three numbers, nothing else; anything else reads `unknown`); `soa --version` prints `son of anton 0.1.0 (abc1234)`, or just the number without git. |
| `soa_update_whats_new OLD_ID` | after an update, when the number changed: `Updated to 0.2.0.` then `What's new:` and the bullets of every `CHANGELOG.md` section newer than the old number, up to the new one, newest first. Capped at 12 lines (11 and `and more`). Changelog text is outside text: only `- ` lines, printable ASCII only, cut at 70 characters, printed through the UI helpers with a fixed format. Number unchanged: the old line `Updated to the newest version (now on ID).` |
| `tools_update_due` / `tools_update_background` / `tools_update_now` | AI tool updates at most every 20 h, in the background at launch (log in `state_dir/tools-update.log`), or now from Settings. A failure is a plain warning, never a stop. |
| `soa_selftest` | syntax of every file, every required provider function present for every provider, commands built for every AI that is available (installed or not) and only for declared capabilities, config/history/menu round trip in a throwaway folder. It never runs any AI tool or any other program of the person's (recording stand-ins for every AI program, node and npm sit first on `PATH` for the whole check, and a call to one fails it and names it, so this holds whatever the launcher's functions are called; it also fails when a function the launcher relies on, such as `soa_npm_ai_node_ok` or `_codex_mcp_off_args`, is missing): the one probe that did (Codex's add-on list for a second opinion) is swapped for an empty answer inside the self-check's own subshell, and is tested on its own. A broken, old or hanging AI tool can therefore never fail the self-check, block a self-update or make the installer move a healthy copy aside. |

**Release line.** `VERSION` and `CHANGELOG.md` sit at the repo root. The changelog may begin with one `## Unreleased` section. Release sections follow in newest-first order. The first release must match `VERSION` and contain a `Released YYYY-MM-DD` line and at least one `- ` bullet of its own. `tests/test_release_version.sh` enforces this. People follow the `stable` branch; `main` is work in progress. A fresh install (`install.sh`; the Windows installer hands over to it) is a full clone with `--branch stable` when the origin has `stable`, otherwise the default branch as before; it is not single-branch so the updater needs nothing special (its upstream is `origin/stable`). The one-line install commands and `RawBase` use `.../stable/`. `SOA_CHANNEL=stable|main` (any other word means `stable`) is a test and maintainer override, with no menu.
A copy whose upstream is `origin/main` is moved to `stable` by the launcher's update (and by the installer's next run) when `stable` exists on the origin: only with no hand edits ("Not moved to the steady version: the installed copy has been edited by hand."), only when its HEAD is an ancestor of, or level with, `stable` (otherwise "This copy is ahead of the steady version, so it keeps following the newest changes instead." and it carries on following `main` as before), under the `install` lock, with the same pre-check in a temporary folder as any update, then one `checkout --no-overwrite-ignore -B stable --track origin/stable` that changes files and branch together, then the installed self-check, and on failure a checkout back to the old branch and `reset --keep` as the roll-back. (The "ahead" line is shown at most once a day; the stamp is `ahead-notice` in the state folder.) With no `stable` on the origin nothing differs from before. `SOA_UPDATE_STATE` is `current` after a successful check with nothing newer; Settings, Update now says `You have version N.` and `That is the newest version.` only then, else `Launcher check finished.`
Time limits: the update's fetch and self-checks use `_su_limited` (`timeout` where it exists, the launcher's own `run_limited` otherwise, as on a Mac). If HEAD is not an ancestor of the upstream (history rewritten online, or saves of the copy's own), the launcher says "The installed copy cannot be updated in place. Please run the Son of Anton installer again. It will fix this." (not the "in the way" line, which stays for stray files); `install.sh` treats that case as needing a fresh copy (old one moved to its dated backup folder; settings live elsewhere and are untouched; nothing is reset or forced). The move from `main` to `stable` switches branch and files in one `checkout --no-overwrite-ignore -B stable --track origin/stable`, so it is never left looking like that case. Settings, Update now: after any update it shows the Updated/What's new lines (when the number changed), runs the AI updates, then restarts into the new copy with the original arguments (`exec bin/soa`, as start-up does); if there is no `SOA_ORIGINAL_ARGS` it says "Close and open Son of Anton to finish the update." and exits.
`scripts/release.sh` (maintainer only; the self-check and installer ignore it): `--check` refuses unless the tree is clean, HEAD is `main` and level with `origin/main`, `VERSION` is valid and newer than every `vX.Y.Z` tag (here or on origin), `CHANGELOG.md` has a `## VERSION` section with a bullet, and `stable` (if it exists) is an ancestor. `--go` runs the check, needs the typed words `release X.Y.Z` read from a terminal (piped input is refused; `SOA_RELEASE_TEST_ALLOW_PIPE=yes` is a test-only override), then one atomic plain push of `HEAD` to `stable` and the tag `vX.Y.Z`. No force, no delete, nothing without `--go`.

`soa_selftest` runs in a subshell with a throwaway `HOME` and `TMPDIR` (`CODEX_HOME`,
`CLAUDE_CONFIG_DIR` unset): the person's own AI settings can never turn it red.
The subshell removes that folder on exit, Ctrl-C or TERM; the caller's
environment and traps are untouched.

`bin/soa` options: `--help`, `--selftest`, `--version`, `--no-update`,
`--setup-only` (the first-time wizard, then exit with no menu: status 0 when
setup completed or was already done ("Setup is already done."), non-zero when
cancelled; `soa_setup_only` in `lib/menu.sh`), and the subcommand
`second-opinion` (7.1).
Without a terminal (and without `SOA_INPUT=pipe`, which tests use to feed
keys) it updates, then prints how to open it and exits 0.

## 9. Start-up order (`lib/menu.sh: soa_start`)

1. `selfupdate_launcher` (bin/soa) and restart if updated.
2. `tools_update_background` (skipped with `--no-update`).
3. `brains_settle` (`bin/soa`, section 22): decides which brain this window is in
   (`--brain`, else an inherited `SOA_BRAIN`, else the usual brain), exports `SOA_BRAIN`.
   Then `brain_update_at_launch` for that brain.
4. `ui_intro`.
5. If `SETUP_DONE` is not `yes`: `setup_wizard`. Else if no AI is set up:
   `setup_ai_first_run`. **Core prints nothing here: that function
   asks "You have no AI set up yet. Which would you like?" itself, once.**
6. Main menu: `1 chat_new`, `2 chat_carry_on`, `3 chat_older`,
   `4 projects_menu`, `5 pair_menu`, `S settings_menu`, `0` close.
   With two or more brains: `B Switch brain` (after Helpers) and the Tab key
   (section 22). With one brain the menu is exactly as before.

Wizard end of input: `ui_read_key` sets `UI_EOF` to 0 before its read and to 1 only when
that read fails (the wizard also resets it before each step). When `UI_EOF` is 1 after
any step (whatever the step returned), `setup_wizard` says "Setup was stopped
before it finished." and returns 1, without "All set." and without writing
`SETUP_DONE`; the next start runs the wizard again from step 1. No extra read is ever made, so nothing
typed ahead is lost. A step that sends the person back must have read a key.
`setup_wizard` prints "All set." only after `config_set SETUP_DONE yes`
succeeded; otherwise it says setup could not be saved and returns 1
(`soa --setup-only` then exits non-zero).

Wizard (`lib/setup.sh`), shown as `Step N of 8`, in this order:
`setup_git_name_step`, `setup_github_step`, `brain_link_step`,
`name_setup_step`, `talk_setup_step`, `setup_wizard_ai_step` (core:
ticks off a ready AI, else calls `setup_ai_first_run`),
`careful_setup_step` (core, "How careful"), `setup_shortcut_step`.
`careful_setup_step` and Settings `5 Careful mode` call one function,
`_careful_screen setup|settings`, so the question, the notes and the "Just go"
warning are the same text. In setup Enter keeps `Ask first`; `Just go` needs
the same explicit yes, and anything else leaves `Ask first`; Esc or `0`
returns `SOA_BACK`; end of input returns 1 (skipped, CAREFUL untouched). It
returns 0 when a choice was saved or kept. If the setting cannot be written it says so in one plain line and returns 1 (Settings, Careful mode returns 1 too); it never claims a choice that was not saved. End of input anywhere, including at the "Turn off the questions?" warning, writes nothing and returns 1 with `UI_EOF` still 1. For each set up AI without the
`careful` capability it first prints the same line `careful_ok` uses.
Each step returns 0 done, `SOA_BACK` to go back a step, anything else = skipped ("You can do
this later in Settings").

Settings (`settings_menu`): `1 Add an AI` -> `setup_ai_add` ·
`2 GitHub sign-in` -> `setup_github_settings` · `3 Brain` ->
`brain_settings` · `4 Projects folder` (core) · `5 Careful mode`
(core) · `6 Phone remote` (core) · `7 Save my notes now` ->
`brain_save_notes` · `8 Update now` (core) · `9 Remove a saved key`
(shown only when `setup_ai_remove_key` exists; it returns 1 when nothing was
removed and prints every message itself; core adds none) ·
`0 Back`.

Wording: the one word for an AI that is installed and signed in is "set up"
(never "ready") everywhere a person reads it: menu, Add an AI, Settings,
wizard and error lines.

## 9.1 Node on demand (`lib/node.sh`, core)

| Function | Does |
|---|---|
| `soa_need_node [MIN]` | 0 when `node` and `npm` are both available (and, with `MIN`, Node is version `MIN` or newer). Otherwise, if `$SOA_ROOT/install.sh` exists: one plain line ("This AI needs a free helper program called Node...", or with an old Node "This AI needs Node 20 or newer, and this computer has Node 18."), asks "Go ahead?", on yes runs `bash "$SOA_ROOT/install.sh" --only node [--min MIN] --yes` with the terminal attached, then checks the version again (still too old = says so, returns 1); on no returns 1. With no `install.sh`: says plainly that Node is needed and returns 1. Never use it in unattended code (it asks a question). Note: the route is the system's package manager; the launcher does not fetch a Node of its own, so on a system whose package manager only has an older Node it ends with a plain pointer to https://nodejs.org. |
| `soa_node_major` / `soa_node_fits MIN` | the main version of `node --version` (`run_limited 10` when its helper tools exist; a missing node, a hung node or an answer that is not a version has no version and never fits), kept for 3 seconds per process by the path of the node (`soa_node_forget` drops it); `soa_node_fits` with an empty or non-numeric `MIN` means any Node. |
| `soa_node_route MIN [LABEL]` | the ONE place that decides how a missing or too-old Node is got (a later change that gives the launcher its own Node replaces only this). Today: `install.sh --only node --min MIN --can-help` first (no password, nothing installed: asks the package manager, with `apt-cache policy nodejs`, `dnf -C -q info --available nodejs`, `zypper --no-refresh info nodejs` or `pacman -Si nodejs` (the candidate, not the installed copy; from disk only, each limited to 20 s, no installer banner), which Node it would install; when that is older than `MIN` it says so plainly, points to https://nodejs.org or nvm, and the route stops with status 1; unknown = nothing ruled out), then asks "Go ahead?" and runs `install.sh --only node --min MIN --yes` (its exit status is returned to the caller as it is), then checks. A fresh install of an AI that runs on Node (`_setup_ai_connect`) checks Node FIRST, with this route, and stops there when it cannot help: no "Go ahead?" for the AI and no "try again from this list". `LABEL` names an AI that is already installed ("Gemini is installed, but it needs Node 20 or newer and this computer has Node 18."). |
| `soa_npm_ai_node_ok BIN PACKAGE` | 0 unless `BIN` is the launcher's own npm copy and Node is older than `prov_BIN_node_min`. A provider with `node_min` also offers `node_problem` (status 0 = its own copy is there but Node is too old or missing); `provider_state` then answers `needs_node` (listed in Add an AI as "installed - needs a newer Node"), never `not_installed`, and `installed` stays false so the AI is not offered for chats. |
| `soa_npm_install PACKAGE` | `npm install -g --prefix "$HOME/.local" PACKAGE`; returns npm's status. For installs AND updates, so no administrator rights are ever needed. |

Every AI installed with npm (Codex, Gemini) uses two shared helpers, so the
"only touch the copy that actually runs" rule is written once:

| Function | Does |
|---|---|
| `soa_npm_is_ours FILE PACKAGE` | 0 only when `FILE` (links resolved) lies inside `~/.local/lib/node_modules/<that exact package>/` (scoped names such as `@google/gemini-cli` included; a version suffix like `@latest` is ignored) with no deeper `node_modules/` in between. A nested dependency, or another package that provides the same program name, is not ours. |
| `soa_npm_ai_install BIN PACKAGE LABEL` | Does nothing when `BIN` is already found and Node fits it (an own copy with a too-old Node goes through `soa_need_node MIN`). Uses the minimum from `prov_BIN_node_min`. Refuses to replace a foreign file at `~/.local/bin/BIN`. Otherwise `soa_need_node && soa_npm_install PACKAGE`, then checks `command -v BIN` is the new copy; if another copy is in front (or it is not visible yet) it says so plainly and returns 1. |
| `soa_npm_ai_update BIN PACKAGE LABEL [OWN_UPDATE_ARG...]` | `BIN` not found = fail; the launcher's own npm copy = `soa_npm_install PACKAGE`, then it checks that the copy that runs is still that one (otherwise it says so and returns 1); an own copy whose Node is too old is not updated (plain line, status 1); other copies go through `soa_mise_ai_update`. The fallback runs `BIN OWN_UPDATE_ARG...` when the tool has an update command, and otherwise (or if that fails) says "This copy of LABEL was installed another way, so it has to be updated the way it was installed." (status 1, so the caller never says "up to date"). Never creates a second copy, never asks a question. |
| `soa_mise_ai_update BIN FALLBACK [ARGS...]` | When mise is on PATH, reads all current requests with `mise ls --current --json`. Matches the resolved executable against the installed paths of the provider's supported identities. For shims and recognized shell wrappers, it checks the executable from `mise which`, scoped to the wrapper's explicit tool when applicable. Upgrades only a uniquely matched tool with every current request installed, using `mise upgrade TOOL` within the provider's existing time limit. An unreadable inventory, unresolved mise ownership, missing request, failed upgrade or failed version check returns 1. When mise is absent or the executable is external, calls the fallback. |

A changed set of installed versions reports that the AI was updated. If the
set is unchanged and mise emitted warnings or other output besides its normal
confirmation, the report says the version has not changed. A clean run with
the same installed versions reports that the AI is up to date.

The providers: `prov_codex_install` = `soa_npm_ai_install codex @openai/codex@latest Codex`,
`prov_codex_update` = `soa_npm_ai_update codex @openai/codex@latest Codex update`;
`prov_gemini_install` / `prov_gemini_update` the same with
`@google/gemini-cli@latest` and no own update command (Gemini has none).
Grok and Antigravity use their vendors' own installers (`curl` to a temporary
file, then run), not npm. Claude and Grok check for mise before trying their
own update commands.

## 9.2 Keys and routes hooks

- `lib/keys.sh` (keys) is loaded before `setup-ai`. Its functions:
  `keys_set NAME` (reads the value from standard input, hidden), `keys_get`,
  `keys_check NAME REGEX`, `keys_list` (names only), `keys_remove NAME`,
  `keys_env_for AI` (fills `KEYS_ENV` with `NAME=value` for the names the AI's
  `key_env` lists, only on the `key` route), `routes_get AI`, `routes_set AI
  ROUTE`, `routes_clear AI` (`ROUTE` = `account`, `key` or `existing`; none
  chosen = nothing handed over). Keys live in `config_dir/keys`, routes in
  `config_dir/routes`, both owner-only and written under lock `config`.
- `keys_run_with AI_ID CMD [ARG...]`: core starts every AI through it when it
  exists (chat start in `session_run`, second opinion in `soa second-opinion`).
  On the `key` route the AI sees its saved key and none of its other key
  variables; on the `account` route none of its key variables; on `existing`
  or no route the environment is untouched. The export is done in a subshell
  by a builtin, so a key is never in argv, output, history or the brain. Core
  never exports or prints a key.
- `AI_ID` is `SOA_CMD_AI`, set only by `provider_call ID command`. Code in other files
  never builds `SOA_CMD` by hand: project chats and Pair up go through
  `session_build` / `session_run`, so the id for Antigravity is `antigravity`,
  never the program name `agy`.
- `setup_ai_remove_key`: 0 = a key was removed, 1 = nothing removed.
  The function owns every message ("You have no saved keys." when the store is
  empty; nothing extra when the person backs out); core's Settings prints
  nothing of its own. Settings shows "Remove a saved key" only when it exists.

## 10. Feature contracts and acceptance cases

Every feature: tests first; stub executables for every outside tool (`gh`,
`git` remotes as local bare repos, `npm`, `curl` replaced by stubs);
throwaway `HOME`; `tests/run.sh` green including shellcheck; back works at
every question; no jargon on screen; no `eval`; no personal data.

### More AIs and "Add an AI"

Files: `providers/gemini.sh`, `providers/grok.sh`, `providers/antigravity.sh`,
`lib/keys.sh`, `lib/setup-ai.sh` (Antigravity and the keys file were added
after the first contract; see 3.1 and 9.2 for their functions).

Functions:
- every function in section 3.1 for `gemini` and `grok` (including
  `careful_note`), plus `available` where the official CLI cannot be
  confirmed.
- `setup_ai_add` -> 0 if an AI became ready, 1 otherwise.
- `setup_ai_first_run` -> 0 if an AI is ready afterwards, 1 if "not now".

Acceptance cases:
1. `soa --selftest` passes with the new provider files present.
2. Each new provider's `careful_args` returns the exact verified arrays for
   `ask`/`go` x each use the provider declares (`new`, and `resume` /
   `carry_on` / `second_opinion` where its `caps` have `older_chats` /
   `carry_on` / `second_opinion`), tested element by element; `caps` lists
   only verified capabilities.
3. Each new provider's `command` builds exact arrays for every action it
   declares (an action whose capability is missing is refused), with spaces, quotes, `$`, `&`, `;` in folders and prompts kept intact.
4. A provider whose official CLI could not be confirmed reports
   `available` = 1 and is shown as "not available yet", never installed;
   `provider_call` refuses its install/sign-in/command with the plain
   message (section 3.1).
4a. `careful_note` gives one honest sentence for every mode and use; `caps`
   includes `careful` only if interactive `ask` is verified to ask before
   edits (otherwise `careful_ok` warns).
4b. `command` starts with `provider_check_command` and uses the
   options-then-`--` layout: leading-dash prompts, ids, folders and models
   are tested for every action the provider declares.
4c. `second_opinion` is declared only with a read-only argument set checked
   against the tool's own help and docs (cite them in a comment); otherwise
   the AI cannot be the second opinion.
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

### Brain, GitHub, Save my notes

Files: `lib/brain.sh`, `lib/brain-send.sh` (review and send of saved notes,
loaded by `setup-github.sh`), `lib/setup-github.sh`, `template/brain/`.
Real names: `setup_git_name_step`, `setup_git_name_change`, `setup_github_step`,
`setup_github_settings`, `brain_link_step`, `brain_settings`,
`brain_make_online_copy`, `brain_save_notes`, `brain_update_at_launch`,
`brain_conf_get`, `brain_scaffold`, `brain_scaffold_locked`,
`brain_check_folders`.

Functions:
- `setup_git_name_step`, `setup_github_step`, `brain_link_step` (wizard
  steps: 0 / `SOA_BACK` / 1).
- `setup_github_settings`, `brain_settings`, `brain_save_notes` (0/1).
- `brain_update_at_launch` (always returns 0; prints only warnings).
- `brain_conf_get KEY` -> **absolute** folder for `NOTES_DIR TOPICS_DIR
  INCIDENTS_DIR DEVICES_DIR PROJECTS_DIR MEMORY_DIR` (status 1 for other
  keys; **status 2 = no safe folder**, and every caller must refuse to
  write). Both `brain.conf` values and the defaults go through
  `brain_subdir_check`. `lib/pair.sh` depends on this exact name.

Acceptance cases:
1. `brain_conf_get` returns the defaults with no `brain.conf`.
2. `brain.conf` is parsed, never sourced (a `$(...)` value is not run).
3. Values that are absolute, contain `..`, or resolve (through symlinks)
   outside the brain are rejected and the default is used; if the default
   is unsafe too (e.g. `devices` is a link leading out), status 2 and
   nothing is written there (tested for Save my notes and scaffolding).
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
10. Launch update: only when the branch has a configured upstream; no
    remote, no commits, or detached HEAD = nothing done, nothing alarming
    said. The newest save is read from the CHECKED address and branch (the
    one a send would use, `brain_join_target`), never from the remote's name.
11. The download (objects only, no ref, no `FETCH_HEAD`, 20 s limit, offline
    silent) happens before the lock; then under `soa_with_lock brain`,
    **held across the `ai_active_in` check and the change**, the brain is
    brought together with it (`brain_join_locked`, section 23): fast-forward,
    or a real join when both sides are new.
12. Nothing is changed while `ai_active_in "$(brain_dir)"` is true (tested
    with a recorded chat and with a process named `claude`).
13. Plain lines for: brought up to date (fast-forward, or "N update(s) from
    GitHub joined with M of yours"), behind, the same note changed in two
    places, a join waiting in a chat, a half-finished merge or rebase from
    another tool, notes not saved, notes not sent to GitHub. Never saves new
    notes on its own (a join of two saved histories is not a save).
14. Save my notes: refuses, explaining, if anything outside the note
    folders is already staged; that staged change survives untouched
    (tested). It runs while an AI works in the brain (it only reads files,
    and a join never overwrites a file with unsaved changes); after a join
    with an AI at work it says "If it has one of these notes open, ask it to
    read them again."
15. Shows the exact files; skips git-ignored files and files matching the
    secret patterns below; commits only those paths with
    `git commit --only -- <paths>`.
16. Shows where it will be sent and how many commits, asks before pushing.
    After saving and before sending it brings the brain together with the
    online copy when that moved (section 23); "the same note was changed in
    two places" stops it with the person-facing lines. The send runs
    WITHOUT the brain lock (an exact, already-made commit); the
    lock is taken again briefly to record the result: the tracking ref, the
    upstream, and the place the person approved (`brain_place_remember`).
    Refused because GitHub moved on: "GitHub got newer notes while you were
    deciding, so nothing was sent. Choose Save my notes now again: it will
    bring them together and then send." Back at "Which GitHub copy should the
    notes go to?" says nothing more and returns 1. A join made
    just now is listed as "Brought together just now with the notes on
    GitHub:" and is reviewed only against the parent already at the
    destination (what it adds there), not against the other side's notes.
17a. Every git call in a brain goes through `brain_git` (`lib/brain-git.sh`):
    `core.hooksPath=/dev/null`, `submodule.recurse=false`,
    `fetch.recurseSubmodules=false`, `push.recurseSubmodules=no` (and
    `--no-recurse-submodules` on fetch and push), `gc.auto=0`,
    `maintenance.auto=false`, no signing, no editor, `core.fsmonitor=false`,
    `rerere.enabled=false`, `merge.autoStash=false`, `GIT_TERMINAL_PROMPT=0`,
    `GIT_NO_REPLACE_OBJECTS=1`. `msg_git` calls it. A static test checks that
    `lib/brain*.sh`, `lib/setup-github.sh`, `lib/talk.sh`, `lib/name.sh` and
    `lib/msg-store.sh` call git only through a wrapper (a line marked
    `not-a-brain-git` is a global setting, never a brain).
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

#### Skills in the brain template (grill-me)

- `template/brain/skills/grill-me.md` is the one source of the text (under 60
  lines, names no save command; it points at the house rules in `AGENTS.md`).
  `skills/grill-me.NOTICE.md` credits the idea (mattpocock/skills, MIT); the
  text is our own.
- Wrappers hold no copy, only "read `skills/grill-me.md`":
  `.claude/skills/grill-me/SKILL.md` (Claude Code, `/grill-me`),
  `.agents/skills/grill-me/SKILL.md` (Antigravity `/grill-me`; Codex `$grill-me`),
  `.grok/skills/grill-me/SKILL.md` (Grok, `/grill-me`),
  `.gemini/commands/grill-me.toml` (Gemini CLI, `/grill-me`).
- `AGENTS.md` carries a "Skills" line, so any AI can use the phrase "grill me".
- `skills` is a fixed folder name (not a `brain.conf` key). It joins the saved
  set through `brain_conf_get SKILLS_DIR`, with the same inside-the-brain and
  not-a-link-out checks as the keyed folders.
- Existing brains: `brain_check_folders` (link step and Brain > Check my
  folders) first fetches and fast-forwards the brain, then lists missing
  folders and starter files together with ONE yes/no (a no is remembered for
  this run). The files are a fixed list: `skills/*`, the four wrapper folders
  and `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `README.md`. A file already in
  `HEAD` or `@{u}`, or present in any form (file, folder, link, dangling link),
  is never added. It never overwrites; an edited `AGENTS.md` keeps its text and
  gets a printed hint instead. Files it adds are not committed yet (held).
- Saving the files it adds: by explicit path through `_brain_commit_files`,
  after dropping any path the person's ignore settings keep out; any failure
  unstages exactly those paths (`_brain_unstage_offer` refuses no paths, the
  brain folder, and any path outside it). Starter files left on disk unsaved
  by a skipped save are offered again by the next check when they are
  untracked, in no save, not ignored and byte-identical to the shipped
  version. When a starter file changes in a later version, that finder must
  accept the blob id of any shipped version, and that list is kept with the
  files.
- Tests: `tests/test_skill_grill.sh`, `tests/test_skill_offer.sh`,
  `tests/test_skill_save.sh`, `tests/test_skill_commit.sh`.

### Projects and pair up

Files: `lib/projects.sh`, `lib/pair.sh`, `briefs/` (pair, project,
project-part, common; `solo.md` stays core). Briefs are filled with core's
single-pass `brief_render`; there is no second renderer. Real names:
`projects_menu`, `projects_add`, `project_brief`, `project_path`,
`pair_menu`, `pair_brief`.

Functions:
- `projects_menu` (menu item 4), `projects_add`, `pair_menu` (item 5,
  "Pair up - a second AI checks the work"): 0/1.
- `project_brief SLUG` prints the opening brief for a project chat.
- `project_path SLUG` prints the absolute local folder of a project (from
  `projects.tsv`); status 1 if unknown. `soa second-opinion` calls it.

Acceptance cases:
1. Projects are listed from `PROJECTS_DIR/<slug>/README.md` in the brain
   (`brain_conf_get PROJECTS_DIR`; status 2 = refuse to write there); the
   header (`name`, `repo`, `summary`, `status`) is parsed, never sourced.
2. Slugs must match `slug_ok`; `projects.tsv` fields pass `tsv_field_ok`;
   paths with spaces and quotes work.
3. A project not on this machine: offers to download it into
   `PROJECTS_HOME` (clone as an array), then records it in `projects.tsv`.
4. Work on a project: `choose_ai new`, `choose_model`, `careful_ok`, then
   `session_build new AI MODEL ID BRIEF "$project_dir"`; the AI starts in
   the brain with the project as its one extra folder (stub log shows
   `CWD=<brain>`; the extra-folder flag is asserted per provider: Claude
   gets `--add-dir`, Codex gets none because it only checks the folder).
5. The brief holds the project README and latest notes, the folder, branch,
   unsaved changes and recent commits, and tells the AI to read the
   project's own instruction files and to keep code commits in the project
   and notes in the brain.
6. History records the chat with the project slug.
7. Add a project: paste a GitHub address, or pick from folders found on this
   machine; one line on what it is; creates `README.md` and `notes.md`
   only if missing (never overwrites).
8. Pair up: pick the main AI (`choose_ai new`), then the second AI
   (`choose_ai second_opinion`; the same AI twice is allowed), then an
   optional project; `pair_notes MAIN SECOND`; then the main AI starts as a
   normal chat in the brain (project as its extra folder when chosen),
   history role `pair`.
9. The pair brief tells the main AI to ask only with exactly
   `soa second-opinion --ai SECOND [--project <slug>] --ask
   handoff/ASK-<name>.md` (no raw AI commands), and when to ask: before
   starting anything non-trivial (check the plan), after finishing (check
   the result against the real changes), and whenever it is unsure. It
   must tell the person, in plain words, what the second AI said and what
   it changed as a result. Answers are in `handoff/OPINION-<name>.md`.
10. The second AI never changes files: read-only settings, project folder
    or brain, no extra folders, one at a time (proven in
    `tests/test_pair_proof.sh` with stubs).
11. Claude-main/Codex-second and Codex-main/Claude-second both produce
    correct commands.

### Installers, shortcut, README

Files: `install.sh`, `install-windows.ps1`, `Setup-Windows.bat`,
`windows/`, `linux/`, `README.md`, `lib/setup-shortcut.sh`.

Functions:
- `setup_shortcut_step` (wizard step 8 of 8: 0 / `SOA_BACK` / 1). On WSL it says
  the Windows setup makes the shortcut and returns 0.

Acceptance cases:
1. `install.sh` is safe to re-run: second run changes nothing and says so.
2. Says what it will install (git, curl, jq, GitHub CLI, Node when an
   npm-based AI needs it) before installing, using the system package manager; tested
   with stub package managers.
3. Clones the launcher (the `stable` line when the address has it; section 8) to `~/.local/share/son-of-anton` (full clone) and
   links `~/.local/bin/soa` to `bin/soa`; an existing different file there is
   not overwritten without asking.
4. Then starts the wizard (`soa`).
5. Linux shortcut: a `.desktop` entry named after `BRAIN_NAME` with the icon.
   Chooses `xdg-terminal-exec` first, then the executable in `TERMINAL`, then
   the first installed fallback, including Foot, Ghostty and WezTerm.
   `TERMINAL` accepts one executable name or absolute path. A command with
   arguments such as `foot --server` falls through to the candidate list.
   The command follows `xdg-terminal-exec` and `foot` directly. Ghostty uses
   `-e` and WezTerm uses `start --`. `SOA_TERMINAL_LIST` replaces the whole
   search in tests.
6. Windows bootstrap is staged and resumable with progress in
   `%LOCALAPPDATA%\SonOfAnton\setup-state.txt`; has `-DryRun`; WSL feature is
   the only elevated step; Ubuntu first run as the original user; a non-root
   default Linux user is verified.
7. `launch.bat` opens Windows Terminal with
   `wsl.exe -d Ubuntu --exec bash -lic "exec soa"`, and works without
   Windows Terminal (plain console).
8. README: two-sentence introduction, a 3-step install per system, a
   text mock-up of the real main menu and tables of the real main, Settings
   and Helpers rows, the eight first-time setup steps, adding an AI, linking or
   making a brain, adding a project, Pair up, how your AI talks, keeping the
   computer tidy, helpers and messages, five likely problems, a known limits
   list, and a step-by-step "Setting this up with an AI helper" section with
   commands, expected output and checks. `tests/test_install_readme.sh` and
   `tests/test_readme_facts.sh` rebuild its facts from the code.
9. No personal names (beyond credits), emails, IPs, hostnames or private
   paths anywhere (grep test).
10. `install.sh` installs `jq` and a second run checks it is present.
11. No commit trailers in this repo.
12. Windows setup and awkward names. The Windows setup
    works when the profile folder has accents, spaces or `& ( ) ' %` in its
    name, is on another drive, or is long. One rule for paths: the Windows
    path of `install.sh` goes into Ubuntu as an ARGUMENT
    (`wsl.exe -d Ubuntu --exec bash -c '<script>' soa <windows path>`, see
    `Get-InstallerHandoffArgs`), and Ubuntu converts it with `wslpath -u`
    itself; no path is ever read back from `wsl.exe` and handed in again.
    One rule for text: everything read from `wsl.exe` is captured as raw
    bytes (`Invoke-WslCapture`) and decoded by `ConvertFrom-ProgramBytes`
    (byte order mark, UTF-16 by its zero bytes, else UTF-8, else the PC's old
    code page), never through the console code page. Arguments are quoted by
    `ConvertTo-ArgumentString` (only those that need it). A missing
    installer file inside Ubuntu is exit code 197 and a plain message.
13. Where the support files come from. Only `Setup-Windows.bat` passes
    `-UseLocalFiles`, and then `install.sh`, `windows\launch.bat` and
    `windows\icon.ico` must all be next to the script or nothing local is
    used. Without the switch (the README's one-line install, which leaves the
    script in `%TEMP%` among other files) everything is downloaded into a new
    folder of this run, `%LOCALAPPDATA%\SonOfAnton\download-<32 random hex>`,
    created without `-Force` so it must not already exist, and removed when
    setup ends or stops for a restart.
14. Restarts never loop. `restart-after` holds a boot stamp: `cim:<time>`
    (WMI boot time) or `up:<time>` (clock minus the high-resolution counter, which does not wrap), or
    `unreadable`. Two stamps within two minutes are the same boot. If either
    cannot be read (or an old `unknown` is found) setup says so, clears the
    marker and carries on to the WSL check itself instead of asking for a
    restart. WSL counts as ready when `wsl --status` OR `wsl -l -q` succeeds.
15. The WSL switch-on marker (`feature-on`, cleared by `-Reset`) holds the boot
    stamp of the switch-on, then `after:<boot stamp>` once the first run after
    a restart has gone on. The switch-on is asked for at most once in two boots.
    Each state of the WSL feature stage:

    | WSL ready? | marker | what happens |
    |---|---|---|
    | yes (answers, Virtual Machine Platform on or not known) | none | `[ok]`, carry on |
    | yes (answers; the optional feature Windows Subsystem for Linux is off, Virtual Machine Platform on) | any | `[ok]`, ready: a healthy modern WSL install has that optional feature off, so it is never asked |
    | yes (same) | any | `[ok]`, marker cleared, carry on |
    | no: `wsl.exe` answers (`--status` or `-l -q` exits 0) but Virtual Machine Platform is known to be off (`Win32_OptionalFeature` `InstallState` not 1) | none | counts as not ready: ask to switch on, as in the "no, none" row |
    | no: same, Virtual Machine Platform off | boot B, restarted (or unreadable) | carry on once; marker becomes `after:<this boot>` (the Ubuntu step reports the real error) |
    | no: same, Virtual Machine Platform off | `after:B`, a later boot | marker cleared; stop with the "did not switch WSL on" message; the next run asks again (so at most once in two boots) |
    | yes (answers) but the feature query fails or gives no answer | any | "cannot tell" is treated as before: ready, no loop |
    | any | a switch-on process saved in the state file is still running | stop: "Windows is still switching WSL on: wait for it to finish"; nothing is started |
    | no | none | ask to switch on (UAC); on success ALWAYS save marker = this boot, save the restart marker and ask for a restart, whatever `wsl --status` says afterwards (it exits 0 while a restart is still pending); Ubuntu is never tried in that boot; a failed or cancelled prompt saves nothing and stops |
    | no | boot B, no restart since (same boot) | stop: "Windows has not restarted since WSL was switched on. Please restart your PC" |
    | no | boot B, restarted (or unreadable) | carry on once; marker becomes `after:<this boot>`; the Ubuntu step reports any real error |
    | no | `after:B`, same boot | carry on |
    | any | plain marker `B`, Ubuntu fails to install or start, same boot as `B` | save the restart marker, ask for a restart (plain words). With `after:` or no marker, or a later boot, this does nothing, so it cannot loop |
    | no | `after:B`, a later boot | marker cleared; stop: "Windows did not switch WSL on, even after a restart", naming two things to try: Turn Windows features on or off, and virtualization in the computer's own start-up settings (BIOS or UEFI); the next run asks again |
    | no | `unreadable` (the switch-on boot could not be read) | carry on once; the marker becomes `after:<this boot>` (or `after:unreadable` when this boot cannot be read either) |
    | no | `after:unreadable`, or this boot cannot be read now | carry on every run: there is no boot to compare, so it never stops and never asks again |
16. One `wsl.exe`. Every start of `wsl.exe` (captures, `Invoke-Native`, the
    elevated step, which hands it to the elevated PowerShell as data) uses `$script:WslProgram`: the full path
    `%SystemRoot%\System32\wsl.exe` (`Sysnative` in a 32-bit PowerShell on
    64-bit Windows), never the bare name (a bare name is searched for in the
    current folder first). `launch.bat` uses `%SystemRoot%\System32\wsl.exe`
    too, and starts Windows Terminal only from
    `%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe`. Setup's "Windows Terminal
    is installed" (`Test-StoreTerminal`) tests that same path, so a scoop or
    portable copy counts in neither place. Nothing from the environment can
    change any of this: there is no override variable in `install-windows.ps1`
    or `launch.bat`. The only test seam is the setup script's `-TestStubDir`
    parameter, which needs a `soa-test-stubs.marker` file in that folder, makes
    the stand-in there the only `wsl.exe`, and refuses to start any program
    outside the folder. `launch.bat` is tested through a copy whose two fixed
    `set` lines name the stand-ins. `SOA_TEST_NO_ELEVATE` (set by the test
    harnesses inside PowerShell) makes the administrator step refuse; it can
    only ever refuse. In test mode `Start-Program` refuses the `elevated` mode
    whatever else is set. `install-windows.ps1` has `PositionalBinding = $false`
    and `Setup-Windows.bat` passes no arguments through, so files dropped on the
    batch file set no parameter.
17. What setup reads from `wsl.exe`: `Invoke-WslCapture` returns `Code`, `Text`
    (standard output only, with any `wsl: ...` warning line removed) and `Err`
    (standard error, used only in `Get-WslNote` for messages). A call that
    waits prints "Still working, please wait..." every 20 s and is stopped
    after 3 minutes; the interactive installer and the Ubuntu install have no time
    limit (the elevated step has 60 minutes, item 21). The download folder is removed when setup
    ends, stops for a restart, or is interrupted (Ctrl+C).
18. `windows\launch.bat` runs with delayed expansion off, starts Windows
    Terminal with `-d "<its folder>"` (a `;` written `\;`) and
    `"%ComSpec%" /c launch.bat`, so no path is re-quoted by Terminal or cmd. A
    folder with `&` or `;` used to fail to open.
19. Shortcut names keep accented letters and symbols (only `\ / : * ? " < > |`,
    control characters and trailing dots or spaces go) and fall back to "Son of
    Anton" for Windows' reserved names (CON, NUL, COM1 ...). The name in
    `brain-name.txt` (read by the batch file) stays plain ASCII.
20. Failure messages from the Windows setup carry what `wsl.exe` said
    (`Get-WslNote`: its exit code and first line from standard error), and the
    last lines of a failed health check are shown. Tests:
    `tests/test_install_windows_wsl.sh` (stand-in `wsl.exe` and `wt.exe` built
    by `tests/fixtures/windows/make-stubs.ps1`; every harness starts with
    `guard.ps1`, which rebuilds PATH to the stand-ins plus System32 and refuses to
    go on if a real `wt.exe` or `wsl.exe` could be reached; the one harness that
    runs the real `wsl.exe` needs `SOA_TEST_REAL_WSL=1`, passed to it as a PowerShell parameter; the PowerShell parts
    need `SOA_TEST_WINDOWS=1`). `docs/WINDOWS-VM-CHECKS.md` lists what only a
    clean Windows 11 machine can prove.

21. Found on a real Windows 11 VM. (a) WSL's own installer runs `msiexec ... /L*V <log
    path>` with the path unquoted, so a space in the temp folder (a user folder such
    as `josé café`) hangs it. Elevation gives the elevated process a fresh
    environment for the elevated account, so TEMP and TMP cannot be passed on from
    the normal PowerShell. The switch-on step therefore runs
    `%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile
    -EncodedCommand ...` with fixed script text (`Get-ElevatedSwitchOnScript`; no value
    is pasted into it, a test-only wsl.exe path and base folder travel as encoded
    data) which, every time, creates a new random folder under `%SystemRoot%\Temp` in
    ONE call with an access list for SYSTEM and administrators only (nothing
    inherited), refuses it if it is a link, not empty or has other rules, sets TEMP and
    TMP to it, runs `%SystemRoot%\System32\wsl.exe --install --no-distribution` by
    full path, removes the folder and exits with wsl.exe's exit code (90 when the
    folder could not be made safely). The non-elevated Ubuntu install keeps
    `Invoke-WithSafeTemp`: when `TEMP` or `TMP` has a space, both point at a new
    folder under `%ProgramData%\SonOfAnton\tmp\<random>`, created in one call with an
    access list for this user, SYSTEM and administrators, removed afterwards.
    (b) Programs in `/usr/sbin` (`adduser`, `usermod`) are run by full path: `wsl --exec`
    has no `/usr/sbin` on its PATH. (c) `wsl --status` exit 0 is not proof WSL is ready
    (see the table). (d) A progress file that cannot be saved is a plain message
    naming the file, never a raw .NET error. (e) `Setup-Windows.bat` ends with the
    installer's exit code, after its `pause`. (f) Exactly one function,
    `Start-Program`, starts a program: nothing else in `install-windows.ps1`, outside
    that function and the fixed text run by the elevated PowerShell, uses
    `Start-Process`, `[Process]::Start`, `ProcessStartInfo`, `.Start(`, `WScript.Shell`
    `.Run`/`.Exec`, `Win32_Process`, `Invoke-CimMethod`/`Invoke-WmiMethod`, `schtasks`,
    `wscript`/`cscript`, `rundll32`, `Start-Job`, `Add-Type`, `Invoke-Expression`, `cmd`
    or an `&` call; a test fails on any of them. (Setup compiles nothing: the
    uptime fallback reads `[System.Diagnostics.Stopwatch]::GetTimestamp()` divided by its `Frequency`.) The Desktop shortcut targets
    `launch.bat` itself (no `cmd /c` string), and Windows Terminal is given
    `-d "<folder>"` and `"<cmd.exe>" /c launch.bat` by plain name. (g) The switch-on is
    given up on after 60 minutes (a slow line downloads a large package), with
    "Still working" every minute; at the limit setup says it may still be running.
    The process number and start time of the elevated step are saved as
    `switch-on-process` in the state file; a later run that finds that same process
    alive says "Windows is still switching WSL on: wait for it to finish" and starts
    nothing; the record also holds the boot stamp and the time it was saved, so a
    record from another start of Windows is dropped, and when the start time of the
    elevated process cannot be read the record is trusted for 75 minutes (longer than the step's 60) and then
    dropped with a plain line. (h) Only Virtual Machine Platform is asked for readiness; the optional feature Windows Subsystem for Linux is never consulted. The elevated script waits for `wsl.exe` itself
    (not for its children). On a failure it keeps what Windows said in
    `%ProgramData%\SonOfAnton-logs\switch-on-<time>.log` (a folder the elevated side
    makes in one call for SYSTEM and administrators only; if it already exists it must
    be protected, not a link and owned by administrators or SYSTEM) and exits with its
    own code: wsl.exe's, 90 (no safe working folder), 91 (wsl.exe not found or not
    started), 92 (the record could not be kept), 93 (the download came back empty: an installer file of 0 bytes, or error 1619; setup says Windows could not download WSL just now and to check the internet, restart and run Setup again), 99 (wsl.exe itself gave 90 to 93). A failed switch-on saves no marker and no note of a running step, so a re-run asks again. A "Welcome to WSL" window that Windows opens at the first start of Ubuntu is not fought: one plain line before the Ubuntu step says it may open and can be closed.
    Setup prints plain words for each and where an administrator can read the file; a
    good run keeps nothing. Test-only values (another wsl.exe, base folder or log
    folder) are ignored by a really elevated script unless the wsl.exe folder holds
    `soa-test-stubs.marker`. The Windows feature query has a 15 second limit; a
    timeout or error means "cannot tell".

### How your AI talks

Files: `lib/talk.sh`, `lib/talk-ui.sh`, `briefs/talk/<id>.md`,
`tests/test_talk*.sh`. Core touches, each small: one entry in
`SOA_LANE_LIBS` (`lib/load.sh`), one wizard step and one Settings row
(`lib/setup.sh`), a `{{TALK}}` place in `briefs/solo.md`, `project.md` and
`pair.md`, and a guarded `talk_block_load` call in the three callers that
render them (`_solo_brief`, `project_brief`, `pair_brief`). `brief_render`
and `briefs/common.md` are not changed. The second AI of a pair-up never
gets the block (it is asked through `soa second-opinion`, which has no brief).

`brain.conf` keys (parsed, never sourced; a commented line is not a setting):
- `TALK=id,id`: the switches that are on. Ids not in the shipped list are
  ignored. An empty `TALK=` means the person chose nothing; no `TALK` line
  means they were never asked.
- `TALK_NOTE=text`: one line, 200 characters at most, no control characters,
  trimmed. Text only, never a path or a command; it reaches the brief as typed.

Functions other code may call:
- `talk_ids`: the shipped ids, one per line, in the order shown.
- `talk_label ID`, `talk_note_of ID`, `talk_instruction ID`: label, short
  note, and the one-line instruction from `briefs/talk/ID.md` (status 1 for an
  id that is not shipped).
- `talk_read`: sets `TALK_ON` (array, shipped order, no duplicates) and
  `TALK_NOTE_TEXT` from the brain. `talk_has_choice`: status 0 when a `TALK=`
  line exists.
- `talk_summary`: one short line for a menu row (`nothing chosen` when empty).
- Opposites never reach a brief or a file together: on every read and save, if `summary` or `short` is on then `detail` is dropped (the quieter choice wins); reading never rewrites the file.
- `talk_flip ID`: change `TALK_ON` (new list); turning one on turns its
  opposites off (`SOA_TALK_OPPOSITES`) and says so in one line.
- `talk_save NOTE [ID...]`: under the `brain` lock, rewrite only the `TALK=`
  and `TALK_NOTE=` lines through a temporary file and one `mv`, then commit
  only `brain.conf` with hooks off (message `Change how my AI talks to me`).
  Never pushes. 0 saved, 1 refused or failed (a plain message was shown and
  nothing changed; a failed commit puts the file back), 75 brain busy. The
  writing is the shared `brain_conf_put` (section 21); `talk_save`
  only cleans the note, resolves the ids and passes `TALK=` and an optional
  `?TALK_NOTE=`.
- `talk_block_load`: sets `TALK_BLOCK` to the text for `{{TALK}}`: the heading
  `How to talk to this person:`, one bullet per switch that is on, the
  person's own line, and the closing line, followed by one blank line; empty
  when nothing is on and there is no note, so no heading or gap is left.
- Screens: `talk_screen setup|settings` (a number flips a row, Enter is Done
  and saves, `0` or Esc goes back and saves nothing), `talk_settings` (the
  Settings row, key `V`), `talk_setup_step` (wizard step: 0 done or skipped
  because the brain already holds `TALK`, `SOA_BACK` for 0 or end of input, 1
  when it could not be saved or there is no brain yet).

To add a switch: add one row to `SOA_TALK_SWITCHES` and one file
`briefs/talk/<id>.md` (id: lowercase letters only).

## 12. Test folders and space (`lib/scratch.sh`, `lib/space.sh`, `lib/tidy.sh`)

Each chat gets its own throwaway folder so abandoned test setups cannot fill
the disk unseen. These files are optional: core calls them only after
`declare -F name >/dev/null`.

**Where.** `${XDG_CACHE_HOME:-$HOME/.cache}/son-of-anton/scratch/` (a relative
`XDG_CACHE_HOME` is ignored). One folder per chat, named
`YYYYMMDD-HHMMSS-PID`, mode 700, holding `.soa-scratch` (marker: `created`,
`ai`, `project`, `pid`, `launcher`) and `tmp/`. When a chat ends without
leaving files it is removed; otherwise `.soa-ended` (`ended=<epoch>`) is
written. The chat's lock lives outside the folder in `scratch/.locks/<name>.lock`.

**Functions other code may call**

| Function | Does |
|---|---|
| `scratch_enter AI DIR` | Only inside a chat's own subshell (`_session_child`). Makes the folder, takes and keeps its lock (inherited through `exec`), exports `SOA_SCRATCH` and `TMPDIR=<folder>/tmp`. Reuses an inherited `SOA_SCRATCH` only when it passes the structure checks and its chat still holds the lock. The launcher's own environment is never changed. |
| `scratch_chat_ended` | Called from `session_after`. Removes an empty folder, otherwise stamps it ended; asks "This chat left 3.4 GB of test files. Clear them now? [y/N]" over 1 GB. |
| `scratch_check PATH [hold]` | Deletion rules 1 to 5. Status 0 = may be removed. On failure `SCRATCH_WHY` holds a short plain reason. |
| `scratch_remove PATH` | The ONLY function that deletes a test folder. Applies every rule each time, under the `tidy` lock, with `rm -rf --one-file-system -- <resolved path>`. |
| `scratch_list` | Fills `SCRATCH_PATHS` (oldest first). |
| `scratch_mountpoints` | One mount point per line from `/proc/self/mountinfo` (`SOA_MOUNTINFO` overrides, for tests). |
| `size_human KB` | "3.4 GB", "120 MB", "under 1 MB". The only size formatter. |
| `space_launch_check` | Called from `soa_start` before the menu: low-space line, background measure, the once-a-day question or automatic clear. Reads only the cache. |
| `space_df`, `space_is_low` | Free space on the home folder (`SPACE_FREE_KB`, `SPACE_TOTAL_KB`); low = under 5 GB or 5%. |
| `space_plan` | `SPACE_PLAN` = what a tidy-up would clear: ended over 7 days ago (measured only from the ended stamp; an idle folder with none is stamped now and left for a later pass), then the others that ended earliest while over the cap; never anything in use. |
| `tidy_menu` | Settings, "Tidy up". Row 3 opens `tidy_choose_mode`: Ask me first, Do it for me, Off (nothing is cleared), writing `TIDY=ask\|auto\|off`. `tidy_report` is the report-only "What else is using space". |

**Deletion rules** (all of them, every time, fail closed): only a direct child
of the root; root is not a link; child is a real folder (not a link) whose
resolved parent equals the resolved root and whose name matches
`^[0-9]{8}-[0-9]{6}-[0-9]+$`; it holds `.soa-scratch` as a regular file owned
by this user; no chat holds the folder (each chat and each second opinion sharing it keeps a shared lock, tidy needs the exclusive lock without waiting); the scan of running programs is time-limited, may exit 0 or 1, must list the checking process itself, and anything else counts as in use; no process of this
user has its current folder inside; no mount point lies inside; removal runs
under the `tidy` lock, stepping into the checked root and removing `./NAME` so the path is never looked up twice; nothing outside
the root (a project, the brain, `/tmp`, a worktree) is ever deleted. The
checks need `flock` and `/proc`; without them no folder is made and none is
cleared.

**What the scan can miss.** The per-folder lock is the main protection and the
scan of running programs is the second. A process of the same person whose
current-folder link cannot be read is ignored by the scan; this is accepted.

**Config keys** (parsed, never sourced): `TIDY` = `ask` (default), `auto` or
`off`; anything else counts as `ask`. `SCRATCH_CAP_GB`, a whole number above
zero, default 5.

**Core touches** (each a guarded call): `lib/load.sh` optional-library list,
`_session_child` (`scratch_enter`), `session_after` (`scratch_chat_ended`),
`soa_start` (`space_launch_check`), `settings_menu` (`T|Tidy up`),
`tests/helpers.sh` (`XDG_CACHE_HOME` inside the throwaway home), and two lines
in `briefs/common.md`.

**Known limit.** On Windows the space freed inside WSL is not handed back to
Windows until its disk is compacted.

### Messages between AIs, and helpers

Files: `lib/msg-format.sh`, `lib/msg-store.sh`, `lib/msg-cmd.sh`,
`lib/helpers-menu.sh`, `briefs/helper.md`, `template/brain/messages/README.md`,
`tests/test_msg_*.sh`, `tests/test_helpers_menu.sh`, `tests/msg_world.sh`
(shared test set-up, not a test). Core touches, each tiny: `bin/soa`
dispatches `soa msg ...` (only when the messages library is loaded), `lib/load.sh` adds
the four files to the optional-library list, `lib/menu.sh` shows item 6 "Helpers" only
when `helpers_menu` exists, `lib/brain.sh` knows the `MESSAGES_DIR` default
(`messages`; it is deliberately not in `SOA_BRAIN_KEYS`, so Save my notes
never treats the messages folder as notes), `template/brain/brain.conf`, and
the one "Save and push your notes after each piece of work" line in
`briefs/common.md` and `briefs/solo.md` (the "Save your notes with
`soa save`" lines, section 23).

Files in the messages folder (names are small letters, digits and dashes,
at most 40 characters; `all` is a name): a message
`YYYYMMDD-HHMMSS-FROM-to-TO-abcd.md` (header `to:`, `from:`, `sent:`, optional
`re:`, a blank line, the text); receipts `ID.seen-by-WHO.md`,
`ID.taken-by-WHO.md`, `ID.done-by-WHO.md` (one line: when, UTC); helpers
`helpers/NAME.md`; archive `archive/YYYY-MM/`. Nothing in the folder is ever
changed after it is written. Reading is forgiving (any plain `.md` file
directly in the folder that is not a receipt or the README is a message, a
missing or odd header means from "unknown" to "all", and "new for me" means
"no seen receipt from me"; order and newness never depend on a time in a name
or header); writing is strict.

Reading and writing never touch the person's files: the launcher reads the
online copy after a fetch with no ref and no `FETCH_HEAD` (`ls-tree`,
`cat-file`) and writes with a private temporary index (`read-tree`,
`hash-object -w`, `update-index --cacheinfo`, `write-tree`, `commit-tree`). The
working folder, the real index, `HEAD` and every ref are left byte for byte as
they were (`tests/msg_world.sh: snap` checks this around every command).

`msg_push COMMIT PARENT normal|tidy` (in `lib/msg-store.sh`) is the only place
this feature runs `git push`, and it does not use `_brain_push_checked` or
`_brain_push_send` (messages have their own, stricter checks of what a save
may hold). Every time it: finds the one concrete address again
(`_brain_dest_choose` then `_brain_dest_resolve`; several saved links is a
refusal, it never asks a question); requires that COMMIT has exactly one
parent, PARENT; compares COMMIT with PARENT (`diff-tree -r --no-renames --raw
-z`) and refuses unless every entry is an added plain file (mode `100644`),
directly in the messages folder (or `helpers/`), with a name of an allowed
shape, under 64 KB (65536 bytes is refused), and not private-looking (the
existing secret check); in `tidy` mode instead only a delete in the folder
paired with an add of the same file name and the same blob in
`archive/YYYY-MM/`; then pushes without force, hooks off
(`core.hooksPath=/dev/null`, `--no-verify`), `GIT_TERMINAL_PROMPT=0`, as
`COMMIT:refs/heads/BRANCH` to the address itself. Status 0 sent, 2 refused
(reason printed, nothing sent), 3 the online copy moved or no connection.
`msg_transact PLAN_FN MODE` reads the newest online save, lets `PLAN_FN` add
files, builds, calls `msg_push`, and on 3 starts again, at most 5 times
("Could not send just now. Please try again.").

Commands (`soa msg ...`, text on standard input, never in arguments; "who am
I" is `--as NAME` or `SOA_DESK`): `send --to NAME [--re ID]`, `wait [--for
MINUTES]` (looks at most once per `SOA_MSG_WAIT_INTERVAL_MS`, default 60000;
total `SOA_MSG_WAIT_TOTAL_MS` or `--for`, default 9 minutes. `--for` is whole
minutes, 0 to 1440, no leading zero, checked as typed before it is converted;
`SOA_MSG_WAIT_INTERVAL_MS` is 0 to 999999 milliseconds and
`SOA_MSG_WAIT_TOTAL_MS` 0 to 999999999 milliseconds, same rule; anything else
is refused; Ctrl+C stops at once; "Nothing new." and status 0 when
the time is up), `check`, `take ID`, `reply ID` (reply plus done receipt in
one save), `list`, `tidy`. Everything that was received is shown between
`----- message begins: ID -----` and `----- message ends: ID -----`, every
line of the text prefixed `> `, control characters removed, at most 64 KB.
Status 0 done, 1 could not (reason on standard error), 2 used wrongly. With
no brain saved online every command, and the Helpers menu, say "Messages need
your brain to be saved online first." and do nothing else.

Helpers: `msg_helper_save NAME AI JOB`, `msg_helpers_read`, `helpers_menu`,
`helpers_start`, `helpers_add`, `helpers_messages`, `helpers_connect` (text
only). A helper starts through `_chat_go` like any new chat (saved keys,
sign-in routes and Careful mode apply) with `SOA_DESK` set for that chat only;
its brief is `briefs/helper.md` through `brief_render`.

## 21. Your own name for it (`lib/name.sh`, `lib/brain-values.sh`)

The project, the repo, the command (`soa`) and the installer stay "Son of
Anton". What the assistant is called on screen can be changed by the person.

Files: `lib/brain-values.sh` (shared writer), `lib/name.sh`,
`tests/test_name*.sh`. Core touches, each small: both files in
`SOA_LANE_LIBS` (`lib/load.sh`, after `brain`, before `talk`), one wizard step
`name_setup_step` (`lib/setup.sh`, between the brain step and
`talk_setup_step`, so the wizard then had 7 steps, and 8 once `careful_setup_step` was added after `setup_wizard_ai_step`) and one Settings row `N`,
`{{NAME_LINE}}` in front of `{{TALK}}` in `briefs/solo.md`, `project.md`,
`pair.md` and `helper.md` (never in the second AI's path: it has no brief),
a guarded `name_block_load` call in the four callers that render them,
`name_load` at the top of `menu_header`, and `soa_name` in the lines
listed below. `brief_render` is not changed.

`brain.conf` key (parsed, never sourced; a commented line is not a setting):
`NAME=text`. One line, control characters removed (including the two-byte
C1 ones), the bidirectional formatting characters removed (U+061C, U+200E,
U+200F, U+202A to U+202E, U+2066 to U+2069; the zero-width joiner and the
variation selectors stay), spaces trimmed, runs of spaces made one, then 1 to
30 characters with at least one letter or digit. All of this is done on the
UTF-8 bytes with `LC_ALL=C`, so every locale gives the same answer: a
character is a byte that is not 0x80 to 0xBF, and any non-ASCII character
counts as a letter. A name of just `0` is a name like any other; only Esc and
the end of the input mean "go back". Text that is not well-formed UTF-8 (one
ASCII byte; 0xC2 to 0xDF plus 1 continuation byte; 0xE0 to 0xEF plus 2; 0xF0
to 0xF4 plus 3; continuation bytes 0x80 to 0xBF; checked as bytes under
`LC_ALL=C`, nothing may be left over) is refused on write and ignored on read,
and U+2028 and U+2029 are removed with the other separators. The same cleaning
and the same check are applied on read; a value that fails
falls back to the original name without a word. An empty `NAME=` means "asked,
kept the original name"; no `NAME` line means never asked. A `NAME=` holding
the original name counts as the original name. The brain's own display name
(`BRAIN_NAME` in the settings file) is a separate thing and is not touched.

The name is display text only: never a path, a file name, a command, a flag or
a format string (always printed with `%s`), never split on `|`, never
expanded or globbed, and it reaches briefs through `brief_render` without
re-expansion, exactly as typed. Layout never depends on the name's width
(terminals disagree about how wide many characters are): the name is never
inside a box, a table or a fixed-width row, never padded, centred, measured or
shortened. It is shown whole, in plain sentences (which may wrap) or on a line
of its own, at a fixed indent, with nothing after it. A test lists every call
site and fails if the name is passed to a padding, centring or box helper.

Shared writer (`lib/brain-values.sh`):
- `brain_value_get KEY`: the plain value of the first `KEY=` line, status 1
  when there is none, no `brain.conf`, or `brain.conf` is a link (never read).
- `brain_conf_put MESSAGE KEY=VALUE [?KEY=VALUE...]`: under the `brain` lock,
  on the brain folder resolved once, rewrite only the first line of each key
  (new keys are added at the end, in the order given; a `?` key with an empty
  value is only written where its line already exists) through a temporary
  file beside `brain.conf` and one `mv`. The save holds ONLY the key change
  (see section 23): it is built from the last saved `brain.conf` plus the
  change, in a private temporary index inside the brain's git folder, and
  HEAD moves to it only if HEAD is still what it was; a staged version of
  `brain.conf` gets the same change (and stays staged), otherwise the index
  entry becomes the new saved version; any other unsaved edit in the
  working file stays there, unsaved. The saved version passes the private
  text check, or nothing changes. If the save fails nothing is changed. Refuses a linked, not ordinary or
  unwritable `brain.conf`, a bad key (`[A-Z][A-Z0-9_]*`), a repeated key and a
  value holding a byte 0x00 to 0x1F or 0x7F (checked as bytes under `LC_ALL=C`, so
  every computer agrees; nothing else is refused). 0 saved or already so, 1 refused (a plain
  line was shown, nothing changed), 75 brain busy. Never pushes. The tone
  writer (`talk_save`) and `name_save` both use it.

Functions (`lib/name.sh`):
- `soa_name`: prints the name (the original when unset, empty, unreadable or
  invalid). Reads only the loaded result; `name_load` (re)reads the brain and
  is called at the top of every main menu, after every save, by the setup step
  and Settings, and whenever a brief is built. `name_is_custom`,
  `name_has_choice`.
- `name_clean TEXT`, `_name_clean_into` (sets `NAME_CLEAN`), `_name_why`
  (sets `NAME_WHY`: the plain refusal, or empty).
- `name_save TEXT`: clean, check, save through `brain_conf_put` (message
  `Change what I call my assistant`) and refresh. The original name is saved
  as an empty `NAME=`. 0, 1 or 75 as the writer.
- `name_block_load`: sets `NAME_BLOCK`: for a custom name the one line `The
  person calls this assistant "NAME". Answer to that name.` and a blank line,
  empty for the original name (every brief is then byte for byte what it was).
- Screens: `name_settings` (Settings row `N|Name|what you call it`, fixed text; the screen shows
  `It is called: <name>` on a line of its own: Change it, and
  Back to Son of Anton when a name is set), `name_setup_step` (nothing is
  written until the person answers; Enter on a new brain writes `NAME=`; a
  brain that already holds a `NAME=` line, even an empty one, is not asked and
  gets one line; 0 or Esc go back with status `SOA_BACK`; the end of the input
  skips with status 1 and never loops).

The title and the opening screen draw the original name exactly as before
(byte for byte). For a custom name the title shows it on a plain line under the
box, indented 4, and the opening screen shows it on its own line at column 5,
with nothing after it and no scramble.

Where the name shows (every line below calls `soa_name`, or `$SOA_NAME_CUSTOM` for the title;
`tests/test_name_places.sh` lists them): the title under the brain name and
the opening reveal; "X never deletes any of these" (`lib/tidy.sh`); "Close X
and open it again", "that X did not install" and "the one X manages"
(`lib/node.sh`);
"X cannot give it that access" (`lib/helpers-menu.sh`); "X did not make it"
and "start X from a shortcut" (`lib/setup-shortcut.sh`); "X is ready. Open it
in a terminal window" (`bin/soa`).

Where the original name stays on purpose (a static test fails when a literal
"Son of Anton" appears anywhere else, so a new one needs a decision): every
"run the Son of Anton installer again" line (`bin/soa`, `lib/load.sh`,
`lib/providers.sh`, `lib/setup-github.sh`, `lib/self-update.sh`), messages
printed before the libraries are loaded (`bin/soa`, `lib/load.sh`), `--help`
and `--version` (`bin/soa`), the definition of the original name
(`lib/name.sh`), the title and opening screen of the original name
(`lib/ui.sh`, `lib/ui-intro.sh`), and the brain template's documents
(`template/brain/messages/README.md`, `template/brain/AGENTS.md`). Also kept,
not code: file and folder names, the command, the README and the desktop
shortcut's label (the Windows shortcut is made by the installer before setup
runs; a known limit, to be stated in the README).

Greetings: "Good morning, Sam." names the person, not the assistant, and
"See you soon." names nobody, so neither uses the name.

## 22. More than one brain (`lib/brains.sh`, `lib/brains-rows.sh`, `lib/brains-win.sh`, `lib/brains-ui.sh`)

A person may have several brains on one computer (for example Work, Home, and
a small one shared with a friend) and switch between them. There is still one
launcher. Each brain already carries its own assistant name, tone, messages and
helpers (`brain.conf`, `messages/`), so those follow once the launcher points at
the right folder. Core touches, each small: `brains`, `brains-rows` and `brains-win` after
`config` and `brains-ui` last in `lib/load.sh`; `brain_dir` and `projects_tsv`
moved out of `config.sh` into `brains.sh`; `config_set_many`; the `--brain`
option, `brains_settle` calls and the `soa msg` / `soa second-opinion` guard in
`bin/soa`; the `B` row, Tab key and window check in `lib/menu.sh`;
`UI_MENU_TAB` and `UI_MENU_HINT` in `ui_menu`; the banner rule in `lib/ui.sh`;
`brains_adopt` in place of `config_set BRAIN_DIR` / `BRAIN_NAME` in
`lib/setup-github.sh`; `brain_settings` moved from `setup-github.sh` to
`brains-ui.sh`; `brain_name` in place of `config_get BRAIN_NAME` wherever the
brain "I am in" is meant (banner, briefs, shortcut, remote name, settings line);
`lib/tidy.sh` reads every brain's project list.

**The list.** `<config folder>/brains.tsv`, one line per brain:
`id<TAB>absolute folder<TAB>name`. `id` passes `slug_ok`, the folder is
absolute and passes `tsv_field_ok`, the name is one clean line (not empty, no
control character, well-formed UTF-8). A bad line, or a repeated id (the first
wins), is ignored on read. Every write is a new file moved into place under lock
`config`. `BRAIN_DIR` and `BRAIN_NAME` in the settings file stay: the brain that
opens when you do not say. They are only written together, in one locked write
(`config_set_many`, used by `brains_set_default ID` and `brains_adopt`).

**Silent migration.** `brains_migrate` (called by `brains_settle`, and by
`brains_adopt` when needed) adds a row for the usual brain when the list has none
for it (folders compared with links resolved, but the row keeps the folder exactly as configured). The id comes from the name (below),
the name from `BRAIN_NAME`, kept byte for byte when it is a usable name (only an unusable one is cleaned). When the list was empty, the old
`<config>/projects.tsv` is COPIED to `<config>/brains/<id>/projects.tsv`; the old
file is left in place untouched. The settings file is not changed. A person with
one brain sees no new row, question or message on the main menu, and every
existing screen is byte for byte as before (`tests/test_brains_screens.sh` compares
against screens captured from the launcher before this change,
`tests/fixtures/one-brain/`). The one new row they can see is "Add another
brain" on the Settings, Brain screen, which is how a second brain is made.

**A brain's folder is never worked out again.** Once a brain is on the
list its folder is recorded exactly as configured (a linked folder is NOT replaced by
what it points at: AIs, history lookups and the Settings screen all see the same
string as before; folders are resolved only to compare). The silent migration writes
that folder into the list and, when `BRAIN_DIR` was empty, into `BRAIN_DIR`. Changing
the Projects folder in Settings afterwards leaves every brain where it is. It says
"Your brain stays where it is: FOLDER" only when the setting was saved AND it is news
(two or more brains, or the brain's folder is not inside the new Projects folder).
**No brain inside or around another** (and no two at the same place): refused when
adding or linking, and a list that already has one ignores the later line, with one
plain warning when the launcher starts (`BRAINS_IGNORED`).

**A window is in one brain.** `SOA_WIN_ID` (shell variable) is the brain id this window
is in; `brains_settle` also exports `SOA_BRAIN=<id>`, so every chat, helper and
second opinion started from the window inherits it. `brain_dir`, `brain_name` and
`projects_tsv` read the window's row each time (so a rename shows at once). Order:
`--brain ID-OR-NAME` (an id, or an exact name, ASCII case ignored, if only one
brain has it), else an inherited `SOA_BRAIN`, else the usual brain. Both must pass
`slug_ok` (an id) and be on the list. A bad `--brain`: a plain line, the brains
listed by name, exit 1. A bad inherited `SOA_BRAIN` on a normal start: one plain
warning, the usual brain opens. For `soa msg ...` and `soa second-opinion`
(`SOA_BRAIN_STRICT=1`): a bad `SOA_BRAIN` is REFUSED ("This chat belongs to a brain that is not
on this computer's list now, so I did nothing.", exit 1); they never fall back to
another brain. With `SOA_BRAIN` unset they use the usual brain, as before.
`soa --brain ID` does not change the usual brain. A window that has a brain id
NEVER falls back to the usual brain: `brain_dir`, `brain_name` and `projects_tsv`
return that brain or fail (status 1, no output), and `brains_adopt` refuses. The one
function that notices a window whose brain was taken off the list from another
window is `brains_window_check` (`brains_window_guard` for Settings): one line, the
window moves to the usual brain, and that action starts nothing. It runs at the top
of the main menu loop, before keys 1 to 6, on entering Settings, before every action
in Settings, on entering the Brain screen and before every action there. Nothing
outside `lib/brains.sh` and `lib/brains-rows.sh` reads `BRAIN_DIR` or `BRAIN_NAME` from
the settings. Commands that leave early (`soa msg`, `soa second-opinion`, and later
`soa save`) call `brains_settle_strict || exit 1` first.
**Setup resumes the brain step** (`brain_setup_step`, `lib/brains-ui.sh`; the wizard step
for "Your brain"). When the usual brain is already a real brain (the launcher's marker
files and its own git folder) it says so, keeps it by default, and carries on with what
had not finished (online copy, send); the first version is trusted for the default
answer only when it is one save holding only the starter files. "Choose a different one"
is the all-or-nothing add flow. Choosing a brain already on the list inside an add ends
the add with nothing added (`BRAINS_ADD_USED`). End of input returns 1 and leaves
`UI_EOF` set; only Escape and Back return `SOA_BACK`. `brain-linked` in the config
folder records that setup ever made or linked a brain, so a deleted brain is mentioned
but the untouched first-start default is not.
A listed brain whose folder is gone, when the person asks for that name or folder, says
"That brain's folder is gone: FOLDER." and offers "Make a fresh one there" (the same list
entry and id), "I already have one" (the existing GitHub link flow, downloaded into that
same folder, the same entry) or Back. The default is "Make a fresh one there" only when
no listed brain has its folder (so Enter throughout still ends with a brain); otherwise
Enter chooses nothing. NOTHING (the list, the window, the usual brain, a pending add) is
switched, renamed, repointed or added until the make or the download has fully worked;
Back, Escape, end of input and any failure leave all of it as it was and say "Nothing was
changed."; "I made a fresh one there. ..." is printed only after it is true. Something in
the way (a file, a link) or a folder that is not a real brain (`_brains_looks_like_brain`
fails, for example a killed download that left only `.git`) is never accepted as "a brain
you already have": a plain line, nothing changed, ask again. No online address is
recorded or read back. The `brain-linked` record is written only after the brain exists.
The first-version trust compares each saved file's content with the template's.

For the branch that adds `soa save` (and any later early-exit command): put
`brains_settle_strict || exit 1` before any use of a brain, and add the command to the
table in `tests/test_brains_safety.sh`. Every brain-path helper now FAILS on an empty or
unknown brain instead of using the current folder: `resolve_path ""` fails (it never
means "here"), `brain_root` (the checked brain folder) and `brain_canonical` fail when
this window has no brain, `_brain_is_repo ""` is false, and `brain_gone_say` is the
one plain line to show. Callers use `brain_root` in a checked assignment and stop with that
line, changing nothing; `tests/test_brains_gone.sh` takes the brain away from under each
action, from a git folder and from a plain one, and compares everything on disk.

**Switching** (`brains_switch ID`, main menu `B` and Tab, Settings, Brain). It never
stops, signals or touches a running chat; chats already open stay in their own
brain (the running-chat record keeps the old folder). It changes this window
and writes the usual brain (`BRAIN_DIR` and `BRAIN_NAME` together), then runs
`brain_update_at_launch` for the new brain, then the main menu draws. It leaves the
line "2 chats are still open in Work. They carry on there." (singular: "1 chat is
still open in Work. It carries on there."; nothing when none) in `BRAINS_NOTE` and, from the
menu, in `SOA_NOTICE`. The count is `chats_open_in DIR`, from the running-chat
records. The `B|Switch brain|go to another brain` row and the Tab hint line
("Tab goes straight to the next brain.") appear only with two or more brains; Tab
(`UI_MENU_TAB=1`, answer `TAB`) goes to the next brain in list order and does
nothing on any other menu. The switch screen is plain lines, not menu rows: a line
`You are in: NAME`, then `[1]  NAME` for each other brain, then `[0]  Back`. A brain
name is always LAST on its line, never in a padded row or a box.

**Banner.** The brain name stays in its box exactly as before when it is printable
ASCII of 0 to 40 characters; for any other name (a non-ASCII or control
character, or more than 40 characters) it is drawn on its own plain line at
indent 4 with no box, and the assistant name or "son of anton" line follows as
before (section 21). `tests/test_brains_screens.sh` has the sentinel proof.

**Adding, renaming, taking off** (Settings, Brain, `brains_add`, `brains_remove`).
Add asks "What do you want to call this brain?" (the cleaning and checks of
section 21: well-formed UTF-8, 1 to 30 characters, a letter or number; it must differ
from every brain's name, ASCII case ignored). The id comes from the name
(`brains_id_from_name`: ASCII letters lower-cased, digits kept, anything else a
dash, runs squeezed, ends trimmed, at most 24 characters, empty becomes `brain`;
`brains_unique_id` adds `-2`, `-3`). The default folder is
`<PROJECTS_HOME>/<id>-brain`: it must not exist, or be an empty folder, or already
be a brain made by this launcher (it has `brain.conf` or the starter `AGENTS.md`
AND is its own git top level; any other repository does not count) that no listed
brain has; a link, a file, a folder with other things in it, or a folder that is
the same as, inside or around another brain is refused with a plain reason.
Adding is all or nothing: the new brain is carried only by this window
(`SOA_PENDING_*`) and goes on the list, becomes this window's and the usual brain,
only after the whole flow worked; Ctrl-C, a closed window or a kill (INT, TERM,
HUP) leave the list as it was. This window moves to it, and the
existing `brain_link_step` runs (the name typed is kept, `BRAINS_CHOSEN_NAME`; the
folder offered by "make me a new one" and "not now" is the default folder,
`BRAINS_SUGGEST`, `BRAINS_ADD_DIR`). When that finishes the new brain becomes the
usual one. If the person backs out, or it fails, the window goes back to the
previous brain, the row is dropped and the usual brain was never changed; a folder
that was made is never deleted and the screen says where it is. The brain this
window is in can be linked to a different folder or renamed through the existing
flow (`brains_adopt DIR NAME`): its row is kept in step, and so is the usual
brain when it is that brain; a folder or a name another brain has is refused with
a plain line and nothing changes. Taking a brain off takes the row off the list
only: the folder and everything in it stay (the screen shows the folder and says
so), and its per-brain project list is moved (never deleted) to
`<config>/brains/.removed-<id>-<date>/`, so a later brain with the same name does
not inherit it; an id whose `brains/<id>/` folder exists is never reused. The
brain name is last on each of the three lines of this flow. Refused for the brain this window
is in ("Switch to another brain first.") and for a brain with a chat running in
it. If the usual brain is the one taken off, this window's brain becomes the
usual one. No desktop shortcut is offered for a new brain: `setup_shortcut_step`
writes one fixed file name (`son-of-anton.desktop`), so a second one would replace
the first, and on Windows the shortcut is made by the installer, not here.

**Per computer, not per brain (known limits).** AI sign-ins and saved keys, the
GitHub sign-in, careful mode, phone remote, tidy settings, `DEFAULT_AI` and
`PROJECTS_HOME`. History (`history.tsv`) is per brain already: "Carry on", "Last
time" and "Older chats" show only the brain the window is in.

**Sharing a brain between two people.** Two computers that link the same
GitHub brain: see `tests/test_brains_share.sh`, which pins what the launcher
shows (section 23). (a) Only the other computer saved: opening the
launcher brings their notes in ("Brain brought up to date (N new update(s) from
GitHub)."); a Save my notes now before reopening saves here, brings theirs in
("Brain brought up to date: N update(s) from GitHub joined with M of yours.")
and sends both when the person says yes. (b) Both saved different notes:
opening the launcher joins them the same way and counts what is not sent yet;
Save my notes now asks before sending. (c) Both changed the same note: the
note is named ("The same note was changed here and on GitHub:"), nothing here
is changed, nothing is sent, and the person is asked to start a chat and say
"bring my notes together" (`soa save --join`).

## 23. Bringing notes together and `soa save`

Files: `lib/brain-git.sh` (`brain_git`), `lib/brain-join.sh` (the join),
`lib/brain-join-chat.sh` (`soa save --join`), `lib/brain-cmd.sh` (`soa save`),
all in `SOA_LANE_LIBS`; `bin/soa` dispatches `soa save ...` early, like `soa
msg` (no update check, no menu, no AI update, nothing read from the keyboard).
Tests: `tests/brain_world.sh` (online copy plus computers A, B and C, each with
its own settings and state folder; a small `git` stub that runs the real one
after a signal or a pause), `tests/test_brain_join.sh`,
`tests/test_brain_soa_save.sh`, `tests/test_brain_git_wrapper.sh`,
`tests/test_brain_conf_keys.sh`, `tests/test_state_locks.sh`.

**The join** (`brain_join_target`, `brain_join_fetch`, `brain_join_locked`):
the newest save at the checked address and branch is fetched first, without
the lock (objects only). Then under lock `brain`:
- a join the launcher started and a hard kill cut short (marker
  `soa-join-auto` in the git folder, holding the commit before and the online
  save) is recovered first (see "Recovery after a hard kill" in 23a; the
  line comes from `brain_join_recovered_line`, the only place it is worded).
- a join a chat started (marker `soa-join-chat`) is left alone: status 6;
  any other half-finished merge or rebase: status 7.
- same, or only this computer is ahead: nothing. Online only ahead:
  fast-forward (`--ff-only --no-overwrite-ignore`). Both new: `git merge
  --no-ff --no-edit --no-verify --no-overwrite-ignore --no-gpg-sign
  --no-rerere-autoupdate -m "Bring together notes from two places"`.
- refused before anything is done (status 3, nothing changed) when something
  is staged, or when GitHub changed a file that has unsaved changes here
  (they are named).
- if the same note was changed in both places: `merge --abort` at once, then
  it is PROVED nothing changed (HEAD, the index entries, every changed or new
  file and its content, compared before and after); status 4 with up to five
  names. If the proof fails: status 5, "Something went wrong while bringing
  your notes together...", never "nothing was changed".
- git runs in its own process group, so Ctrl+C at the keyboard reaches only
  the launcher, which waits for git, puts back a clash, and only then stops
  (status 130/143 from the signal). A completed join is kept whole. A hard
  kill leaves the marker for the next run.
- afterwards the tracking ref (when the remote's address is the checked one)
  points at the online save, so ahead/behind is right at the next start.

When a join may run while an AI works in the brain: the start-up update
never (it warns "An AI is working in your brain, so I have not downloaded the
latest notes yet."); Save my notes and `soa save` may (git never overwrites a
file with unsaved changes, and the pre-check refuses first). `soa save` tells
the AI to read open notes again; Save my notes tells the person to ask it to.

Person-facing lines (start-up and Save my notes): "Brain brought up to date
(N new update(s) from GitHub)."; "Brain brought up to date: N update(s) from
GitHub joined with M of yours."; the same note changed: "The same note was
changed here and on GitHub:", the names, "Nothing was lost and nothing here
was changed.", "Start a chat and say: bring my notes together."; a chat's
join waiting: "Your notes are part way through being brought together in a
chat, so nothing was downloaded." and "Start a chat and say: finish bringing
my notes together. Or say: stop bringing my notes together."; unsaved notes
in the way: "GitHub has newer versions of notes you have not saved yet, so I
did not bring them in:", the names, "Your files are untouched. Save your
notes (Settings, Save my notes now), then they can be brought together."

**The approved place.** `brain_place_remember DIR LOCAL_BRANCH ADDRESS BRANCH`
keeps one line per brain in `<brain_state_home>/send-places.tsv` (outside the brain; see 23a).
It is written only after a send the person said yes to on screen (Save my
notes, Make a private copy on GitHub). `brain_place_confirmed DIR` is true only
when the destination worked out now (no question asked: one followed remote,
one concrete address, no rewrite rule, no sign-in in it) is exactly that line.
An existing brain has no line until the person's next approved send.

**`soa save "what changed"`** works on the configured brain (one marked place,
`_bsave_brain`, for a chat's own brain later). Steps, through the same code as
Save my notes: under the lock (bounded wait `SOA_SAVE_LOCK_WAIT`, default 20
s) finish a chat's join if one is waiting; refuse staged changes outside the
note folders; the private-text check on everything that would be saved,
BEFORE anything is saved (any hit: nothing saved, status 4); save the note
folders with the description (one line, control characters removed, at most
100 characters, passed as one argument, never a flag or a format; empty =
"Save notes YYYY-MM-DD"); then, only if the place is approved: fetch, bring
together, review what would travel (private text: status 4; anything outside
the note folders other than `brain.conf`: kept for the person), send exactly
HEAD without force and without the lock, record under the lock; a refusal
because GitHub moved on starts again (3 rounds). Safe from several chats at
once (each step under the lock).

| Status | Outcome | Line (standard output for 0, standard error otherwise) |
|---|---|---|
| 0 | saved and sent | `Saved N note file(s). Sent K save(s) to ADDRESS.` |
| 0 | saved, kept here: no approved place | `Saved N note file(s). Kept on this computer: the person has not yet approved where this brain is sent from this computer. They can do that once in Settings, Save my notes now.` |
| 0 | saved, kept here: not linked | `... Kept on this computer: this brain is not linked to GitHub, so it stays on this computer.` |
| 0 | saved, kept here: offline | `... Kept on this computer: GitHub could not be reached just now. It will go with the next save.` |
| 0 | saved, kept here: more than notes waiting | `... Kept on this computer: some saves waiting to go hold more than notes, so the person needs to check them in Settings, Save my notes now.` |
| 0 | nothing to save | `Nothing new to save. Everything is already on GitHub.` (or `Nothing new to save. Sent K save(s) to ...` / `... Kept on this computer: ...`) |
| 0 | after a join | the line above plus ` Brought in N update(s) from GitHub first: read any note you have open again before you change it.` |
| 0 | a chat's join finished | `Notes brought together and saved. Sent ...` (or `Notes brought together, and N note file(s) saved. ...`) |
| 1 | could not do it | a plain reason, for example `This brain is not ready for saving yet...`, or unsaved non-note files in the way of what GitHub changed |
| 2 | used wrongly | the usage |
| 4 | refused: private text | `Nothing was saved, because something private-looking was found:`, then `  PATH: KIND` (KIND: something that looks like a password or key / an access key or token / a file name that usually holds passwords or keys / too big to check; never the text), then `Tell the person. Do not try to get around this check.` (when the private text is in an earlier save waiting to go: `Saved N note file(s) on this computer, but nothing was sent: something waiting to go looks private:`) |
| 5 | refused: same note changed in two places | `Saved N note file(s) on this computer. Not sent: the same note was changed in two places:`, the names, `Nothing was lost and nothing here was changed. To bring them together, run: soa save --join` |
| 6 | notes are marked, waiting for edits | from `--join`: `The same note was changed in two places. These notes are now marked:`, the names, how the markers look, `Edit each note so that both sets of changes are kept, and take those marker lines out. Ask the person before leaving anything out.`, `Then run: soa save "brought notes together"`, `To give up and put everything back as it was: soa save --join --stop`; from `soa save` while a marker line (`<<<<<<<`, `>>>>>>>` or `|||||||` at a line start) is left: `Nothing was saved: these notes still have the marker lines in them:` |
| 75 | busy | `The brain is busy (something else is saving it). Nothing was saved. Run soa save again in a moment.` (or, after saving: `Saved N note file(s) on this computer. Not sent: the brain is busy ...`) |

**`soa save --join`**: needs one checked address; fetches; under the lock:
nothing to do (`Nothing to bring together: the notes here already hold
everything on GitHub.`, 0), a plain fast-forward (0), or the join with marker
`soa-join-chat` (commit before, online save, then the notes in question). No
clash: the join is finished at once (`Brought together with no notes to edit
by hand. Run soa save "brought notes together" to send them.`, 0). Clash: the
notes are left marked (6). Refused, changing nothing, when unsaved changes are
in the way (1, "Save your notes first") or something is staged. Finishing
(`soa save`): every note in question (from the marker and from git) must have
no marker line, passes the private-text check, is staged (added, or removed
if the AI deleted it), and the join is saved with the fixed message; then the
normal steps go on. **`soa save --join --stop`**: only a join with the chat
marker is stopped (see 23a for the lines and their proof). A join started by
another tool is never finished or stopped (1).

**Briefs and the brain template** say exactly this (`briefs/common.md`,
`solo.md`, `helper.md`, and `project.md`/`pair.md` through `{{COMMON}}`;
`template/brain/AGENTS.md` rule 4 and "Bringing notes together";
`template/brain/README.md`): save with `soa save "what changed"` after each
piece of work; never run `git commit`, `git push` or `git pull` in the brain;
if private text is found, tell the person and do not work around it; read
open notes again after updates were brought in; "bring my notes together" =
`soa save --join`, edit, `soa save "brought notes together"`; "finish
bringing my notes together" = `soa save --join` to list what is still marked;
"stop bringing my notes together" = `soa save --join --stop`. Existing brains
keep their own `AGENTS.md` (scaffolding only adds missing files, never
overwrites); the briefs say that where older house rules ask for "Save my
notes now", `soa save` is that same checked save.

**Test folder lines** (`{{SCRATCH}}` in `solo.md`, `common.md`, `helper.md`,
from `scratch_brief_text` through `_brief_scratch` in `lib/chats.sh`): where a
test folder can be made, the AI is told to check `printenv SOA_SCRATCH` first,
and if it is empty to ask the person before making test copies anywhere and
never to build a path from an empty `SOA_SCRATCH`; where none can be made
(no `flock` or `/proc`, as on a Mac) the brief says there is no test folder.
Never "set for this chat", never "it is cleared later" as an
invitation to delete it.

### 23a. Nothing is thrown away without a copy

Principle: nothing a person or an AI wrote is discarded without a copy kept,
and "nothing was lost / nothing here was changed" is only said right after it
was proved (the before and after snapshot, `_bjoin_snap`).

**Kept folder** (`lib/brain-guard.sh`, `brain_keep_copy DIR REL...`):
`<brain_state_home>/kept/<YYYYmmdd-HHMMSS[-N]>/<same relative path>`, every
folder made with mode 700, outside the brain. `brain_state_home DIR` is
`<config>/brains/<id>/` when DIR is this window's listed brain (the id the
brain list uses, so a brain taken off the list takes its kept copies and send
places with it to `brains/.removed-<id>-<date>/`), else `<state>/brain/<brain
key>/` (no list yet, or a folder that is not this window's brain). `<brain key>` is the brain
folder's name (letters, digits, `.`, `_`, `-`, at most 40) plus `-` and the
`cksum` of its full path. Nothing in the launcher deletes a kept folder; the
Tidy screen may list them later. If a copy cannot be made, the action that
needed it changes nothing and says so.

**`soa save --join --stop`**: before anything is put back, every file the
stop would change (the join's own changes, the notes in question and the
names kept beside them) whose content is not one of the saved versions is
copied to a kept folder; then those files are put back to the commit before
(one by one, so an auto-joined note edited during the join no longer jams
it) and the join is ended. The put-back is then checked: HEAD is the commit
before, no join is open, and every path it put back is exactly as in that
save (index and disk); otherwise `It could not be put back as it was. Tell
the person.` (1). Lines, in this order: `Copies of the notes edited since soa
save --join are kept in <folder>` (only when there were any), then
`Stopped. Everything is back as it was before soa save --join.` ONLY when the
fingerprint of the whole brain (`_bjoin_print`, the one the automatic join
uses) taken just before `soa save --join` ran git (`soa-join-before` in the
git folder) matches now; otherwise `Stopped. The notes in question are back
as they were in the last save.` A Ctrl+C during `soa save --join` says
`Stopped. Everything is back as it was.` only on the same proof, else
`Stopped part way, and I could not prove that everything is back as it was.
Tell the person.` Copy failed:
`Nothing was stopped: a copy of the edited notes could not be kept. Tell the
person.` (status 1, nothing changed).

**Recovery after a hard kill** (`brain_join_recover`): the launcher's marker
`soa-join-auto` holds the commit before, the online save and, once git has
stopped with notes in question, a fingerprint (`_bjoin_snap | cksum`). At the
next run, on every route (start-up, Save my notes, `soa save`, `--join`,
`--stop`): if MERGE_HEAD is that online save, HEAD is that commit, and the
fingerprint matches, the join is undone: `An earlier try at bringing your
notes together was cut short. I put everything back as it was.` In every
other case where it is that join nothing is undone: it becomes a join
waiting in a chat (`bjoin_finish_open`, below): anything edited since: `An
earlier try at bringing your notes together was cut short, and notes were
changed since, so I left them as they are.`; the kill came while git was
still running, so no fingerprint was written: `An earlier try at bringing
your notes together was cut short. I could not tell whether notes were
changed since, so I left them as they are.` Never "Nothing was lost". All
three lines come from `brain_join_recovered_line` (BRAIN_JOIN_RECOVERED 1,
open, unsure), used by the start-up, Save my notes and `soa save`. A
marker that does not match the open join (another tool's) is removed and the
join is left alone (status 7, "Another tool left a change...").

**How notes are joined.** Before every join (fast-forward included) the
launcher writes the brain's `info/attributes` in the git folder, its own
file, rewritten each time (it outranks any `.gitattributes` from GitHub):
```
# Written by the launcher before notes are brought together, and written
# again each time. It outranks .gitattributes files that arrive from GitHub.
* merge=text conflict-marker-size=7 -working-tree-encoding
```
If the file there is the person's own (a plain file with other text), it is
first copied, once per brain (`<brain_state_home>/attributes-kept` records
it), to `<brain_state_home>/kept/<time>-attributes/attributes`, and the join
says: `Your own .git/info/attributes file was replaced by the launcher's. A
copy of yours is kept in <folder>` (start-up and Save my notes: a note line;
`soa save`: after the result; `soa save --join`: first).
`merge=text`: notes join line by line, never `union`, `ours`, `binary` or a
custom program chosen by online content. `conflict-marker-size=7`: the
marker lines are the ones the instructions describe. `-working-tree-encoding`:
no re-encoding. Filters (a large-file store) are left as the brain sets them.

**Kinds of "same note changed in two places"** (`lib/brain-join-both.sh`;
a "root" is the note's own name, even where git put a side under `NAME~...`;
the kind comes from the two saved versions, never from the working file):
text (both plain files, no NUL byte in the first 8000 bytes): marker lines,
for the AI. Every other kind KEEPS BOTH, never choosing: this computer's
version stays under its name, GitHub's goes beside it as `NAME (from GitHub,
YYYY-MM-DD).EXT` (`, 2`, `, 3` added inside the brackets when taken). The
`soa save --join` lines (after `Some notes could not be joined line by line,
so both versions were kept:`):
- not text: `NAME: changed in both places, and it cannot be joined line by line. This computer's version stays as NAME, and GitHub's version is now BESIDE`
- removed on GitHub, changed here: `NAME: removed on GitHub but changed here. It stays here as it is.`
- removed here, changed on GitHub: `NAME: removed here but changed on GitHub. GitHub's version is now BESIDE`
- a note on one side, a folder on the other: `NAME: a note on one side and a folder on the other. This computer's version stays as NAME, and GitHub's version is now BESIDE`
- a different kind of file (a link): `NAME: a different kind of file on each side. This computer's version stays as NAME, and GitHub's version is now BESIDE`
With no text notes left: `Nothing needs editing by hand. Run soa save "brought notes together" to save and send them.` (0); `soa save` then finishes normally.

**One way to settle an open join** (`bjoin_finish_open DIR HEAD TIP`, used by
`soa save --join`, by the recovery of a cut-short automatic join, and by
`soa save` when it finds a chat's join whose marker has no list yet, which
is what a kill during `soa save --join` leaves): it keeps both for every note
in question that is not text, then writes the chat's marker (commit before,
online save, every name including the files beside) in one step. It is safe
to run again after a kill at any point: before changing anything it writes a
plan (`soa-join-plan` in the git folder: the two saves, then `KIND<TAB>ROOT<TAB>BESIDE`
per note), and a later run for the same saves works from the plan and from
the index and disk, writing the same names (never a second file beside).
A step of the plan that is cut short (the kind of clash, or the name of the
file beside) stops the join before the plan is written; an empty or unknown
answer is never read as "removed online". The stop is the usual one, put
back as before only when proved.
Copies of edited files go to a kept folder first. git's aside copies of a
note in question (`NAME~HEAD`, `NAME~MERGE_HEAD`, `NAME~<save>`, in the
index or the folder) are named in the plan (`aside` lines) when it is
written, before any step that can make them; every run of the plan copies
an edited one to the kept folder and then removes them, so no save ever
takes one for a note. A file beside that is
listed in the marker, still in the index and missing from disk is written
back from the index before `soa save` saves anything, so no later step ever
saves its removal.
The start-up and menu `rc 4` lines name the roots.

**Joined line by line**: notes changed on both sides that git joined with no
clash are named (menu: `ui_note`, `soa save`: standard output after the
result): `These notes were changed in both places and joined automatically:`,
the names, `Read them again.`

**Identical new files**: an untracked file here that is byte for byte the
file arriving from GitHub is not "in the way": it is taken out of git's way
just before the join and put back (from the saved copy) if the join did not
write it. Different content still stops, naming the files.

**Stale copies, status 7** (`_bsave_stale_check`): each chat has an id,
`SOA_CHAT_ID` (exported by `_session_child`: the chat's recorded process
number, the name of its `running/` record) and remembers the newest save it
started with or last saved (`<state>/seen/<id>`: commit, tab, brain folder).
The remembered save moves to the chat's OWN save right after it is made,
before any join that same `soa save` does: what the join brings in counts as
unseen until the chat saves those notes again. On `soa save`, each note this
save changes that saves made since then changed is checked (base: the note
at the remembered save, empty if it did not exist then; theirs: the brain
now; mine: the chat's file), `_bguard_reflects`. The check never edits the
chat's file and never joins two saves of this computer:
- (a) mine already reflects every change since base, compared as line
  multisets (a last line with no newline and a carriage return count as
  part of the line): every line theirs ADDED is in mine at least as often as
  in theirs, and every line theirs REMOVED is in mine at most as often as in
  theirs. The file is saved exactly as written. A note with a NUL byte
  passes only when mine is theirs exactly. Accepted limit: lines are
  compared as a multiset, so where theirs only reordered lines an
  out-of-date copy passes and undoes the reorder (no text is lost, only the
  order).
- an unknown base is never "not stale": when the remembered save is gone or
  is no longer in the history (a save amended or rewritten and sent with
  force), every planned note whose file differs from the saved one is case
  (b), with the cause `Nothing was saved: the saved history was rewritten
  since you last read these notes:`. A note identical to the saved one is
  simply nothing to save.
- (b) otherwise: nothing is saved, status 7, in this order: the chat's
  version is copied to a kept folder and the copy checked; then the note is
  set to theirs exactly (written to a new file beside it and renamed over
  it, or removed if theirs has none); then the remembered save moves to
  now. Between the copy and the first change a pending notice is written
  (`<brain_state_home>/pending/<chat id>`: the kept folder, then the note
  names, each ending in a NUL), and it is removed only after the message
  below is printed. If a kill comes in between, the next `soa save` or start
  of that chat prints `Your earlier save was stopped part way. Your version
  of these notes is kept in <folder>:` and the names first, then removes it.
  At the start of every save (any chat's `soa save`, Save my notes), for
  every chat's pending notice (`brain_pending_finish`): a listed note whose
  file is byte for byte that notice's kept copy and differs from the saved
  version has the cut-short step finished (set to the saved version, as
  above); a note written since is left to the usual rules. The notice itself
  is shown and removed only by its own chat. Chat ids are process numbers,
  so a later unrelated chat that reuses the number may show an old notice
  once (its text is still true). The chat's next save, after it reads the note again and makes its
  change again, is case (a), so a removal or a correction goes through on
  the second try. The heading names the cause, per note, from where the
  saves that touched it came: `Nothing was saved: another chat (or Save my
  notes) on this computer changed these notes since you last read them:`
  (saves the launcher made here, `<brain_state_home>/saved-here`, the newest
  500), `Nothing was saved: these notes were updated from GitHub since you
  last read them:` (saves reached from the online copy), `Nothing was saved:
  these notes were changed by another save since you last read them:`
  (anything else). Then the names, `Nothing is lost: your version of each is
  kept in <folder>` (always, when a file was kept), `Read it again, make
  your change again, then run soa save again.`
Status 7 is never an error to retry around: the chat re-reads the named
notes and makes its change again. With no `SOA_CHAT_ID` (or no record for
it) the check is skipped. When the planned files hold nothing that differs
from the last save, `soa save` has nothing to save (0, `Nothing new to
save.`), never "could not be saved".

**Sent N save(s)** counts what GitHub did not have yet (`git push
--porcelain`: `=` means another chat already sent it, 0).

**Leftovers** (`brain_tidy_leftovers`, under the lock at the start of every
join, save and settings change): `.brain.conf.XXXXXX` in the brain,
`soa-conf.XXXXXX` and `info/attributes.soa.N` in the git folder, and
`<state>/seen/N.tmp.N` and `<brain_state_home>/pending/N.tmp.N`; only names of exactly those shapes, and only ones
older than a minute (a younger one may be being written right now by a
writer without the brain lock, such as a chat starting).

**ssh** never asks: network calls through `brain_git` (fetch, push,
ls-remote, clone) run with `GIT_SSH_COMMAND='ssh -o BatchMode=yes'` unless the
person set `GIT_SSH_COMMAND`, `GIT_SSH` or `core.sshCommand`.

**Numbers from the environment** (`soa_num VALUE MIN MAX DEFAULT` in
`lib/state.sh`): checked with a pattern before any arithmetic, else the
default. `soa_net_secs MULT` (`SOA_NET_TIMEOUT`, 1 to 3600, default 20),
`_bsave_wait` (`SOA_SAVE_LOCK_WAIT`, 0 to 3600, default 20); the lock and
`run_limited` check their own arguments too.

**For the next integration (not built): working out "the brain".** These
read `brain_dir()` themselves and must all follow `SOA_BRAIN` together:
`_bsave_brain` (`lib/brain-cmd.sh`, now `brain_root`; a gone brain gives `brain_gone_say` and changes nothing), `brain_dir` (`lib/config.sh`),
`brain_conf_get` and `_brain_conf_raw` (`lib/brain.sh`), `brain_subdir_check`
(`lib/state.sh`), `brain_canonical` (`lib/sessions.sh`, used by name and tone
saves), `brain_update_at_launch` and `brain_save_notes` (`lib/brain.sh`),
`_bvalues_put_locked` (`lib/brain-values.sh`), `_brain_make_in_locked`
(`lib/setup-github.sh`), `brain_seen_start` and `brain_state_home` (`lib/brain-guard.sh`). `soa save` settles strictly (`SOA_BRAIN_STRICT=1 brains_settle || exit 1`) in `bin/soa` before any brain use. Per brain
already: `send-places.tsv` and the kept folder (both under `brain_state_home`,
one per brain id), both join markers and `info/attributes` (in that brain's git
folder). Shared by all brains: lock `brain` (one queue) and
`<state>/seen/<chat id>` (one record per chat, naming its brain).

## 24. Sign-in sets (`lib/signin-sets.sh`, `docs/SIGNIN-SETS.md`)

Different accounts in different places. Research and sources:
`docs/SIGNIN-SETS.md` (Claude, Codex, Gemini and Grok are SUPPORTED; Antigravity
and GitHub are shared).

- Default set: no folder, nothing applied, nothing asked. Every existing screen
  is unchanged. `SOA_SIGNIN_SET` unset, empty or `default` means it.
- A set is `<config folder>/sign-ins/<id>/` (mode 700): `name` (one line,
  cleaned by `lib/name.sh`), `keys`, `routes` (this set only), and one folder
  per AI (`<id>/<ai>/`, mode 700). Ids are slugs, 1 to 32 characters, not
  starting with a dash, never `default`. Links are refused.
- `signin_set_current` prints the id or nothing. `signin_set_select ID|default`
  sets or clears the exported `SOA_SIGNIN_SET` (for the brain wiring to call).
  `signin_set_create ID NAME`, `signin_set_list`, `signin_set_name ID`,
  `signin_set_rename ID NAME`, `signin_ai_dir SET AI`.
- A set that is named but does not exist (or was removed while the menu is
  open, or whose folder or the `sign-ins` folder is a link, loose or owned by
  someone else) is refused EVERYWHERE and never falls back to the default
  sign-ins: `bin/soa` stops at start (menu, `--setup-only`, sign-in, key save,
  all routes) with one plain line and status 2; `msg` and `second-opinion` the
  same; `_session_child`, `signin_call` and the key and route writers call
  `signin_set_require` themselves; `signin_files_dir` then gives a place that
  cannot exist, so the default's keys are never read or written in its place.
- `signin_env_for AI` validates what the provider printed (name on its own
  `signin_vars` list, shaped `[A-Z][A-Z0-9_]*`, value inside the AI's folder, no
  `..`) and fills `SIGNIN_ENV` / `SIGNIN_CLEAR`; a bad answer refuses the start
  ("I could not safely use that sign-in set for this AI"). `signin_apply AI`
  exports it in the CURRENT subshell only; never call it in the launcher's own
  shell. `signin_value AI NAME` answers a value without exporting, for provider
  code that reads the AI's own folder from the launcher's shell.
- Applied at: `session_run` (`_session_child`, so new, resume, carry on,
  helpers, pair-ups and second opinions), `provider_call` for the functions
  listed in 3.4 (sign-in checks, Add an AI's sign-in step, chat lists), and the
  Codex add-ons check. Tool installs and updates are per tool, not per set.
- Keys and routes: `keys_file` and `routes_file` follow the current set.
- `signin_shared_note AI` and `signin_ai_lines` give the plain words for a
  screen (see 24.1); GitHub is always shared.

### 24.1 What is said about each AI in a set

Only what is known is called separate. `signin_ai_status AI` gives `KIND reason`
(KIND = `separate`, `unproven`, `notsep` or `shared`) from the provider's
optional `signin_status DIR`; `signin_ai_line` turns it into the screen line,
shown when a set is made (`signin_set_create` makes each separate AI's folder
and prints `signin_ai_lines`) and on the set's screen:

- `separate`: "Gemini: separate sign-in. <what was checked>" (never worded as
  checked on this computer unless the code just checked it there)
- `unproven`: "Codex: meant to be separate, not proven on this computer. <why>"
- `notsep`: "Gemini: not separate. Gemini also reads a key from <path>, ..."
- `shared`: "Antigravity: the same sign-in in every set. A Gemini key it uses is
  the one saved for the set it is started in."

Per AI: Claude is "meant to be separate, not proven on this computer"
(Anthropic documents a separate sign-in per folder; a Console sign-in without a
saved key is shared by the tool, said in the line). Codex: when its set folder
is made `signin_prepare` writes `cli_auth_credentials_store = "file"` into
`config.toml` (never over a file that exists). The status reads only a line at
the TOP of the file, before any `[table]` header: `"file"` is separate,
`"keyring"` is `notsep` (plainly shared), anything else unproven. The setting
NAME was found in the installed Codex 0.174.0 binary (its config keys sit next
to `mcp_oauth_credentials_store`); the value `file` rests on Codex's
documentation, not on anything found in the binary. Gemini: separate only for
the exact version 0.29.5 whose source was read, read with `gemini --version`
under a 5 second limit; every other or unreadable version is unproven. Grok:
unproven (never run); GitHub and Antigravity: shared.

Gemini walks up from the working folder and reads the FIRST `.gemini/.env` or
`.env` it finds; if that file names `GEMINI_API_KEY`, `GOOGLE_API_KEY`,
`GOOGLE_APPLICATION_CREDENTIALS`, `GOOGLE_CLOUD_PROJECT`, `GOOGLE_CLOUD_LOCATION`,
`GOOGLE_GENAI_USE_VERTEXAI` or `GOOGLE_GENAI_USE_GCA` (as `NAME=` or `NAME:`)
the key can come back into a set. Only names are read, never values. A first
file that cannot be read counts as "cannot tell": the same label and the same
question as a key found. The label becomes `notsep` with the file's path, and
`signin_start_gate` (called in `_session_child`, from the optional provider
function `signin_start_warn WORKDIR`) says so once and asks "Start it anyway?"
(default no); where it cannot ask it refuses.

Cleared in a set (`signin_clear`), besides each AI's key variables: Claude
`ANTHROPIC_CUSTOM_HEADERS`, `ANTHROPIC_BASE_URL`, `ANTHROPIC_VERTEX_PROJECT_ID`;
Codex `OPENAI_ORG_ID`, `OPENAI_PROJECT`, `OPENAI_BASE_URL`; Gemini
`GEMINI_FORCE_ENCRYPTED_FILE_STORAGE`, `GOOGLE_CLOUD_PROJECT`,
`GOOGLE_CLOUD_LOCATION`, `GOOGLE_CLOUD_REGION`, `GOOGLE_APPLICATION_CREDENTIALS`,
`GOOGLE_GEMINI_BASE_URL`, `GOOGLE_VERTEX_BASE_URL`,
`GEMINI_DEFAULT_AUTH_TYPE`, `GEMINI_CLI_USE_COMPUTE_ADC` (Gemini names read from
the installed 0.29.5 source; the Claude, Codex and Grok lists are from their
documentation and were not re-verified against a running tool; Grok adds
nothing).

### 24.2 What the launcher promises about the environment

The person's OWN shell environment (`GH_TOKEN`, `GITHUB_TOKEN`, `AWS_*`,
`GOOGLE_APPLICATION_CREDENTIALS` outside a set, and the like) is passed to AIs
as the person set it. The launcher's promise is narrower: the keys IT saved
never cross from one AI to another, and inside a sign-in set the declared key
and sign-in variables of OTHER AIs do not either. Inside a set the variables in 24.1 are also cleared, but only
for the AI that owns them (Gemini's own names are cleared for Gemini only).

The default path (no sign-in set) removes NOTHING from the person's
environment when it starts an AI: not other AIs' key names, not folder
variables, nothing. A person with `OPENAI_API_KEY` exported in their own shell
who starts a Claude chat keeps it. What the launcher has always promised on the
default path is unchanged: a key the LAUNCHER saved goes only to its own AI.

Only inside a sign-in set, where the person asked for separation, the other
AIs' own key, login and folder variables are removed from an AI
(`keys.sh` `_keys_own_vars`: `key_env`, `ambient_key_env`, `signin_vars`; never
the `signin_clear` names; never a shared name: `GOOGLE_APPLICATION_CREDENTIALS`,
`GOOGLE_CLOUD_*`, `CLOUDSDK_*`, `AWS_*`, `AZURE_*`, proxy variables, `GH_TOKEN`,
`GITHUB_TOKEN`; see `_keys_shared_name`). `tests/test_keys_default_path.sh`
pins both tables; the default one compares the child's whole environment with
the launcher's own.

### 24.3 Requirements for the multi-brain feature

1. The set is a process-wide exported variable and the second opinion trusts
   the one it inherits. Once a brain binds a set, `soa second-opinion` and `soa
   msg` must check that the inherited `SOA_SIGNIN_SET` equals the set bound to
   the brain they resolve (`SOA_BRAIN`) and refuse on a mismatch; otherwise a
   main AI started in brain A can ask in brain B with A's accounts.
2. The binding must use `signin_set_select`, which exports. A plain assignment
   works inside the launcher but children fall back to the default set.
3. A brain bound to a deleted set must refuse, not fall back (see above).
4. History needs the set column before brains switch sets (done: column 9;
   keep it as one clearly named field when history becomes per brain).
5. If the multi-brain code moves `config_dir` per brain, `sign-ins/` and the default
   keys move with it. Decide this explicitly.
