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

# bjoin_write_attrs DIR: write the launcher's rules. A file there that is
# the person's own (a plain file with other text in it) is first copied, once
# per brain, to <brain_state_home>/kept/<time>/attributes; BJOIN_ATTRS_KEPT
# then names that folder for the join to say (empty when nothing was kept).
bjoin_write_attrs() {
    local f flag
    BJOIN_ATTRS_KEPT=''
    f="$(_bjoin_gitpath "$1" info/attributes)" || return 1
    mkdir -p -- "${f%/*}" 2>/dev/null || return 1
    if [ -f "$f" ] && [ ! -L "$f" ] && [ -s "$f" ] && [ "$(cat -- "$f" 2>/dev/null; printf x)" != "${_BJOIN_ATTRS}x" ]; then
        flag="$(brain_state_home "$1")/attributes-kept" || return 1
        if [ ! -e "$flag" ]; then
            _bjoin_keep_attrs "$1" "$f" "$flag" || return 1
        fi
    fi
    printf '%s' "$_BJOIN_ATTRS" >"$f.soa.$BASHPID" && mv -f -- "$f.soa.$BASHPID" "$f"
}

# Copy the person's own attributes file F into a new kept folder, then mark
# FLAG so it is kept only once. 1 = it could not be kept (nothing written).
_bjoin_keep_attrs() {
    local dir="$1" f="$2" flag="$3" root stamp n=0 d
    root="$(brain_state_home "$dir")/kept" || return 1
    ( umask 077; mkdir -p -- "$root" ) 2>/dev/null || return 1
    stamp="$(date +%Y%m%d-%H%M%S)"
    d="$root/$stamp-attributes"
    until ( umask 077; mkdir -- "$d" ) 2>/dev/null; do
        n=$((n + 1)); [ "$n" -lt 100 ] || return 1
        d="$root/$stamp-attributes-$n"
    done
    ( umask 077; cat -- "$f" >"$d/attributes" ) 2>/dev/null && cmp -s -- "$f" "$d/attributes" || return 1
    printf '%s\n' "$d" >"$flag" 2>/dev/null || return 1
    BJOIN_ATTRS_KEPT="$d"
}

# The line a join says when the person's own attributes file was kept.
bjoin_attrs_line() {
    [ -n "${BJOIN_ATTRS_KEPT:-}" ] || return 0
    printf "Your own .git/info/attributes file was replaced by the launcher's. A copy of yours is kept in %s\n" "$BJOIN_ATTRS_KEPT"
}

