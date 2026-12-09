#!/usr/bin/env bash
# `soa msg ...`: the commands an AI (or a person) runs to pass messages.
# Text comes in on standard input only, never in arguments. Every command
# works from the online copy, so none of them changes anything on this
# computer (see msg-store.sh).
#
#   soa msg send --to NAME [--re ID] [--as NAME]
#   soa msg wait [--for MINUTES] [--as NAME]
#   soa msg check [--as NAME]
#   soa msg take ID [--as NAME]
#   soa msg reply ID [--as NAME]
#   soa msg list
#   soa msg tidy
#
# "Who am I" is --as NAME, or SOA_DESK (set by the launcher for a helper).
# Exit status: 0 done, 1 could not do it (the reason is on standard error),
# 2 the command was used wrongly.
# shellcheck disable=SC2153  # MSG_* names are set by msg-format.sh and msg-store.sh

MSG_TIDY_DAYS=30
# A whole number with no leading zero (so it is never read as octal).
_MSG_NUM_RE='^(0|[1-9][0-9]{0,5})$'

_msg_usage() {
    cat >&2 <<'EOF'
Usage: soa msg send --to NAME [--re ID] [--as NAME]   (the text goes in on standard input)
       soa msg wait [--for MINUTES] [--as NAME]
       soa msg check [--as NAME]
       soa msg take ID [--as NAME]
       soa msg reply ID [--as NAME]                   (the text goes in on standard input)
       soa msg list
       soa msg tidy
EOF
}

# _msg_opts "allowed names" ARGS...: fills MSG_OPT (name -> value). Only the
# listed "--name value" pairs are accepted, nothing else.
_msg_opts() {
    local allowed=" $1 " opt
    shift
    declare -gA MSG_OPT=()
    MSG_OPT=()
    while [ "$#" -gt 0 ]; do
        case "$1" in --?*) opt="${1#--}" ;; *) _msg_usage; return 2 ;; esac
        [[ "$allowed" == *" $opt "* ]] && [ "$#" -ge 2 ] || { _msg_usage; return 2; }
        MSG_OPT["$opt"]="$2"
        shift 2
    done
}

# Who is this? Sets MSG_ME.
_msg_me() {
    local who="${MSG_OPT[as]:-${SOA_DESK:-}}"
    if [ -z "$who" ]; then
        msg_err 'Who are you? Add --as NAME, or run this from a helper.'
        return 2
    fi
    if ! msg_name_chosen "$who"; then
        msg_err 'A name can only use small letters, digits and dashes (and not "all" or "unknown").'
        return 2
    fi
    MSG_ME="$who"
}

