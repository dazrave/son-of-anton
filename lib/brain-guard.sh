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
    ( umask 077; mkdir -p -- "$root" ) || return 1
    stamp="$(date +%Y%m%d-%H%M%S)"
    BRAIN_KEPT_DIR="$root/$stamp"
    until ( umask 077; mkdir -- "$BRAIN_KEPT_DIR" ) 2>/dev/null; do
        n=$((n + 1))
        [ "$n" -lt 100 ] || return 1
        BRAIN_KEPT_DIR="$root/$stamp-$n"
    done
    for p in "${BRAIN_KEPT_FILES[@]}"; do
        dest="$BRAIN_KEPT_DIR/$p"
        ( umask 077; mkdir -p -- "${dest%/*}" ) || return 1
        ( umask 077; cat -- "$dir/$p" >"$dest" ) || return 1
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
    mkdir -p -- "${f%/*}" || return 0
    printf '%s\t%s\n' "$sha" "$dir" >"$f.tmp.$$" && mv -f -- "$f.tmp.$$" "$f"
}

# Called by _session_child when a chat starts (the chat's own process number
# is its id). Never stops a chat from starting.
brain_seen_start() {
    local dir
    export SOA_CHAT_ID="$1"
    dir="$(brain_root)" || return 0
    [ -d "$dir" ] && _brain_is_repo "$dir" 2>/dev/null || return 0
    brain_seen_set "$dir"
}

# Called by soa save under the lock, with BRAIN_SAVE_FILES planned. Status 7
# (with the lines said) when another save changed a note this save changes.
_bsave_stale_check() {
    local dir="$1" f seen sdir head p
    local -a stale=()
    local -A changed=()
    f="$(_bguard_seen_file)" || return 0
    [ -f "$f" ] || return 0
    IFS=$'\t' read -r seen sdir <"$f" || return 0
    [ "$sdir" = "$dir" ] || return 0
    head="$(brain_git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null)" || return 0
    [ "$seen" != "$head" ] || return 0
    brain_git -C "$dir" merge-base --is-ancestor "$seen" "$head" 2>/dev/null || { brain_seen_set "$dir" "$head"; return 0; }
    while IFS= read -r -d '' p; do changed["$p"]=1; done \
        < <(brain_git -C "$dir" diff --name-only -z --no-renames "$seen" "$head" -- 2>/dev/null)
    for p in "${BRAIN_SAVE_FILES[@]}"; do [ -n "${changed[$p]+x}" ] && stale+=("$p"); done
    [ "${#stale[@]}" -gt 0 ] || return 0
    if ! brain_keep_copy "$dir" "${stale[@]}"; then
        _bsave_err 'Nothing was saved: some notes changed since you last read them, and a copy of your version could not be kept. Tell the person.'
        return 1
    fi
    for p in "${stale[@]}"; do
        if brain_git -C "$dir" cat-file -e "HEAD:$p" 2>/dev/null; then
            brain_git -C "$dir" --literal-pathspecs checkout -q HEAD -- "$p" >/dev/null 2>&1
        fi
    done
    brain_seen_set "$dir" "$head"
    _bsave_err 'Nothing was saved: these notes were updated from GitHub since you last read them:'
    brain_join_list _bsave_note '' "${stale[@]}"
    [ -z "$BRAIN_KEPT_DIR" ] || _bsave_err "Nothing is lost: your version of each is kept in $BRAIN_KEPT_DIR"
    _bsave_err 'Read them again, put your change back in, then run soa save again.'
    return 7
}

# ---- leftovers -------------------------------------------------------------------

# brain_tidy_leftovers DIR: under lock `brain` (so no writer is busy), remove
# the launcher's own working files that a kill left behind: brain.conf
# working copies (.brain.conf.XXXXXX), private indexes (soa-conf.XXXXXX in the
# git folder) and half-written info/attributes and seen records. Only names
# of exactly those shapes are touched.
brain_tidy_leftovers() {
    local dir="$1" g f
    for f in "$dir"/.brain.conf.??????; do
        [[ "${f##*/}" =~ ^\.brain\.conf\.[A-Za-z0-9]{6}$ ]] && [ -f "$f" ] && [ ! -L "$f" ] && rm -f -- "$f"
    done
    g="$(brain_git -C "$dir" rev-parse --absolute-git-dir 2>/dev/null)" || return 0
    for f in "$g"/soa-conf.??????; do
        [[ "${f##*/}" =~ ^soa-conf\.[A-Za-z0-9]{6}$ ]] && [ -d "$f" ] && [ ! -L "$f" ] && rm -rf -- "$f"
    done
    for f in "$g"/info/attributes.soa.*; do
        [[ "${f##*/}" =~ ^attributes\.soa\.[0-9]+$ ]] && [ -f "$f" ] && [ ! -L "$f" ] && rm -f -- "$f"
    done
    for f in "$(state_dir)"/seen/*.tmp.*; do
        [[ "${f##*/}" =~ ^[0-9]+\.tmp\.[0-9]+$ ]] && [ -f "$f" ] && [ ! -L "$f" ] && rm -f -- "$f"
    done
    return 0
}
