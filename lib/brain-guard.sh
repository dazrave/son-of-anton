#!/usr/bin/env bash
# Two guards for notes a person or an AI wrote (A22 round 2):
#  - kept copies: before anything the launcher does would replace text that is
#    not saved anywhere, a copy goes to a kept folder OUTSIDE the brain:
#      <brain_state_home>/kept/<date-time>/<same relative path>   (mode 700)
#    Nothing here ever deletes a kept folder.
#  - stale copies: each chat (SOA_CHAT_ID, set by _session_child to the chat's
#    recorded process number) remembers the brain's newest save it started
#    with or last saved. If later saves (a join from GitHub, or another chat)
#    changed a note that this chat's save changes too, soa save refuses once
#    (status 7), keeps the chat's copy, and puts the newer version back.

# <brain key>: the folder's name (safe letters only) and a checksum of its
# full path, so two brains with the same name never share a kept folder.
_bguard_key() {
    local dir="$1" base sum
    base="${dir%/}"; base="${base##*/}"
    base="${base//[^A-Za-z0-9._-]/_}"
    sum="$(printf '%s' "$dir" | cksum)"
    printf '%s-%s' "${base:0:40}" "${sum%% *}"
}

# brain_keep_copy DIR REL...: copy each REL that is a plain file into a new
# kept folder. BRAIN_KEPT_DIR = that folder, BRAIN_KEPT_FILES = what was kept.
# 0 = every plain file was copied (or there was none), 1 = a copy failed (what
# was copied stays; the caller must then change nothing).
brain_keep_copy() {
    local dir="$1" root stamp n=0 p dest
    shift
    BRAIN_KEPT_DIR='' BRAIN_KEPT_FILES=()
    for p in "$@"; do [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ] && BRAIN_KEPT_FILES+=("$p"); done
    [ "${#BRAIN_KEPT_FILES[@]}" -gt 0 ] || return 0
    root="$(brain_state_home "$dir")/kept" || return 1
    ( umask 077; mkdir -p -- "$root" ) 2>/dev/null || return 1
    stamp="$(date +%Y%m%d-%H%M%S)"
    BRAIN_KEPT_DIR="$root/$stamp"
    until ( umask 077; mkdir -- "$BRAIN_KEPT_DIR" ) 2>/dev/null; do
        n=$((n + 1))
        [ "$n" -lt 100 ] || return 1
        BRAIN_KEPT_DIR="$root/$stamp-$n"
    done
    for p in "${BRAIN_KEPT_FILES[@]}"; do
        dest="$BRAIN_KEPT_DIR/$p"
        ( umask 077; mkdir -p -- "${dest%/*}" ) 2>/dev/null || return 1
        ( umask 077; cat -- "$dir/$p" >"$dest" ) 2>/dev/null || return 1
        cmp -s -- "$dir/$p" "$dest" || return 1
    done
    return 0
}

# brain_state_home DIR: the folder for the launcher's own notes about brain
# DIR (kept copies, approved send places). For a brain on the list it is that
# brain's folder in the settings, <config>/brains/<id>/, keyed by the id the
# brain list uses (so it moves with the brain to brains/.removed-<id>-<date>
# when the brain is taken off the list). A folder not on the list (or no list
# yet): <state>/brain/<brain key>/. Run it captured: it reads the list.
brain_state_home() {
    local dir="$1" i
    if declare -F brains_read >/dev/null && brains_read 2>/dev/null; then
        for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
            [[ "${BRAINS_ID[i]}" =~ ^[a-z0-9][a-z0-9-]{0,40}$ ]] || continue
            if _brains_same_dir "${BRAINS_DIR[i]}" "$dir"; then
                printf '%s/brains/%s\n' "$(config_dir)" "${BRAINS_ID[i]}"
                return 0
            fi
        done
    fi
    printf '%s/brain/%s\n' "$(state_dir)" "$(_bguard_key "$dir")"
}

# ---- stale copies ---------------------------------------------------------------

_bguard_seen_file() {
    [[ "${SOA_CHAT_ID:-}" =~ ^[0-9]{1,10}$ ]] || return 1
    printf '%s/seen/%s' "$(state_dir)" "$SOA_CHAT_ID"
}

