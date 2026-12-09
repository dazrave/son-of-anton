# Sign-in sets: research (lane 2j, plan amendment A20)

Question: can each AI keep its sign-in (and settings) in a folder the caller
chooses, so one computer can hold several accounts side by side?

Method: official documentation fetched on 2026-12-08, plus `--help` and
harmless "am I signed in" checks run against EMPTY throwaway folders (no real
sign-in was touched), plus the installed Gemini CLI's own packaged docs and
source (read only). Marks: SUPPORTED = documented; LIKELY = works in practice,
not documented; NOT SUPPORTED = not verified or not possible.

| Tool | Mark | Variable | What lives there | Chat history split? | Linux / WSL |
|---|---|---|---|---|---|
| Claude Code | SUPPORTED | `CLAUDE_CONFIG_DIR` = absolute folder | sign-in file, settings, session history, plugins, and its own `.claude.json` (observed in an empty test folder) | Yes: "Each directory has its own settings, session history, and claude.ai login or API key" | Linux keeps the sign-in in `<folder>/.credentials.json`, mode 0600; macOS keychain entry is keyed to the folder too. Exception (documented): a Console sign-in "without an API key" is stored outside the folder, so two such sign-ins cannot be kept apart |
| Codex | SUPPORTED | `CODEX_HOME` = folder | `config.toml`, `auth.json` (only with file storage), `history.jsonl`, logs, caches; the installed provider already reads chats from `$CODEX_HOME/sessions` | Yes (chats live under the folder) | `cli_auth_credentials_store` is `file`, `keyring`, `auto` or `ephemeral`; docs say `file` puts `auth.json` under `CODEX_HOME`, give no default, and do not say whether keyring entries are keyed by folder. A set folder has no `config.toml`, so it gets Codex's undocumented default. Risk: with keyring/auto and a working keyring, two sets might share one entry. Not mitigated in this lane (see "Open risks") |
| GitHub `gh` | SUPPORTED (not built, see below) | `GH_CONFIG_DIR` = folder | `config.yml`, `hosts.yml` (account list, and the token only if stored as plain text) | n/a | `gh auth login` stores the token "in the system credential store" and falls back to a plain file; `--insecure-storage` forces the file. Keyring entries are not keyed by the folder (not documented either way), so an airtight second sign-in needs `--insecure-storage`. `GH_TOKEN` / `GITHUB_TOKEN` "take precedence over previously stored credentials" and my own shell here had `GITHUB_TOKEN` set, which hid the empty test folder until it was unset. `gh auth switch` switches accounts WITHIN one config folder (changes the default for everything), so it is not a per-brain mechanism. Git itself pushes through the global helper `!/usr/bin/gh auth git-credential` (read from this machine's git config), which runs `gh` with git's environment |
| Gemini CLI | SUPPORTED | `GEMINI_CLI_HOME` = a folder; the CLI makes `.gemini` inside it | settings, `oauth_creds.json` (installed 0.29.5 source: `Storage.getOAuthCredsPath()` is under that folder unless `GEMINI_FORCE_ENCRYPTED_FILE_STORAGE=true`), chats and temp files | Yes (under `.gemini`) | The variable is documented in the packaged docs ("root directory for Gemini CLI's user-level configuration and storage"). Account sign-in is a file in 0.29.5. Key route (`GEMINI_API_KEY`) does not depend on the folder. Later versions may move the account sign-in to the system keychain: unverified |
| Grok CLI (xAI) | SUPPORTED | `GROK_HOME` = folder | "config, auth, sessions, skills, plugins, and logs" | Yes (sessions under the folder) | Docs do not say file or keychain; the installed provider's notes say sign-in is `$GROK_HOME/auth.json`. Tool is NOT installed on this machine, so nothing could be run |
| Antigravity (`agy`) | NOT SUPPORTED | none documented | settings `~/.gemini/antigravity-cli/settings.json`; sign-in in the system keyring | n/a | "The CLI tries to access your operating system's native secure keyring (Apple Keychain, Linux Secret Service/dbus, Windows Credential Manager)". No variable moves the keyring or the folders is documented. Not installed here |

Sources

- Claude Code: https://code.claude.com/docs/en/authentication ("Log in with multiple accounts", "Credential management"), https://code.claude.com/docs/en/settings (note on `CLAUDE_CONFIG_DIR`)
- Codex: https://learn.chatgpt.com/docs/config-file/config-advanced ("Codex stores its local state under `CODEX_HOME`"), https://learn.chatgpt.com/docs/auth (credential store modes), https://learn.chatgpt.com/docs/config-file/config-reference
- GitHub CLI: https://cli.github.com/manual/gh_help_environment (`GH_CONFIG_DIR`, `GH_TOKEN`), https://cli.github.com/manual/gh_auth_login (credential store, `--insecure-storage`), https://cli.github.com/manual/gh_auth_switch
- Gemini CLI: packaged docs of the installed 0.29.5, `docs/get-started/configuration.md` and `docs/cli/enterprise.md` (same text as https://geminicli.com/docs/get-started/configuration); source `config/storage.js`, `utils/paths.js`, `code_assist/oauth2.js` read from the installed package
- Grok: https://docs.grok.com/build/settings/reference (the `GROK_HOME` row; docs.x.ai redirects here)
- Antigravity: https://antigravity.google/docs/cli/install

Checks run (all against empty folders under the scratchpad, never the real sign-ins)

- `CLAUDE_CONFIG_DIR=<empty> claude auth status` printed `loggedIn: false` and created `.claude.json` and `backups` inside that folder only.
- `CODEX_HOME=<empty> codex login status` printed "Not logged in".
- `GH_CONFIG_DIR=<empty> gh auth status` (with `GITHUB_TOKEN` and `GH_TOKEN` removed) printed "not logged into any GitHub hosts". With the token variable present it reported the real account: environment tokens beat the folder.

Findings that shape the build

1. Four AIs (Claude, Codex, Gemini, Grok) accept a folder variable. All four also put their chat history under that folder, so chats are split between sets: resume and "my chats" lists must be read through the same set, or a person would see an empty list.
2. The launcher's provider code already reads chat folders from `CLAUDE_CONFIG_DIR`, `CODEX_HOME`, `GEMINI_CLI_HOME` and `GROK_HOME` when they are exported. A set therefore works by applying the variables to every call, not only to the one that starts the chat.
3. Keyring-keyed sign-ins (Codex `auto`/`keyring`, `gh`, Antigravity, possibly newer Gemini) are the weak spot: the folder may not separate them. Only file storage is certain to separate.
4. GitHub is left shared in this lane (reasons in the lane report): airtight use needs `--insecure-storage`, removal of `GH_TOKEN`/`GITHUB_TOKEN` from every `gh` and `git` call, and a change to every `gh`/`git push` call site, many in files lane 2i is rewriting.

Open risks

- Codex default credential store is not documented; a non-default set on a machine with a working keyring could share the default's sign-in. The launcher can only warn; it cannot read the store.
- Gemini storage may change in later versions (keychain), which would silently stop separating accounts.
- Claude "Console without API key" sign-ins are shared by design.

## Review round 2 additions

- Gemini (0.29.5, `config/settings.js` `findEnvFile`) walks up from the working folder and reads the first `.gemini/.env` or `.env`; only at `/` does it use the home folder, which follows `GEMINI_CLI_HOME`. A key file in `$HOME` (above a brain under `$HOME`) can therefore bring the default account's key into a set. The launcher cannot stop it, so it labels Gemini "not separate" with the file's path and asks before starting (docs/CONTRACTS.md section 24.1).
- Codex (setting name found in the installed 0.174.0 binary; the value `file` is from the docs only): the launcher now writes `cli_auth_credentials_store = "file"` into a new set's Codex `config.toml` (never over an existing file). Whether keyring entries are keyed by folder is still not verified.
- Variables that select an account, project or endpoint are cleared in a set (list in docs/CONTRACTS.md section 24.1). The extra Gemini names were read from the installed 0.29.5 source; the Claude and Codex ones from documentation and were not run.
- Grok has never been run here: its label stays "meant to be separate, not proven".
- With no sign-in set in use the launcher removes nothing from the person's environment when it starts an AI (a key exported in their own shell stays); only a key the launcher itself saved is kept to its own AI. Inside a set the other AIs' own key, login and folder variables are removed, never shared cloud, proxy or GitHub names.