# The entry at PATH in COMMIT: "MODE TYPE SHA", empty when there is none.
_bjoin_entry() {
    local rec
    rec=''
    IFS= read -r -d '' rec < <(brain_git -C "$1" --literal-pathspecs ls-tree -z "$2" -- "$3" 2>/dev/null)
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
    n="$(head -c 8000 < <(brain_git -C "$1" cat-file blob "$2" 2>/dev/null) | tr -cd '\000' | wc -c)"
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

# Keep both sides of ROOT (any kind but text): this computer's version under
# its name, GitHub's under BESIDE ('' when it was removed online). The files
# git left are first checked: anything not equal to a saved version was kept
# by the caller. Running it again gives the same result.
_bjoin_keep_both() {
    local dir="$1" head="$2" tip="$3" root="$4" beside="$5" p
    local -a left=()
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
    if [ -n "$beside" ]; then
        _bjoin_write_side "$dir" "$tip" "$root" "$beside" || return 1
    fi
    return 0
}

# Does ROOT need GitHub's version written beside it (GitHub has it, and it
# differs from this computer's)?
_bjoin_needs_beside() {
    local te
    te="$(_bjoin_entry "$1" "$3" "$4")"
    [ -n "$te" ] && [ "$(_bjoin_entry "$1" "$2" "$4")" != "$te" ]
}

_bjoin_plan_file() { _bjoin_gitpath "$1" soa-join-plan; }

# bjoin_settle DIR HEAD TIP: settle every note in question that is not text
# (keep both, see above). Safe to run again after a kill at ANY point: before
# it changes anything it writes a plan in the git folder (the commit before,
# the online save, then "KIND<TAB>ROOT<TAB>BESIDE" per note in question), and
# a later run for the same two saves works from that plan and from what is in
# the index and on disk, never from memory. Every step is a "make it so" (the
# file beside is GitHub's version under the planned name; the name itself is
# this computer's version), so running it twice changes nothing more. Copies
# of edited files are kept first. Sets BJOIN_TEXT (text notes, for the
# marker lines), BJOIN_BOTH_LINES, BJOIN_LIST (every name to save, the files
# beside included) and BRAIN_KEPT_DIR. The caller removes the plan
# (bjoin_finish_open does) once the chat's marker holds the list.
bjoin_settle() {
    local dir="$1" head="$2" tip="$3" plan day root kind beside h='' t='' line n p bh
    local -a roots=() kinds=() besides=() edited=() asides=()
    BJOIN_TEXT=() BJOIN_BOTH_LINES=() BJOIN_LIST=() BRAIN_KEPT_DIR=''
    plan="$(_bjoin_plan_file "$dir")" || return 1
    [ -f "$plan" ] && { IFS= read -r h; IFS= read -r t; } <"$plan"
    if [ -n "$h" ] && [ "$h" = "$head" ] && [ "$t" = "$tip" ]; then
        n=0
        while IFS= read -r line; do
            n=$((n + 1)); [ "$n" -gt 2 ] || continue
            IFS=$'\t' read -r kind root beside <<<"$line"
            if [ "$kind" = aside ]; then asides+=("$root"); continue; fi
            roots+=("$root") kinds+=("$kind") besides+=("$beside")
        done <"$plan"
    else
        day="$(date +%Y-%m-%d)"
        _bjoin_roots "$dir" "$head" "$tip"
        for root in "${BJOIN_ROOTS[@]}"; do
            case "$root" in *$'\t'* | *$'\n'*) return 1 ;; esac
            # A step cut short must stop the join, never read as "removed".
            kind="$(_bjoin_kind "$dir" "$head" "$tip" "$root")" || return 1
            case "$kind" in text | binary | type | folder | gone-here | gone-online) ;; *) return 1 ;; esac
            beside=''
            if [ "$kind" != text ] && _bjoin_needs_beside "$dir" "$head" "$tip" "$root"; then
                beside="$(_bjoin_beside "$dir" "$head" "$tip" "$root" "$day")" || return 1
                [ -n "$beside" ] || return 1
            fi
            roots+=("$root") kinds+=("$kind") besides+=("$beside")
            if [ "$kind" != text ]; then
                while IFS= read -r -d '' p; do
                    case "$p" in *$'\t'* | *$'\n'*) return 1 ;; esac
                    asides+=("$p")
                done < <(_bjoin_asides "$dir" "$head" "$tip" "$root")
            fi
        done
        { printf '%s\n%s\n' "$head" "$tip"
          for ((n = 0; n < ${#roots[@]}; n++)); do printf '%s\t%s\t%s\n' "${kinds[n]}" "${roots[n]}" "${besides[n]}"; done
          for p in "${asides[@]}"; do printf 'aside\t%s\t\n' "$p"; done
        } >"$plan.tmp" 2>/dev/null && mv -f -- "$plan.tmp" "$plan" || return 1
    fi
    # Copies first: anything under a note in question (or a file beside it)
    # that is not one of the saved versions.
    for ((n = 0; n < ${#roots[@]}; n++)); do
        [ "${kinds[n]}" != text ] || continue
        root="${roots[n]}" beside="${besides[n]}"
        while IFS= read -r -d '' p; do
            [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ] && ! _bjoin_known_content "$dir" "$head" "$tip" "$root" "$p" && edited+=("$p")
        done < <(_bjoin_left_for "$dir" "$root")
        if [ -n "$beside" ] && [ -f "$dir/$beside" ] && [ ! -L "$dir/$beside" ]; then
            bh="$(brain_git -C "$dir" hash-object --no-filters -- "$beside" 2>/dev/null)"
            [ "$bh" = "$(brain_git -C "$dir" rev-parse -q --verify "$tip:$root" 2>/dev/null)" ] || edited+=("$beside")
        fi
    done
    # git's aside copies (NAME~HEAD and the like) named in the plan: copied
    # first when edited, then removed (from the index and the folder), so a
    # later save can never take one for a note.
    for p in "${asides[@]}"; do
        [ -f "$dir/$p" ] && [ ! -L "$dir/$p" ] || continue
        _bjoin_known_content "$dir" "$head" "$tip" "${p%'~'*}" "$p" || edited+=("$p")
    done
    brain_keep_copy "$dir" "${edited[@]}" || return 1
    for p in "${asides[@]}"; do
        brain_git -C "$dir" --literal-pathspecs rm --cached -q --ignore-unmatch -- "$p" >/dev/null 2>&1 || return 1
        if [ -f "$dir/$p" ] || [ -L "$dir/$p" ]; then rm -f -- "$dir/$p" 2>/dev/null || return 1; fi
    done
    for ((n = 0; n < ${#roots[@]}; n++)); do
        root="${roots[n]}" kind="${kinds[n]}" beside="${besides[n]}"
        BJOIN_LIST+=("$root")
        if [ "$kind" = text ]; then BJOIN_TEXT+=("$root"); continue; fi
        _bjoin_keep_both "$dir" "$head" "$tip" "$root" "$beside" || return 1
        [ -z "$beside" ] || BJOIN_LIST+=("$beside")
        BJOIN_BOTH_LINES+=("$(_bjoin_both_line "$kind" "$(_brain_show "$root")" "$(_brain_show "$beside")")")
    done
    return 0
}

# _bjoin_asides DIR HEAD TIP ROOT: git's aside copies of ROOT (where a note
# and a folder clash git writes one side as ROOT~HEAD or ROOT~<save>), in the
# index or in the folder, NUL-separated. Only those exact suffixes.
_bjoin_asides() {
    local dir="$1" head="$2" tip="$3" root="$4" p suf rec
    local -A seen=()
    while IFS= read -r -d '' rec; do
        p="${rec#*$'\t'}"
        case "$p" in "$root~"*) seen["$p"]=1 ;; esac
    done < <(brain_git -C "$dir" ls-files -s -z 2>/dev/null)
    for p in "$dir/$root~"*; do
        [ -e "$p" ] || [ -L "$p" ] || continue
        seen["${p#"$dir/"}"]=1
    done
    for p in "${!seen[@]}"; do
        suf="${p#"$root~"}"
        case "$suf" in
            HEAD | MERGE_HEAD) ;;
            *)
                [[ "$suf" =~ ^[0-9a-f]{7,64}$ ]] || continue
                if [ "${tip#"$suf"}" = "$tip" ] && [ "${head#"$suf"}" = "$head" ]; then continue; fi
                ;;
        esac
        printf '%s\0' "$p"
    done
}

# Is the chat's join already settled (its marker holds the list, and no plan
# is left from a run that was cut short)?
bjoin_open_settled() {
    local mark plan n=0 line
    mark="$(_bjoin_chat_mark "$1")" && [ -f "$mark" ] || return 1
    plan="$(_bjoin_plan_file "$1")" || return 1
    [ ! -e "$plan" ] || return 1
    while IFS= read -r line; do n=$((n + 1)); done <"$mark"
    [ "$n" -gt 2 ]
}

# bjoin_finish_open DIR HEAD TIP: the ONE way an open join is made ready for
# a chat, used by soa save --join, by the recovery of a join cut short, and
# by soa save when it finds a chat's join that was never settled. It settles
# (keeps both where marker lines cannot work), then writes the chat's marker
# (commit before, online save, every name) in one step, then removes the
# plan. Safe to run again after a kill at any point. An already settled join
# only has its names read back (BJOIN_LIST, BJOIN_TEXT stays as listed).
bjoin_finish_open() {
    local dir="$1" head="$2" tip="$3" mark plan n=0 line
    mark="$(_bjoin_chat_mark "$dir")" || return 1
    plan="$(_bjoin_plan_file "$dir")" || return 1
    if bjoin_open_settled "$dir"; then
        BJOIN_LIST=() BJOIN_TEXT=() BJOIN_BOTH_LINES=() BRAIN_KEPT_DIR=''
        while IFS= read -r line; do n=$((n + 1)); [ "$n" -le 2 ] || BJOIN_LIST+=("$line"); done <"$mark"
        return 0
    fi
    bjoin_settle "$dir" "$head" "$tip" || return 1
    for line in "${BJOIN_LIST[@]}"; do case "$line" in *$'\n'*) return 1 ;; esac; done
    { printf '%s\n%s\n' "$head" "$tip"; printf '%s\n' "${BJOIN_LIST[@]}"; } >"$mark.tmp" 2>/dev/null \
        && mv -f -- "$mark.tmp" "$mark" || return 1
    rm -f -- "$plan"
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
