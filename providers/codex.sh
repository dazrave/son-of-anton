#!/usr/bin/env bash
# Codex CLI (OpenAI). Checked against `codex --help`, `codex resume --help`,
# `codex exec --help`, `codex login --help` (0.174.0), parser probes (see
# docs/CONTRACTS.md 3.3), the openai/codex README and the Codex docs page
# "Agent approvals & security" (read-only + on-request asks before edits).
#
# Sign-in routes (amendment A14). Evidence, 8 Dec 2026:
#  - Captures of `codex --help`, `codex login --help` (and status), `codex
#    logout --help`, `codex exec --help`, `codex resume --help` and `codex mcp
#    list --help` of 0.174.0 are in tests/fixtures/vendor-help/
#    codex-0.174.0-help.txt; a test checks each flag used here against them.
#    `codex login --help` offers --with-api-key ("Read the API key from stdin"),
#    --with-access-token and --device-auth.
#  - https://learn.chatgpt.com/docs/auth (the old developers.openai.com/codex/
#    auth address redirects there): "Sign in with ChatGPT for subscription
#    access" and "Sign in with an API key for usage-based access". The page does
#    not name plans, and neither does the screen.
#    It documents `printenv OPENAI_API_KEY | codex login --with-api-key` ("Pipe
#    the key to `codex login` through stdin"), so Codex has its own safe store
#    and the launcher gives it the key only on standard input. Codex keeps ONE
#    login: "a plaintext file at ~/.codex/auth.json or in your OS-specific
#    credential store" (cli_auth_credentials_store), so saving a key replaces
#    an account sign-in; the key route asks before doing that.
#    Codex's status command can tell an account sign-in from a key sign-in
#    (from the 0.174.0 source); the launcher does not rely
#    on it. Codex's own browser sign-in signs the current login out first.
#  - Codex's own settings (config.toml, including forced_login_method and
#    custom providers) are deliberately NOT read or judged by the launcher:
#    the limit is said once when account or key is chosen,
#    and "existing" is the way to use whatever they set.
#  - NOT verified, so not relied on: which of a saved login and an environment
#    variable wins (the page does not say), whether those variables work in a
#    chat at all, and whether a free plan is enough (OpenAI's pricing page
#    lists a Free plan for Codex; the screen only says usage depends on the plan).
#    Hence the documented sign-in variables are removed from Codex's environment
#    on the account and key routes, and no sign-in is described as checked.

prov_codex_label() { printf 'Codex\n'; }
prov_codex_about() { printf 'Codex by OpenAI\n'; }
prov_codex_caps() { printf 'new carry_on older_chats second_opinion careful\n'; }
prov_codex_process_names() { printf 'codex\n'; }

# The least Node this AI runs on, from the engines field the package publishes
# (npm view @openai/codex engines, read 8 Dec 2026): node >=16.
prov_codex_node_min() { printf '16\n'; }

# Installed = found, and when it is the launcher's own npm copy, Node is new
# enough for it: an AI whose Node is too old is never counted as set up.
prov_codex_installed() { command -v codex >/dev/null 2>&1 && soa_npm_ai_node_ok codex @openai/codex; }
# Status 0 = the launcher's own copy is there but its Node is too old or missing:
# its own state ("installed, needs a newer Node"), not "not installed".
prov_codex_node_problem() { command -v codex >/dev/null 2>&1 && ! soa_npm_ai_node_ok codex @openai/codex; }

# ---- Install and update: only ever touch the copy that actually runs --------
# (shared with the other npm-installed AIs: soa_npm_ai_install/_update in lib/node.sh)

# Official npm package (https://github.com/openai/codex README). Needs Node;
# installed under ~/.local so no administrator rights are needed.
prov_codex_install() { soa_npm_ai_install codex @openai/codex@latest Codex; }

_codex_route() { declare -F routes_get >/dev/null 2>&1 && routes_get codex; }

# Tracing is switched off while a key is typed (see keys_quiet in lib/keys.sh;
# copied so this file does not depend on it).
_codex_quiet() {
    local _x=0 _rc
    case "$-" in *x*) _x=1 ;; esac
    set +x
    "$@"
    _rc=$?
    [ "$_x" = 1 ] && set -x
    return "$_rc"
}

