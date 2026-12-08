#!/usr/bin/env bash
# When the same note was changed in two places (A22 round 2):
#  - the launcher's own rules for joining go in the brain's git folder
#    (info/attributes, which outranks any .gitattributes that arrives from
#    GitHub), written again before every join;
#  - each note in question is a "root": its own name, even where git put a
#    side under another name (NAME~HEAD and the like);
#  - a text note changed on both sides gets the marker lines, for an AI to
#    edit; every other kind (not text, removed on one side, a note on one
#    side and a folder on the other, a link on one side) KEEPS BOTH: this
#    computer's version stays under its name and GitHub's goes beside it as
#    "NAME (from GitHub, DATE).EXT". Nothing is ever chosen.

# What info/attributes holds (the launcher's file; rewritten each time):
#   merge=text            notes join line by line, never "union", "ours", a
#                         custom program, or "binary" (take this side)
#   conflict-marker-size  the marker lines are always 7 characters, as the
#                         instructions say
#   -working-tree-encoding  no re-encoding of note text on the way out
# Filters (for example large-file stores) are left as the brain sets them.
_BJOIN_ATTRS='# Written by the launcher before notes are brought together, and written
# again each time. It outranks .gitattributes files that arrive from GitHub.
* merge=text conflict-marker-size=7 -working-tree-encoding
'

bjoin_write_attrs() {
    local f
    f="$(_bjoin_gitpath "$1" info/attributes)" || return 1
    mkdir -p -- "${f%/*}" || return 1
    printf '%s' "$_BJOIN_ATTRS" >"$f.soa.$$" && mv -f -- "$f.soa.$$" "$f"
}

# The entry at PATH in COMMIT: "MODE TYPE SHA", empty when there is none.
_bjoin_entry() {
    local rec
    rec="$(brain_git -C "$1" --literal-pathspecs ls-tree -z "$2" -- "$3" 2>/dev/null | tr '\0' '\n' | head -n 1)"
    [ -n "$rec" ] && [ "${rec#*$'\t'}" = "$3" ] && printf '%s' "${rec%%$'\t'*}"
}

# BJOIN_ROOTS = the notes in question while a join is open (unique, in order).
_bjoin_roots() {
    local dir="$1" head="$2" tip="$3" rec p r
    local -A seen=()
    BJOIN_ROOTS=()
    while IFS= read -r -d '' rec; do
        p="${rec#*$'\t'}"
        r="$p"
        if [ -z "$(_bjoin_entry "$dir" "$head" "$p")" ] && [ -z "$(_bjoin_entry "$dir" "$tip" "$p")" ]; then
            case "$p" in *'~'*)
                r="${p%'~'*}"
                [ -n "$(_bjoin_entry "$dir" "$head" "$r")$(_bjoin_entry "$dir" "$tip" "$r")" ] || r="$p" ;;
            esac
        fi
        [ -n "${seen[$r]+x}" ] || { seen["$r"]=1; BJOIN_ROOTS+=("$r"); }
    done < <(brain_git -C "$dir" ls-files -u -z 2>/dev/null)
}

_bjoin_is_textmode() { case "$1" in 100644|100755) return 0 ;; esac; return 1; }

# The kind of ROOT, from the two saved versions (never from the file, which
# a chat may have edited): text, binary, type, folder,
# gone-here (removed here, changed on GitHub), gone-online (the other way).
_bjoin_kind() {
    local dir="$1" head="$2" tip="$3" root="$4" he te hm tm
    he="$(_bjoin_entry "$dir" "$head" "$root")"
    te="$(_bjoin_entry "$dir" "$tip" "$root")"
    [ -n "$he" ] || { printf 'gone-here'; return; }
    [ -n "$te" ] || { printf 'gone-online'; return; }
    hm="${he%% *}" tm="${te%% *}"
    if [ "${hm:0:2}" = 04 ] || [ "${tm:0:2}" = 04 ] || [ "$hm" = 040000 ] || [ "$tm" = 040000 ]; then printf 'folder'; return; fi
    if ! _bjoin_is_textmode "$hm" || ! _bjoin_is_textmode "$tm"; then printf 'type'; return; fi
    if _bjoin_blob_binary "$dir" "${he##* }" || _bjoin_blob_binary "$dir" "${te##* }"; then printf 'binary'; return; fi
    printf 'text'
}

