#!/usr/bin/env bash
# Codex CLI (OpenAI). Checked against `codex --help`, `codex resume --help`,
# `codex exec --help`, `codex login --help` (0.174.0), parser probes (see
# docs/CONTRACTS.md 3.3), the openai/codex README and the Codex docs page
# "Agent approvals & security" (read-only + on-request asks before edits).

prov_codex_label() { printf 'Codex\n'; }
prov_codex_about() { printf 'Codex by OpenAI\n'; }
prov_codex_caps() { printf 'new carry_on older_chats one_shot careful\n'; }
prov_codex_process_names() { printf 'codex\n'; }

prov_codex_installed() { command -v codex >/dev/null 2>&1; }

# Official npm package (https://github.com/openai/codex README). Needs Node.
prov_codex_install() { npm install -g @openai/codex@latest; }

# `codex login status` exits 0 only when signed in (checked both ways).
prov_codex_signed_in() { codex login status >/dev/null 2>&1; }
prov_codex_sign_in() { codex login; }
prov_codex_update() { codex update; }

prov_codex_models() {
    printf '%s\n' \
        '|Usual|your Codex default' \
        'gpt-6.2-sol|GPT-6.2 Sol|fast, everyday coding' \
        'gpt-6.2-astra|GPT-6.2 Astra|most capable, slower' \
        'gpt-6-luna|GPT-6 Luna|quick and cheap'
}
prov_codex_builder_model() { printf 'gpt-6-luna\n'; }

# prov_codex_careful_args ask|go new|resume|carry_on|one_shot -> SOA_ARGS
# Chats in ask mode use the read-only safe area: every change needs a yes.
# `codex exec` cannot ask anyone, so a builder gets the project as its
# writable safe area instead (it refuses --ask-for-approval).
prov_codex_careful_args() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) SOA_ARGS=(--sandbox read-only --ask-for-approval on-request) ;;
        ask:one_shot) SOA_ARGS=(--sandbox workspace-write) ;;
        go:new|go:resume|go:carry_on|go:one_shot) SOA_ARGS=(--dangerously-bypass-approvals-and-sandbox) ;;
        *) SOA_ARGS=(); return 1 ;;
    esac
}

prov_codex_careful_note() {
    case "$1:$2" in
        ask:one_shot) printf '%s\n' 'The builder can change files and run commands in the project folder (and temporary folders) without asking; it cannot change anything else or use the internet.' ;;
        ask:*) printf '%s\n' 'Codex can read files and run commands that only read without asking, but asks before it changes a file or uses the internet.' ;;
        go:one_shot) printf '%s\n' 'Nothing confines the builder: it can change any file your account can reach, run any command and use the internet, without asking.' ;;
        go:*) printf '%s\n' 'Codex acts without asking and outside its safe area: it can change any file your account can reach, run any command and use the internet.' ;;
        *) return 1 ;;
    esac
}

# prov_codex_command ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]
# Extra folders are checked but not passed: in ask mode Codex may read any
# folder and must ask before writing anywhere; in go mode nothing is fenced.
prov_codex_command() {
    local action="$1" careful="$2" model="$3" cwd="$4" chat_id="$5" prompt="$6" use
    shift 6
    provider_check_command codex "$action" "$careful" "$model" "$cwd" "$chat_id" "$prompt" "$@" || return 1
    SOA_CMD=(codex)
    case "$action" in
        carry_on) SOA_CMD+=(resume --last) ;;
        resume) SOA_CMD+=(resume) ;;
        one_shot) SOA_CMD+=(exec) ;;
    esac
    [ -n "$model" ] && SOA_CMD+=(--model "$model")
    use="$action"
    [ "$use" = carry_on ] && use=resume
    prov_codex_careful_args "$careful" "$use" || return 1
    SOA_CMD+=("${SOA_ARGS[@]}" --cd "$cwd" "${SOA_EXTRA_OPTS[@]}" --)
    [ "$action" = resume ] && SOA_CMD+=("$chat_id")
    # "-" is kept: `codex exec -` reads the instructions from standard input.
    [ -n "$prompt" ] && SOA_CMD+=("$prompt")
    SOA_CMD_CWD="$cwd"
}

# Codex chooses its own id; the launcher finds it afterwards (chat_since).
prov_codex_new_chat_id() { printf '\n'; }

_codex_sessions_dir() { printf '%s/sessions\n' "${CODEX_HOME:-$HOME/.codex}"; }

# Id of a session file started in WANT (empty if another folder or no id).
_codex_chat_id_in() {
    head -n 1 "$1" 2>/dev/null | jq -Rr --arg want "$2" 'fromjson? | select(.type == "session_meta")
        | select(.payload.cwd == $want) | .payload.id // empty' 2>/dev/null
}

_codex_chat_title() {
    head -n 60 "$1" 2>/dev/null | jq -Rrn 'first(inputs | fromjson? | .payload? // empty
        | select(type == "object" and .role == "user") | .content[]? | .text? // empty
        | select(type == "string" and length > 0 and (startswith("<") | not))) // ""' 2>/dev/null
}

# prov_codex_list_chats DIR -> "id<TAB>epoch<TAB>title", newest first.
# Only chats started in DIR are listed. Looks back 90 days.
prov_codex_list_chats() {
    local want="$1" base file id
    need_jq || return 1
    base="$(_codex_sessions_dir)"
    [ -d "$base" ] || return 0
    while IFS= read -r -d '' file; do
        id="$(_codex_chat_id_in "$file" "$want")"
        chat_id_ok "$id" || continue
        printf '%s\t%s\t%s\n' "$id" "$(file_mtime "$file")" "$(short_title "$(_codex_chat_title "$file")")"
    done < <(find "$base" -type f -name 'rollout-*.jsonl' -mtime -90 -print0 2>/dev/null) | sort -t $'\t' -k2,2nr
}

prov_codex_chat_since() { prov_codex_list_chats "$1" | only_chat_since "$2"; }
