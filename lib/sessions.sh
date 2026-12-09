#!/usr/bin/env bash
# Starting chats: the launcher's own history, opening briefs, building the
# command for the chosen AI, and running it inside the brain folder.
#
# History file (state dir, history.tsv), one chat per line, tab separated:
#   entry_id started(epoch) brain ai project role chat_id model signin_set
# entry_id is unique per line; brain is the brain's full path with links
# resolved; project is a slug or empty; role is solo, pair (the main AI in
# a pair-up) or second (a second opinion);
# chat_id and model may be empty (not known yet / the AI's usual model).
# signin_set is the sign-in set the chat was started in (empty = this computer's
# own sign-ins). The column is written ONLY when a set is in use: a line for
# the default sign-ins has exactly 8 columns, as it always had. Lines without it
# count as the default. Chats are only offered again in the set they came from.

SOA_ROLES=(solo pair second)
SOA_BRAIN_LOCK_WAIT="${SOA_BRAIN_LOCK_WAIT:-30}"

history_file() { printf '%s/history.tsv\n' "$(state_dir)"; }

# The current brain as stored in history (links resolved).
# Fails (no output) when this window has no brain folder: never "here".
brain_canonical() {
    local d
    d="$(brain_root)" || return 1
    resolve_path "$d"
}

_role_ok() {
    local r
    for r in "${SOA_ROLES[@]}"; do [ "$r" = "$1" ] && return 0; done
    return 1
}

_history_append() { printf '%s\n' "$1" >>"$(history_file)"; }

# history_add STARTED AI PROJECT ROLE CHAT_ID MODEL -> prints the entry id.
# The current brain is recorded with it.
history_add() {
    local started="$1" ai="$2" project="$3" role="$4" chat_id="$5" model="$6" f brain id set
    brain="$(brain_canonical)" || return 1
    set="$(signin_set_current)"
    for f in "$@" "$brain" "$set"; do tsv_field_ok "$f" || { printf 'History field holds a tab or line break\n' >&2; return 1; }; done
    if ! [[ "$started" =~ ^[0-9]+$ ]] || ! slug_ok "$ai" || ! _role_ok "$role"; then
        printf 'Bad history entry\n' >&2
        return 1
    fi
    [ -z "$project" ] || slug_ok "$project" || { printf 'Bad project name\n' >&2; return 1; }
    mkdir -p "$(state_dir)" || return 1
    id="$(new_uuid)"
    soa_with_lock history 10 _history_append \
        "$(printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' "$id" "$started" "$brain" "$ai" "$project" "$role" "$chat_id" "$model")${set:+$'\t'$set}" || return 1
    printf '%s\n' "$id"
}

# history_last [AI] [PROJECT] -> newest matching line for the CURRENT brain.
# PROJECT "-" means "no project".
history_last() {
    local ai="${1:-}" project="${2:-}" file brain
    file="$(history_file)"
    [ -f "$file" ] || return 0
    brain="$(brain_canonical)" || return 0
    # Values go in through the environment: awk -v would turn a backslash in
    # a folder name into an escape. A second opinion is never "the last chat".
    SOA_H_BRAIN="$brain" SOA_H_AI="$ai" SOA_H_PR="$project" SOA_H_SET="$(signin_set_current)" awk -F '\t' '
        BEGIN { b = ENVIRON["SOA_H_BRAIN"]; ai = ENVIRON["SOA_H_AI"]; pr = ENVIRON["SOA_H_PR"]; st = ENVIRON["SOA_H_SET"] }
        $6 != "second" && $3 == b && $9 == st && (ai == "" || $4 == ai) && (pr == "" || (pr == "-" && $5 == "") || $5 == pr) { print }
    ' "$file" | sort -t $'\t' -k2,2n -s | tail -n 1
}

# history_second_since AI STARTED -> second-opinion lines for the current
# brain and AI, with no project, started at or after STARTED.
history_second_since() {
    local file brain
    file="$(history_file)"
    [ -f "$file" ] || return 0
    brain="$(brain_canonical)" || return 0
    SOA_H_BRAIN="$brain" SOA_H_AI="$1" SOA_H_SINCE="$2" SOA_H_SET="$(signin_set_current)" awk -F '\t' '
        BEGIN { b = ENVIRON["SOA_H_BRAIN"]; ai = ENVIRON["SOA_H_AI"]; t = ENVIRON["SOA_H_SINCE"] + 0; st = ENVIRON["SOA_H_SET"] }
        $6 == "second" && $3 == b && $9 == st && $4 == ai && $5 == "" && $2 + 0 >= t { print }
    ' "$file"
}

