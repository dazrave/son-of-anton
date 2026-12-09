#!/usr/bin/env bash
# `soa second-opinion`: how the main AI in a pair-up asks the second AI.
#   soa second-opinion --ai ID [--project NAME-OR-FULL-PATH] --ask FILE [--model ID]
# The second AI runs READ-ONLY (the provider's verified read-only settings,
# whatever careful mode says), in the project folder or else the brain, with
# the question file on standard input. Its answer is printed and saved to
# handoff/OPINION-<name>.md in the brain. One at a time (lock "second").
# Exit status: the second AI's, or 2 bad input, 74 brain busy, 75 another
# second opinion still running.

SOA_OPINION_WAIT="${SOA_OPINION_WAIT:-900}"
SOA_OPINION_LIMIT_DEFAULT=110
SOA_OPINION_TIMEOUT_LINE='The second AI did not answer in time. Carry on without it, or ask again with a shorter question.'

# How long the whole second opinion may take, in seconds: a little under the
# two minutes a main AI's own command tool usually allows. SOA_OPINION_LIMIT
# may change it, but only to a whole number from 5 to 1800.
_opinion_limit() {
    local v="${SOA_OPINION_LIMIT:-}"
    if [[ "$v" =~ ^[0-9]+$ ]] && [ "$((10#$v))" -ge 5 ] && [ "$((10#$v))" -le 1800 ]; then
        printf '%s\n' "$((10#$v))"
    else
        printf '%s\n' "$SOA_OPINION_LIMIT_DEFAULT"
    fi
}

# The launcher's own cache folder for the answer while it is being written:
# never the brain. A real folder (not a link) that the person owns, mode 700.
_opinion_work_dir() {
    local cache="${XDG_CACHE_HOME:-}" dir
    case "$cache" in /*) ;; *) cache="$HOME/.cache" ;; esac
    dir="$cache/son-of-anton/second-opinion"
    (umask 077; mkdir -p "$dir") && chmod 700 "$dir" || return 1
    [ -d "$dir" ] && [ ! -L "$dir" ] && [ -O "$dir" ] || return 1
    printf '%s\n' "$dir"
}

_opinion_usage() {
    printf 'Usage: soa second-opinion --ai ID [--project NAME-OR-FULL-PATH] --ask FILE [--model ID]\n' >&2
}

# Parse options into OP_AI, OP_PROJECT, OP_ASK, OP_MODEL (OP_MODEL_SET=1 if given).
_opinion_parse() {
    OP_AI='' OP_PROJECT='' OP_ASK='' OP_MODEL='' OP_MODEL_SET=0
    while [ "$#" -gt 0 ]; do
        [ "$#" -ge 2 ] || { _opinion_usage; return 2; }
        case "$1" in
            --ai) OP_AI="$2" ;;
            --project) OP_PROJECT="$2" ;;
            --ask) OP_ASK="$2" ;;
            --model) OP_MODEL="$2" OP_MODEL_SET=1 ;;
            *) _opinion_usage; return 2 ;;
        esac
        shift 2
    done
    [ -n "$OP_AI" ] && [ -n "$OP_ASK" ] || { _opinion_usage; return 2; }
}

# A file-name-safe word: small letters, digits and dashes.
_opinion_word() {
    local w
    w="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9-' '-' | tr -s '-')"
    w="${w#-}"; w="${w%-}"
    printf '%s\n' "${w:-brain}"
}

# Sets OP_DIR (absolute, links resolved), OP_SLUG (slug or empty), OP_NAME.
_opinion_folder() {
    OP_SLUG='' OP_NAME=brain
    case "$OP_PROJECT" in
        '') OP_DIR="$(brain_root)" || { brain_gone_say >&2; return 2; } ;;
        /*) OP_DIR="$OP_PROJECT"; OP_NAME="$(_opinion_word "${OP_PROJECT##*/}")" ;;
        *)
            slug_ok "$OP_PROJECT" || { printf 'Project names use small letters, digits and dashes.\n' >&2; return 2; }
            OP_DIR="$(project_path "$OP_PROJECT")" || OP_DIR=''
            [ -n "$OP_DIR" ] || { printf 'I do not know a project called %s on this computer.\n' "$OP_PROJECT" >&2; return 2; }
            OP_SLUG="$OP_PROJECT" OP_NAME="$OP_PROJECT" ;;
    esac
    if ! abs_path_ok "$OP_DIR" || ! [ -d "$OP_DIR" ]; then
        printf 'The folder was not found: %s\n' "$OP_DIR" >&2
        return 2
    fi
    OP_DIR="$(resolve_path "$OP_DIR")"
}

