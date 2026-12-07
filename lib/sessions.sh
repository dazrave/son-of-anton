#!/usr/bin/env bash
# Starting chats: the launcher's own history, opening briefs, building the
# command from the chosen AI, and running it inside the brain folder.
#
# History file (state dir, history.tsv), one chat per line, tab separated:
#   started(epoch) ai project role chat_id model
# project is a slug or empty; role is solo, lead or builder; chat_id and
# model may be empty (unknown id / the AI's usual model).

SOA_ROLES=(solo lead builder)

history_file() { printf '%s/history.tsv\n' "$(state_dir)"; }

_role_ok() {
    local r
    for r in "${SOA_ROLES[@]}"; do [ "$r" = "$1" ] && return 0; done
    return 1
}

# history_add STARTED AI PROJECT ROLE CHAT_ID MODEL
history_add() {
    local started="$1" ai="$2" project="$3" role="$4" chat_id="$5" model="$6" f
    for f in "$@"; do tsv_field_ok "$f" || { printf 'History field holds a tab or line break\n' >&2; return 1; }; done
    if ! [[ "$started" =~ ^[0-9]+$ ]] || ! slug_ok "$ai" || ! _role_ok "$role"; then
        printf 'Bad history entry\n' >&2
        return 1
    fi
    [ -z "$project" ] || slug_ok "$project" || { printf 'Bad project name\n' >&2; return 1; }
    mkdir -p "$(state_dir)" || return 1
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$started" "$ai" "$project" "$role" "$chat_id" "$model" >>"$(history_file)"
}

# history_last [AI] [PROJECT] -> newest matching line (PROJECT "-" = no project).
history_last() {
    local ai="${1:-}" project="${2:-}" file
    file="$(history_file)"
    [ -f "$file" ] || return 0
    awk -F '\t' -v ai="$ai" -v pr="$project" '
        (ai == "" || $2 == ai) && (pr == "" || (pr == "-" && $3 == "") || $3 == pr) { print }
    ' "$file" | sort -t $'\t' -k1,1n | tail -n 1
}

# history_set_chat_id STARTED AI CHAT_ID: fill in an id found after the chat.
history_set_chat_id() {
    local started="$1" ai="$2" id="$3" file tmp
    tsv_field_ok "$id" || return 1
    file="$(history_file)"
    [ -f "$file" ] || return 1
    tmp="$(mktemp "$file.XXXXXX")" || return 1
    awk -F '\t' -v OFS='\t' -v s="$started" -v ai="$ai" -v id="$id" '
        $1 == s && $2 == ai && $5 == "" { $5 = id } { print }
    ' "$file" >"$tmp" && mv -f "$tmp" "$file"
}

# brief_render FILE KEY=VALUE... : replace {{KEY}} with VALUE, literally.
brief_render() {
    local file="$1" text pair key value
    shift
    text="$(cat "$file")" || return 1
    for pair in "$@"; do
        key="${pair%%=*}"
        value="${pair#*=}"
        text="${text//"{{$key}}"/"$value"}"
    done
    printf '%s\n' "$text"
}

# session_build ACTION AI MODEL CHAT_ID PROMPT [EXTRA_DIR...]
# Fills SOA_CMD and SOA_CMD_CWD for a chat in the brain folder.
session_build() {
    local action="$1" ai="$2" model="$3" chat_id="$4" prompt="$5" careful
    shift 5
    careful="$(config_get CAREFUL)"
    provider_call "$ai" command "$action" "$careful" "$model" "$(brain_dir)" "$chat_id" "$prompt" "$@" || return 1
    remote_args_for "$ai" || return 0
    SOA_CMD+=("${SOA_ARGS[@]}")
}