# Text from standard input into MSG_IN (cleaned, not empty, not too long).
_msg_read_text() {
    local LC_ALL=C raw
    if [ -t 0 ]; then msg_err 'Put the text in on standard input. Nothing was read.'; return 2; fi
    raw="$(head -c $((MSG_MAX_TEXT + 1)); printf x)"
    raw="${raw%x}"
    if [ "${#raw}" -gt "$MSG_MAX_TEXT" ]; then msg_err 'That is too long to send. Please make it shorter.'; return 2; fi
    MSG_IN="$(msg_clean "$raw")"
    MSG_IN="${MSG_IN#"${MSG_IN%%[![:space:]]*}"}"
    MSG_IN="${MSG_IN%"${MSG_IN##*[![:space:]]}"}"
    if [ -z "$MSG_IN" ]; then msg_err 'There was nothing to send.'; return 2; fi
    if msg_text_private "$MSG_IN"; then
        msg_err 'That looks like it has a password or key in it, so nothing was sent. Please leave it out.'
        return 2
    fi
}

# ---- send ----------------------------------------------------------------------

_msg_plan_send() {
    local try
    for try in 1 2 3 4 5 6 7 8; do
        msg_make_id "$MSG_ME" "$MSG_TO"
        [ -n "${MSG_FILE["$MSG_NEW_ID.md"]+x}" ] || break
    done
    msg_id_strict_ok "$MSG_NEW_ID" || return 1
    msg_add "$MSG_REL/$MSG_NEW_ID.md" "$(msg_compose "$MSG_TO" "$MSG_ME" "$MSG_RE" "$MSG_IN")"
    MSG_SUBJECT="Message $MSG_NEW_ID"
}

_msg_cmd_send() {
    _msg_opts 'to re as' "$@" || return 2
    _msg_me || return 2
    MSG_TO="${MSG_OPT[to]:-}" MSG_RE="${MSG_OPT[re]:-}"
    if ! msg_name_ok "$MSG_TO"; then msg_err 'Who is it for? Add --to NAME (small letters, digits and dashes).'; return 2; fi
    if [ -n "$MSG_RE" ] && ! msg_id_ok "$MSG_RE"; then msg_err 'That message id does not look right.'; return 2; fi
    _msg_read_text || return 2
    msg_transact _msg_plan_send normal || return 1
    printf 'Sent: %s\n' "$MSG_NEW_ID"
}

# ---- reading what is new -------------------------------------------------------

# One message between clear begin and end lines. Every line of the text starts
# with "> ", so nothing in a message can look like the launcher's own lines.
_msg_show() {
    local id="$1" blob="$2" text line
    text="$(msg_text "$blob")" || text=''
    msg_parse "$text"
    printf -- '----- message begins: %s -----\n' "$id"
    printf 'from: %s\nto: %s\n' "$MSG_P_FROM" "$MSG_P_TO"
    [ -z "$MSG_P_SENT" ] || printf 'sent: %s\n' "$MSG_P_SENT"
    [ -z "$MSG_P_RE" ] || printf 're: %s\n' "$MSG_P_RE"
    printf 'text:\n'
    while IFS= read -r line; do printf '> %s\n' "$line"; done <<<"${MSG_P_BODY%$'\n'}"
    printf -- '----- message ends: %s -----\n' "$id"
}

# MSG_NEW = ids that are for MSG_ME and have no "seen" receipt from MSG_ME.
# Nothing here depends on the time written in a name or header.
_msg_find_new() {
    local id text
    MSG_NEW=()
    for id in "${MSG_IDS[@]}"; do
        msg_has_receipt "$id" seen "$MSG_ME" && continue
        text="$(msg_text "${MSG_FILE["$id.md"]}")" || continue
        msg_parse "$text"
        [ "$MSG_P_FROM" = "$MSG_ME" ] && continue
        [ "$MSG_P_TO" = "$MSG_ME" ] || [ "$MSG_P_TO" = all ] || continue
        MSG_NEW+=("$id")
    done
}

_msg_plan_seen() {
    local id n=0
    for id in "${MSG_NEW[@]}"; do
        [ -n "${MSG_FILE["$id.md"]+x}" ] || continue
        msg_has_receipt "$id" seen "$MSG_ME" && continue
        msg_add "$MSG_REL/$(msg_receipt_name "$id" seen "$MSG_ME")" "$(msg_receipt_text)"
        n=$((n + 1))
    done
    [ "$n" -gt 0 ] || return 3
    MSG_SUBJECT="Read $n message(s) as $MSG_ME"
}

# Print what is new, then save the "seen" receipts in one go. The messages are
# shown even if the receipts cannot be saved.
_msg_show_new() {
    local id rc
    for id in "${MSG_NEW[@]}"; do _msg_show "$id" "${MSG_FILE["$id.md"]}"; done
    msg_transact _msg_plan_seen normal; rc=$?
    if [ "$rc" -ne 0 ] && [ "$rc" -ne 3 ]; then
        msg_err 'The messages are shown above, but I could not save that you read them. You may see them again.'
    fi
}

# Read the newest online save and find what is new. 0 = something is new,
# 3 = nothing, 1 = could not read (reason printed).
_msg_poll() {
    local rc
    msg_sync; rc=$?
    [ "$rc" -eq 0 ] || { msg_sync_say "$rc"; return 1; }
    msg_load || { msg_err 'I could not read the messages just now. Please try again.'; return 1; }
    _msg_find_new
    [ "${#MSG_NEW[@]}" -gt 0 ] || return 3
}

_msg_cmd_check() {
    local rc
    _msg_opts 'as' "$@" || return 2
    _msg_me || return 2
    _msg_poll; rc=$?
    case "$rc" in
        0) _msg_show_new ;;
        3) printf 'Nothing new.\n' ;;
        *) return 1 ;;
    esac
}