_opinion_check() {
    local label
    provider_known "$OP_AI" || { printf 'Unknown AI: %s\n' "$OP_AI" >&2; return 2; }
    label="$(provider_call "$OP_AI" label)" || return 2
    provider_ready "$OP_AI" || { printf '%s is not set up on this computer.\n' "$label" >&2; return 2; }
    provider_can "$OP_AI" second_opinion || { printf '%s cannot give a second opinion.\n' "$label" >&2; return 2; }
    [ "$OP_MODEL_SET" = 1 ] || OP_MODEL="$(provider_call "$OP_AI" opinion_model)"
    provider_model_ok "$OP_AI" "$OP_MODEL" || { printf 'That model is not one this AI offers: %s\n' "$OP_MODEL" >&2; return 2; }
    if ! [ -f "$OP_ASK" ] || ! [ -r "$OP_ASK" ]; then
        printf 'The question file was not found: %s\n' "$OP_ASK" >&2
        return 2
    fi
    OP_ASK="$(resolve_path "$OP_ASK")"
    _opinion_folder || return 2
    OP_HANDOFF="$(brain_subdir_check handoff)" ||
        { printf 'There is no safe place in your brain to save the answer.\n' >&2; return 2; }
}

# Lock order: "second" first, then "brain"; never the other way round, and
# "brain" is only ever held for a short step (checks, writes), never while
# the second AI runs. So a brain update can never be blocked for long, and
# yet sees the whole opinion as activity in the brain: the launcher records
# itself as a running chat in the brain until it finishes.

# Is the final answer path fine to write? Absent, or a regular file that is
# inside the brain once links are resolved. A folder, a dangling link or a
# link to anywhere outside the brain is not.
_opinion_dest_ok() {
    local root real
    [ -e "$OP_OUT" ] || [ -L "$OP_OUT" ] || return 0
    [ -f "$OP_OUT" ] || return 1
    root="$(brain_canonical)" || return 1
    real="$(resolve_path "$OP_OUT")" || return 1
    path_inside "$real" "$root"
}

# Under lock "brain": check the folder and the answer path, make the
# temporary answer file, and record this opinion as activity in the brain.
_opinion_prepare() {
    local root
    OP_HANDOFF="$(brain_subdir_check handoff)" || return 2
    mkdir -p "$OP_HANDOFF" || return 2
    OP_HANDOFF="$(brain_subdir_check handoff)" || return 2
    OP_OUT="$OP_HANDOFF/OPINION-$OP_NAME.md"
    _opinion_dest_ok || return 3
    OP_WORK="$(_opinion_work_dir)" || return 4
    OP_TMP="$(mktemp "$OP_WORK/opinion-answer.XXXXXX")" || return 2
    root="$(brain_root)" || return 2
    chat_register "$BASHPID" "$root" "$OP_AI" || return 2
}

# Move FROM onto TO as a file, never into a folder. GNU mv has -T; where it
# is missing (macOS) a folder at TO is refused first.
_opinion_move() {
    mv -fT -- "$1" "$2" 2>/dev/null && return 0
    [ ! -d "$2" ] || return 1
    mv -f -- "$1" "$2" 2>/dev/null
}

# Under lock "brain": check everything again, then put the answer in place.
_opinion_save() {
    [ "$(brain_subdir_check handoff)" = "$OP_HANDOFF" ] || return 1
    _opinion_dest_ok || return 1
    [ -f "$OP_TMP" ] && [ ! -L "$OP_TMP" ] || return 1
    # The answer is written in the launcher's cache; only now does it reach the
    # brain, as a new file in the same folder moved into place.
    OP_SAVE="$(mktemp "$OP_HANDOFF/.opinion.XXXXXX")" || return 1
    if cp -- "$OP_TMP" "$OP_SAVE" && _opinion_move "$OP_SAVE" "$OP_OUT"; then OP_SAVE=''; return 0; fi
    rm -f "$OP_SAVE"
    OP_SAVE=''
    return 1
}

# Safe to run more than once, and on every way out: finished, time limit, signal.
_opinion_cleanup() {
    [ -z "${OP_WORK:-}" ] || find "$OP_WORK" -maxdepth 1 -type f -name 'opinion-probe.*' -delete 2>/dev/null
    [ -z "${OP_TMP:-}" ] || rm -f "$OP_TMP"
    [ -z "${OP_SAVE:-}" ] || rm -f "$OP_SAVE"
    OP_TMP='' OP_SAVE=''
    chat_unregister "$BASHPID"
}