# git's own test: a NUL byte in the first 8000 bytes means "not text".
_bjoin_blob_binary() {
    local n
    n="$(brain_git -C "$1" cat-file blob "$2" 2>/dev/null | head -c 8000 | tr -cd '\000' | wc -c)"
    [ "${n:-0}" -gt 0 ]
}

# A free name beside ROOT: "NAME (from GitHub, DATE).EXT".
_bjoin_beside() {
    local dir="$1" head="$2" tip="$3" root="$4" day="$5" d='' n stem ext='' cand i=2
    case "$root" in */*) d="${root%/*}/" ;; esac
    n="${root##*/}"
    stem="$n"
    case "$n" in ?*.*) stem="${n%.*}" ext=".${n##*.}" ;; esac
    cand="$d$stem (from GitHub, $day)$ext"
    while [ -e "$dir/$cand" ] || [ -L "$dir/$cand" ] || [ -n "$(_bjoin_entry "$dir" "$head" "$cand")" ] \
        || [ -n "$(_bjoin_entry "$dir" "$tip" "$cand")" ] \
        || [ -n "$(brain_git -C "$dir" --literal-pathspecs ls-files -- "$cand" 2>/dev/null)" ]; do
        cand="$d$stem (from GitHub, $day, $i)$ext"
        i=$((i + 1))
    done
    printf '%s' "$cand"
}

