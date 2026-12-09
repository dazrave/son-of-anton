#!/usr/bin/env bash
# Bringing notes together by hand, from a chat (A22 item 3), when the same
# note was changed in two places:
#   soa save --join          start; stop with the notes in question marked
#   (the AI edits them so both sets of changes are kept)
#   soa save "..."           finish (brain-cmd.sh calls _bsave_finish_join)
#   soa save --join --stop   give up and put everything back
# The join is marked as the chat's own (soa-join-chat in the git folder:
# the commit before, the online save, then the notes in question, one per
# line), so the launcher's start-up update and Save my notes leave it alone
# and say so, and nothing else's half-done work is ever finished or stopped.

# A note still has the lines git puts around the two versions.
_BJCHAT_MARKS='^(<<<<<<<|>>>>>>>|\|\|\|\|\|\|\|)( |$)'

# What soa save says after brain_join_recover, on every route.
_bsave_say_recovered() {
    local line
    line="$(brain_join_recovered_line)"
    [ -z "$line" ] || _bsave_err "$line"
    if brain_join_recovered_open; then _bjchat_say_both; fi
    return 0
}

# The notes kept both ways (bjoin_settle), and where edited copies went.
_bjchat_say_both() {
    local l
    [ "${#BJOIN_BOTH_LINES[@]}" -gt 0 ] || return 0
    _bsave_err 'Some notes could not be joined line by line, so both versions were kept:'
    for l in "${BJOIN_BOTH_LINES[@]}"; do _bsave_note "$l"; done
    [ -z "${BRAIN_KEPT_DIR:-}" ] || _bsave_err "Copies of notes that were edited are kept in $BRAIN_KEPT_DIR"
}

_bjchat_say_marked() {
    _bsave_err 'The same note was changed in two places. These notes are now marked:'
    brain_join_list _bsave_note '' "$@"
    _bsave_err 'In each one, the two versions sit between a line starting <<<<<<< and a line starting >>>>>>>, split by a line of =======.'
    _bsave_err 'Edit each note so that both sets of changes are kept, and take those marker lines out. Ask the person before leaving anything out.'
    _bsave_err 'Then run: soa save "brought notes together"'
    _bsave_err 'To give up and put everything back as it was: soa save --join --stop'
}

# BJCHAT_FILES = the notes in question: those named in the marker and those
# git still holds as unresolved. Only plain relative paths are kept.
_bjchat_files() {
    local dir="$1" mark p n=0
    local -A seen=()
    BJCHAT_FILES=()
    mark="$(_bjoin_chat_mark "$dir")" || return 1
    while IFS= read -r p; do
        n=$((n + 1))
        [ "$n" -gt 2 ] || continue
        _normal_rel_ok "$p" && [ -z "${seen[$p]+x}" ] && { seen["$p"]=1; BJCHAT_FILES+=("$p"); }
    done <"$mark"
    while IFS= read -r -d '' p; do
        _normal_rel_ok "$p" && [ -z "${seen[$p]+x}" ] && { seen["$p"]=1; BJCHAT_FILES+=("$p"); }
    done < <(brain_git -C "$dir" diff --name-only -z --diff-filter=U 2>/dev/null)
}

# The marker's commit-before and online save: BJCHAT_HEAD, BJCHAT_TIP.
_bjchat_read_mark() {
    local mark
    mark="$(_bjoin_chat_mark "$1")" && [ -f "$mark" ] || return 1
    { IFS= read -r BJCHAT_HEAD; IFS= read -r BJCHAT_TIP; } <"$mark"
    [ "$(brain_git -C "$1" rev-parse -q --verify MERGE_HEAD 2>/dev/null)" = "$BJCHAT_TIP" ]
}

# ---- finishing (from soa save, under the lock) ---------------------------------

