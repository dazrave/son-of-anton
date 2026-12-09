#!/usr/bin/env bash
# `soa save`: the one checked way for an AI (or a person who likes typing) to
# save the brain's notes and send them on. It asks nothing and reads nothing
# from the keyboard. It uses the same code as Settings, Save my notes now:
#
#   soa save "what changed"     check for private text, save the note folders
#                               with that description, bring them together
#                               with the online copy if it moved, then send
#                               (fast-forward only) to the place the person
#                               approved for this brain on this computer
#   soa save --join             start bringing the notes together; when the
#                               same note was changed in two places it stops
#                               with those notes marked for the AI to edit
#   soa save --join --stop      give up a join soa save --join started and
#                               put everything back
#
# Exit status (AIs read these; the one-line results are in docs/CONTRACTS.md
# section 23):
#   0 saved and sent, or saved and kept on this computer, or nothing to save
#   1 could not do it      2 used wrongly        4 refused: private text
#   5 refused: the same note was changed in two places (nothing changed)
#   6 notes are marked and waiting to be edited (a join is in progress)
#   75 busy: something else is saving this brain; try again in a moment
# Results go to standard output, refusals and problems to standard error.

SOA_SAVE_MAX_DESC=100

_bsave_out() { printf '%s\n' "$1"; }
_bsave_err() { printf '%s\n' "$1" >&2; }
_bsave_note() { _bsave_err "  $1"; }

# How long soa save waits for the brain lock: SOA_SAVE_LOCK_WAIT, a plain
# whole number of seconds (0 to 3600, checked before use), else 20.
_bsave_wait() { soa_num "${SOA_SAVE_LOCK_WAIT:-}" 0 3600 20; }

_bsave_usage() {
    cat >&2 <<'EOF'
Usage: soa save "what changed"
       soa save --join
       soa save --join --stop
EOF
}

# The brain this command works on: the configured brain. NOT the only place
# that works out "the brain": brain_conf_get (_brain_conf_raw),
# brain_subdir_check, brain_canonical, brain_update_at_launch,
# brain_save_notes, _bvalues_put_locked and _brain_make_in_locked read
# brain_dir() themselves (docs/CONTRACTS.md section 23 has the list for the
# change that makes them all follow SOA_BRAIN).
_bsave_brain() { brain_root; }