# ---- wait ----------------------------------------------------------------------

_msg_now_ms() {
    if [ -n "${EPOCHREALTIME:-}" ]; then
        local t="${EPOCHREALTIME/[.,]/}"
        printf '%s\n' "$((10#${t} / 1000))"
    else
        printf '%s000\n' "$(date +%s)"
    fi
}

_msg_sleep_ms() { sleep "$(printf '%d.%03d' $(($1 / 1000)) $(($1 % 1000)))"; }

# Sets MSG_INTERVAL_MS and MSG_TOTAL_MS. What was typed is checked before
# anything is worked out: --for is whole minutes, 0 to 1440, no leading zero.
# The environment can shorten both so tests take moments, each in its own unit:
# SOA_MSG_WAIT_INTERVAL_MS 0 to 999999 milliseconds, SOA_MSG_WAIT_TOTAL_MS 0 to
# 999999999 milliseconds. Anything else is refused.
_msg_wait_times() {
    local minutes="${MSG_OPT[for]-9}"
    MSG_INTERVAL_MS="${SOA_MSG_WAIT_INTERVAL_MS:-60000}"
    MSG_TOTAL_MS="${SOA_MSG_WAIT_TOTAL_MS:-}"
    if ! [[ "$minutes" =~ ^(0|[1-9][0-9]{0,3})$ ]] || [ "$minutes" -gt 1440 ]; then
        msg_err 'How long to wait must be a whole number of minutes, from 0 to 1440.'
        return 2
    fi
    if ! [[ "$MSG_INTERVAL_MS" =~ $_MSG_NUM_RE ]]; then
        msg_err 'SOA_MSG_WAIT_INTERVAL_MS must be a whole number from 0 to 999999.'
        return 2
    fi
    if [ -n "$MSG_TOTAL_MS" ] && ! [[ "$MSG_TOTAL_MS" =~ ^(0|[1-9][0-9]{0,8})$ ]]; then
        msg_err 'SOA_MSG_WAIT_TOTAL_MS must be a whole number from 0 to 999999999.'
        return 2
    fi
    [ -n "$MSG_TOTAL_MS" ] || MSG_TOTAL_MS=$((minutes * 60000))
    [ "$MSG_INTERVAL_MS" -ge 1 ] || MSG_INTERVAL_MS=1
}

_msg_wait_stop() { msg_err 'Stopped waiting.'; exit 130; }

# Look at most once per interval; stop at once on Ctrl+C; "Nothing new." when
# the time is up. After a look, if the next one would be past the end, it just
# waits out the time.
_msg_wait_loop() {
    local deadline last now rc next
    deadline=$(($(_msg_now_ms) + MSG_TOTAL_MS))
    while :; do
        last="$(_msg_now_ms)"
        _msg_poll; rc=$?
        case "$rc" in
            0) _msg_show_new; return 0 ;;
            3) ;;
            *) msg_err 'I will keep trying until the time is up.' ;;
        esac
        next=$((last + MSG_INTERVAL_MS))
        [ "$next" -le "$deadline" ] || next="$deadline"
        now="$(_msg_now_ms)"
        [ "$next" -le "$now" ] || _msg_sleep_ms $((next - now))
        if [ "$next" -ge "$deadline" ]; then printf 'Nothing new.\n'; return 0; fi
    done
}

_msg_cmd_wait() {
    local rc
    _msg_opts 'for as' "$@" || return 2
    _msg_me || return 2
    _msg_wait_times || return 2
    trap _msg_wait_stop INT TERM
    _msg_wait_loop
    rc=$?
    trap - INT TERM
    return "$rc"
}

