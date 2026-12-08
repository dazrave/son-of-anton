#!/usr/bin/env bash
# Bringing notes together (A22): the brain on this computer and its online
# copy both got something new (a message sent online, a save made here). One
# function, brain_join_locked, puts them together under lock `brain`, after
# the newest save at the CHECKED address has been fetched (brain_join_fetch,
# no lock needed: it only stores objects, no ref and no FETCH_HEAD).
#
#   same, or only this computer is ahead: nothing to do
#   only the online copy is ahead:        fast-forward
#   both are new:                         a real join (git merge --no-ff)
#
# Rules this file keeps:
#  - every git call goes through brain_git (hooks, submodules, tidy-ups off)
#  - nothing that is not saved is ever overwritten: if GitHub has a newer
#    version of a file that has unsaved changes here, nothing is done
#  - if the same note was changed in both places the join is called off at
#    once and it is proved that nothing changed (same HEAD, same index, same
#    working files); a join is never left half done, even on Ctrl+C: Ctrl+C
#    waits until git is finished, then everything is put back. A join cut
#    short by a hard kill leaves a marker, and the next run puts it back.
#  - a join a chat started on purpose (soa save --join) is left alone; it has
#    its own marker and is finished or stopped by soa save.

BRAIN_JOIN_MSG='Bring together notes from two places'
BRAIN_JOIN_RECOVERED_LINE='An earlier try at bringing your notes together was cut short. I put everything back as it was.'
BRAIN_JOIN_OPEN_LINE='An earlier try at bringing your notes together was cut short, and notes were changed since, so I left them as they are.'
BRAIN_JOIN_UNSURE_LINE='An earlier try at bringing your notes together was cut short. I could not tell whether notes were changed since, so I left them as they are.'

# brain_join_recovered_line: the ONE place that words what brain_join_recover
# just did (BRAIN_JOIN_RECOVERED): 1 = undone after the fingerprint matched,
# open = left open because notes changed, unsure = left open because no
# fingerprint was written. Prints nothing when there was nothing to recover.
brain_join_recovered_line() {
    case "${BRAIN_JOIN_RECOVERED:-}" in
        1) printf '%s\n' "$BRAIN_JOIN_RECOVERED_LINE" ;;
        open) printf '%s\n' "$BRAIN_JOIN_OPEN_LINE" ;;
        unsure) printf '%s\n' "$BRAIN_JOIN_UNSURE_LINE" ;;
    esac
}

# brain_join_recovered_open: did the recovery leave a join open (for a chat)?
brain_join_recovered_open() { case "${BRAIN_JOIN_RECOVERED:-}" in open | unsure) return 0 ;; esac; return 1; }