# `codex login status` exits 0 only when signed in (checked both ways). The
# existing route (chosen on purpose) counts without a check: what Codex finds
# cannot be seen from here. Account and key routes cannot tell a key login
# from an account login (not verified), so both follow `codex login status`.
prov_codex_signed_in() {
    [ "$(_codex_route)" = existing ] && return 0
    _codex_run codex login status >/dev/null 2>&1
}

# The plain credential check, whatever route is recorded (used to look at the
# real state after a failed attempt from the "existing" route).
prov_codex_signed_in_plain() { codex login status >/dev/null 2>&1; }

# Runs a Codex command with the environment of the chosen route (the same as a
# chat gets): on account and key the sign-in variables are removed, so a stray
# one cannot satisfy or redirect a sign-in or a status check. No route chosen or
# "existing": the command is run directly, exactly as before routes existed (so
# a wrapper function named like the tool still works; `exec` would bypass it).
_codex_run() {
    case "$(_codex_route)" in
        account|key) declare -F keys_run_with >/dev/null 2>&1 && { keys_run_with codex "$@"; return; } ;;
    esac
    "$@"
}

# The launcher does not read, parse or judge Codex's own settings file
# (config.toml): what is in it is Codex's business. The limit is said once, in
# plain words, when the account or key route is chosen.
_codex_limit_say() {
    printf "If you have changed Codex's own settings to sign in a different way, those settings still apply. Choose 'Use what is already set up on this computer' if that is what you want.\n"
}

# Routes (see the evidence above):
#  - account: `codex login`, the person's ChatGPT plan.
#  - key: an OpenAI key, billed by use, stored by Codex itself.
#  - existing: whatever is already set up on this computer.
prov_codex_sign_in_methods() {
    printf '%s\n' \
        'account|Sign in with my ChatGPT account|uses your ChatGPT plan; how much you can use depends on the plan' \
        'key|Use a key|pay as you go, billed by OpenAI; you create the key on the OpenAI website' \
        'existing|Use what is already set up on this computer|for a sign-in or key you have already added'
}

# Exactly the sign-in variables OpenAI documents, removed from Codex's
# environment on the account and key routes so a stray one in the person's
# shell cannot change which login runs:
#  https://learn.chatgpt.com/docs/config-file/environment-variables :
#   CODEX_API_KEY, CODEX_ACCESS_TOKEN, OPENAI_FEDERATION_RULE_ID,
#   OPENAI_IDENTITY_TOKEN_FILE
#  (OPENAI_WORKLOAD_IDENTITY_CONTEXT on the same page is audit attribution only,
#  not sign-in, so it is left alone)
#  https://learn.chatgpt.com/docs/auth (the piped-login example): OPENAI_API_KEY
# There is no key_env: the key is kept by Codex, never handed over.
prov_codex_ambient_key_env() {
    printf '%s\n' OPENAI_API_KEY CODEX_API_KEY CODEX_ACCESS_TOKEN \
        OPENAI_FEDERATION_RULE_ID OPENAI_IDENTITY_TOKEN_FILE
}

# Both sign-in kinds can end with Codex signed out (an account sign-in signs
# Codex out of the current login first), so Add an AI checks the real state
# after a failed attempt (lib/setup-ai.sh).
prov_codex_sign_in_replaces() { return 0; }

# Reads one hidden line and gives it to `codex login --with-api-key` on
# standard input (a builtin printf into a pipe: never in argv). Runs under
# _codex_quiet. A paste of several lines, or of something that is not a key
# shape, is refused before Codex is called.
_codex_store_key() {
    local value='' extra='' more=0 rc
    printf '  Paste or type your key on one line. It will not be shown.\n  > ' >&2
    IFS= read -rs value || [ -n "$value" ] || { printf '\n' >&2; return 1; }
    printf '\n' >&2
    if IFS= read -rs -t 0.2 extra || [ -n "$extra" ]; then
        more=1
        while IFS= read -rs -t 0.1 extra || [ -n "$extra" ]; do :; done
    fi
    extra=''
    if [ "$more" = 1 ]; then
        value=''
        printf '  That was more than one line, so nothing was saved. A key is a single line. Please try again.\n' >&2
        return 1
    fi
    if ! [[ "$value" =~ ^[^[:space:]]{20,}$ ]]; then
        value=''
        printf '  That does not look like a key, so nothing was saved. Please check it and try again.\n' >&2
        return 1
    fi
    printf '%s\n' "$value" | _codex_run codex login --with-api-key
    rc=$?
    value=''
    return "$rc"
}