# ---- take and reply ------------------------------------------------------------

# The id given on the command line, checked before anything uses it.
_msg_arg_id() {
    MSG_ID="${1:-}"
    if [ -z "$MSG_ID" ] || ! msg_id_ok "$MSG_ID"; then msg_err 'Which message? Give its id (the long name without .md).'; return 2; fi
}

_msg_plan_take() {
    if [ -z "${MSG_FILE["$MSG_ID.md"]+x}" ]; then msg_err 'I cannot find that message.'; return 1; fi
    if msg_has_receipt "$MSG_ID" taken "$MSG_ME"; then printf 'You already took it.\n'; return 3; fi
    if msg_any_receipt "$MSG_ID" 'done'; then printf 'That one is already done.\n'; return 3; fi
    if msg_any_receipt "$MSG_ID" taken; then msg_err "$MSG_S_WHO already took that one."; return 1; fi
    msg_add "$MSG_REL/$(msg_receipt_name "$MSG_ID" taken "$MSG_ME")" "$(msg_receipt_text)"
    MSG_SUBJECT="$MSG_ME took $MSG_ID"
}

_msg_cmd_take() {
    local id_arg="${1:-}" rc
    [ "$#" -eq 0 ] || shift
    _msg_arg_id "$id_arg" || return 2
    _msg_opts 'as' "$@" || return 2
    _msg_me || return 2
    msg_transact _msg_plan_take normal; rc=$?
    [ "$rc" -eq 0 ] && printf 'Taken: %s\n' "$MSG_ID"
    [ "$rc" -eq 3 ] && return 0
    return "$rc"
}

# The reply goes to whoever wrote the message, and marks it done, in one save.
_msg_plan_reply() {
    local text target
    if [ -z "${MSG_FILE["$MSG_ID.md"]+x}" ]; then msg_err 'I cannot find that message.'; return 1; fi
    text="$(msg_text "${MSG_FILE["$MSG_ID.md"]}")" || text=''
    msg_parse "$text"
    target="$MSG_P_FROM"
    if [ "$target" = unknown ]; then
        msg_err 'I cannot tell who wrote that message, so I cannot reply. Use soa msg send --to NAME instead.'
        return 1
    fi
    msg_make_id "$MSG_ME" "$target"
    msg_id_strict_ok "$MSG_NEW_ID" || return 1
    msg_add "$MSG_REL/$MSG_NEW_ID.md" "$(msg_compose "$target" "$MSG_ME" "$MSG_ID" "$MSG_IN")"
    msg_has_receipt "$MSG_ID" 'done' "$MSG_ME" ||
        msg_add "$MSG_REL/$(msg_receipt_name "$MSG_ID" 'done' "$MSG_ME")" "$(msg_receipt_text)"
    MSG_SUBJECT="$MSG_ME answered $MSG_ID"
}

_msg_cmd_reply() {
    local id_arg="${1:-}"
    [ "$#" -eq 0 ] || shift
    _msg_arg_id "$id_arg" || return 2
    _msg_opts 'as' "$@" || return 2
    _msg_me || return 2
    _msg_read_text || return 2
    msg_transact _msg_plan_reply normal || return 1
    printf 'Replied: %s (and marked %s as done)\n' "$MSG_NEW_ID" "$MSG_ID"
}

# ---- list ----------------------------------------------------------------------

