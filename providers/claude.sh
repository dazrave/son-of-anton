#!/usr/bin/env bash
# Claude Code (Anthropic). Checked against `claude --help` 2.1.339, parser
# probes (see docs/CONTRACTS.md 3.3) and https://code.claude.com/docs
# (setup, permission-modes, model-config).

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

# `claude auth status` exits 0 only when signed in (checked both ways).
prov_claude_signed_in() { claude auth status >/dev/null 2>&1; }
prov_claude_sign_in() { claude auth login; }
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