# One line, control characters taken out, at most SOA_SAVE_MAX_DESC characters.
_bsave_clean_desc() {
    local d="$1"
    d="${d//[$'\n\r\t']/ }"
    d="${d//[[:cntrl:]]/}"
    d="${d#"${d%%[![:space:]]*}"}"
    d="${d%"${d##*[![:space:]]}"}"
    [ -n "$d" ] || d="Save notes $(date +%Y-%m-%d)"
    printf '%s' "${d:0:$SOA_SAVE_MAX_DESC}"
}

# What kind of private-looking thing is in FILE (relative to DIR)? Never the text.
_bsave_secret_kind() {
    local dir="$1" p="$2"
    if _brain_secret_name "$p"; then printf 'a file name that usually holds passwords or keys'; return 0; fi
    if [ "$(wc -c <"$dir/$p" 2>/dev/null || echo 0)" -gt "$_BRAIN_MAX_CHECK" ]; then printf 'too big to check'; return 0; fi
    if grep -aqE -e "$_BRAIN_SECRET_2" -- "$dir/$p" 2>/dev/null; then printf 'something that looks like an access key or token'; return 0; fi
    printf 'something that looks like a password or key'
}

_bsave_refuse_private() {
    local dir="$1" i
    shift
    _bsave_err 'Nothing was saved, because something private-looking was found:'
    for ((i = 1; i <= $# && i <= 5; i++)); do _bsave_note "$(_brain_show "${!i}"): $(_bsave_secret_kind "$dir" "${!i}")"; done
    [ "$#" -le 5 ] || _bsave_note "and $(($# - 5)) more"
    _bsave_err 'Tell the person. Do not try to get around this check.'
    return 4
}

# ---- step 1: save, under the lock --------------------------------------------

_bsave_save_locked() {
    local dir="$1" desc="$2" rc
    BSAVE_SAVED=0 BSAVE_FINISHED=0
    brain_tidy_leftovers "$dir"
    brain_join_recover "$dir"
    _bsave_say_recovered
    brain_pending_finish "$dir"
    brain_pending_say "$dir"
    if brain_join_chat_open "$dir"; then
        _bsave_finish_join "$dir" || return $?
        BSAVE_FINISHED=1
    elif _brain_midway "$dir"; then
        _bsave_err 'Another tool left a change to the brain half finished, so nothing was saved. Tell the person.'
        return 1
    fi
    _brain_note_rels "$dir" || return 1
    [ "${#BRAIN_NOTE_RELS[@]}" -gt 0 ] || { _bsave_err 'None of the note folders is safe to use, so nothing was saved.'; return 1; }
    if _brain_staged_outside "$dir"; then
        _bsave_err 'Some other changes outside the note folders are already lined up to be saved by another tool, so nothing was saved:'
        brain_join_list _bsave_note '' "${BRAIN_STAGED_OUT[@]}"
        return 1
    fi
    _brain_plan_files "$dir"
    [ "${#BRAIN_LEFT_OUT[@]}" -eq 0 ] || { _bsave_refuse_private "$dir" "${BRAIN_LEFT_OUT[@]}"; return 4; }
    BSAVE_NESTED=("${BRAIN_NESTED[@]}") BSAVE_OTHER=("${BRAIN_OTHER[@]}")
    _bsave_stale_check "$dir" || return $?
    if _brain_save_has_lfs "$dir"; then
        _bsave_err 'This brain keeps some large files in a separate store, which soa save cannot send. Nothing was saved. Tell the person.'
        return 1
    fi
    [ "${#BRAIN_SAVE_FILES[@]}" -gt 0 ] || return 0
    _brain_stage_existing "$dir"
    rc=$?
    if [ "$rc" -eq 2 ]; then
        _bsave_err 'Nothing was saved, because a folder here has its own history and cannot be saved as notes:'
        brain_join_list _bsave_note '' "${BRAIN_GITLINKS[@]}"
        return 1
    fi
    [ "$rc" -eq 0 ] || { _bsave_err 'The notes could not be saved: the files could not be made ready to save (one may be in use or unreadable). Tell the person.'; return 1; }
    # Nothing left that differs from the last save: nothing to save (0).
    _bsave_nothing_left "$dir" && return 0
    _brain_commit_files "$dir" "$desc" || { _bsave_err "$(_brain_commit_fail_text)"; return 1; }
    BSAVE_SAVED="${#BRAIN_SAVE_FILES[@]}"
    # This chat has seen its own save, and nothing the join after it brings
    # in: those changes count as unseen until it saves those notes again.
    brain_seen_set "$dir"
    return 0
}

# ---- the parts of a send ----------------------------------------------------

# Where would this go, without asking? 0 = the approved place (BRAIN_DEST_*),
# otherwise BSAVE_KEPT says why it stays here.
_bsave_place() {
    local dir="$1" rc
    brain_join_target "$dir"
    rc=$?
    if [ "$rc" -eq 1 ] && { [ "$BRAIN_DEST_WHY" = link ] || [ "$BRAIN_DEST_WHY" = branch ]; }; then
        BSAVE_KEPT='this brain is not linked to GitHub, so it stays on this computer.'; return 1
    fi
    if [ "$rc" -ne 0 ] || ! brain_place_confirmed "$dir"; then
        BSAVE_KEPT='the person has not yet approved where this brain is sent from this computer. They can do that once in Settings, Save my notes now.'
        return 1
    fi
    return 0
}

# The saves that would travel are reviewed exactly as Save my notes reviews
# them. Without a person to look, only note folders and the top-level files in SOA_BRAIN_SAVED_TOP may go.
_bsave_review() {
    local dir="$1" p
    BSAVE_PRIVATE=()
    _brain_review_scan "$dir" || { BSAVE_KEPT='the saves waiting to go could not be checked.'; return 1; }
    if [ "${#BRAIN_OUT_PRIVATE[@]}" -gt 0 ]; then BSAVE_PRIVATE=("${BRAIN_OUT_PRIVATE[@]}"); return 4; fi
    if [ "$BRAIN_OUT_LFS" = 1 ]; then BSAVE_KEPT='some large files are kept in a separate store, so the person must send these with their own git tool.'; return 1; fi
    for p in "${BRAIN_OUT_OUTSIDE_PATHS[@]}"; do
        _brain_is_saved_top "$p" && continue
        BSAVE_KEPT='some saves waiting to go hold more than notes, so the person needs to check them in Settings, Save my notes now.'
        return 1
    done
    return 0
}

# Do the planned files hold nothing that differs from the last save (in the
# index or on disk)? Then there is nothing to save.
_bsave_nothing_left() {
    local out
    out="$(brain_git -C "$1" --literal-pathspecs status --porcelain=v1 --no-renames --untracked-files=all -- "${BRAIN_SAVE_FILES[@]}" 2>/dev/null)" || return 1
    [ -z "$out" ]
}

_bsave_record_locked() { _brain_push_record "$@"; }

# Bring together (if the online copy moved), review, send. Up to 3 rounds,
# because the online copy can move again while this runs. Sets BSAVE_SENT,
# BSAVE_KEPT, BSAVE_JOINED. Status as soa save's own.
_bsave_send() {
    local dir="$1" try rc sha
    BSAVE_SENT=0 BSAVE_KEPT='' BSAVE_JOINED=0 BSAVE_BOTH=() BSAVE_ATTRS=''
    _bsave_place "$dir" || return 0
    for try in 1 2 3; do
        BRAIN_JOIN_TIP=''
        brain_join_fetch "$dir" || { BSAVE_KEPT='GitHub could not be reached just now. It will go with the next save.'; return 0; }
        soa_with_lock brain "$(_bsave_wait)" brain_join_locked "$dir"
        rc=$?
        [ -z "${BJOIN_ATTRS_KEPT:-}" ] || BSAVE_ATTRS="$BJOIN_ATTRS_KEPT"
        brain_join_after_signal
        case "$rc" in
            0) [ "${BRAIN_JOIN_DID:-none}" = none ] || BSAVE_JOINED=$((BSAVE_JOINED + BRAIN_JOIN_THEIRS))
               BSAVE_BOTH+=("${BRAIN_JOIN_BOTH[@]}") ;;
            75) return 75 ;;
            *) BSAVE_JOIN_RC="$rc"; return $((100 + rc)) ;;
        esac
        sha="$(brain_git -C "$dir" rev-parse -q --verify HEAD)" || return 0
        if [ -n "$BRAIN_JOIN_TIP" ]; then
            brain_git -C "$dir" merge-base --is-ancestor "$sha" "$BRAIN_JOIN_TIP" 2>/dev/null && return 0
            mapfile -t BRAIN_OUT_COMMITS < <(brain_git -C "$dir" rev-list --reverse "$BRAIN_JOIN_TIP..$sha" 2>/dev/null)
        else
            mapfile -t BRAIN_OUT_COMMITS < <(brain_git -C "$dir" rev-list --reverse "$sha" 2>/dev/null)
        fi
        _bsave_review "$dir"
        rc=$?
        [ "$rc" -ne 4 ] || return 4
        [ "$rc" -eq 0 ] || return 0
        if _brain_push_send "$dir" "$BRAIN_DEST_RAW" "$BRAIN_DEST_BRANCH" "$sha"; then
            BSAVE_SENT="${BRAIN_PUSH_NEW:-${#BRAIN_OUT_COMMITS[@]}}"
            soa_with_lock brain "$(_bsave_wait)" _bsave_record_locked "$dir" "$BRAIN_DEST_RAW" \
                "$BRAIN_DEST_BRANCH" "$sha" "$BRAIN_DEST_REMOTE" "$BRAIN_DEST_LOCAL"
            return 0
        fi
        [ "$BRAIN_PUSH_WHY" = moved ] || { BSAVE_KEPT='GitHub could not be reached just now. It will go with the next save.'; return 0; }
    done
    BSAVE_KEPT='GitHub kept getting newer notes while this ran. Run soa save again in a moment.'
    return 0
}

