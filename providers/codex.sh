#!/usr/bin/env bash
# Codex CLI (OpenAI). Flags checked against `codex --help`, `codex resume
# --help`, `codex exec --help` and `codex login --help` (0.174), and the
# official README (npm package @openai/codex).

prov_codex_label() { printf 'Codex\n'; }
prov_codex_about() { printf 'Codex by OpenAI\n'; }
prov_codex_caps() { printf 'new carry_on older_chats one_shot careful\n'; }
prov_codex_process_names() { printf 'codex\n'; }

prov_codex_installed() { command -v codex >/dev/null 2>&1; }

# Official npm package. Needs Node (the installer sets that up).
prov_codex_install() { npm install -g @openai/codex@latest; }

# `codex login status` exits 0 only when signed in.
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

# prov_codex_careful_args ask|go new|resume|one_shot -> SOA_ARGS
# `codex exec` never stops to ask, so its "ask" is the sandbox alone.
prov_codex_careful_args() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) SOA_ARGS=(--sandbox workspace-write --ask-for-approval on-request) ;;
        ask:one_shot) SOA_ARGS=(--sandbox workspace-write) ;;
        go:new|go:resume|go:carry_on|go:one_shot) SOA_ARGS=(--dangerously-bypass-approvals-and-sandbox) ;;
        *) SOA_ARGS=(); return 1 ;;
    esac
}

# prov_codex_command ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]
prov_codex_command() {
    local action="$1" careful="$2" model="$3" cwd="$4" chat_id="$5" prompt="$6" dir use
    shift 6
    provider_check_command "$action" "$careful" "$chat_id" "$prompt" || return 1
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
    SOA_CMD+=("${SOA_ARGS[@]}" --cd "$cwd")
    for dir in "$@"; do [ -n "$dir" ] && SOA_CMD+=(--add-dir "$dir"); done
    [ "$action" = resume ] && SOA_CMD+=("$chat_id")
    # "-" is kept: `codex exec -` reads the instructions from standard input.
    [ -n "$prompt" ] && SOA_CMD+=("$prompt")
    SOA_CMD_CWD="$cwd"
}

# Codex chooses its own id; the launcher finds it afterwards (chat_since).
prov_codex_new_chat_id() { printf '\n'; }

_codex_sessions_dir() { printf '%s/sessions\n' "${CODEX_HOME:-$HOME/.codex}"; }

_codex_chat_title() {
    local line text=''
    while IFS= read -r line; do
        [[ "$line" == *'"role":"user"'* ]] || continue
        text="$(json_str "$line" text)"
        [ -n "$text" ] && [ "${text:0:1}" != '<' ] && break
        text=''
    done < <(head -n 40 "$1" 2>/dev/null)
    short_title "$text"
}

# prov_codex_list_chats DIR -> "id<TAB>epoch<TAB>title", newest first.
# Only chats started in DIR are listed. Looks back 90 days.
prov_codex_list_chats() {
    local want="$1" base file meta id cwd
    base="$(_codex_sessions_dir)"
    [ -d "$base" ] || return 0
    while IFS= read -r file; do
        meta="$(head -n1 "$file" 2>/dev/null)"
        [[ "$meta" == *'"session_meta"'* ]] || continue
        cwd="$(json_str "$meta" cwd)"
        [ "$cwd" = "$want" ] || continue
        id="$(json_str "$meta" id)"
        [ -n "$id" ] || continue
        printf '%s\t%s\t%s\n' "$id" "$(file_mtime "$file")" "$(_codex_chat_title "$file")"
    done < <(find "$base" -type f -name 'rollout-*.jsonl' -mtime -90 2>/dev/null) | sort -t $'\t' -k2,2nr
}

prov_codex_chat_since() {
    prov_codex_list_chats "$1" | awk -F '\t' -v t="$2" '$2 >= t { print $1; exit }'
}
