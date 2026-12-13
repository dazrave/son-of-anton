#!/usr/bin/env bash
# Claude Code (Anthropic). Checked against `claude --help` 2.1.339, parser
# probes (see docs/CONTRACTS.md 3.3) and https://code.claude.com/docs
# (setup, permission-modes, model-config, authentication, settings).
#
# Sign-in routes. Evidence, 8 Dec 2026:
#  - Captures of `claude --help` and every `claude auth` help screen of 2.1.339
#    are in tests/fixtures/vendor-help/claude-2.1.339-help.txt; a test checks
#    each flag used here against them. `claude auth login` has --claudeai
#    ("Use Claude subscription (default)") and --console ("Anthropic Console
#    (API usage billing)"); it has NO way to be given a key, and `claude
#    setup-token` only prints a token and stores nothing.
#  - https://code.claude.com/docs/en/authentication (read 8 Dec 2026):
#    account types are the paid subscriptions (Pro, Max or Ultra, Teams or
#    Enterprise), a Claude Console account, or a cloud provider. A free claude.ai
#    account is not listed, so no route here promises that it works. The screen
#    names no plans, because such a list goes stale.
#    The key variable is ANTHROPIC_API_KEY ("Use this for direct Anthropic API
#    access with a key from the Claude Console"). Precedence, first wins: cloud
#    provider switches (CLAUDE_CODE_USE_BEDROCK / _VERTEX / _FOUNDRY),
#    ANTHROPIC_AUTH_TOKEN, ANTHROPIC_API_KEY ("In interactive mode, you are
#    prompted once to approve or decline the key, and your choice is
#    remembered"; with -p "the key is always used when present"), apiKeyHelper,
#    CLAUDE_CODE_OAUTH_TOKEN, a profile (ANTHROPIC_PROFILE, federation
#    variables), then the subscription login from `claude auth login`.
#    Tool-own safe key storage: none (no standard-input option; apiKeyHelper
#    means editing the settings file), so the launcher keeps the key
#    (lib/keys.sh) and hands it over as ANTHROPIC_API_KEY only.
#  - Claude's own settings files (user, project, local, managed) can also set
#    keys, helpers and cloud switches. The launcher deliberately does NOT read
#    or judge them: it says so once when account or key is
#    chosen, and "existing" is the way to use whatever they set.
#  - NOT verified, so not relied on: what Claude does after a person declined
#    the "use this key?" question earlier, a key saved by Claude's own /login,
#    and an active profile or gateway session that outranks the choice.

prov_claude_label() { printf 'Claude\n'; }
prov_claude_about() { printf 'Claude Code by Anthropic\n'; }
prov_claude_caps() { printf 'new carry_on older_chats second_opinion careful remote\n'; }
prov_claude_process_names() { printf 'claude\n'; }

prov_claude_installed() { command -v claude >/dev/null 2>&1; }

# Official native installer (https://code.claude.com/docs/en/setup):
#   curl -fsSL https://claude.ai/install.sh | bash
# Downloaded to a file first so nothing is piped straight into a shell.
prov_claude_install() {
    local tmp rc
    tmp="$(mktemp)" || return 1
    if ! curl -fsSL --max-time 120 -o "$tmp" https://claude.ai/install.sh; then
        rm -f "$tmp"
        return 1
    fi
    bash "$tmp"
    rc=$?
    rm -f "$tmp"
    return "$rc"
}

_claude_route() { declare -F routes_get >/dev/null 2>&1 && routes_get claude; }
_claude_key_ok() { [ "${#1}" -ge 20 ] && [[ "$1" != *[[:space:]]* ]]; }
_claude_saved_key_ok() { declare -F keys_check >/dev/null 2>&1 && keys_check ANTHROPIC_API_KEY '^[^[:space:]]{20,}$'; }

# Tracing is switched off while a key is looked at (see
# keys_quiet in lib/keys.sh; copied so this file does not depend on it).
_claude_quiet() {
    local _x=0 _rc
    case "$-" in *x*) _x=1 ;; esac
    set +x
    "$@"
    _rc=$?
    [ "$_x" = 1 ] && set -x
    return "$_rc"
}