# ---- what soa save says --------------------------------------------------------

_bsave_saved_words() {
    if [ "$BSAVE_FINISHED" = 1 ] && [ "$BSAVE_SAVED" -gt 0 ]; then printf 'Notes brought together, and %s note file(s) saved' "$BSAVE_SAVED"
    elif [ "$BSAVE_FINISHED" = 1 ]; then printf 'Notes brought together and saved'
    elif [ "$BSAVE_SAVED" -gt 0 ]; then printf 'Saved %s note file(s)' "$BSAVE_SAVED"
    else printf 'Nothing new to save'; fi
}

# 0 = proven that the saved set is on GitHub right now: nothing in it was left
# unsaved, and the online tip just checked is this computer's HEAD or has it.
_bsave_proven_online() {
    local dir sha
    [ "${#BSAVE_NESTED[@]}" -eq 0 ] || return 1
    [ "${BSAVE_SAVED:-0}" -eq 0 ] || return 1
    [ -n "${BRAIN_JOIN_TIP:-}" ] || return 1
    dir="$(_bsave_brain)" || return 1
    sha="$(brain_git -C "$dir" rev-parse -q --verify HEAD)" || return 1
    brain_git -C "$dir" merge-base --is-ancestor "$sha" "$BRAIN_JOIN_TIP" 2>/dev/null
}

# What was left out and why, on standard output, after the main line.
_bsave_extras_out() {
    local line BRAIN_NESTED=("${BSAVE_NESTED[@]}") BRAIN_OTHER=("${BSAVE_OTHER[@]}")
    while IFS= read -r line; do _bsave_out "$line"; done < <(_brain_extras_lines)
}