# A file in the brain's git folder (works for linked worktrees too).
_bjoin_gitpath() {
    local x
    x="$(brain_git -C "$1" rev-parse --git-path "$2" 2>/dev/null)" || return 1
    case "$x" in /*) ;; *) x="$1/$x" ;; esac
    printf '%s\n' "$x"
}
_bjoin_auto_mark() { _bjoin_gitpath "$1" soa-join-auto; }
_bjoin_chat_mark() { _bjoin_gitpath "$1" soa-join-chat; }
_bjoin_has_merge() { local m; m="$(_bjoin_gitpath "$1" MERGE_HEAD)" && [ -e "$m" ]; }

# 0 = a join started by `soa save --join` is waiting to be finished.
brain_join_chat_open() {
    local m
    m="$(_bjoin_chat_mark "$1")" || return 1
    [ -f "$m" ] && _bjoin_has_merge "$1"
}

# Work out the checked address and branch (never asking anything): sets the
# BRAIN_DEST_* values. 0 = ready, 1 = nowhere (BRAIN_DEST_WHY), 2 = more than
# one saved place and none is followed (the person would have to choose).
brain_join_target() {
    local dir="$1" rc
    _brain_dest_choose "$dir"
    rc=$?
    [ "$rc" -eq 0 ] || return "$rc"
    case "$BRAIN_DEST_REMOTE" in -*) BRAIN_DEST_WHY=concrete; return 1 ;; esac
    brain_git check-ref-format "refs/heads/$BRAIN_DEST_BRANCH" 2>/dev/null || { BRAIN_DEST_WHY=branch; return 1; }
    _brain_single_push_url "$dir" "$BRAIN_DEST_REMOTE"
}

# Network part (no lock): BRAIN_JOIN_TIP = the newest save at the checked
# address, here on this computer (empty when the branch is not online yet).
# 0 = known, 1 = could not reach it, or the answer did not make sense.
brain_join_fetch() {
    local dir="$1" tip try
    BRAIN_JOIN_TIP=''
    for try in 1 2; do
        tip="$(_brain_remote_tip "$dir")" || return 1
        [ -n "$tip" ] || return 0
        if _brain_fetch_tip "$dir" "$tip"; then BRAIN_JOIN_TIP="$tip"; return 0; fi
    done
    return 1
}

# Everything "nothing here was changed" covers: HEAD, the index entries, and
# every changed or new file with its content.
_bjoin_snap() {
    local dir="$1" rec p
    brain_git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null
    brain_git -C "$dir" ls-files -s -z 2>/dev/null | cksum
    while IFS= read -r -d '' rec; do
        p="${rec:3}"
        printf '%s\n' "$rec"
        if [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ]; then brain_git -C "$dir" hash-object --no-filters -- "$p" 2>/dev/null; fi
    done < <(brain_git -C "$dir" --literal-pathspecs status --porcelain=v1 -z --no-renames --untracked-files=all --ignore-submodules=none 2>/dev/null)
}

# Run git for a join in its own process group, so Ctrl+C at the keyboard goes
# to the launcher (which then puts things back) and never stops git half way.
_bjoin_shielded() {
    local pid rc had_m=0
    [[ "$-" == *m* ]] && had_m=1
    set -m
    brain_git "$@" </dev/null >/dev/null 2>&1 &
    pid=$!
    [ "$had_m" = 1 ] || set +m
    while :; do
        { wait "$pid"; rc=$?; } 2>/dev/null
        kill -0 "$pid" 2>/dev/null || break
    done
    return "$rc"
}

# BRAIN_JOIN_FILES = paths in LIST (NUL separated, from git) that are also in
# the changed-or-new list of this computer. Status 0 when there are any.
_bjoin_in_the_way() {
    local dir="$1" base="$2" tip="$3" rec p
    local -A dirty=()
    BRAIN_JOIN_FILES=() BJOIN_SAME=()
    while IFS= read -r -d '' rec; do
        p="${rec:3}"
        # A new file here that is byte for byte the one arriving is the same file.
        if [ "${rec:0:2}" = '??' ] && _bjoin_same_as "$dir" "$tip" "$p"; then BJOIN_SAME+=("$p"); continue; fi
        dirty["$p"]=1
    done < <(brain_git -C "$dir" status --porcelain=v1 -z --no-renames --untracked-files=all 2>/dev/null)
    while IFS= read -r -d '' p; do
        [ -n "${dirty[$p]+x}" ] && BRAIN_JOIN_FILES+=("$p")
    done < <(brain_git -C "$dir" diff --name-only -z --no-renames "$base" "$tip" -- 2>/dev/null)
    [ "${#BRAIN_JOIN_FILES[@]}" -gt 0 ]
}

# Is the untracked file P here exactly the plain file P in TIP?
_bjoin_same_as() {
    local dir="$1" tip="$2" p="$3" e
    [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ] || return 1
    e="$(_bjoin_entry "$dir" "$tip" "$p")" || return 1
    _bjoin_is_textmode "${e%% *}" || return 1
    [ "${e##* }" = "$(brain_git -C "$dir" hash-object --no-filters -- "$p" 2>/dev/null)" ]
}

# Those same files are taken out of git's way just before it starts, and put
# back (from the saved copy, which is the same) if they are not there after.
_bjoin_same_clear() { local p; for p in "${BJOIN_SAME[@]}"; do _bjoin_same_as "$1" "$2" "$p" && rm -f -- "$1/$p"; done; }
_bjoin_same_back() {
    local dir="$1" tip="$2" p
    for p in "${BJOIN_SAME[@]}"; do
        [ -e "$dir/$p" ] || [ -L "$dir/$p" ] || brain_git -C "$dir" cat-file blob "$tip:$p" >"$dir/$p" 2>/dev/null
    done
}

# Notes changed on both sides that git joined line by line: BRAIN_JOIN_BOTH.
_bjoin_both_changed() {
    local dir="$1" base="$2" head="$3" tip="$4" p
    local -A ours=()
    BRAIN_JOIN_BOTH=()
    while IFS= read -r -d '' p; do ours["$p"]=1; done < <(brain_git -C "$dir" diff --name-only -z --no-renames "$base" "$head" -- 2>/dev/null)
    while IFS= read -r -d '' p; do [ -n "${ours[$p]+x}" ] && BRAIN_JOIN_BOTH+=("$p"); done \
        < <(brain_git -C "$dir" diff --name-only -z --no-renames "$base" "$tip" -- 2>/dev/null)
}

# Keep what this computer knows about the online copy in step, as a normal
# download would (only when the remote's own address is the checked one).
_bjoin_note_tip() {
    local dir="$1" tip="$2" fetch tracking
    [ -n "$tip" ] || return 0
    tracking="refs/remotes/$BRAIN_DEST_REMOTE/$BRAIN_DEST_BRANCH"
    fetch="$(brain_git -C "$dir" config --get "remote.$BRAIN_DEST_REMOTE.url" 2>/dev/null)"
    [ "$fetch" = "$BRAIN_DEST_RAW" ] && brain_git check-ref-format "$tracking" 2>/dev/null || return 0
    brain_git -C "$dir" update-ref --no-deref "$tracking" "$tip" >/dev/null 2>&1
}

# A fingerprint of everything a join is responsible for (see _bjoin_snap).
_bjoin_print() { _bjoin_snap "$1" | cksum; }

# A join the launcher started and that was cut short by a hard kill. Its
# marker holds the commit before, the online save, and (once git had
# stopped) a fingerprint of what git left. Only when everything is exactly as
# git left it is the join undone (BRAIN_JOIN_RECOVERED=1). If anything was
# edited since, or the fingerprint was never written, nothing is undone: it
# becomes a join waiting in a chat, as soa save --join leaves one
# (BRAIN_JOIN_RECOVERED=open). A join that is not exactly that one is left alone.
brain_join_recover() {
    local dir="$1" mark head='' tip='' print='' mh cmark
    BRAIN_JOIN_RECOVERED=''
    mark="$(_bjoin_auto_mark "$dir")" || return 0
    [ -f "$mark" ] || return 0
    { IFS= read -r head; IFS= read -r tip; IFS= read -r print; } <"$mark"
    if _bjoin_has_merge "$dir"; then
        mh="$(brain_git -C "$dir" rev-parse -q --verify MERGE_HEAD 2>/dev/null)"
        if [ -n "$tip" ] && [ "$mh" = "$tip" ] && [ "$(brain_git -C "$dir" rev-parse -q --verify HEAD)" = "$head" ]; then
            if [ -n "$print" ] && [ "$(_bjoin_print "$dir")" = "$print" ]; then
                _bjoin_shielded -C "$dir" merge --abort
                BRAIN_JOIN_RECOVERED=1
            else
                bjoin_finish_open "$dir" "$head" "$tip" || return 0
                BRAIN_JOIN_RECOVERED=open
                [ -n "$print" ] || BRAIN_JOIN_RECOVERED=unsure
            fi
        fi
    fi
    rm -f -- "$mark"
    return 0
}

# The real join. 0 = joined, 4 = the same note was changed in both places
# (called off, nothing changed), 5 = it did not work (BRAIN_JOIN_WHY = same
# when nothing changed, notsame when that could not be proved, cut when Ctrl+C
# came and everything was put back). BRAIN_JOIN_FILES = the notes in question.
_bjoin_merge() {
    local dir="$1" head="$2" tip="$3" mark before after sig='' p
    trap 'sig=INT' INT
    trap 'sig=TERM' TERM
    trap 'sig=HUP' HUP
    if ! mark="$(_bjoin_auto_mark "$dir")" || ! printf '%s\n%s\n' "$head" "$tip" >"$mark"; then
        trap - INT TERM HUP
        return 5
    fi
    before="$(_bjoin_snap "$dir")"
    _bjoin_same_clear "$dir" "$tip"
    _bjoin_shielded -C "$dir" merge --no-ff --no-edit --no-verify --no-overwrite-ignore --no-gpg-sign \
        --no-rerere-autoupdate --quiet -m "$BRAIN_JOIN_MSG" "$tip"
    BRAIN_JOIN_FILES=()
    if _bjoin_has_merge "$dir"; then
        printf '%s\n' "$(_bjoin_print "$dir")" >>"$mark"
        _bjoin_roots "$dir" "$head" "$tip"
        BRAIN_JOIN_FILES=("${BJOIN_ROOTS[@]}")
        _bjoin_shielded -C "$dir" merge --abort
    fi
    _bjoin_same_back "$dir" "$tip"
    trap - INT TERM HUP
    rm -f -- "$mark"
    BRAIN_JOIN_SIGNAL="$sig"
    if [ "$(brain_git -C "$dir" rev-parse -q --verify HEAD)" != "$head" ]; then
        _bjoin_is_join "$dir" "$head" "$tip" && return 0
        BRAIN_JOIN_WHY=notsame
        return 5
    fi
    after="$(_bjoin_snap "$dir")"
    if [ "$after" != "$before" ]; then BRAIN_JOIN_WHY=notsame; return 5; fi
    [ -z "$sig" ] || { BRAIN_JOIN_WHY='cut'; return 5; }
    [ "${#BRAIN_JOIN_FILES[@]}" -gt 0 ] && return 4
    BRAIN_JOIN_WHY=same
    return 5
}

# Is HEAD the join of HEAD-before and TIP, made just now?
_bjoin_is_join() {
    local self p1 p2 extra
    read -r self p1 p2 extra < <(brain_git -C "$1" rev-list --parents -n 1 HEAD -- 2>/dev/null)
    [ -n "$self" ] && [ "$p1" = "$2" ] && [ "$p2" = "$3" ] && [ -z "$extra" ]
}

# brain_join_locked DIR: under lock `brain`, with BRAIN_JOIN_TIP from
# brain_join_fetch and BRAIN_DEST_* from brain_join_target. Sets
# BRAIN_JOIN_DID (none, ff, join), BRAIN_JOIN_THEIRS and BRAIN_JOIN_OURS (how
# many saves came from each side). Status:
#   0 done (or nothing to do)       3 unsaved changes are in the way (or
#   4 the same note was changed       something is lined up to be saved:
#     in two places                   BRAIN_JOIN_WHY = unsaved or staged)
#   5 it did not work               6 a chat's join is waiting to be finished
#   7 a join or similar was started by another tool and is half done
# BRAIN_JOIN_FILES names the notes for 3 and 4.
brain_join_locked() {
    local dir="$1" tip="${BRAIN_JOIN_TIP:-}" head base
    BRAIN_JOIN_DID=none BRAIN_JOIN_THEIRS=0 BRAIN_JOIN_OURS=0 BRAIN_JOIN_FILES=() BRAIN_JOIN_WHY='' BRAIN_JOIN_BOTH=()
    BJOIN_ATTRS_KEPT=''
    brain_tidy_leftovers "$dir"
    brain_join_recover "$dir"
    if brain_join_chat_open "$dir"; then return 6; fi
    rm -f -- "$(_bjoin_chat_mark "$dir")" 2>/dev/null
    if _brain_midway "$dir"; then return 7; fi
    head="$(brain_git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null)" || return 0
    [ -n "$tip" ] || return 0
    _bjoin_note_tip "$dir" "$tip"
    [ "$tip" = "$head" ] && return 0
    brain_git -C "$dir" merge-base --is-ancestor "$tip" "$head" 2>/dev/null && return 0
    BRAIN_JOIN_THEIRS="$(brain_git -C "$dir" rev-list --count "$head..$tip" 2>/dev/null)"
    BRAIN_JOIN_OURS="$(brain_git -C "$dir" rev-list --count "$tip..$head" 2>/dev/null)"
    base="$(brain_git -C "$dir" merge-base "$head" "$tip" 2>/dev/null)" || { BRAIN_JOIN_WHY=same; return 5; }
    if ! brain_git -C "$dir" diff --cached --quiet --ignore-submodules=none 2>/dev/null; then BRAIN_JOIN_WHY=staged; return 3; fi
    if _bjoin_in_the_way "$dir" "$base" "$tip"; then BRAIN_JOIN_WHY=unsaved; return 3; fi
    bjoin_write_attrs "$dir" || { BRAIN_JOIN_WHY=same; return 5; }
    if [ "$base" = "$head" ]; then
        _bjoin_same_clear "$dir" "$tip"
        if brain_git -C "$dir" merge --ff-only --no-overwrite-ignore --quiet "$tip" >/dev/null 2>&1; then
            BRAIN_JOIN_DID=ff
            return 0
        fi
        _bjoin_same_back "$dir" "$tip"
        BRAIN_JOIN_WHY=same
        [ "$(brain_git -C "$dir" rev-parse -q --verify HEAD)" = "$head" ] || BRAIN_JOIN_WHY=notsame
        return 5
    fi
    _bjoin_merge "$dir" "$head" "$tip" || return $?
    _bjoin_both_changed "$dir" "$base" "$head" "$tip"
    BRAIN_JOIN_DID='join'
    BRAIN_JOIN_MADE="$(brain_git -C "$dir" rev-parse -q --verify HEAD)"
    return 0
}

# Up to five names, then "and N more". PREFIX before each line; FN shows one.
brain_join_list() {
    local fn="$1" prefix="$2" i
    shift 2
    for ((i = 1; i <= $# && i <= 5; i++)); do "$fn" "$prefix$(_brain_show "${!i}")"; done
    [ "$#" -le 5 ] || "$fn" "${prefix}and $(($# - 5)) more"
}

# What the person sees for each outcome of brain_join_locked (start-up and
# Save my notes). Never shows git words.
brain_join_say() {
    local rc="$1"
    local line
    line="$(brain_join_recovered_line)"
    [ -z "$line" ] || ui_note "$line"
    line="$(bjoin_attrs_line)"
    [ -z "$line" ] || ui_note "$line"
    case "$rc" in
        0) case "$BRAIN_JOIN_DID" in
               ff) ui_tick "Brain brought up to date ($BRAIN_JOIN_THEIRS new update(s) from GitHub)." ;;
               join) ui_tick "Brain brought up to date: $BRAIN_JOIN_THEIRS update(s) from GitHub joined with $BRAIN_JOIN_OURS of yours."
                     if [ "${#BRAIN_JOIN_BOTH[@]}" -gt 0 ]; then
                         ui_note 'These notes were changed in both places and joined automatically:'
                         brain_join_list ui_note '  ' "${BRAIN_JOIN_BOTH[@]}"
                         ui_note 'Read them again.'
                     fi ;;
           esac ;;
        3) if [ "$BRAIN_JOIN_WHY" = staged ]; then
               ui_warn 'GitHub has newer notes, but some changes here are lined up to be saved by another tool, so I did not bring them in. Your files are untouched. Ask your AI to help.'
           else
               ui_warn 'GitHub has newer versions of notes you have not saved yet, so I did not bring them in:'
               brain_join_list ui_note '  ' "${BRAIN_JOIN_FILES[@]}"
               ui_note 'Your files are untouched. Save your notes (Settings, Save my notes now), then they can be brought together.'
           fi ;;
        4) ui_warn 'The same note was changed here and on GitHub:'
           brain_join_list ui_note '  ' "${BRAIN_JOIN_FILES[@]}"
           ui_note 'Nothing was lost and nothing here was changed.'
           ui_note 'Start a chat and say: bring my notes together.' ;;
        5) if [ "$BRAIN_JOIN_WHY" = notsame ]; then
               ui_warn 'Something went wrong while bringing your notes together. Please ask your AI to check your brain before you save again.'
           elif [ "$BRAIN_JOIN_WHY" = cut ]; then
               ui_warn 'Bringing your notes together was stopped. Everything is back as it was.'
           else
               ui_warn 'I could not bring your notes together just now. Nothing here was changed.'
           fi ;;
        6) ui_warn 'Your notes are part way through being brought together in a chat, so nothing was downloaded.'
           ui_note 'Start a chat and say: finish bringing my notes together. Or say: stop bringing my notes together.' ;;
        7) ui_warn 'An update to your brain was never finished. Nothing was downloaded. Ask your AI to help finish it.' ;;
    esac
}

# After a join, a Ctrl+C (or other stop) that came while git was busy takes
# effect now, once nothing is half done.
brain_join_after_signal() {
    local sig="${BRAIN_JOIN_SIGNAL:-}"
    [ -n "$sig" ] || return 0
    BRAIN_JOIN_SIGNAL=''
    trap - "$sig"
    kill -s "$sig" "$BASHPID"
}