_bsave_finish_join() {
    local dir="$1" p
    local -a marked=() private=()
    if ! _bjchat_read_mark "$dir"; then
        _bsave_err 'A bringing-together was started by another tool, so it was left alone and nothing was saved. Tell the person.'
        return 1
    fi
    # A join cut short before it was settled (a kill during soa save --join):
    # settle it now, the same way, before anything is saved.
    if ! bjoin_open_settled "$dir"; then
        if ! bjoin_finish_open "$dir" "$BJCHAT_HEAD" "$BJCHAT_TIP"; then
            _bsave_err 'The notes could not be brought together just now, so nothing was saved. Tell the person.'
            return 1
        fi
        _bjchat_say_both
    fi
    _bjchat_restore_beside "$dir"
    _bjchat_files "$dir"
    for p in "${BJCHAT_FILES[@]}"; do
        [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ] && grep -qaE -e "$_BJCHAT_MARKS" -- "$dir/$p" 2>/dev/null && marked+=("$p")
    done
    if [ "${#marked[@]}" -gt 0 ]; then
        _bsave_err 'Nothing was saved: these notes still have the marker lines in them:'
        brain_join_list _bsave_note '' "${marked[@]}"
        _bsave_err 'Edit them so both sets of changes are kept, take the marker lines out, then run soa save again.'
        return 6
    fi
    for p in "${BJCHAT_FILES[@]}"; do
        if _brain_secret_name "$p" || { [ -f "$dir/$p" ] && _brain_looks_secret "$dir/$p"; }; then private+=("$p"); fi
    done
    [ "${#private[@]}" -eq 0 ] || { _bsave_refuse_private "$dir" "${private[@]}"; return 4; }
    for p in "${BJCHAT_FILES[@]}"; do
        if [ -e "$dir/$p" ] || [ -L "$dir/$p" ]; then
            brain_git -C "$dir" --literal-pathspecs add -- "$p" >/dev/null 2>&1 || { _bsave_err 'The notes could not be saved just now.'; return 1; }
        else
            brain_git -C "$dir" --literal-pathspecs rm --cached --quiet --ignore-unmatch -- "$p" >/dev/null 2>&1
        fi
    done
    if ! brain_git -C "$dir" commit --no-verify --no-edit --quiet -m "$BRAIN_JOIN_MSG" >/dev/null 2>&1; then
        _bsave_err 'The notes could not be saved just now (check the name and email in Settings, GitHub sign-in).'
        return 1
    fi
    rm -f -- "$(_bjoin_chat_mark "$dir")" "$(_bjoin_gitpath "$dir" soa-join-before)"
    return 0
}

# A file the join wrote beside a note ("NAME (from GitHub, DATE).EXT") that is
# listed in the chat's marker, still in the index, and gone from disk is
# written back from the index: no later step may save its removal.
_bjchat_restore_beside() {
    local dir="$1" mark n=0 p
    mark="$(_bjoin_chat_mark "$dir")" && [ -f "$mark" ] || return 0
    while IFS= read -r p; do
        n=$((n + 1)); [ "$n" -gt 2 ] || continue
        case "$p" in *' (from GitHub, '*) ;; *) continue ;; esac
        _normal_rel_ok "$p" || continue
        [ -e "$dir/$p" ] || [ -L "$dir/$p" ] && continue
        [ -n "$(brain_git -C "$dir" --literal-pathspecs ls-files -- "$p" 2>/dev/null)" ] || continue
        brain_git -C "$dir" --literal-pathspecs checkout-index -f -- "$p" >/dev/null 2>&1
    done <"$mark"
}

# ---- soa save --join -------------------------------------------------------------

_bjchat_start_locked() {
    local dir="$1" tip="$BRAIN_JOIN_TIP" head base mark before sig='' rc
    brain_join_recover "$dir"
    _bsave_say_recovered
    if brain_join_chat_open "$dir"; then _bjchat_open_said "$dir"; return $?; fi
    if _brain_midway "$dir"; then
        _bsave_err 'Another tool left a change to the brain half finished, so nothing was done. Tell the person.'
        return 1
    fi
    head="$(brain_git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null)" || return 1
    if [ -z "$tip" ] || [ "$tip" = "$head" ] || brain_git -C "$dir" merge-base --is-ancestor "$tip" "$head" 2>/dev/null; then
        _bsave_out 'Nothing to bring together: the notes here already hold everything on GitHub.'
        return 0
    fi
    base="$(brain_git -C "$dir" merge-base "$head" "$tip" 2>/dev/null)" || { _bsave_err 'The notes could not be brought together just now. Nothing was changed.'; return 1; }
    if [ "$base" = "$head" ]; then
        brain_join_locked "$dir"
        rc=$?
        [ "$rc" -eq 0 ] && { _bsave_out "Brought in $BRAIN_JOIN_THEIRS update(s) from GitHub. There was nothing to bring together by hand."; return 0; }
        _bsave_err 'The newer notes from GitHub could not be brought in just now. Nothing was changed.'
        return 1
    fi
    if ! brain_git -C "$dir" diff --cached --quiet --ignore-submodules=none 2>/dev/null; then
        _bsave_err 'Some changes are already lined up to be saved by another tool, so nothing was done. Tell the person.'
        return 1
    fi
    if _bjoin_in_the_way "$dir" "$base" "$tip"; then
        _bsave_err 'Save your notes first (soa save "..."). These files have changes here that are not saved, and newer versions on GitHub:'
        brain_join_list _bsave_note '' "${BRAIN_JOIN_FILES[@]}"
        return 1
    fi
    bjoin_write_attrs "$dir" || { _bsave_err 'The notes could not be brought together just now. Nothing was changed.'; return 1; }
    trap 'sig=INT' INT
    trap 'sig=TERM' TERM
    trap 'sig=HUP' HUP
    mark="$(_bjoin_chat_mark "$dir")" || { trap - INT TERM HUP; return 1; }
    before="$(_bjoin_gitpath "$dir" soa-join-before)" || { trap - INT TERM HUP; return 1; }
    _bjoin_print "$dir" >"$before" 2>/dev/null || { trap - INT TERM HUP; return 1; }
    printf '%s\n%s\n' "$head" "$tip" >"$mark" || { trap - INT TERM HUP; return 1; }
    _bjoin_same_clear "$dir" "$tip"
    _bjoin_shielded -C "$dir" merge --no-ff --no-edit --no-verify --no-overwrite-ignore --no-gpg-sign \
        --no-rerere-autoupdate --quiet -m "$BRAIN_JOIN_MSG" "$tip"
    BJCHAT_FILES=() BJOIN_BOTH_LINES=() BJOIN_TEXT=()
    if _bjoin_has_merge "$dir"; then
        if ! bjoin_finish_open "$dir" "$head" "$tip"; then
            sig=odd
            _bjoin_shielded -C "$dir" merge --abort
            rm -f -- "$mark" "$(_bjoin_plan_file "$dir")"
        fi
        BJCHAT_FILES=("${BJOIN_TEXT[@]}")
    else
        rm -f -- "$mark" "$before"
    fi
    _bjoin_same_back "$dir" "$tip"
    trap - INT TERM HUP
    BRAIN_JOIN_SIGNAL=''
    case "$sig" in INT|TERM|HUP) BRAIN_JOIN_SIGNAL="$sig" ;; esac
    _bjchat_start_said "$dir" "$head" "$sig"
}