# Run SOA_CMD from SOA_CMD_CWD in the foreground and wait for it.
# The chat records itself (pid file) so the launcher never pulls under it.
session_run() {
    local rc ai
    ai="${SOA_CMD[0]}"
    mkdir -p "$SOA_CMD_CWD" || { ui_warn "Could not open the folder $SOA_CMD_CWD"; return 1; }
    trap ':' INT
    (
        chat_register "$BASHPID" "$SOA_CMD_CWD" "$ai"
        cd "$SOA_CMD_CWD" || exit 1
        exec "${SOA_CMD[@]}"
    )
    rc=$?
    trap - INT
    chat_reap
    return "$rc"
}

# Remove records of chats that have finished.
chat_reap() {
    local file pid
    for file in "$(state_dir)"/running/*; do
        [ -f "$file" ] || continue
        pid="${file##*/}"
        kill -0 "$pid" 2>/dev/null || rm -f "$file"
    done
}

# A file whose time is EPOCH, for find -newer. Prints its path.
_stamp_at() {
    local f
    f="$(mktemp)" || return 1
    touch -d "@$1" "$f" 2>/dev/null || touch -t "$(date -r "$1" +%Y%m%d%H%M.%S)" "$f"
    printf '%s\n' "$f"
}

# Count files in DIR changed since EPOCH, ignoring git's own folder.
changed_files_since() {
    local dir="$1" stamp n
    [ -d "$dir" ] || { printf '0\n'; return 0; }
    stamp="$(_stamp_at "$2")" || { printf '0\n'; return 0; }
    n="$(find "$dir" -name .git -prune -o -type f -newer "$stamp" -print 2>/dev/null | wc -l)"
    rm -f "$stamp"
    printf '%s\n' "$((n))"
}

# session_after AI STARTED CHAT_ID: save a late-found id, then a summary line.
session_after() {
    local ai="$1" started="$2" chat_id="$3" n label
    if [ -z "$chat_id" ] && provider_has "$ai" chat_since; then
        chat_id="$(provider_call "$ai" chat_since "$(brain_dir)" "$started")"
        [ -n "$chat_id" ] && history_set_chat_id "$started" "$ai" "$chat_id"
    fi
    label="$(provider_call "$ai" label)"
    n="$(changed_files_since "$(brain_dir)" "$started")"
    case "$n" in
        0) ui_say "Back from $label." ;;
        1) ui_tick "Nice work. 1 note changed in your brain." ;;
        *) ui_tick "Nice work. $n notes changed in your brain." ;;
    esac
}

# ---- One-shot builders (pair protocol, amendment A5) ----------------------

# ai_one_shot_build AI MODEL PROJECT_DIR INSTRUCTIONS
# Fills SOA_CMD / SOA_CMD_CWD for a builder run that works in PROJECT_DIR
# only (no extra folders). INSTRUCTIONS is the plan text itself, or "-" to
# read it from standard input (see cmd_to_text and ai_run_one_shot).
ai_one_shot_build() {
    local ai="$1" model="$2" project="$3" prompt="$4"
    provider_can "$ai" one_shot || { ui_warn "$(provider_call "$ai" label) cannot run a builder step."; return 1; }
    provider_call "$ai" command one_shot "$(config_get CAREFUL)" "$model" "$project" '' "$prompt"
}

# cmd_to_text [STDIN_FILE]: SOA_CMD as bash text for an AI lead to run:
#   cd <folder> && <command> [< STDIN_FILE]
# Every word is quoted with printf %q, so nothing in it is expanded.
cmd_to_text() {
    local out
    printf -v out 'cd %q &&' "$SOA_CMD_CWD"
    printf -v out '%s%s' "$out" "$(printf ' %q' "${SOA_CMD[@]}")"
    [ -n "${1:-}" ] && printf -v out '%s < %q' "$out" "$1"
    printf '%s\n' "$out"
}

# ai_run_one_shot [STDIN_FILE]: run SOA_CMD from SOA_CMD_CWD, return its status.
ai_run_one_shot() {
    if [ -n "${1:-}" ]; then
        ( cd "$SOA_CMD_CWD" && exec "${SOA_CMD[@]}" ) <"$1"
    else
        ( cd "$SOA_CMD_CWD" && exec "${SOA_CMD[@]}" )
    fi
}