# brain_seen_set DIR [COMMIT]: this chat has now seen COMMIT (default HEAD).
brain_seen_set() {
    local dir="$1" sha="${2:-}" f
    f="$(_bguard_seen_file)" || return 0
    [ -n "$sha" ] || sha="$(brain_git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null)" || return 0
    mkdir -p -- "${f%/*}" 2>/dev/null || return 0
    printf '%s\t%s\n' "$sha" "$dir" >"$f.tmp.$BASHPID" && mv -f -- "$f.tmp.$BASHPID" "$f"
}

# Called by _session_child when a chat starts (the chat's own process number
# is its id). Never stops a chat from starting.
brain_seen_start() {
    local dir
    export SOA_CHAT_ID="$1"
    dir="$(brain_root)" || return 0
    [ -d "$dir" ] && _brain_is_repo "$dir" 2>/dev/null || return 0
    brain_pending_say "$dir"
    brain_seen_set "$dir"
}

# brain_saved_here_add DIR: the launcher just made a save on this computer
# (HEAD). Kept in <brain_state_home>/saved-here (the newest 500), so a later
# stale check can tell another chat's save from an update from GitHub.
brain_saved_here_add() {
    local dir="$1" sha f
    local -a keep=()
    sha="$(brain_git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null)" || return 0
    f="$(brain_state_home "$dir")/saved-here" || return 0
    ( umask 077; mkdir -p -- "${f%/*}" ) 2>/dev/null || return 0
    [ ! -f "$f" ] || mapfile -t keep <"$f"
    keep+=("$sha")
    [ "${#keep[@]}" -le 500 ] || keep=("${keep[@]: -500}")
    printf '%s\n' "${keep[@]}" >"$f.tmp.$BASHPID" 2>/dev/null && mv -f -- "$f.tmp.$BASHPID" "$f"
    return 0
}

# _bguard_cause DIR SEEN HEAD PATH: where the changes to PATH since SEEN came
# from: here (saves the launcher made on this computer: another chat or Save
# my notes), github (saves that came from the online copy) or other.
_bguard_cause() {
    local dir="$1" seen="$2" head="$3" p="$4" f sha here=0 gh=0 other=0
    local -A mine=()
    f="$(brain_state_home "$dir")/saved-here" || f=''
    if [ -n "$f" ] && [ -f "$f" ]; then while IFS= read -r sha; do mine["$sha"]=1; done <"$f"; fi
    while IFS= read -r sha; do
        [ -n "$sha" ] || continue
        if [ -n "${mine[$sha]+x}" ]; then here=1
        elif [ -n "$(brain_git -C "$dir" for-each-ref --count=1 --contains "$sha" --format=x refs/remotes 2>/dev/null)" ]; then gh=1
        else other=1; fi
    done < <(brain_git -C "$dir" --literal-pathspecs rev-list --no-merges "$seen..$head" -- "$p" 2>/dev/null)
    if [ "$here" = 1 ] && [ "$gh$other" = 00 ]; then printf 'here'
    elif [ "$gh" = 1 ] && [ "$here$other" = 00 ]; then printf 'github'
    elif [ "$here$gh$other" = 000 ]; then printf 'github'
    else printf 'other'; fi
}

# _bguard_count NAME: count the lines read from standard input into the
# associative array NAME (key: "k" plus the line, so an empty line counts
# too). A last line with no newline is a line like any other; a carriage
# return is part of its line.
_bguard_count() {
    local -n _bc="$1"
    local line
    while IFS= read -r line || [ -n "$line" ]; do
        _bc["k$line"]=$(( ${_bc["k$line"]:-0} + 1 ))
    done
}

# _bguard_reflects DIR SEEN P: does the chat's file P already reflect
# everything that happened to the note since SEEN (the chat's seen point)?
# base = P at SEEN (empty if it did not exist then), theirs = P now (HEAD),
# mine = the file. Compared as line multisets against the base-to-theirs
# change: every line theirs ADDED is in mine at least as often as in theirs,
# and every line theirs REMOVED is in mine at most as often as in theirs.
# A note with a NUL byte on any side reflects only when mine is theirs exactly.
_bguard_reflects() {
    local dir="$1" seen="$2" p="$3" k b t m
    local -A B=() T=() M=()
    if _bguard_blob_nul "$dir" "$seen" "$p" || _bguard_blob_nul "$dir" HEAD "$p" || _bguard_has_nul "$dir/$p"; then
        _bguard_same_as_head "$dir" "$p"
        return
    fi
    _bguard_count B < <(brain_git -C "$dir" --literal-pathspecs show "$seen:$p" 2>/dev/null)
    _bguard_count T < <(brain_git -C "$dir" --literal-pathspecs show "HEAD:$p" 2>/dev/null)
    if [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ]; then _bguard_count M <"$dir/$p"; fi
    for k in "${!B[@]}" "${!T[@]}"; do
        b="${B[$k]:-0}" t="${T[$k]:-0}" m="${M[$k]:-0}"
        if [ "$t" -gt "$b" ] && [ "$m" -lt "$t" ]; then return 1; fi
        if [ "$t" -lt "$b" ] && [ "$m" -gt "$t" ]; then return 1; fi
    done
    return 0
}