# Is the brain exactly as it was just before soa save --join (the same
# fingerprint the automatic join uses, taken before git ran)? The record is
# used once.
_bjchat_back_as_before() {
    local f want=''
    f="$(_bjoin_gitpath "$1" soa-join-before)" || return 1
    [ -f "$f" ] && IFS= read -r want <"$f"
    rm -f -- "$f"
    [ -n "$want" ] && [ "$(_bjoin_print "$1")" = "$want" ]
}

# Are these paths exactly as in the last save (in the index and on disk,
# nothing extra)? Checked after a stop puts them back.
_bjchat_paths_as_saved() {
    local dir="$1" out
    shift
    [ "$#" -gt 0 ] || return 0
    out="$(brain_git -C "$dir" --literal-pathspecs status --porcelain=v1 -z --no-renames --untracked-files=all -- "$@" 2>/dev/null)" || return 1
    [ -z "$out" ]
}

# Every name can go in the marker (one per line).
_bjchat_list_ok() { local p; for p in "$@"; do case "$p" in *$'\n'*) return 1 ;; esac; done; return 0; }

# A chat's join is already open: say what is still to do.
_bjchat_open_said() {
    local dir="$1" p
    local -a marked=()
    _bjchat_files "$dir"
    for p in "${BJCHAT_FILES[@]}"; do
        [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ] && grep -qaE -e "$_BJCHAT_MARKS" -- "$dir/$p" 2>/dev/null && marked+=("$p")
    done
    if [ "${#marked[@]}" -gt 0 ]; then _bjchat_say_marked "${marked[@]}"; return 6; fi
    _bsave_out 'The notes are brought together and no marker lines are left. Run soa save "brought notes together" to save and send them.'
    return 0
}

# What soa save --join says once git is done.
_bjchat_start_said() {
    local dir="$1" head="$2" sig="$3" line
    line="$(bjoin_attrs_line)"
    [ -z "$line" ] || _bsave_err "$line"
    if _bjoin_has_merge "$dir"; then
        _bjchat_say_both
        if [ "${#BJCHAT_FILES[@]}" -gt 0 ]; then _bjchat_say_marked "${BJCHAT_FILES[@]}"; return 6; fi
        _bsave_out 'Nothing needs editing by hand. Run soa save "brought notes together" to save and send them.'
        return 0
    fi
    if [ -n "$sig" ] && [ "$(brain_git -C "$dir" rev-parse -q --verify HEAD)" = "$head" ]; then
        if _bjchat_back_as_before "$dir"; then
            _bsave_err 'Stopped. Everything is back as it was.'
        else
            [ -z "${BRAIN_KEPT_DIR:-}" ] || _bsave_err "Copies of notes that were edited are kept in $BRAIN_KEPT_DIR"
            _bsave_err 'Stopped part way, and I could not prove that everything is back as it was. Tell the person.'
        fi
        return 1
    fi
    if [ "$(brain_git -C "$dir" rev-parse -q --verify HEAD)" != "$head" ]; then
        _bsave_out 'Brought together with no notes to edit by hand. Run soa save "brought notes together" to send them.'
        return 0
    fi
    _bsave_err 'The notes could not be brought together just now. Nothing was changed.'
    return 1
}

