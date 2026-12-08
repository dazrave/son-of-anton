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

# _bguard_three_way DIR SEEN P: the chat's file P against what it last saw
# (SEEN) and what the brain holds now (HEAD). 0 = the file already holds
# every newer change (BGUARD_JOINED=0) or the two sets of changes do not
# overlap and were joined into the file (BGUARD_JOINED=1); 1 = a real overlap,
# a removal, or not text: stale.
_bguard_three_way() {
    local dir="$1" seen="$2" p="$3" g base theirs out rc
    BGUARD_JOINED=0
    [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ] || return 1
    brain_git -C "$dir" cat-file -e "HEAD:$p" 2>/dev/null || return 1
    g="$(brain_git -C "$dir" rev-parse --absolute-git-dir 2>/dev/null)" || return 1
    base="$(mktemp "$g/soa-base.XXXXXX")" || return 1
    theirs="$(mktemp "$g/soa-theirs.XXXXXX")" || { rm -f -- "$base"; return 1; }
    if brain_git -C "$dir" cat-file -e "$seen:$p" 2>/dev/null; then
        brain_git -C "$dir" --literal-pathspecs show "$seen:$p" >"$base" 2>/dev/null
    fi
    brain_git -C "$dir" --literal-pathspecs show "HEAD:$p" >"$theirs" 2>/dev/null
    rc=1
    if ! _bguard_has_nul "$base" && ! _bguard_has_nul "$theirs" && ! _bguard_has_nul "$dir/$p"; then
        out="$(mktemp "$g/soa-mine.XXXXXX")" || out=''
        if [ -n "$out" ] && _bguard_join_text "$dir/$p" "$base" "$theirs" "$out"; then
            if cmp -s -- "$out" "$dir/$p"; then rc=0
            elif cat -- "$out" >"$dir/$p" 2>/dev/null; then rc=0; BGUARD_JOINED=1
            fi
        fi
        [ -z "$out" ] || rm -f -- "$out"
    fi
    rm -f -- "$base" "$theirs"
    return "$rc"
}

# _bguard_join_text MINE BASE THEIRS OUT: join two sets of changes to one
# note, line by line, into OUT. Where both sides only ADDED lines at the same
# place: if one side's added lines already contain the other's, that side is
# used (a chat's file that already holds the newer lines); otherwise both are
# kept, the other side's lines first. Where both changed or removed the same
# existing lines: a real overlap, status 1 (OUT is not to be used).
_BGUARD_M=40
_bguard_join_text() {
    local mine="$1" base="$2" theirs="$3" out="$4" raw="$4.raw" line state=n lt gt bar eq a b rc bad=0
    local -a o=() bs=() t=()
    printf -v lt '%*s' "$_BGUARD_M" ''; gt="${lt// />}" bar="${lt// /|}" eq="${lt// /=}" lt="${lt// /<}"
    # A note that already has lines like the markers cannot be read back safely.
    if grep -qaF -e "$lt" -e "$gt" -e "$bar" -e "$eq" -- "$mine" "$base" "$theirs" 2>/dev/null; then return 1; fi
    brain_git merge-file -p --diff3 --marker-size="$_BGUARD_M" -- "$mine" "$base" "$theirs" >"$out" 2>/dev/null
    rc=$?
    [ "$rc" -ne 0 ] || return 0
    [ "$rc" -lt 128 ] || return 1
    if ! mv -f -- "$out" "$raw" || ! : >"$out"; then rm -f -- "$raw"; return 1; fi
    while IFS= read -r line || [ -n "$line" ]; do
        case "$state" in
            n) if [ "${line:0:$_BGUARD_M}" = "$lt" ]; then state=o o=() bs=() t=(); else printf '%s\n' "$line" >>"$out"; fi ;;
            o) if [ "${line:0:$_BGUARD_M}" = "$bar" ]; then state=b; else o+=("$line"); fi ;;
            b) if [ "$line" = "$eq" ]; then state=t; else bs+=("$line"); fi ;;
            t) if [ "${line:0:$_BGUARD_M}" = "$gt" ]; then
                   state=n
                   [ "${#bs[@]}" -eq 0 ] || { bad=1; break; }
                   a=$'\n'"$(printf '%s\n' "${o[@]}")"$'\n' b=$'\n'"$(printf '%s\n' "${t[@]}")"$'\n'
                   if [[ "$a" == *"$b"* ]]; then printf '%s\n' "${o[@]}" >>"$out"
                   elif [[ "$b" == *"$a"* ]]; then printf '%s\n' "${t[@]}" >>"$out"
                   else printf '%s\n' "${t[@]}" "${o[@]}" >>"$out"; fi
               else t+=("$line"); fi ;;
        esac
    done <"$raw"
    rm -f -- "$raw"
    [ "$bad" = 0 ] && [ "$state" = n ]
}