# Runs a Claude command with the environment of the chosen route (the same as a
# chat gets): on account and key the sign-in variables are removed, so a stray
# one cannot satisfy or redirect a sign-in or a status check. No route chosen or
# "existing": the command is run directly, exactly as before routes existed (so
# a wrapper function named like the tool still works; `exec` would bypass it).
_claude_run() {
    case "$(_claude_route)" in
        account|key) declare -F keys_run_with >/dev/null 2>&1 && { keys_run_with claude "$@"; return; } ;;
    esac
    "$@"
}

# `claude auth status` exits 0 only when signed in (checked both ways). The
# chosen route decides what counts; none chosen = exactly the old behaviour.
# A key is never claimed to work: only a chat can tell.
prov_claude_signed_in() { _claude_quiet _claude_signed_in; }
_claude_signed_in() {
    case "$(_claude_route)" in
        key)
            _claude_key_ok "${ANTHROPIC_API_KEY:-}" && return 0
            _claude_saved_key_ok ;;
        existing) return 0 ;;
        *) _claude_run claude auth status >/dev/null 2>&1 ;;
    esac
}

# The plain credential check, whatever route is recorded (used to look at the
# real state after a failed attempt from the "existing" route, which always
# counts as signed in).
prov_claude_signed_in_plain() { claude auth status >/dev/null 2>&1; }

# The launcher does not read, parse or judge Claude's own settings files (user,
# project or local): what is in them is Claude's business. The limit is said
# once, in plain words, when the account or key route is chosen.
_claude_limit_say() {
    printf "If you have changed Claude's own settings to sign in a different way, those settings still apply. Choose 'Use what is already set up on this computer' if that is what you want.\n"
}

# Routes (see the evidence above):
#  - account: `claude auth login` (the vendor default, as before routes), the
#    person's Claude subscription.
#  - key: a Claude Console key, billed by use.
#  - existing: whatever is already set up (a Console login, a cloud provider,
#    a key in the environment, an earlier sign-in).
prov_claude_sign_in_methods() {
    printf '%s\n' \
        'account|Sign in with my Claude account|uses your Claude subscription; Anthropic lists paid plans for this' \
        'key|Use a key|pay as you go, billed by Anthropic; you create the key in the Claude Console' \
        'existing|Use what is already set up on this computer|for a sign-in, key or company setup you have already added'
}

prov_claude_key_env() { printf 'ANTHROPIC_API_KEY\n'; }
# Every variable that can make Claude use a different login than the route
# chosen (removed from its environment on the account and key routes).
# Exactly the variables Anthropic documents as supplying credentials or choosing
# the provider / sign-in path, listed by name, never by pattern (other
# CLAUDE_CODE_USE_* names, for example CLAUDE_CODE_USE_POWERSHELL_TOOL which only
# controls a tool, are not sign-in and are left alone). Sources:
#  A = https://code.claude.com/docs/en/authentication (precedence list,
#      federation and long-lived-token sections)
#  E = https://code.claude.com/docs/en/env-vars (read 8 Dec 2026)
#   ANTHROPIC_API_KEY, ANTHROPIC_AUTH_TOKEN ......... A, E (credentials)
#   CLAUDE_CODE_OAUTH_TOKEN ......................... A, E (credential)
#   CLAUDE_CODE_OAUTH_REFRESH_TOKEN, _SCOPES ........ E (login exchanges the
#       token instead of opening a browser)
#   CLAUDE_CODE_USE_BEDROCK / _VERTEX / _FOUNDRY .... A, E (provider)
#   CLAUDE_CODE_USE_ANTHROPIC_AWS, _ANTHROPIC_GOOGLE_CLOUD, _MANTLE ... E (provider)
#   ANTHROPIC_PROFILE, ANTHROPIC_FEDERATION_RULE_ID,
#   ANTHROPIC_ORGANIZATION_ID ....................... A, E (federation / profile)
#   ANTHROPIC_IDENTITY_TOKEN_FILE ................... A (federation token file)
#   ANTHROPIC_AWS_API_KEY, AWS_BEARER_TOKEN_BEDROCK,
#   ANTHROPIC_FOUNDRY_API_KEY, ANTHROPIC_FOUNDRY_AUTH_TOKEN ... E (credentials)
# Not listed on purpose: endpoint and region settings, workspace and project
# ids, client-certificate (mTLS) files and general AWS keys, which are not the
# choice of who is signed in.
prov_claude_ambient_key_env() {
    printf '%s\n' ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN \
        CLAUDE_CODE_OAUTH_REFRESH_TOKEN CLAUDE_CODE_OAUTH_SCOPES \
        CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY \
        CLAUDE_CODE_USE_ANTHROPIC_AWS CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD CLAUDE_CODE_USE_MANTLE \
        ANTHROPIC_PROFILE ANTHROPIC_FEDERATION_RULE_ID ANTHROPIC_ORGANIZATION_ID \
        ANTHROPIC_IDENTITY_TOKEN_FILE \
        ANTHROPIC_AWS_API_KEY AWS_BEARER_TOKEN_BEDROCK ANTHROPIC_FOUNDRY_API_KEY ANTHROPIC_FOUNDRY_AUTH_TOKEN
}