# Saving a key replaces the sign-in Codex already has (it keeps just one).
_codex_key_replace_ok() {
    _codex_run codex login status >/dev/null 2>&1 || return 0
    printf 'Codex is already signed in on this computer. Saving a key here replaces that sign-in.\n'
    declare -F ui_confirm >/dev/null 2>&1 || return 1
    ui_confirm 'Replace it with a key?' n || { printf 'Okay, nothing was changed.\n'; return 1; }
}

# Codex's own browser sign-in signs the current login out first (the
# 0.174.0 source, cli/src/login.rs), so stopping half-way leaves Codex signed out.
_codex_account_replace_ok() {
    _codex_run codex login status >/dev/null 2>&1 || return 0
    printf 'Signing in with your account first signs Codex out of its current sign-in, such as a key. If you stop half-way, Codex will be signed out and you will need to sign in again.\n'
    declare -F ui_confirm >/dev/null 2>&1 || return 1
    ui_confirm 'Go ahead?' n || { printf 'Okay, nothing was changed.\n'; return 1; }
}

# prov_codex_sign_in [METHOD]: account | key | existing. No method = the plain
# sign-in as before routes existed. A failed sign-in keeps its own status.
prov_codex_sign_in() {
    case "${1:-}" in
        '') codex login ;;
        account)
            _codex_limit_say
            _codex_account_replace_ok || return 1
            _codex_run codex login ;;
        key)
            _codex_limit_say
            _codex_key_replace_ok || return 1
            printf 'Create a key on the OpenAI website (it is billed by use), then paste it here. Codex keeps it in its own store.\n'
            _codex_quiet _codex_store_key ;;
        existing) printf 'Codex will use what is already set up on this computer.\n' ;;
        *) return 1 ;;
    esac
}
# Updates work on the copy that runs (never a second one) and never ask
# questions (they run unattended): the launcher's own npm copy is updated
# through npm; any other copy with its own update command.
prov_codex_update() { soa_npm_ai_update codex @openai/codex@latest Codex update; }

prov_codex_models() {
    printf '%s\n' \
        '|Usual|your Codex default' \
        'gpt-6.2-sol|GPT-6.2 Sol|fast, everyday coding' \
        'gpt-6.2-astra|GPT-6.2 Astra|most capable, slower' \
        'gpt-6-luna|GPT-6 Luna|quick and cheap'
}
# Second opinions use the usual Codex model.
prov_codex_opinion_model() { printf '\n'; }

# prov_codex_careful_args ask|go new|resume|carry_on|second_opinion -> SOA_ARGS
# Chats in ask mode use the read-only safe area: every change needs a yes,
# and approvals_reviewer="user" makes sure a person (not an automatic
# reviewer set up in the user's own config) gives that yes.
# A second opinion (`codex exec`, which never stops to ask) always uses the
# read-only safe area, in either mode; outside a git folder it would refuse
# to start, hence --skip-git-repo-check (safe: nothing can be written). The
# safe area does not cover web search or the user's Codex add-ons (MCP
# servers), so approval_policy is "never" and web search is disabled here;
# `prov_codex_command` also switches off each configured add-on.
prov_codex_careful_args() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) SOA_ARGS=(--sandbox read-only --ask-for-approval on-request -c 'approvals_reviewer="user"') ;;
        go:new|go:resume|go:carry_on) SOA_ARGS=(--dangerously-bypass-approvals-and-sandbox) ;;
        ask:second_opinion|go:second_opinion)
            SOA_ARGS=(--sandbox read-only --skip-git-repo-check -c 'approval_policy="never"' -c 'web_search="disabled"') ;;
        *) SOA_ARGS=(); return 1 ;;
    esac
}

prov_codex_careful_note() {
    case "$1:$2" in
        ask:second_opinion|go:second_opinion) printf '%s\n' 'As the second opinion Codex can read files and run commands that only read; it cannot change files, use the internet or use your Codex add-ons.' ;;
        ask:*) printf '%s\n' 'Codex can read files and run commands that only read without asking, but asks you before it changes a file or uses the internet, except for anything you have already told Codex to allow.' ;;
        go:*) printf '%s\n' 'Codex acts without asking and outside its safe area: it can change any file your account can reach, run any command and use the internet.' ;;
        *) return 1 ;;
    esac
}