# The files git left for ROOT (under its name, inside it, and its NAME~ copies).
_bjoin_left_for() {
    local dir="$1" root="$2" rec p
    local -A seen=()
    while IFS= read -r -d '' rec; do
        p="${rec#*$'\t'}"
        case "$p" in "$root" | "$root"/* | "$root"'~'*) ;; *) continue ;; esac
        [ -n "${seen[$p]+x}" ] || { seen["$p"]=1; printf '%s\0' "$p"; }
    done < <(brain_git -C "$dir" ls-files -s -z 2>/dev/null)
}

# Is FILE's content one of the saved versions git knows for it (so removing
# it loses nothing)? Compared with every index stage of P and the two sides.
_bjoin_known_content() {
    local dir="$1" head="$2" tip="$3" root="$4" p="$5" h rec
    h="$(brain_git -C "$dir" hash-object --no-filters -- "$p" 2>/dev/null)" || return 1
    while IFS= read -r -d '' rec; do
        [ "${rec#*$'\t'}" = "$p" ] || continue
        rec="${rec%%$'\t'*}"; rec="${rec#* }"
        [ "${rec%% *}" = "$h" ] && return 0
    done < <(brain_git -C "$dir" ls-files -s -z 2>/dev/null)
    for rec in "$head:$p" "$tip:$p" "$head:$root" "$tip:$root"; do
        [ "$(brain_git -C "$dir" rev-parse -q --verify "$rec" 2>/dev/null)" = "$h" ] && return 0
    done
    return 1
}

# Write the entry (file or whole folder) at ROOT in COMMIT under NEW.
_bjoin_write_side() {
    local dir="$1" commit="$2" root="$3" new="$4" rec meta p mode type sha dest
    while IFS= read -r -d '' rec; do
        meta="${rec%%$'\t'*}" p="${rec#*$'\t'}"
        read -r mode type sha <<<"$meta"
        [ "$type" = blob ] || continue
        dest="$new${p#"$root"}"
        brain_git -C "$dir" --literal-pathspecs update-index --add --cacheinfo "$mode,$sha,$dest" >/dev/null 2>&1 || return 1
        brain_git -C "$dir" --literal-pathspecs checkout-index -f -- "$dest" >/dev/null 2>&1 || return 1
    done < <(brain_git -C "$dir" --literal-pathspecs ls-tree -r -z "$commit" -- "$root" 2>/dev/null)
}

# Keep both sides of ROOT (any kind but text). BJOIN_BESIDE = where GitHub's
# version went ('' when it was removed online). The files git left are first
# checked: anything not equal to a saved version was kept by the caller.
_bjoin_keep_both() {
    local dir="$1" head="$2" tip="$3" root="$4" day="$5" p
    local -a left=()
    BJOIN_BESIDE=''
    mapfile -d '' -t left < <(_bjoin_left_for "$dir" "$root")
    if [ "${#left[@]}" -gt 0 ]; then
        brain_git -C "$dir" --literal-pathspecs rm -r --cached -q --ignore-unmatch -- "${left[@]}" >/dev/null 2>&1 || return 1
        for p in "${left[@]}"; do
            if [ -L "$dir/$p" ] || [ -f "$dir/$p" ]; then rm -f -- "$dir/$p" || return 1; fi
        done
        # Folders git made for ROOT that are now empty (never one holding a file).
        if [ -d "$dir/$root" ] && [ ! -L "$dir/$root" ]; then
            find "$dir/$root" -depth -type d -empty -exec rmdir -- {} + 2>/dev/null
        fi
    fi
    if [ -n "$(_bjoin_entry "$dir" "$head" "$root")" ]; then
        brain_git -C "$dir" --literal-pathspecs checkout -q "$head" -- "$root" >/dev/null 2>&1 || return 1
    fi
    if [ -n "$(_bjoin_entry "$dir" "$tip" "$root")" ] && [ "$(_bjoin_entry "$dir" "$head" "$root")" != "$(_bjoin_entry "$dir" "$tip" "$root")" ]; then
        BJOIN_BESIDE="$(_bjoin_beside "$dir" "$head" "$tip" "$root" "$day")"
        _bjoin_write_side "$dir" "$tip" "$root" "$BJOIN_BESIDE" || return 1
    fi
    return 0
}

# bjoin_settle DIR HEAD TIP: after git stopped with notes in question, keep
# both sides of every root that cannot carry marker lines. Edited files that
# would be replaced are copied to a kept folder first (BRAIN_KEPT_DIR).
# Sets BJOIN_TEXT (roots left with marker lines), BJOIN_BOTH_LINES (what was
# done, one plain line each) and BJOIN_LIST (roots and beside names, for the
# chat marker). 0 = done, 1 = could not (nothing was replaced).
bjoin_settle() {
    local dir="$1" head="$2" tip="$3" day root kind p n
    local -a other=() edited=() kinds=()
    BJOIN_TEXT=() BJOIN_BOTH_LINES=() BJOIN_LIST=() BRAIN_KEPT_DIR=''
    day="$(date +%Y-%m-%d)"
    _bjoin_roots "$dir" "$head" "$tip"
    for root in "${BJOIN_ROOTS[@]}"; do
        kind="$(_bjoin_kind "$dir" "$head" "$tip" "$root")"
        if [ "$kind" = text ]; then BJOIN_TEXT+=("$root"); BJOIN_LIST+=("$root"); continue; fi
        other+=("$root"); kinds+=("$kind")
        while IFS= read -r -d '' p; do
            [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ] && ! _bjoin_known_content "$dir" "$head" "$tip" "$root" "$p" && edited+=("$p")
        done < <(_bjoin_left_for "$dir" "$root")
    done
    [ "${#other[@]}" -gt 0 ] || return 0
    brain_keep_copy "$dir" "${edited[@]}" || return 1
    for ((n = 0; n < ${#other[@]}; n++)); do
        root="${other[$n]}"
        _bjoin_keep_both "$dir" "$head" "$tip" "$root" "$day" || return 1
        BJOIN_LIST+=("$root")
        [ -z "$BJOIN_BESIDE" ] || BJOIN_LIST+=("$BJOIN_BESIDE")
        BJOIN_BOTH_LINES+=("$(_bjoin_both_line "${kinds[$n]}" "$(_brain_show "$root")" "$(_brain_show "$BJOIN_BESIDE")")")
    done
    return 0
}

_bjoin_both_line() {
    case "$1" in
        gone-online) printf '%s: removed on GitHub but changed here. It stays here as it is.' "$2" ;;
        gone-here) printf '%s: removed here but changed on GitHub. GitHub'"'"'s version is now %s' "$2" "$3" ;;
        folder) printf '%s: a note on one side and a folder on the other. This computer'"'"'s version stays as %s, and GitHub'"'"'s version is now %s' "$2" "$2" "$3" ;;
        type) printf '%s: a different kind of file on each side. This computer'"'"'s version stays as %s, and GitHub'"'"'s version is now %s' "$2" "$2" "$3" ;;
        *) printf '%s: changed in both places, and it cannot be joined line by line. This computer'"'"'s version stays as %s, and GitHub'"'"'s version is now %s' "$2" "$2" "$3" ;;
    esac
}