_msg_cmd_list() {
    local rc id text i n=0 limit=30
    _msg_opts '' "$@" || return 2
    msg_sync; rc=$?
    [ "$rc" -eq 0 ] || { msg_sync_say "$rc"; return 1; }
    msg_load || { msg_err 'I could not read the messages just now. Please try again.'; return 1; }
    if [ "${#MSG_IDS[@]}" -eq 0 ]; then printf 'No messages yet.\n'; return 0; fi
    msg_ids_by_arrival
    for ((i = ${#MSG_ORDER[@]} - 1; i >= 0 && n < limit; i--, n++)); do
        id="${MSG_ORDER[i]}"
        text="$(msg_text "${MSG_FILE["$id.md"]}")" || text=''
        msg_parse "$text"
        msg_state_of "$id"
        printf '%-18s %s  (%s to %s)\n' "$(msg_state_word "$MSG_S_RANK")" "$id" "$MSG_P_FROM" "$MSG_P_TO"
    done
}

# ---- tidy ----------------------------------------------------------------------

# MSG_DONE_AT[receipt file name] = the newest committer time (seconds) of any
# save that ADDED that "done" receipt, relative to any of its parents (merges
# included), read from the history of the online copy in one call. What a
# receipt says inside is never trusted for its age.
_msg_done_times() {
    local line ct='' name
    declare -gA MSG_DONE_AT=()
    MSG_DONE_AT=()
    while IFS= read -r line; do
        case "$line" in
            $'\x01'*) ct="${line#$'\x01'}"; [[ "$ct" =~ ^[0-9]{1,12}$ ]] || ct='' ;;
            "$MSG_REL"/*)
                name="${line#"$MSG_REL"/}"
                case "$name" in */*) continue ;; esac
                [ -n "$ct" ] || continue
                msg_file_is_receipt "$name" || continue
                [ "$MSG_R_KIND" = 'done' ] || continue
                if [ -z "${MSG_DONE_AT["$name"]+x}" ] || [ "$ct" -gt "${MSG_DONE_AT["$name"]}" ]; then
                    MSG_DONE_AT["$name"]="$ct"
                fi ;;
        esac
    done < <(msg_git -C "$MSG_DIR" log -m --no-renames --diff-filter=A --name-only --format=$'%x01%ct' "$MSG_TIP" -- "$MSG_REL/" 2>/dev/null)
}

# Is every "done" receipt of ID in the tip old enough? Sets MSG_T_AT to the
# newest of their times. Status 1 when any has no known time, is in the future
# or is not more than the cutoff old (so the message stays).
_msg_done_old_enough() {
    local id="$1" now="$2" cutoff="$3" kind who name ct n=0
    MSG_T_AT=0
    while IFS='|' read -r kind who; do
        [ "$kind" = 'done' ] || continue
        name="$(msg_receipt_name "$id" 'done' "$who")"
        ct="${MSG_DONE_AT["$name"]:-}"
        [ -n "$ct" ] && [ "$ct" -le "$now" ] && [ "$ct" -lt "$cutoff" ] || return 1
        [ "$ct" -le "$MSG_T_AT" ] || MSG_T_AT="$ct"
        n=$((n + 1))
    done <<<"${MSG_RECS_OF["$id"]:-}"
    [ "$n" -gt 0 ]
}

# The files of one message (the message and every receipt for it) into
# MSG_T_NAMES, none of which may look private. Status 1 = leave it alone.
_msg_tidy_files() {
    local id="$1" kind who name
    MSG_T_NAMES=("$id.md")
    while IFS='|' read -r kind who; do
        [ -n "$kind" ] || continue
        MSG_T_NAMES+=("$(msg_receipt_name "$id" "$kind" "$who")")
    done <<<"${MSG_RECS_OF["$id"]:-}"
    for name in "${MSG_T_NAMES[@]}"; do
        [ -n "${MSG_FILE["$name"]+x}" ] || return 1
        if msg_text_private "$(msg_git -C "$MSG_DIR" cat-file blob "${MSG_FILE["$name"]}" 2>/dev/null)"; then return 1; fi
    done
}

# Move every message that is done, and whose last "done" is over 30 days old,
# into archive/YYYY-MM/ (the one place files are moved; nothing is deleted).
_msg_plan_tidy() {
    local now cutoff id name n=0 ct month
    now="$(date +%s)"
    cutoff=$((now - MSG_TIDY_DAYS * 86400))
    _msg_done_times
    for id in "${MSG_IDS[@]}"; do
        [ "$n" -lt 100 ] || break
        msg_any_receipt "$id" 'done' || continue
        _msg_done_old_enough "$id" "$now" "$cutoff" || continue
        ct="$MSG_T_AT"
        _msg_tidy_files "$id" || continue
        month="$(msg_epoch_month "$ct")" || continue
        for name in "${MSG_T_NAMES[@]}"; do
            msg_add_blob "$MSG_REL/archive/$month/$name" "${MSG_FILE["$name"]}"
            msg_remove "$MSG_REL/$name"
        done
        n=$((n + 1))
    done
    MSG_TIDIED="$n"
    [ "$n" -gt 0 ] || return 3
    MSG_SUBJECT="Tidy $n finished message(s)"
}

_msg_cmd_tidy() {
    local rc
    _msg_opts '' "$@" || return 2
    msg_transact _msg_plan_tidy tidy; rc=$?
    case "$rc" in
        0) printf 'Moved %s finished message(s) into the archive.\n' "$MSG_TIDIED" ;;
        3) printf 'Nothing to tidy.\n'; return 0 ;;
    esac
    return "$rc"
}