# history_in_other_set CHAT_ID: status 0 when that chat is recorded under a
# sign-in set other than the current one (it must not be opened here).
history_in_other_set() {
    local file
    file="$(history_file)"
    [ -f "$file" ] && [ -n "$1" ] || return 1
    [ -n "$(SOA_H_ID="$1" SOA_H_SET="$(signin_set_current)" awk -F '\t' '
        $7 == ENVIRON["SOA_H_ID"] && $9 != ENVIRON["SOA_H_SET"] { print "x"; exit }' "$file")" ]
}

_history_set_locked() {
    local entry="$1" chat_id="$2" file tmp
    file="$(history_file)"
    [ -f "$file" ] || return 1
    tmp="$(mktemp "$file.XXXXXX")" || return 1
    SOA_H_ENTRY="$entry" SOA_H_ID="$chat_id" awk -F '\t' -v OFS='\t' '
        BEGIN { e = ENVIRON["SOA_H_ENTRY"]; id = ENVIRON["SOA_H_ID"] }
        $1 == e && $7 == "" { $7 = id } { print }
    ' "$file" >"$tmp" && mv -f "$tmp" "$file"
}

# history_set_chat_id ENTRY_ID CHAT_ID: fill in an id learned after the chat.
history_set_chat_id() {
    tsv_field_ok "$2" && [ -n "$1" ] || return 1
    soa_with_lock history 10 _history_set_locked "$1" "$2"
}

_history_drop_locked() {
    local entry="$1" file tmp
    file="$(history_file)"
    [ -f "$file" ] || return 0
    tmp="$(mktemp "$file.XXXXXX")" || return 1
    SOA_H_ENTRY="$entry" awk -F '\t' '$1 != ENVIRON["SOA_H_ENTRY"] { print }' "$file" >"$tmp" && mv -f "$tmp" "$file"
}

# history_drop ENTRY_ID: take back an entry for a run that never started.
history_drop() {
    [ -n "$1" ] || return 1
    soa_with_lock history 10 _history_drop_locked "$1"
}

# brief_render FILE KEY=VALUE... : replace {{KEY}} with VALUE, literally, in
# one pass: text inserted for one key is never scanned for more keys.
brief_render() {
    local file="$1" text pair key rest out='' name
    local -A values=()
    shift
    text="$(cat "$file")" || return 1
    for pair in "$@"; do
        key="${pair%%=*}"
        [[ "$key" =~ ^[A-Za-z0-9_]+$ ]] || continue
        [ -n "${values[$key]+x}" ] || values[$key]="${pair#*=}"
    done
    rest="$text"
    while [[ "$rest" == *'{{'* ]]; do
        out+="${rest%%'{{'*}"
        rest="${rest#*'{{'}"
        name="${rest%%'}}'*}"
        if [[ "$rest" == *'}}'* ]] && [[ "$name" =~ ^[A-Za-z0-9_]+$ ]] && [ -n "${values[$name]+x}" ]; then
            out+="${values[$name]}"
            rest="${rest#*'}}'}"
        elif [[ "$rest" == *'}}'* ]]; then
            # A bad span (empty, odd, or holding another opener) is passed
            # through as written, and its contents are not looked at again.
            out+="{{$name}}"
            rest="${rest#*'}}'}"
        else
            out+='{{'
        fi
    done
    printf '%s\n' "$out$rest"
}

# session_build ACTION AI MODEL CHAT_ID PROMPT [EXTRA_DIR...]
# Fills SOA_CMD and SOA_CMD_CWD for a chat in the brain folder. When the AI
# refuses to start (for example its own settings disagree with the chosen
# sign-in route) its plain message is shown as it is, once, and nothing else
# is added; with no message of its own a short generic line is shown. Callers
# just return when this fails.
session_build() {
    local action="$1" ai="$2" model="$3" chat_id="$4" prompt="$5" careful rc errfile cwd
    shift 5
    careful="$(config_get CAREFUL)"
    cwd="$(brain_root)" || { brain_gone_say; return 1; }
    SOA_EXTRA_OPTS=()
    remote_args_for "$ai" && SOA_EXTRA_OPTS=("${SOA_ARGS[@]}")
    errfile="$(mktemp "${TMPDIR:-/tmp}/soa-build.XXXXXX")" || errfile=/dev/null
    provider_call "$ai" command "$action" "$careful" "$model" "$cwd" "$chat_id" "$prompt" "$@" 2>"$errfile"
    rc=$?
    SOA_EXTRA_OPTS=()
    _session_build_say "$rc" "$errfile"
    [ "$errfile" = /dev/null ] || rm -f "$errfile"
    return "$rc"
}

# _session_build_say STATUS FILE: show what the AI said about starting. On
# failure the first line is a warning and any more lines follow as notes.
_session_build_say() {
    local rc="$1" file="$2" line first=1 any=0
    while IFS= read -r line || [ -n "$line" ]; do
        [ -n "$line" ] || continue
        any=1
        if [ "$rc" -ne 0 ] && [ "$first" = 1 ]; then ui_warn "$line"
        elif [ "$rc" -ne 0 ]; then ui_note "$line"
        else printf '%s\n' "$line" >&2; fi
        first=0
    done <"$file"
    [ "$rc" -eq 0 ] || [ "$any" = 1 ] || ui_warn 'Could not start that chat.'
}

# Inside the chat's own process: record it while holding the brain lock (so
# a brain update never pulls between its check and this record), then start.
_session_child() {
    local ai="$1" stdin_file="$2" stdout_file="$3"
    # A non-default sign-in set is applied here, in this chat's own process
    # only. If the AI cannot be named, nothing starts (never the default).
    signin_set_require || exit 2
    if [ -n "$(signin_set_current)" ]; then
        [ -n "$SOA_CMD_AI" ] && signin_apply "$SOA_CMD_AI" || exit 1
        signin_start_gate "$SOA_CMD_AI" "$SOA_CMD_CWD" || exit 2
    fi
    if ! soa_with_lock brain "$SOA_BRAIN_LOCK_WAIT" chat_register "$BASHPID" "$SOA_CMD_CWD" "$ai"; then
        ui_warn 'Your brain is being updated just now. Please try again in a moment.'
        exit 75
    fi
    # The chat's id (its recorded process number) and the newest save it starts with.
    declare -F brain_seen_start >/dev/null && brain_seen_start "$BASHPID"
    cd "$SOA_CMD_CWD" || exit 1
    # This chat's own test folder (set up here, in the chat's own process).
    declare -F scratch_enter >/dev/null && scratch_enter "$ai" "$SOA_CMD_CWD"
    [ -z "$stdin_file" ] || exec <"$stdin_file"
    [ -z "$stdout_file" ] || exec >"$stdout_file"
    # The AI is started as a child of this process, which keeps the launcher's
    # own locks (the chat's test folder) and releases them when the AI ends. The
    # AI itself inherits no launcher descriptor: a helper it leaves running, even
    # in a new session, can then never keep a lock open.
    local rc
    trap ':' INT
    (
        trap - INT
        _close_inherited_fds
        # A saved key (if any) is added by the keys lane; core never touches it.
        if declare -F keys_run_with >/dev/null; then
            keys_run_with "${SOA_CMD_AI:-$ai}" "${SOA_CMD[@]}"
            exit $?
        fi
        exec "${SOA_CMD[@]}"
    )
    rc=$?
    exit "$rc"
}

# Close every inherited descriptor above 2 (the launcher's lock files and the
# like) in THIS process, so what it starts next does not hold them. Bash's own
# script descriptor (255) is left alone. No eval: bash closes the number held
# in a variable written as {name}>&- .
_close_inherited_fds() {
    local f n
    for f in /dev/fd/* /proc/self/fd/*; do
        n="${f##*/}"
        [[ "$n" =~ ^[0-9]+$ ]] || continue
        [ "$n" -gt 2 ] && [ "$n" -ne 255 ] || continue
        { command exec {n}>&-; } 2>/dev/null || true
    done
    return 0
}