# Has the saved version of P in COMMIT a NUL byte in its first 8000 bytes?
_bguard_blob_nul() {
    local n
    brain_git -C "$1" cat-file -e "$2:$3" 2>/dev/null || return 1
    n="$(head -c 8000 < <(brain_git -C "$1" --literal-pathspecs cat-file blob "$2:$3" 2>/dev/null) | tr -cd '\000' | wc -c)"
    [ "${n:-0}" -gt 0 ]
}

# Is the file P exactly the saved version in HEAD (both missing counts)?
_bguard_same_as_head() {
    local dir="$1" p="$2" h
    if ! brain_git -C "$dir" cat-file -e "HEAD:$p" 2>/dev/null; then [ ! -e "$dir/$p" ] && [ ! -L "$dir/$p" ]; return; fi
    [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ] || return 1
    h="$(brain_git -C "$dir" hash-object --no-filters -- "$p" 2>/dev/null)" || return 1
    [ "$h" = "$(brain_git -C "$dir" rev-parse -q --verify "HEAD:$p" 2>/dev/null)" ]
}

_bguard_has_nul() { [ -f "$1" ] && [ "$(head -c 8000 -- "$1" | tr -cd '\000' | wc -c)" -gt 0 ]; }

# _bguard_set_to_head DIR P: the note becomes the saved version in HEAD
# exactly: written to a new file beside it, then renamed over it (never an
# in-between). Not in HEAD: the file is removed.
_bguard_set_to_head() {
    local dir="$1" p="$2" tmp
    if ! brain_git -C "$dir" cat-file -e "HEAD:$p" 2>/dev/null; then
        if [ -f "$dir/$p" ] || [ -L "$dir/$p" ]; then rm -f -- "$dir/$p" 2>/dev/null || return 1; fi
        return 0
    fi
    mkdir -p -- "$(dirname -- "$dir/$p")" 2>/dev/null || return 1
    tmp="$(mktemp "$(dirname -- "$dir/$p")/.soa-note.XXXXXX" 2>/dev/null)" || return 1
    if brain_git -C "$dir" --literal-pathspecs cat-file blob "HEAD:$p" >"$tmp" 2>/dev/null && mv -f -- "$tmp" "$dir/$p"; then
        return 0
    fi
    rm -f -- "$tmp"
    return 1
}

# The pending notice: <brain_state_home>/pending/<chat id>, the kept folder
# then the note names, each ending in a NUL. Written before a stale save
# changes any note, removed once the message naming the copy is printed.
_bguard_pending_file() {
    [[ "${SOA_CHAT_ID:-}" =~ ^[0-9]{1,10}$ ]] || return 1
    printf '%s/pending/%s' "$(brain_state_home "$1")" "$SOA_CHAT_ID"
}
brain_pending_write() {
    local dir="$1" f tmp
    shift
    f="$(_bguard_pending_file "$dir")" || return 0
    tmp="$f.tmp.$BASHPID"
    ( umask 077; mkdir -p -- "${f%/*}" ) 2>/dev/null || return 1
    ( umask 077; printf '%s\0' "$@" >"$tmp" ) 2>/dev/null && mv -f -- "$tmp" "$f"
}
brain_pending_clear() {
    local f
    f="$(_bguard_pending_file "$1")" || return 0
    rm -f -- "$f" 2>/dev/null
    return 0
}
_bguard_pending_line() { printf '%s\n' "$1" >&2; }
# A save of this chat that was stopped part way: say where its copy is
# (standard error), then forget it.
brain_pending_say() {
    local dir="$1" f kept p
    local -a names=()
    f="$(_bguard_pending_file "$dir")" || return 0
    [ -f "$f" ] && [ ! -L "$f" ] || return 0
    { IFS= read -r -d '' kept && while IFS= read -r -d '' p; do names+=("$p"); done; } <"$f"
    if [ -n "$kept" ]; then
        _bguard_pending_line "Your earlier save was stopped part way. Your version of these notes is kept in $kept:"
        brain_join_list _bguard_pending_line '  ' "${names[@]}"
    fi
    rm -f -- "$f" 2>/dev/null
    return 0
}

