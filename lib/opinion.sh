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
        '') OP_DIR="$(brain_dir)" ;;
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
    root="$(resolve_path "$(brain_dir)")" || return 1
    real="$(resolve_path "$OP_OUT")" || return 1
    path_inside "$real" "$root"
}

# Under lock "brain": check the folder and the answer path, make the
# temporary answer file, and record this opinion as activity in the brain.
_opinion_prepare() {
    OP_HANDOFF="$(brain_subdir_check handoff)" || return 2
    mkdir -p "$OP_HANDOFF" || return 2
    OP_HANDOFF="$(brain_subdir_check handoff)" || return 2
    OP_OUT="$OP_HANDOFF/OPINION-$OP_NAME.md"
    _opinion_dest_ok || return 3
    OP_TMP="$(mktemp "$OP_HANDOFF/.opinion.XXXXXX")" || return 2
    chat_register "$BASHPID" "$(brain_dir)" "$OP_AI" || return 2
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
    _opinion_move "$OP_TMP" "$OP_OUT"
}

_opinion_cleanup() {
    [ -z "${OP_TMP:-}" ] || rm -f "$OP_TMP"
    chat_unregister "$BASHPID"
}

_opinion_locked() {
    local started entry rc
    soa_with_lock brain "$SOA_BRAIN_LOCK_WAIT" _opinion_prepare
    rc=$?
    case "$rc" in
        0) ;;
        75) ui_warn 'Your brain is being updated just now. Please try again in a moment.'; return 74 ;;
        3) printf 'I could not save the answer: something is in the way at handoff/OPINION-%s.md in your brain.\n' "$OP_NAME" >&2
           _opinion_cleanup; return 2 ;;
        *) printf 'There is no safe place in your brain to save the answer.\n' >&2; _opinion_cleanup; return 2 ;;
    esac
    started="$(date +%s)"
    SOA_EXTRA_OPTS=()
    provider_call "$OP_AI" command second_opinion "$(config_get CAREFUL)" "$OP_MODEL" "$OP_DIR" '' - || { _opinion_cleanup; return 2; }
    entry="$(history_add "$started" "$OP_AI" "$OP_SLUG" second '' "$OP_MODEL")" || entry=''
    session_run "$OP_ASK" "$OP_TMP"
    rc=$?
    # 75 belongs to the "second" lock; a busy brain is reported as 74.
    [ "$rc" -eq 75 ] && rc=74
    if [ "$rc" -eq 0 ] && [ -s "$OP_TMP" ]; then
        cat "$OP_TMP"
        if soa_with_lock brain "$SOA_BRAIN_LOCK_WAIT" _opinion_save; then
            printf '\n(Saved in your brain: handoff/%s)\n' "${OP_OUT##*/}"
        else
            printf '\nI could not save the answer in your brain (handoff/%s). It is shown above.\n' "${OP_OUT##*/}" >&2
            rc=1
        fi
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
    soa_with_lock second 0 _opinion_locked
    rc=$?
    if [ "$rc" -eq 75 ]; then
        printf 'Another second opinion is still running; waiting for it to finish.\n'
        soa_with_lock second "$SOA_OPINION_WAIT" _opinion_locked
        rc=$?
        [ "$rc" -eq 75 ] && printf 'Another second opinion is still running. Try again when it has finished.\n' >&2
    fi
    return "$rc"
}