# session_run [STDIN_FILE] [STDOUT_FILE]: run SOA_CMD from SOA_CMD_CWD in the
# foreground and return its status (75 = not started, the brain was busy).
session_run() {
    local rc
    mkdir -p "$SOA_CMD_CWD" || { SOA_CMD_AI=''; ui_warn "Could not open the folder $SOA_CMD_CWD"; return 1; }
    trap ':' INT
    ( _session_child "${SOA_CMD[0]}" "${1:-}" "${2:-}" )
    rc=$?
    trap - INT
    SOA_CMD_AI=''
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

# session_after AI ENTRY_ID STARTED CHAT_ID: save an id found afterwards
# (only when exactly one chat fits), then print a one-line summary.
session_after() {
    local ai="$1" entry="$2" started="$3" chat_id="$4" n label dir
    dir="$(brain_root)" || dir=''
    if [ -z "$chat_id" ] && [ -n "$entry" ] && [ -n "$dir" ]; then
        chat_id="$(provider_call "$ai" chat_since "$dir" "$started" 2>/dev/null)"
        [ -n "$chat_id" ] && history_set_chat_id "$entry" "$chat_id"
    fi
    label="$(provider_call "$ai" label)"
    n=0
    [ -z "$dir" ] || n="$(changed_files_since "$dir" "$started")"
    case "$n" in
        0) ui_say "Back from $label." ;;
        1) ui_tick "Nice work. 1 note changed in your brain." ;;
        *) ui_tick "Nice work. $n notes changed in your brain." ;;
    esac
    if declare -F scratch_chat_ended >/dev/null; then scratch_chat_ended; fi
}

# pair_notes MAIN SECOND: before a pair-up starts, say plainly what each AI
# may do without asking. For lane 2c's pair_menu.
pair_notes() {
    local careful
    careful="$(config_get CAREFUL)"
    ui_note "$(provider_call "$1" label): $(provider_call "$1" careful_note "$careful" new)" || return 1
    ui_note "$(provider_call "$2" careful_note "$careful" second_opinion)" || return 1
}