_bsave_report() {
    local rc="$1" words joined=''
    words="$(_bsave_saved_words)"
    [ "${BSAVE_JOINED:-0}" -gt 0 ] && joined=" Brought in $BSAVE_JOINED update(s) from GitHub first: read any note you have open again before you change it."
    case "$rc" in
        0)  if [ "$BSAVE_SENT" -gt 0 ]; then _bsave_out "$words. Sent $BSAVE_SENT save(s) to $BRAIN_DEST_URL.$joined"
            elif [ -n "$BSAVE_KEPT" ]; then _bsave_out "$words. Kept on this computer: $BSAVE_KEPT$joined"
            elif _bsave_proven_online; then _bsave_out "$words. Everything is already on GitHub.$joined"
            else _bsave_out "$words.$joined"; fi
            _bsave_extras_out
            return 0 ;;
        4)  _bsave_err "$words on this computer, but nothing was sent: something waiting to go looks private:"
            brain_join_list _bsave_note '' "${BSAVE_PRIVATE[@]}"
            _bsave_err 'Tell the person. Do not try to get around this check.'
            return 4 ;;
        75) _bsave_err "$words on this computer. Not sent: the brain is busy (something else is saving it). Run soa save again in a moment."
            return 75 ;;
        103) _bsave_err "$words on this computer. Not sent: GitHub has newer versions of files that have changes here that are not saved:"
            brain_join_list _bsave_note '' "${BRAIN_JOIN_FILES[@]}"
            _bsave_err 'Nothing was changed. Save those notes (soa save "...") or ask the person about the other files, then run soa save again.'
            return 1 ;;
        104) _bsave_err "$words on this computer. Not sent: the same note was changed in two places:"
            brain_join_list _bsave_note '' "${BRAIN_JOIN_FILES[@]}"
            _bsave_err 'Nothing was lost and nothing here was changed. To bring them together, run: soa save --join'
            return 5 ;;
        *)  _bsave_err "$words on this computer. Not sent: the notes could not be brought together with GitHub just now. Tell the person."
            return 1 ;;
    esac
}

# ---- soa save "what changed" ----------------------------------------------------

_bsave_run() {
    local dir="$1" desc="$2" rc
    soa_with_lock brain "$(_bsave_wait)" _bsave_save_locked "$dir" "$desc"
    rc=$?
    case "$rc" in
        0) ;;
        75) _bsave_err 'The brain is busy (something else is saving it). Nothing was saved. Run soa save again in a moment.'; return 75 ;;
        *) return "$rc" ;;
    esac
    _bsave_send "$dir"
    rc=$?
    _bsave_report "$rc"
    rc=$?
    if [ "$rc" -eq 0 ] && [ "${#BSAVE_BOTH[@]}" -gt 0 ]; then
        _bsave_out 'These notes were changed in both places and joined automatically:'
        brain_join_list _bsave_out '  ' "${BSAVE_BOTH[@]}"
        _bsave_out 'Read them again.'
    fi
    [ -z "${BSAVE_ATTRS:-}" ] || _bsave_out "$(BJOIN_ATTRS_KEPT="$BSAVE_ATTRS" bjoin_attrs_line)"
    return "$rc"
}

soa_save_main() {
    local dir desc='' join=0 stop=0
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --join) join=1 ;;
            --stop) stop=1 ;;
            -h|--help) _bsave_usage; return 0 ;;
            --) shift; [ "$#" -le 1 ] || { _bsave_usage; return 2; }; desc="${1:-}"; break ;;
            -*) _bsave_usage; return 2 ;;
            *) [ -z "$desc" ] || { _bsave_usage; return 2; }; desc="$1" ;;
        esac
        shift
    done
    if [ "$stop" = 1 ] && [ "$join" = 0 ]; then _bsave_usage; return 2; fi
    if [ "$join" = 1 ] && [ -n "$desc" ]; then _bsave_usage; return 2; fi
    if ! dir="$(_bsave_brain)"; then brain_gone_say; return 1; fi
    if [ ! -d "$dir" ] || ! _brain_is_repo "$dir"; then
        _bsave_err 'This brain is not ready for saving yet. The person can set it up in Settings, Brain.'
        return 1
    fi
    if [ "$stop" = 1 ]; then bsave_join_stop "$dir"; return $?; fi
    if [ "$join" = 1 ]; then bsave_join_start "$dir"; return $?; fi
    _bsave_run "$dir" "$(_bsave_clean_desc "$desc")"
}
