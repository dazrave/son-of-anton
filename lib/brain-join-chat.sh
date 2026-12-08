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
        _bsave_err "A bringing-together was started outside $(soa_name), so it was left alone and nothing was saved. Tell the person."
        return 1
    fi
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
    rm -f -- "$(_bjoin_chat_mark "$dir")"
    return 0
}

# ---- soa save --join -------------------------------------------------------------

_bjchat_start_locked() {
    local dir="$1" tip="$BRAIN_JOIN_TIP" head base mark sig='' p rc
    brain_join_recover "$dir"
    if brain_join_chat_open "$dir"; then _bjchat_files "$dir"; _bjchat_say_marked "${BJCHAT_FILES[@]}"; return 6; fi
    if _brain_midway "$dir"; then
        _bsave_err "Something else (not $(soa_name)) left a change to the brain half finished, so nothing was done. Tell the person."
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
    trap 'sig=INT' INT
    trap 'sig=TERM' TERM
    trap 'sig=HUP' HUP
    mark="$(_bjoin_chat_mark "$dir")" || { trap - INT TERM HUP; return 1; }
    printf '%s\n%s\n' "$head" "$tip" >"$mark" || { trap - INT TERM HUP; return 1; }
    _bjoin_shielded -C "$dir" merge --no-ff --no-edit --no-verify --no-overwrite-ignore --no-gpg-sign \
        --no-rerere-autoupdate --quiet -m "$BRAIN_JOIN_MSG" "$tip"
    BJCHAT_FILES=()
    if _bjoin_has_merge "$dir"; then
        while IFS= read -r -d '' p; do
            case "$p" in *$'\n'*) sig=odd ;; *) BJCHAT_FILES+=("$p"); printf '%s\n' "$p" >>"$mark" ;; esac
        done < <(brain_git -C "$dir" diff --name-only -z --diff-filter=U 2>/dev/null)
        if [ -n "$sig" ]; then _bjoin_shielded -C "$dir" merge --abort; rm -f -- "$mark"; fi
    else
        rm -f -- "$mark"
    fi
    trap - INT TERM HUP
    BRAIN_JOIN_SIGNAL=''
    case "$sig" in INT|TERM|HUP) BRAIN_JOIN_SIGNAL="$sig" ;; esac
    _bjchat_start_said "$dir" "$head" "$sig"
}

# What soa save --join says once git is done.
_bjchat_start_said() {
    local dir="$1" head="$2" sig="$3"
    if _bjoin_has_merge "$dir"; then _bjchat_say_marked "${BJCHAT_FILES[@]}"; return 6; fi
    if [ -n "$sig" ] && [ "$(brain_git -C "$dir" rev-parse -q --verify HEAD)" = "$head" ]; then
        _bsave_err 'Stopped. Everything is back as it was.'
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
    soa_with_lock brain "${SOA_SAVE_LOCK_WAIT:-20}" _bjchat_start_locked "$dir"
    rc=$?
    [ "$rc" -ne 75 ] || _bsave_err 'The brain is busy (something else is saving it). Nothing was changed. Run soa save --join again in a moment.'
    brain_join_after_signal
    return "$rc"
}

# ---- soa save --join --stop --------------------------------------------------------

_bjchat_stop_locked() {
    local dir="$1"
    if _bjchat_read_mark "$dir"; then
        _bjoin_shielded -C "$dir" merge --abort
        if _bjoin_has_merge "$dir" || [ "$(brain_git -C "$dir" rev-parse -q --verify HEAD)" != "$BJCHAT_HEAD" ]; then
            _bsave_err 'It could not be put back as it was. Tell the person.'
            return 1
        fi
        rm -f -- "$(_bjoin_chat_mark "$dir")"
        _bsave_out 'Stopped. Everything is back as it was before soa save --join. Edits made to the marked notes since then are gone.'
        return 0
    fi
    if _bjoin_has_merge "$dir"; then
        _bsave_err "That was started outside $(soa_name), so it was left alone. Tell the person."
        return 1
    fi
    rm -f -- "$(_bjoin_chat_mark "$dir")" 2>/dev/null
    _bsave_out 'There is nothing to stop.'
    return 0
}

bsave_join_stop() {
    local rc
    soa_with_lock brain "${SOA_SAVE_LOCK_WAIT:-20}" _bjchat_stop_locked "$1"
    rc=$?
    [ "$rc" -ne 75 ] || _bsave_err 'The brain is busy (something else is saving it). Nothing was changed. Run it again in a moment.'
    return "$rc"
}
