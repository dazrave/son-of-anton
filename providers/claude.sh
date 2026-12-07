#!/usr/bin/env bash
# Claude Code (Anthropic). Flags checked against `claude --help` 2.1.x and
# https://code.claude.com/docs (setup, permission modes, model aliases).

prov_claude_label() { printf 'Claude\n'; }
prov_claude_about() { printf 'Claude Code by Anthropic\n'; }
prov_claude_caps() { printf 'new carry_on older_chats one_shot careful remote\n'; }
prov_claude_process_names() { printf 'claude\n'; }

prov_claude_installed() { command -v claude >/dev/null 2>&1; }

# Official native installer: curl -fsSL https://claude.ai/install.sh | bash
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

# `claude auth status` exits 0 only when signed in.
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
prov_claude_builder_model() { printf 'sonnet\n'; }

# prov_claude_careful_args ask|go new|resume|one_shot -> SOA_ARGS
prov_claude_careful_args() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) SOA_ARGS=(--permission-mode default) ;;
        ask:one_shot) SOA_ARGS=(--permission-mode acceptEdits) ;;
        go:new|go:resume|go:carry_on|go:one_shot) SOA_ARGS=(--dangerously-skip-permissions) ;;
        *) SOA_ARGS=(); return 1 ;;
    esac
}

# prov_claude_command ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]
# Sets SOA_CMD and SOA_CMD_CWD. Claude has no folder flag: the caller runs
# the command from SOA_CMD_CWD. The prompt goes before --add-dir because
# --add-dir takes several values.
prov_claude_command() {
    local action="$1" careful="$2" model="$3" cwd="$4" chat_id="$5" prompt="$6" dir use
    shift 6
    provider_check_command "$action" "$careful" "$chat_id" "$prompt" || return 1
    SOA_CMD=(claude)
    case "$action" in
        carry_on) SOA_CMD+=(--continue) ;;
        resume) SOA_CMD+=(--resume "$chat_id") ;;
        one_shot) SOA_CMD+=(-p) ;;
    esac
    [ -n "$model" ] && SOA_CMD+=(--model "$model")
    [ "$action" = new ] && [ -n "$chat_id" ] && SOA_CMD+=(--session-id "$chat_id")
    use="$action"
    [ "$use" = carry_on ] && use=resume
    prov_claude_careful_args "$careful" "$use" || return 1
    SOA_CMD+=("${SOA_ARGS[@]}")
    # "-" means the instructions come on standard input (claude -p reads it).
    [ -n "$prompt" ] && [ "$prompt" != - ] && SOA_CMD+=("$prompt")
    for dir in "$@"; do [ -n "$dir" ] && SOA_CMD+=(--add-dir "$dir"); done
    SOA_CMD_CWD="$cwd"
}

# Claude accepts --session-id, so the launcher picks the id up front.
prov_claude_new_chat_id() { new_uuid; }

# Folder where Claude keeps chats for DIR: every non-alphanumeric becomes "-".
_claude_chat_dir() {
    local base="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
    printf '%s/projects/%s\n' "$base" "${1//[^A-Za-z0-9]/-}"
}

_claude_chat_title() {
    local line text=''
    line="$(grep -m1 '"type":"user"' "$1" 2>/dev/null)"
    text="$(json_str "$line" content)"
    [ -n "$text" ] || text="$(json_str "$line" text)"
    short_title "$text"
}

# prov_claude_list_chats DIR -> "id<TAB>epoch<TAB>title" lines, newest first.
prov_claude_list_chats() {
    local dir file
    dir="$(_claude_chat_dir "$1")"
    [ -d "$dir" ] || return 0
    for file in "$dir"/*.jsonl; do
        [ -f "$file" ] || continue
        printf '%s\t%s\t%s\n' "$(basename "$file" .jsonl)" "$(file_mtime "$file")" "$(_claude_chat_title "$file")"
    done | sort -t $'\t' -k2,2nr
}

# Newest chat in DIR changed at or after EPOCH (empty if none).
prov_claude_chat_since() {
    prov_claude_list_chats "$1" | awk -F '\t' -v t="$2" '$2 >= t { print $1; exit }'
}

# Phone remote: Claude Code can be driven from the Claude app.
prov_claude_remote_args() { SOA_ARGS=(--remote-control "$1"); }