# A signal: stop the second AI and everything it started, clean up, leave.
_opinion_on_signal() {
    trap '' TERM INT HUP
    # The timer's own sleep holds the lock too, so it goes with it.
    _stop_watcher "${SOA_LIMITED_WATCHER:-}"
    [ -z "${SOA_LIMITED_PID:-}" ] || _kill_group "$SOA_LIMITED_PID"
    _opinion_cleanup
    # The locks are held by keeper processes (soa_with_lock): let go now, so
    # they are free the moment this ends, not up to a second later.
    declare -F soa_locks_let_go >/dev/null && soa_locks_let_go
    exit "$1"
}

# soa_with_lock, but waiting in short steps so a signal is acted on within a
# fraction of a second (a wait inside flock would put it off until the end).
# Returns 75 when the lock stayed busy for WAIT seconds.
_opinion_with_lock() {
    local name="$1" wait_s="$2" rc until_s
    shift 2
    until_s=$((SECONDS + wait_s))
    while :; do
        soa_with_lock "$name" 0 "$@"
        rc=$?
        [ "$rc" -eq 75 ] || return "$rc"
        [ "$SECONDS" -lt "$until_s" ] || return 75
        sleep 0.2
    done
}

# One time limit means one: every wait below draws on what is left of it.
SOA_OPINION_MIN_RUN=20    # the second AI is never started with less than this
SOA_OPINION_GRACE=2       # TERM, then KILL this long after

# Seconds left of the whole limit (never below 0).
_opinion_left() {
    local left=$((OP_DEADLINE - SECONDS))
    [ "$left" -ge 0 ] || left=0
    printf '%s\n' "$left"
}

# A wait of up to MAX seconds that still leaves the second AI its minimum.
_opinion_wait_for() {
    local left room
    left="$(_opinion_left)"
    room=$((left - SOA_OPINION_MIN_RUN))
    [ "$room" -ge 0 ] || room=0
    [ "$1" -le "$room" ] || set -- "$room"
    printf '%s\n' "$1"
}

# The last brain wait (saving the answer): what is left, but 1 to 3 seconds.
_opinion_save_wait() {
    local left
    left="$(_opinion_left)"
    [ "$left" -ge 1 ] || left=1
    [ "$left" -le 3 ] || left=3
    printf '%s\n' "$left"
}

# While THIS AI is being updated by a live updater, wait for it (the same wait
# and the same plain line as a chat start), but only as long as the one time
# limit allows: the second AI still needs its minimum afterwards. Nothing is
# started or recorded when it is still updating.
_opinion_update_wait() {
    local room secs label
    _update_marker_live "$OP_AI" || return 0
    secs="$(update_wait_secs)"
    room="$(_opinion_wait_for "$secs")"
    if [ "$room" -lt 5 ]; then
        label="$(provider_call "$OP_AI" label 2>/dev/null)" || label="$OP_AI"
        printf '%s is still being updated. Try again in a minute, or pick another AI.\n' "$label" >&2
        return 1
    fi
    SOA_UPDATE_WAIT="$room" update_wait_for "$OP_AI"
}

