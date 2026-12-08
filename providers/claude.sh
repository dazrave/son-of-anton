#!/usr/bin/env bash
# Claude Code (Anthropic). Checked against `claude --help` 2.1.339, parser
# probes (see docs/CONTRACTS.md 3.3) and https://code.claude.com/docs
# (setup, permission-modes, model-config, authentication, settings).
#
# Sign-in routes (amendment A14). Evidence, 8 Dec 2026:
#  - Captures of `claude --help` and every `claude auth` help screen of 2.1.339
#    are in tests/fixtures/vendor-help/claude-2.1.339-help.txt; a test checks
#    each flag used here against them. `claude auth login` has --claudeai
#    ("Use Claude subscription (default)") and --console ("Anthropic Console
#    (API usage billing)"); it has NO way to be given a key, and `claude
#    setup-token` only prints a token and stores nothing.
#  - https://code.claude.com/docs/en/authentication (read 8 Dec 2026):
#    account types are Claude Pro, Max or Ultra, Claude for Teams or
#    Enterprise, a Claude Console account, or a cloud provider. A free claude.ai
#    account is not listed, so no route here promises that it works.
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
#  - https://code.claude.com/docs/en/settings: user settings live in
#    ~/.claude/settings.json (CLAUDE_CONFIG_DIR moves them), project settings in
#    <project>/.claude/settings.json and .claude/settings.local.json; they are
#    strict JSON, and an `env` block is an ordinary key that sets variables.
#  - NOT verified, so not relied on: where managed (organisation) settings
#    live on this computer, what Claude does after a person declined the
#    "use this key?" question earlier, and a key saved by Claude's own /login.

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

# Tracing is switched off while a key or a settings file is looked at (see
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
        *) claude auth status >/dev/null 2>&1 ;;
    esac
}

# ---- the chosen route must be the one that runs
# Settings that would beat the chosen route (see the precedence list above).
# account: an apiKeyHelper, or an env block setting any key, token, cloud
# switch, long-lived token or profile. key: an env block setting a token above
# the key, a cloud switch or another key (an apiKeyHelper ranks below the key).
_claude_settings_files() {
    printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
    [ -z "${1:-}" ] || printf '%s\n%s\n' "$1/.claude/settings.json" "$1/.claude/settings.local.json"
}

_claude_file_competes() { # ROUTE FILE
    jq -e --arg route "$1" '
        (.env // {}) as $e
        | if ($e | type) != "object" then true
          else ($e | keys) as $k
            | ($k | any(. == "ANTHROPIC_API_KEY" or . == "ANTHROPIC_AUTH_TOKEN" or startswith("CLAUDE_CODE_USE_")))
              or ($route == "account" and (
                   has("apiKeyHelper")
                   or ($k | any(. == "CLAUDE_CODE_OAUTH_TOKEN" or . == "ANTHROPIC_PROFILE" or . == "ANTHROPIC_FEDERATION_RULE_ID"))))
          end' "$2" >/dev/null 2>&1
}

# _claude_competes ROUTE [CWD]: 0 = settings override the route, or they cannot
# be read (no jq, not one JSON object): refused, never guessed. Only the
# account and key routes are checked.
_claude_competes() {
    local f
    case "$1" in account|key) ;; *) return 1 ;; esac
    while IFS= read -r f; do
        [ -e "$f" ] && [ -s "$f" ] || continue
        command -v jq >/dev/null 2>&1 || return 0
        jq -e -s 'length == 1 and (.[0] | type == "object")' "$f" >/dev/null 2>&1 || return 0
        _claude_file_competes "$1" "$f" && return 0
    done < <(_claude_settings_files "${2:-}")
    return 1
}

_claude_competes_say() {
    printf 'Claude is set up, in its own settings, to sign in a different way than the one you chose.\n' >&2
    printf 'Open its settings file (%s) or the one in your project, remove the line that sets a key, token or key helper, then choose how you sign in again in Add an AI. Or choose "Use what is already set up on this computer".\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json" >&2
}