# At the start of every save: a stale save of ANY chat stopped between
# keeping its copy and setting the note left the chat's out-of-date version
# on disk. For each note in each pending notice whose file is still byte for
# byte that notice's kept copy and differs from the saved version, finish
# that step (set the note to the saved version). A note written since (not
# the kept copy) is left to the usual rules. The notice stays for its chat.
brain_pending_finish() {
    local dir="$1" f kept p
    local -a names=()
    for f in "$(brain_state_home "$dir")"/pending/*; do
        [[ "${f##*/}" =~ ^[0-9]{1,10}$ ]] && [ -f "$f" ] && [ ! -L "$f" ] || continue
        kept='' names=()
        { IFS= read -r -d '' kept && while IFS= read -r -d '' p; do names+=("$p"); done; } <"$f"
        [ -n "$kept" ] && [ -d "$kept" ] || continue
        for p in "${names[@]}"; do
            case "/$p/" in *'/../'* | *'/./'* | '//'*) continue ;; esac
            [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ] && [ -f "$kept/$p" ] && [ ! -L "$kept/$p" ] || continue
            cmp -s -- "$dir/$p" "$kept/$p" || continue
            _bguard_same_as_head "$dir" "$p" && continue
            _bguard_set_to_head "$dir" "$p"
        done
    done
    return 0
}

# Called by soa save under the lock, with BRAIN_SAVE_FILES planned. It never
# edits a chat's file to join changes, and never joins two saves of this
# computer. For each note this save changes that changed since the chat's
# seen point: (a) the file already reflects every change since then
# (_bguard_reflects): saved exactly as written; (b) otherwise stale: status 7.
# The chat's version is copied to a kept folder (copied and checked FIRST),
# then the note is set to the saved version exactly, the seen point moves to
# now, and the screen names each note, the true cause and where the copy is.
# After that one re-read, the chat's next save is case (a): nothing loops.
_bsave_stale_check() {
    local dir="$1" f seen sdir head p cause
    local -a stale=() s_here=() s_gh=() s_other=() s_rw=()
    local -A changed=()
    f="$(_bguard_seen_file)" || return 0
    [ -f "$f" ] || return 0
    IFS=$'\t' read -r seen sdir <"$f" || return 0
    [ "$sdir" = "$dir" ] || return 0
    head="$(brain_git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null)" || return 0
    [ "$seen" != "$head" ] || return 0
    if ! brain_git -C "$dir" merge-base --is-ancestor "$seen" "$head" 2>/dev/null; then
        # The seen point is gone or no longer in the history (a rewritten
        # save): the base is unknown, and an unknown base is never "not
        # stale". Every planned note that differs from the saved one is 7.
        for p in "${BRAIN_SAVE_FILES[@]}"; do
            _bguard_same_as_head "$dir" "$p" && continue
            stale+=("$p") s_rw+=("$p")
        done
    else
        while IFS= read -r -d '' p; do changed["$p"]=1; done \
            < <(brain_git -C "$dir" diff --name-only -z --no-renames "$seen" "$head" -- 2>/dev/null)
    fi
    for p in "${BRAIN_SAVE_FILES[@]}"; do
        [ -n "${changed[$p]+x}" ] || continue
        _bguard_reflects "$dir" "$seen" "$p" && continue
        stale+=("$p")
        cause="$(_bguard_cause "$dir" "$seen" "$head" "$p")"
        case "$cause" in here) s_here+=("$p") ;; github) s_gh+=("$p") ;; *) s_other+=("$p") ;; esac
    done
    [ "${#stale[@]}" -gt 0 ] || return 0
    if ! brain_keep_copy "$dir" "${stale[@]}"; then
        _bsave_err 'Nothing was saved: some notes changed since you last read them, and a copy of your version could not be kept. Tell the person.'
        return 1
    fi
    # Before any note changes: a record of where the copy is, so a kill
    # before the message below still has it said by the next save.
    if [ -n "$BRAIN_KEPT_DIR" ] && ! brain_pending_write "$dir" "$BRAIN_KEPT_DIR" "${BRAIN_KEPT_FILES[@]}"; then
        _bsave_err 'Nothing was saved: some notes changed since you last read them. Your version of each is kept in '"$BRAIN_KEPT_DIR"', and your notes were left as they are. Tell the person.'
        return 1
    fi
    for p in "${stale[@]}"; do
        if ! _bguard_set_to_head "$dir" "$p"; then
            _bsave_err 'Nothing was saved: some notes changed since you last read them, and the newer version could not be put back in place. Tell the person.'
            [ -z "$BRAIN_KEPT_DIR" ] || _bsave_err "Your version of each is kept in $BRAIN_KEPT_DIR"
            return 1
        fi
    done
    brain_seen_set "$dir" "$head"
    if [ "${#s_here[@]}" -gt 0 ]; then
        _bsave_err 'Nothing was saved: another chat (or Save my notes) on this computer changed these notes since you last read them:'
        brain_join_list _bsave_note '' "${s_here[@]}"
    fi
    if [ "${#s_gh[@]}" -gt 0 ]; then
        _bsave_err 'Nothing was saved: these notes were updated from GitHub since you last read them:'
        brain_join_list _bsave_note '' "${s_gh[@]}"
    fi
    if [ "${#s_other[@]}" -gt 0 ]; then
        _bsave_err 'Nothing was saved: these notes were changed by another save since you last read them:'
        brain_join_list _bsave_note '' "${s_other[@]}"
    fi
    if [ "${#s_rw[@]}" -gt 0 ]; then
        _bsave_err 'Nothing was saved: the saved history was rewritten since you last read these notes:'
        brain_join_list _bsave_note '' "${s_rw[@]}"
    fi
    [ -z "$BRAIN_KEPT_DIR" ] || _bsave_err "Nothing is lost: your version of each is kept in $BRAIN_KEPT_DIR"
    _bsave_err 'Read it again, make your change again, then run soa save again.'
    brain_pending_clear "$dir"
    return 7
}