_opinion_locked() {
    local started entry rc remaining
    if [ "$(_opinion_left)" -lt "$SOA_OPINION_MIN_RUN" ]; then
        return 76
    fi
    _opinion_update_wait || return 74
    _opinion_with_lock brain "$(_opinion_wait_for "$SOA_BRAIN_LOCK_WAIT")" _opinion_prepare
    rc=$?
    case "$rc" in
        0) ;;
        75) ui_warn 'Your brain is being updated just now. Please try again in a moment.'; return 74 ;;
        4) printf 'I have no safe place to keep the answer while it is written. Nothing was asked.\n' >&2; return 2 ;;
        3) printf 'I could not save the answer: something is in the way at handoff/OPINION-%s.md in your brain.\n' "$OP_NAME" >&2
           _opinion_cleanup; return 2 ;;
        *) printf 'There is no safe place in your brain to save the answer.\n' >&2; _opinion_cleanup; return 2 ;;
    esac
    started="$(date +%s)"
    SOA_EXTRA_OPTS=()
    # The add-ons check (Codex) draws on the same time.
    SOA_PROBE_DIR="$OP_WORK"
    SOA_PROBE_LIMIT="$(_opinion_wait_for 20)"
    [ "$SOA_PROBE_LIMIT" -ge 1 ] || SOA_PROBE_LIMIT=1
    export SOA_PROBE_LIMIT SOA_PROBE_DIR
    provider_call "$OP_AI" command second_opinion "$(config_get CAREFUL)" "$OP_MODEL" "$OP_DIR" '' - || { _opinion_cleanup; return 2; }
    entry="$(history_add "$started" "$OP_AI" "$OP_SLUG" second '' "$OP_MODEL")" || entry=''
    remaining="$(_opinion_left)"
    if [ "$remaining" -lt "$SOA_OPINION_MIN_RUN" ]; then
        printf '%s\n' "$SOA_OPINION_TIMEOUT_LINE"
        _opinion_cleanup
        return 124
    fi
    # Whatever the second AI leaves running is stopped when it ends (success
    # too): a left-over would hold the "second" lock for ever.
    SOA_LIMITED_REAP=1 run_limited "$remaining" session_run "$OP_ASK" "$OP_TMP"
    rc=$?
    SOA_CMD_AI=''
    # 75 belongs to the "second" lock; a busy brain is reported as 74.
    if [ "$rc" -eq 75 ]; then
        rc=74
        # Refused, so nothing started: take the history line back.
        [ -z "$entry" ] || history_drop "$entry"
        entry=''
    fi
    if [ "$rc" -eq 0 ] && [ -s "$OP_TMP" ]; then
        cat "$OP_TMP"
        if _opinion_with_lock brain "$(_opinion_save_wait)" _opinion_save; then
            printf '\n(Saved in your brain: handoff/%s)\n' "${OP_OUT##*/}"
        else
            printf '\nI could not save the answer in your brain (handoff/%s). It is shown above.\n' "${OP_OUT##*/}" >&2
            rc=1
        fi
    elif [ "$rc" -eq 124 ]; then
        printf '%s\n' "$SOA_OPINION_TIMEOUT_LINE"
    else
        [ "$rc" -eq 0 ] && { printf 'The second AI gave no answer.\n' >&2; rc=1; }
        [ "$rc" -eq 74 ] || printf 'The second AI did not finish (status %s).\n' "$rc" >&2
    fi
    _opinion_cleanup
    [ -n "$entry" ] && _opinion_note_id "$entry" "$started"
    return "$rc"
}

# Record the second AI's chat id when exactly one new chat appeared.
_opinion_note_id() {
    local id
    id="$(provider_call "$OP_AI" chat_since "$OP_DIR" "$2" 2>/dev/null)"
    [ -n "$id" ] && history_set_chat_id "$1" "$id"
    return 0
}

soa_opinion_main() {
    local rc
    signin_set_require || return 2
    _opinion_parse "$@" || return 2
    # This process was started by the main AI: drop the other AIs' variables
    # before anything looks at, or starts, the second one.
    keys_scrub_foreign "$OP_AI"
    _opinion_check || return 2
    printf 'Asking %s for a second opinion. %s\n' "$(provider_call "$OP_AI" label)" \
        "$(provider_call "$OP_AI" careful_note "$(config_get CAREFUL)" second_opinion)"
    # One time limit for the whole thing (waiting for another opinion included),
    # and a clean exit however it ends.
    OP_LIMIT="$(_opinion_limit)"
    OP_DEADLINE=$((SECONDS + OP_LIMIT))
    # The second AI needs 20 s at least (less when the limit itself is small).
    SOA_OPINION_MIN_RUN=20
    [ "$OP_LIMIT" -ge 40 ] || SOA_OPINION_MIN_RUN=$((OP_LIMIT / 2))
    OP_TMP='' OP_SAVE=''
    trap '_opinion_on_signal 143' TERM
    trap '_opinion_on_signal 130' INT
    trap '_opinion_on_signal 129' HUP
    trap '_opinion_cleanup' EXIT
    _opinion_run_locked
    rc=$?
    trap - TERM INT HUP EXIT
    return "$rc"
}

# The lock dance: one second opinion at a time, waiting no longer than the limit.
_opinion_run_locked() {
    local rc wait_s="$SOA_OPINION_WAIT"
    [[ "$wait_s" =~ ^[0-9]+$ ]] || wait_s="$OP_LIMIT"
    _opinion_with_lock second 0 _opinion_locked
    rc=$?
    if [ "$rc" -eq 75 ]; then
        wait_s="$(_opinion_wait_for "$wait_s")"
        printf 'Another second opinion is still running; waiting for it to finish.\n'
        _opinion_with_lock second "$wait_s" _opinion_locked
        rc=$?
    fi
    if [ "$rc" -eq 75 ] || [ "$rc" -eq 76 ]; then
        printf 'Another second opinion is still running. Try again when it has finished.\n' >&2
        rc=75
    fi
    return "$rc"
}