# The user's Codex add-ons (MCP servers) are not covered by the read-only
# safe area. `codex mcp list --json` (checked in `codex mcp list --help`)
# names them; each one is switched off for a second opinion with
# -c mcp_servers.<id>.enabled=false. (`-c mcp_servers={}` does not work and
# `--disable mcp` is refused.) Run in the working folder, because Codex can
# also read add-ons from a folder's own settings.
# In a non-default sign-in set the add-ons are the set's own, so it is read with
# the set's folder (this runs in its own subshell, so the export goes no further).
_codex_mcp_json() {
    local h
    cd "$1" 2>/dev/null || return 1
    h="$(signin_value codex CODEX_HOME 2>/dev/null)" && [ -n "$h" ] && export CODEX_HOME="$h"
    codex mcp list --json 2>/dev/null
}

# _codex_mcp_off_args CWD -> SOA_MCP_ARGS. Status 1 (with a plain message)
# when the list cannot be read or holds a name that is not safe to pass on.
_codex_mcp_off_args() {
    local json ids id tmp
    SOA_MCP_ARGS=()
    # Run in this shell (not inside $(...)), so a signal is acted on at once.
    tmp="$(mktemp "${SOA_PROBE_DIR:-${TMPDIR:-/tmp}}/opinion-probe.XXXXXX")" || tmp=''
    if [ -n "$tmp" ] && command -v jq >/dev/null 2>&1 && run_limited "${SOA_PROBE_LIMIT:-20}" _codex_mcp_json "$1" >"$tmp"; then
        json="$(cat "$tmp")"
        rm -f "$tmp"
        ids="$(printf '%s' "$json" | jq -r 'if type == "array" and all(.[]; (.name | type) == "string" and (.name | length > 0 and (contains("\n") | not)))
            then .[].name else error("not a list") end' 2>/dev/null)" || json=''
    else
        [ -z "$tmp" ] || rm -f "$tmp"
        json=''
    fi
    if [ -z "$json" ]; then
        _bad 'I could not check which Codex add-ons you have, so Codex cannot give a second opinion safely right now.'
        return 1
    fi
    [ -n "$ids" ] || return 0
    while IFS= read -r id; do
        if ! [[ "$id" =~ ^[A-Za-z0-9_-]+$ ]]; then
            _bad "One of your Codex add-ons has a name I cannot switch off safely, so Codex cannot give a second opinion."
            return 1
        fi
        SOA_MCP_ARGS+=(-c "mcp_servers.$id.enabled=false")
    done <<<"$ids"
}

# prov_codex_command ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]
# Extra folders are checked but not passed: in ask mode Codex may read any
# folder and must ask before writing anywhere; in go mode nothing is fenced.
prov_codex_command() {
    local action="$1" careful="$2" model="$3" cwd="$4" chat_id="$5" prompt="$6" use
    shift 6
    provider_check_command codex "$action" "$careful" "$model" "$cwd" "$chat_id" "$prompt" "$@" || return 1
    SOA_MCP_ARGS=()
    [ "$action" = second_opinion ] && { _codex_mcp_off_args "$cwd" || return 1; }
    SOA_CMD=(codex)
    case "$action" in
        carry_on) SOA_CMD+=(resume --last) ;;
        resume) SOA_CMD+=(resume) ;;
        second_opinion) SOA_CMD+=(exec) ;;
    esac
    [ -n "$model" ] && SOA_CMD+=(--model "$model")
    use="$action"
    [ "$use" = carry_on ] && use=resume
    prov_codex_careful_args "$careful" "$use" || return 1
    SOA_CMD+=("${SOA_ARGS[@]}" "${SOA_MCP_ARGS[@]}" --cd "$cwd" "${SOA_EXTRA_OPTS[@]}" --)
    [ "$action" = resume ] && SOA_CMD+=("$chat_id")
    # "-" is kept: `codex exec -` reads the instructions from standard input.
    [ -n "$prompt" ] && SOA_CMD+=("$prompt")
    SOA_CMD_CWD="$cwd"
}

# Codex chooses its own id; the launcher finds it afterwards (chat_since).
prov_codex_new_chat_id() { printf '\n'; }

_codex_sessions_dir() {
    local h
    h="$(signin_value codex CODEX_HOME 2>/dev/null)" && [ -n "$h" ] || h="${CODEX_HOME:-$HOME/.codex}"
    printf '%s/sessions\n' "$h"
}