# A sign-in attempt may end with Claude signed out (not verified either way), so
# Add an AI checks the real state after a failed one (lib/setup-ai.sh).
prov_claude_sign_in_replaces() { return 0; }

# prov_claude_sign_in [METHOD]: account | key | existing. No method = the plain
# sign-in as before routes existed. A failed sign-in keeps its own status.
prov_claude_sign_in() {
    case "${1:-}" in
        '') claude auth login ;;
        account)
            _claude_limit_say
            _claude_run claude auth login ;;
        key)
            declare -F keys_set >/dev/null 2>&1 || return 1
            _claude_limit_say
            printf 'Create a key in the Claude Console (it is billed by use), then paste it here.\n'
            keys_set ANTHROPIC_API_KEY '^[^[:space:]]{20,}$' || return $?
            printf 'The first time you start a chat, Claude asks whether to use this key. Say yes.\n' ;;
        existing) printf 'Claude will use what is already set up on this computer.\n' ;;
        *) return 1 ;;
    esac
}
prov_claude_update() { soa_mise_ai_update claude @anthropic-ai/claude-code claude update; }

# id|Label|note. An empty id means "no --model flag" (the account default).
prov_claude_models() {
    printf '%s\n' \
        '|Usual|your account default' \
        'opus|Opus|deep thinking, bigger jobs' \
        'sonnet|Sonnet|fast and strong for everyday work' \
        'haiku|Haiku|quickest and cheapest' \
        'fable|Fable|hardest, longest tasks'
}
# Second opinions use the account's usual model.
prov_claude_opinion_model() { printf '\n'; }

# prov_claude_careful_args ask|go new|resume|carry_on|second_opinion -> SOA_ARGS
# "default" is the docs' Manual mode: asks before edits and commands.
# A second opinion is read-only in either mode: plan mode, restricted mode
# (no command-running tools, no settings-file hooks), only the Read, Grep
# and Glob tools, and no MCP servers. All four are in `claude --help`.
prov_claude_careful_args() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) SOA_ARGS=(--permission-mode default) ;;
        go:new|go:resume|go:carry_on) SOA_ARGS=(--dangerously-skip-permissions) ;;
        ask:second_opinion|go:second_opinion)
            SOA_ARGS=(--permission-mode plan --restricted --tools 'Read,Grep,Glob' --strict-mcp-config) ;;
        *) SOA_ARGS=(); return 1 ;;
    esac
}

# One plain sentence: what Claude may do without asking.
prov_claude_careful_note() {
    case "$1:$2" in
        ask:second_opinion|go:second_opinion) printf '%s\n' 'As the second opinion Claude can only read files; it cannot change files or run commands.' ;;
        ask:*) printf '%s\n' 'Claude can read your files without asking, but asks before it changes a file or runs a command, except for things you have already told it to always allow.' ;;
        go:*) printf '%s\n' 'Claude acts without asking: it can change any file your account can reach and run any command.' ;;
        *) return 1 ;;
    esac
}