# ---- leftovers -------------------------------------------------------------------

# brain_tidy_leftovers DIR: under lock `brain` (so no writer is busy), remove
# the launcher's own working files that a kill left behind: brain.conf
# working copies (.brain.conf.XXXXXX), private indexes (soa-conf.XXXXXX in the
# git folder) and half-written info/attributes and seen records. Only names
# of exactly those shapes, and only ones older than a minute, are touched.
brain_tidy_leftovers() {
    local dir="$1" g f
    for f in "$dir"/.brain.conf.??????; do
        [[ "${f##*/}" =~ ^\.brain\.conf\.[A-Za-z0-9]{6}$ ]] && [ -f "$f" ] && [ ! -L "$f" ] && _bguard_old "$f" && rm -f -- "$f"
    done
    g="$(brain_git -C "$dir" rev-parse --absolute-git-dir 2>/dev/null)" || return 0
    for f in "$g"/soa-conf.??????; do
        [[ "${f##*/}" =~ ^soa-conf\.[A-Za-z0-9]{6}$ ]] && [ -d "$f" ] && [ ! -L "$f" ] && _bguard_old "$f" && rm -rf -- "$f"
    done
    for f in "$g"/info/attributes.soa.*; do
        [[ "${f##*/}" =~ ^attributes\.soa\.[0-9]+$ ]] && [ -f "$f" ] && [ ! -L "$f" ] && _bguard_old "$f" && rm -f -- "$f"
    done
    for f in "$(brain_state_home "$dir")"/pending/*.tmp.*; do
        [[ "${f##*/}" =~ ^[0-9]+\.tmp\.[0-9]+$ ]] && [ -f "$f" ] && [ ! -L "$f" ] && _bguard_old "$f" && rm -f -- "$f"
    done
    for f in "$(state_dir)"/seen/*.tmp.*; do
        [[ "${f##*/}" =~ ^[0-9]+\.tmp\.[0-9]+$ ]] && [ -f "$f" ] && [ ! -L "$f" ] && _bguard_old "$f" && rm -f -- "$f"
    done
    return 0
}

# Is F older than a minute? Every one of these files is written and moved
# into place within a moment, so a younger one may be in use right now (by a
# writer that does not hold the brain lock, such as a chat starting).
_bguard_old() { [ -n "$(find "$1" -maxdepth 0 -mmin +1 2>/dev/null)" ]; }