# Id of a session file started in WANT, or in WANT2 (the same folder with its
# links resolved; the tool may record either), empty if another folder or no id.
_codex_chat_id_in() {
    head -n 1 "$1" 2>/dev/null | jq -Rr --arg want "$2" --arg want2 "${3:-$2}" 'fromjson? | select(.type == "session_meta")
        | select(.payload.cwd == $want or .payload.cwd == $want2) | .payload.id // empty' 2>/dev/null
}

_codex_chat_title() {
    local head60
    head60="$(head -n 60 "$1" 2>/dev/null | tr -d '\0')"   # NULs stripped: bash warns about them in $( )
    # jq stops at the first match: fed from a variable, never a pipe it can close early.
    jq -Rrn 'first(inputs | fromjson? | .payload? // empty
        | select(type == "object" and .role == "user") | .content[]? | .text? // empty
        | select(type == "string" and length > 0 and (startswith("<") | not))) // ""' <<<"$head60" 2>/dev/null
}

# prov_codex_list_chats DIR -> "id<TAB>epoch<TAB>title", newest first.
# Only chats started in DIR are listed. Looks back 90 days.
prov_codex_list_chats() {
    local want="$1" want2 base file id
    need_jq || return 1
    want2="$(resolve_path "$want" 2>/dev/null)" || want2="$want"
    base="$(_codex_sessions_dir)"
    [ -d "$base" ] || return 0
    while IFS= read -r -d '' file; do
        id="$(_codex_chat_id_in "$file" "$want" "$want2")"
        chat_id_ok "$id" || continue
        printf '%s\t%s\t%s\n' "$id" "$(file_mtime "$file")" "$(short_title "$(_codex_chat_title "$file")")"
    done < <(find "$base" -type f -name 'rollout-*.jsonl' -mtime -90 -print0 2>/dev/null) | sort -t $'\t' -k2,2nr
}

prov_codex_chat_since() { prov_codex_list_chats "$1" | only_chat_since "$2"; }

# Sign-in sets (docs/SIGNIN-SETS.md): Codex keeps its sign-in file, settings and chats in this folder.
# signin_vars is the only variable the launcher will let signin_env set;
# signin_clear are the variables removed in a set so no other account comes in.
prov_codex_signin_vars() { printf '%s\n' CODEX_HOME; }
prov_codex_signin_env() { abs_path_ok "${1:-}" && printf 'CODEX_HOME=%s\n' "$1"; }
# What also picks an account, a project or an endpoint is removed in a set too.
# Written once, when the set's Codex folder is made: Codex's documented setting
# that keeps the sign-in in a file inside the folder (never the system keyring,
# which other sets would share). A file the person already has is never touched.
prov_codex_signin_prepare() {
    local dir="${1:-}" tmp
    abs_path_ok "$dir" && [ -d "$dir" ] && [ ! -L "$dir" ] || return 1
    [ ! -e "$dir/config.toml" ] && [ ! -L "$dir/config.toml" ] || return 0
    tmp="$(umask 077; mktemp "$dir/.config.toml.XXXXXX")" || return 1
    if printf 'cli_auth_credentials_store = "file"\n' >"$tmp" && mv -n -- "$tmp" "$dir/config.toml"; then rm -f "$tmp"; return 0; fi
    rm -f "$tmp"
    return 1
}
# The credential-store line counts only at the top of the file, before any
# [table] header (under [profiles.x] or another table it is something else).
_codex_store_value() {
    [ -f "$1" ] && [ ! -L "$1" ] || return 1
    awk '
        /^[[:space:]]*\[/ { exit }
        /^[[:space:]]*cli_auth_credentials_store[[:space:]]*=/ {
            v = $0; sub(/^[^=]*=[[:space:]]*/, "", v); sub(/[[:space:]]*(#.*)?$/, "", v); gsub(/"/, "", v); gsub(/\047/, "", v); print v; exit }
    ' "$1" 2>/dev/null
}
prov_codex_signin_status() {
    local v
    v="$(_codex_store_value "${1:-}/config.toml")"
    case "$v" in
        file) printf 'separate Its sign-in is kept in a file inside this set (the setting is in that folder, as Codex documents it).\n' ;;
        keyring) printf "notsep This set's Codex settings say keyring, so its sign-in is shared with the other sets.\n" ;;
        *) printf "unproven This set's Codex settings do not force file storage, so Codex may keep the sign-in in the system keyring, shared with the other sets.\n" ;;
    esac
}
prov_codex_signin_clear() { prov_codex_ambient_key_env; printf '%s\n' OPENAI_ORG_ID OPENAI_PROJECT OPENAI_BASE_URL; }