# prov_claude_command ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]
# Options first, then "--", then the prompt, so no value can act as a flag.
# Claude has no folder flag: callers run it from SOA_CMD_CWD.
prov_claude_command() {
    local action="$1" careful="$2" model="$3" cwd="$4" chat_id="$5" prompt="$6" dir use
    shift 6
    provider_check_command claude "$action" "$careful" "$model" "$cwd" "$chat_id" "$prompt" "$@" || return 1
    SOA_CMD=(claude)
    case "$action" in
        carry_on) SOA_CMD+=(--continue) ;;
        resume) SOA_CMD+=(--resume "$chat_id") ;;
        second_opinion) SOA_CMD+=(-p) ;;
    esac
    [ -n "$model" ] && SOA_CMD+=(--model "$model")
    [ "$action" = new ] && [ -n "$chat_id" ] && SOA_CMD+=(--session-id "$chat_id")
    use="$action"
    [ "$use" = carry_on ] && use=resume
    prov_claude_careful_args "$careful" "$use" || return 1
    SOA_CMD+=("${SOA_ARGS[@]}")
    for dir in "$@"; do [ -n "$dir" ] && SOA_CMD+=(--add-dir "$dir"); done
    SOA_CMD+=("${SOA_EXTRA_OPTS[@]}")
    # "-" means the instructions arrive on standard input (claude -p reads it).
    [ -n "$prompt" ] && [ "$prompt" != - ] && SOA_CMD+=(-- "$prompt")
    SOA_CMD_CWD="$cwd"
}

# Claude accepts --session-id, so the launcher picks the id up front.
prov_claude_new_chat_id() { new_uuid; }

# Folder where Claude keeps chats for DIR: every non-alphanumeric becomes "-".
_claude_chat_dir() {
    local h
    h="$(signin_value claude CLAUDE_CONFIG_DIR 2>/dev/null)" && [ -n "$h" ] || h="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
    printf '%s/projects/%s\n' "$h" "${1//[^A-Za-z0-9]/-}"
}

_claude_chat_title() {
    jq -Rrn 'first(inputs | fromjson? | select(.type == "user") | .message.content
        | if type == "string" then . else ([.[]? | select(.type == "text") | .text] | join(" ")) end
        | select(length > 0)) // ""' "$1" 2>/dev/null
}

# prov_claude_list_chats DIR -> "id<TAB>epoch<TAB>title" lines, newest first.
prov_claude_list_chats() {
    local want="$1" real dir file id
    local -a dirs=()
    need_jq || return 1
    # The tool names the folder for where it really ran (links resolved), but
    # a brain reached through a link may be recorded either way: look in both.
    real="$(resolve_path "$want" 2>/dev/null)" || real="$want"
    for dir in "$(_claude_chat_dir "$want")" "$(_claude_chat_dir "$real")"; do
        [ -d "$dir" ] || continue
        case " ${dirs[*]} " in *" $dir "*) continue ;; esac
        dirs+=("$dir")
    done
    for dir in "${dirs[@]}"; do
        for file in "$dir"/*.jsonl; do
            [ -f "$file" ] || continue
            id="$(basename "$file" .jsonl)"
            chat_id_ok "$id" || continue
            printf '%s\t%s\t%s\n' "$id" "$(file_mtime "$file")" "$(short_title "$(_claude_chat_title "$file")")"
        done
    done | sort -t $'\t' -k2,2nr
}

# The one chat in DIR changed at or after EPOCH (empty if none or several).
prov_claude_chat_since() { prov_claude_list_chats "$1" | only_chat_since "$2"; }

# Phone remote: Claude Code can be followed from the Claude app.
prov_claude_remote_args() { SOA_ARGS=("--remote-control=$1"); }

# Sign-in sets (docs/SIGNIN-SETS.md): Claude Code keeps its sign-in, settings and chats in this folder (docs/SIGNIN-SETS.md).
# signin_vars is the only variable the launcher will let signin_env set;
# signin_clear are the variables removed in a set so no other account comes in.
prov_claude_signin_vars() { printf '%s\n' CLAUDE_CONFIG_DIR; }
prov_claude_signin_env() { abs_path_ok "${1:-}" && printf 'CLAUDE_CONFIG_DIR=%s\n' "$1"; }
# What also picks an account, a project or an endpoint is removed in a set too.
# What the launcher can honestly say about this AI in a set (see signin_ai_status):
# first word separate | unproven | notsep, then one plain line.
prov_claude_signin_status() { printf 'unproven Anthropic documents a separate sign-in for each Claude folder, but this was not tried on this computer. A Console sign-in without a saved key is shared by the tool, so use a saved key for that.\n'; }
prov_claude_signin_clear() { prov_claude_ambient_key_env; printf '%s\n' ANTHROPIC_CUSTOM_HEADERS ANTHROPIC_BASE_URL ANTHROPIC_VERTEX_PROJECT_ID; }