_bguard_has_nul() { [ -f "$1" ] && [ "$(head -c 8000 -- "$1" | tr -cd '\000' | wc -c)" -gt 0 ]; }

# Called by soa save under the lock, with BRAIN_SAVE_FILES planned. For each
# note this save changes that changed since the chat last saw the brain: a
# three-way check (what it saw, what is there now, what it wrote). A note
# that already holds the newer changes is saved as it is; changes that do not
# overlap are joined into the file (BSAVE_STALE_JOINED names them, "read them
# again"); only a real overlap is stale: status 7, the chat's version is kept
# in the kept folder (named), and the note holds the other side's version.
_bsave_stale_check() {
    local dir="$1" f seen sdir head p cause
    local -a stale=() s_here=() s_gh=() s_other=()
    local -A changed=()
    BSAVE_STALE_JOINED=()
    f="$(_bguard_seen_file)" || return 0
    [ -f "$f" ] || return 0
    IFS=$'\t' read -r seen sdir <"$f" || return 0
    [ "$sdir" = "$dir" ] || return 0
    head="$(brain_git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null)" || return 0
    [ "$seen" != "$head" ] || return 0
    brain_git -C "$dir" merge-base --is-ancestor "$seen" "$head" 2>/dev/null || { brain_seen_set "$dir" "$head"; return 0; }
    while IFS= read -r -d '' p; do changed["$p"]=1; done \
        < <(brain_git -C "$dir" diff --name-only -z --no-renames "$seen" "$head" -- 2>/dev/null)
    for p in "${BRAIN_SAVE_FILES[@]}"; do
        [ -n "${changed[$p]+x}" ] || continue
        if _bguard_three_way "$dir" "$seen" "$p"; then
            [ "$BGUARD_JOINED" = 0 ] || BSAVE_STALE_JOINED+=("$p")
            continue
        fi
        stale+=("$p")
        cause="$(_bguard_cause "$dir" "$seen" "$head" "$p")"
        case "$cause" in here) s_here+=("$p") ;; github) s_gh+=("$p") ;; *) s_other+=("$p") ;; esac
    done
    [ "${#stale[@]}" -gt 0 ] || return 0
    if ! brain_keep_copy "$dir" "${stale[@]}"; then
        _bsave_err 'Nothing was saved: some notes changed since you last read them, and a copy of your version could not be kept. Tell the person.'
        return 1
    fi
    for p in "${stale[@]}"; do
        if brain_git -C "$dir" cat-file -e "HEAD:$p" 2>/dev/null; then
            brain_git -C "$dir" --literal-pathspecs checkout -q HEAD -- "$p" >/dev/null 2>&1
        elif [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ]; then
            rm -f -- "$dir/$p"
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
    [ -z "$BRAIN_KEPT_DIR" ] || _bsave_err "Nothing is lost: your version of each is kept in $BRAIN_KEPT_DIR"
    _bsave_err 'Read them again, put your change back in, then run soa save again.'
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
    for f in "$(state_dir)"/seen/*.tmp.*; do
        [[ "${f##*/}" =~ ^[0-9]+\.tmp\.[0-9]+$ ]] && [ -f "$f" ] && [ ! -L "$f" ] && _bguard_old "$f" && rm -f -- "$f"
    done
    return 0
}

# Is F older than a minute? Every one of these files is written and moved
# into place within a moment, so a younger one may be in use right now (by a
# writer that does not hold the brain lock, such as a chat starting).
_bguard_old() { [ -n "$(find "$1" -maxdepth 0 -mmin +1 2>/dev/null)" ]; }