# ---- helpers (the files other tools can read to see who exists) ----------------

# msg_helper_save NAME AI JOB: write messages/helpers/NAME.md. An existing
# helper is never changed. 0 = saved.
_msg_plan_helper() {
    msg_ls "$MSG_REL/helpers" || return 1
    local name
    for name in "${MSG_LS_NAME[@]}"; do
        if [ "$name" = "$MSG_H_NAME.md" ]; then msg_err 'There is already a helper with that name.'; return 1; fi
    done
    msg_add "$MSG_REL/helpers/$MSG_H_NAME.md" "$(msg_helper_compose "$MSG_H_NAME" "$MSG_H_AI" "$MSG_H_JOB")"
    MSG_SUBJECT="Helper $MSG_H_NAME"
}

msg_helper_save() {
    msg_ready || return 1
    MSG_H_NAME="$1" MSG_H_AI="$2"
    MSG_H_JOB="$(msg_one_paragraph "$3")"
    msg_name_chosen "$MSG_H_NAME" || { msg_err 'A helper name can only use small letters, digits and dashes.'; return 1; }
    msg_name_ok "$MSG_H_AI" || { msg_err 'That AI name does not look right.'; return 1; }
    [ -n "$MSG_H_JOB" ] || { msg_err 'Please say in a sentence what the helper does.'; return 1; }
    msg_text_private "$MSG_H_JOB" && { msg_err 'That looks like it has a password or key in it, so nothing was saved. Please leave it out.'; return 1; }
    msg_transact _msg_plan_helper normal
}

# Reads the helpers online into HELPER_NAME, HELPER_AI and HELPER_JOB (at most
# 35). 0 = read (maybe none), 1 = could not read (reason printed).
msg_helpers_read() {
    local rc i n=0
    HELPER_NAME=() HELPER_AI=() HELPER_JOB=()
    msg_ready || return 1
    msg_sync; rc=$?
    [ "$rc" -eq 0 ] || { msg_sync_say "$rc"; return 1; }
    msg_ls "$MSG_REL/helpers" || return 1
    for ((i = 0; i < ${#MSG_LS_NAME[@]} && n < 35; i++)); do
        [[ "${MSG_LS_NAME[i]}" == *.md ]] || continue
        msg_name_chosen "${MSG_LS_NAME[i]%.md}" || continue
        msg_helper_parse "$(msg_text "${MSG_LS_BLOB[i]}")"
        HELPER_NAME+=("${MSG_LS_NAME[i]%.md}")
        HELPER_AI+=("$MSG_P_AI")
        HELPER_JOB+=("$MSG_P_BODY")
        n=$((n + 1))
    done
}

# ---- the entry point -------------------------------------------------------------

soa_msg_main() {
    local cmd="${1:-}"
    signin_set_require || return 2
    [ "$#" -eq 0 ] || shift
    case "$cmd" in
        send|wait|check|take|reply|list|tidy) ;;
        *) msg_ready || return 1; _msg_usage; return 2 ;;
    esac
    msg_ready || return 1
    "_msg_cmd_$cmd" "$@"
}