# Routes (see the evidence above):
#  - account: `claude auth login --claudeai`, the person's Claude plan.
#  - key: a Claude Console key, billed by use.
#  - existing: whatever is already set up (a Console login, a cloud provider,
#    a key in the environment, an earlier sign-in).
prov_claude_sign_in_methods() {
    printf '%s\n' \
        'account|Sign in with my Claude account|uses your Claude plan (Pro, Max, Team or Enterprise); Anthropic does not list a free account' \
        'key|Use a key|pay as you go, billed by Anthropic; you create the key in the Claude Console' \
        'existing|Use what is already set up on this computer|for a sign-in, key or company setup you have already added'
}

prov_claude_key_env() { printf 'ANTHROPIC_API_KEY\n'; }
# Every variable that can make Claude use a different login than the route
# chosen (removed from its environment on the account and key routes).
prov_claude_ambient_key_env() {
    printf '%s\n' ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN \
        CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY \
        ANTHROPIC_PROFILE ANTHROPIC_FEDERATION_RULE_ID
}

# prov_claude_sign_in [METHOD]: account | key | existing. No method = the plain
# sign-in as before routes existed. A failed sign-in keeps its own status.
prov_claude_sign_in() {
    case "${1:-}" in
        '') claude auth login ;;
        account)
            if _claude_quiet _claude_competes account; then _claude_competes_say; return 1; fi
            if declare -F keys_run_with >/dev/null 2>&1; then keys_run_with claude claude auth login --claudeai
            else claude auth login --claudeai; fi ;;
        key)
            declare -F keys_set >/dev/null 2>&1 || return 1
            if _claude_quiet _claude_competes key; then _claude_competes_say; return 1; fi
            printf 'Create a key in the Claude Console (it is billed by use), then paste it here.\n'
            keys_set ANTHROPIC_API_KEY '^[^[:space:]]{20,}$' || return $?
            printf 'The first time you start a chat, Claude asks whether to use this key. Say yes.\n' ;;
        existing) printf 'Claude will use what is already set up on this computer.\n' ;;
        *) return 1 ;;
    esac
}
prov_claude_update() { claude update; }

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
    if _claude_quiet _claude_competes "$(_claude_route)" "$cwd"; then
        _bad 'Claude is set to sign in a different way than the one you chose. Open Add an AI and choose how you sign in again, or remove the key or key helper from its settings.'
        _claude_competes_say
        return 1
    fi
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
    printf '%s/projects/%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" "${1//[^A-Za-z0-9]/-}"
}

_claude_chat_title() {
    jq -Rrn 'first(inputs | fromjson? | select(.type == "user") | .message.content
        | if type == "string" then . else ([.[]? | select(.type == "text") | .text] | join(" ")) end
        | select(length > 0)) // ""' "$1" 2>/dev/null
}

# prov_claude_list_chats DIR -> "id<TAB>epoch<TAB>title" lines, newest first.
prov_claude_list_chats() {
    local dir file id
    need_jq || return 1
    dir="$(_claude_chat_dir "$1")"
    [ -d "$dir" ] || return 0
    for file in "$dir"/*.jsonl; do
        [ -f "$file" ] || continue
        id="$(basename "$file" .jsonl)"
        chat_id_ok "$id" || continue
        printf '%s\t%s\t%s\n' "$id" "$(file_mtime "$file")" "$(short_title "$(_claude_chat_title "$file")")"
    done | sort -t $'\t' -k2,2nr
}

# The one chat in DIR changed at or after EPOCH (empty if none or several).
prov_claude_chat_since() { prov_claude_list_chats "$1" | only_chat_since "$2"; }

# Phone remote: Claude Code can be followed from the Claude app.
prov_claude_remote_args() { SOA_ARGS=("--remote-control=$1"); }