bsave_join_start() {
    local dir="$1" rc
    if ! brain_join_target "$dir"; then
        _bsave_err 'This brain has no single online copy to bring together with. Tell the person.'
        return 1
    fi
    BRAIN_JOIN_TIP=''
    brain_join_fetch "$dir" || { _bsave_err 'GitHub could not be reached just now. Nothing was changed. Try again in a moment.'; return 1; }
    soa_with_lock brain "$(_bsave_wait)" _bjchat_start_locked "$dir"
    rc=$?
    [ "$rc" -ne 75 ] || _bsave_err 'The brain is busy (something else is saving it). Nothing was changed. Run soa save --join again in a moment.'
    brain_join_after_signal
    return "$rc"
}

# ---- soa save --join --stop --------------------------------------------------------

# The files a stop puts back: every one whose saved-to-be version differs
# from the commit before (the join's own changes and the notes in question).
_bjchat_stop_paths() {
    local dir="$1" p
    local -A seen=()
    BJCHAT_STOP=()
    _bjchat_files "$dir"
    while IFS= read -r -d '' p; do
        [ -n "${seen[$p]+x}" ] || { seen["$p"]=1; BJCHAT_STOP+=("$p"); }
    done < <(brain_git -C "$dir" diff --cached --name-only -z --no-renames HEAD -- 2>/dev/null
             brain_git -C "$dir" diff --name-only -z --diff-filter=U 2>/dev/null
             for p in "${BJCHAT_FILES[@]}"; do printf '%s\0' "$p"; done
             for p in "${BJCHAT_FILES[@]}"; do brain_git -C "$dir" --literal-pathspecs ls-files -z -- "$p" 2>/dev/null; done)
}

_bjchat_stop_locked() {
    local dir="$1" p
    local -a edited=()
    brain_join_recover "$dir"
    _bsave_say_recovered
    if _bjchat_read_mark "$dir"; then
        _bjchat_stop_paths "$dir"
        for p in "${BJCHAT_STOP[@]}"; do
            [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ] || continue
            _bjoin_known_content "$dir" "$BJCHAT_HEAD" "$BJCHAT_TIP" "$p" "$p" || edited+=("$p")
        done
        if ! brain_keep_copy "$dir" "${edited[@]}"; then
            _bsave_err 'Nothing was stopped: a copy of the edited notes could not be kept. Tell the person.'
            return 1
        fi
        for p in "${BJCHAT_STOP[@]}"; do
            if [ -n "$(_bjoin_entry "$dir" "$BJCHAT_HEAD" "$p")" ]; then
                brain_git -C "$dir" --literal-pathspecs checkout -q "$BJCHAT_HEAD" -- "$p" >/dev/null 2>&1
            else
                brain_git -C "$dir" --literal-pathspecs rm -r --cached -q --ignore-unmatch -- "$p" >/dev/null 2>&1
                if [ -f "$dir/$p" ] || [ -L "$dir/$p" ]; then rm -f -- "$dir/$p" 2>/dev/null; fi
            fi
        done
        _bjoin_shielded -C "$dir" merge --abort
        rm -f -- "$(_bjoin_plan_file "$dir")"
        if _bjoin_has_merge "$dir" || [ "$(brain_git -C "$dir" rev-parse -q --verify HEAD)" != "$BJCHAT_HEAD" ] \
            || ! _bjchat_paths_as_saved "$dir" "${BJCHAT_STOP[@]}"; then
            [ -z "$BRAIN_KEPT_DIR" ] || _bsave_err "Copies of the notes edited since soa save --join are kept in $BRAIN_KEPT_DIR"
            _bsave_err 'It could not be put back as it was. Tell the person.'
            return 1
        fi
        rm -f -- "$(_bjoin_chat_mark "$dir")"
        [ -z "$BRAIN_KEPT_DIR" ] || _bsave_out "Copies of the notes edited since soa save --join are kept in $BRAIN_KEPT_DIR"
        if _bjchat_back_as_before "$dir"; then
            _bsave_out 'Stopped. Everything is back as it was before soa save --join.'
        else
            _bsave_out 'Stopped. The notes in question are back as they were in the last save.'
        fi
        return 0
    fi
    if _bjoin_has_merge "$dir"; then
        _bsave_err 'That was started by another tool, so it was left alone. Tell the person.'
        return 1
    fi
    rm -f -- "$(_bjoin_chat_mark "$dir")" 2>/dev/null
    _bsave_out 'There is nothing to stop.'
    return 0
}

bsave_join_stop() {
    local rc
    soa_with_lock brain "$(_bsave_wait)" _bjchat_stop_locked "$1"
    rc=$?
    [ "$rc" -ne 75 ] || _bsave_err 'The brain is busy (something else is saving it). Nothing was changed. Run it again in a moment.'
    return "$rc"
}
