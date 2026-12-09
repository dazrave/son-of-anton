#!/usr/bin/env bash
# Plain values kept in the brain's brain.conf (KEY=VALUE lines), read and
# written in one safe way for every setting that lives there: the tone
# settings (talk.sh, TALK and TALK_NOTE) and the assistant's name (name.sh,
# NAME).
#
# Rules this file keeps:
#  - brain.conf is parsed, never sourced; a value is plain text and is never
#    treated as a path, a command or a format
#  - a change rewrites only the lines for the keys given, under the brain
#    lock, on the brain folder resolved once at the start. The save holds
#    ONLY that change (built from the last saved brain.conf), never another
#    unsaved edit; the working file gets the same change through a temporary
#    file beside it and one mv. If the save fails nothing is changed.
#  - a brain.conf that is a link, is not an ordinary file, or cannot be
#    written is refused with a plain line and nothing is changed
#  - nothing here pushes anything

# brain_value_get KEY: print the value of the first KEY= line of the brain's
# brain.conf (a commented line is not a setting). Status 1 when there is no
# such line, no brain.conf, or brain.conf is a link (a link is never read).
brain_value_get() {
    local conf root
    root="$(brain_root)" || return 1
    conf="$root/brain.conf"
    [ -f "$conf" ] && [ ! -L "$conf" ] || return 1
    _brain_conf_raw "$1"
}

# Say why nothing was changed, in plain words. Returns 1.
_bvalues_refuse() { ui_warn "$1 Nothing was changed."; return 1; }

# May brain.conf be rewritten? Not through a link, not without its folder.
_bvalues_ready() {
    local dir="$1" conf="$2"
    [ -d "$dir" ] || { _bvalues_refuse 'I cannot find your brain folder.'; return 1; }
    if [ -L "$conf" ]; then _bvalues_refuse 'Your brain settings file is a link, so I will not change it.'; return 1; fi
    if [ -e "$conf" ] && [ ! -f "$conf" ]; then _bvalues_refuse 'Your brain settings file is not an ordinary file.'; return 1; fi
    if [ ! -w "$dir" ] || { [ -e "$conf" ] && [ ! -w "$conf" ]; }; then
        _bvalues_refuse 'Your brain settings file cannot be written to.'; return 1
    fi
    _brain_is_repo "$dir" || { _bvalues_refuse 'Your brain is not ready for saving yet.'; return 1; }
}

_bvalues_key_ok() { local LC_ALL=C; [[ "$1" =~ ^[A-Z][A-Z0-9_]*$ ]]; }

# _bvalues_plain_line VALUE: 0 when VALUE holds no byte 0x01 to 0x1F or 0x7F
# (so no newline, return or tab). Byte rules under LC_ALL=C: the same answer on
# every computer, and nothing else is refused (U+2028 is fine, for example).
_bvalues_plain_line() {
    local LC_ALL=C
    [[ "$1" != *[$'\x01'-$'\x1f'$'\x7f']* ]]
}

# Sets BV_KEYS (names, in the order given), BV_VALS (by name) and BV_OPTIONAL
# (names that are only added when their value is not empty). Each pair is
# KEY=VALUE, or ?KEY=VALUE for an optional one. Status 1 for a bad key, a
# repeated key, or a value that is not one plain line.
_bvalues_parse() {
    local pair key optional
    BV_KEYS=()
    BV_VALS=()
    BV_OPTIONAL=()
    for pair in "$@"; do
        key="${pair%%=*}"
        [[ "$pair" == *=* ]] || return 1
        optional=''
        if [[ "$key" == '?'* ]]; then key="${key#\?}"; optional=1; fi
        # Checked before the key is used as an array index (an empty one is an error).
        _bvalues_key_ok "$key" || return 1
        [ -z "$optional" ] || BV_OPTIONAL["$key"]=1
        [ -z "${BV_VALS[$key]+x}" ] || return 1
        pair="${pair#*=}"
        _bvalues_plain_line "$pair" || return 1
        BV_KEYS+=("$key")
        BV_VALS["$key"]="$pair"
    done
    [ "${#BV_KEYS[@]}" -gt 0 ]
}

# _bvalues_rewrite CONF OUT: copy CONF to OUT, replacing only the first line
# of each key in BV_KEYS (a commented line is not a setting). Every other
# line, comment and line ending is copied as it was. Missing keys are added at
# the end, in the order given; an optional key with an empty value is only
# written where its line already exists.
_bvalues_rewrite() {
    local conf="$1" out="$2" line nl cr key lastnl=1 buf=''
    local -A seen=()
    if [ -f "$conf" ]; then
        while :; do
            if IFS= read -r line; then nl=$'\n'
            else [ -n "$line" ] || break; nl=''; fi
            cr=''
            [[ "$line" == *$'\r' ]] && cr=$'\r'
            key="${line%%=*}"
            if [[ "$line" == *=* ]] && [ -n "$key" ] && [ -n "${BV_VALS[$key]+x}" ] && [ -z "${seen[$key]+x}" ]; then
                seen["$key"]=1
                line="$key=${BV_VALS[$key]}$cr"
            fi
            buf+="$line$nl"
            if [ -n "$nl" ]; then lastnl=1; else lastnl=0; fi
        done <"$conf"
    fi
    _bvalues_missing seen "$lastnl"
    buf+="$BV_TAIL"
    # One write, and its status is the answer: a cut-short file never goes on.
    printf '%s' "$buf" >"$out" || return 1
}

# BV_TAIL = the lines for keys not yet in the file (see _bvalues_rewrite). SEEN
# is the name of the array of keys already replaced; LASTNL says whether the
# file's last line ended with a newline (the tail starts with one if not). Set
# as a variable, never captured: a capture would drop the final newline.
_bvalues_missing() {
    local -n _seen="$1"
    local key add='' lead=''
    for key in "${BV_KEYS[@]}"; do
        [ -z "${_seen[$key]+x}" ] || continue
        [ -n "${BV_OPTIONAL[$key]+x}" ] && [ -z "${BV_VALS[$key]}" ] && continue
        add+="$key=${BV_VALS[$key]}"$'\n'
    done
    [ -n "$add" ] && [ "$2" != 1 ] && lead=$'\n'
    BV_TAIL="$lead$add"
}

# The saved version is built from the LAST SAVED brain.conf plus the key
# change, in a private temporary index (as msg-store.sh does), so any other
# unsaved edit in the working file is never saved with it; the same key
# change is then made to the index entry and to the working file, and every
# other line there stays as it was (and stays unsaved).

# _bvalues_blob_of DIR SPEC OUT: write the blob SPEC (e.g. HEAD:brain.conf)
# to OUT. Status 1 when there is none; BV_MODE = its mode (100644 or 100755).
_bvalues_blob_of() {
    local dir="$1" spec="$2" out="$3" meta
    meta="$(brain_git -C "$dir" ls-tree "${spec%%:*}" -- "${spec#*:}" 2>/dev/null)"
    [ -n "$meta" ] || return 1
    BV_MODE="${meta%% *}"
    case "$BV_MODE" in 100644|100755) ;; *) return 2 ;; esac
    brain_git -C "$dir" cat-file blob "$spec" >"$out" 2>/dev/null
}

# The index entry for brain.conf (when it differs from HEAD's) into OUT.
_bvalues_staged_of() {
    local dir="$1" out="$2" head_id="$3" meta id
    meta="$(brain_git -C "$dir" ls-files -s -- brain.conf 2>/dev/null)"
    [ -n "$meta" ] || return 1
    id="${meta#* }"
    id="${id%% *}"
    [ "$id" != "$head_id" ] || return 1
    brain_git -C "$dir" cat-file blob "$id" >"$out" 2>/dev/null
}

# A new save of SAVED (a file) as brain.conf on top of HEAD, made with a
# private index; then HEAD is moved to it only if HEAD is still what it was.
_bvalues_commit_file() {
    local dir="$1" saved="$2" tmpd="$3" msg="$4" head="$5" blob tree new
    local -a parent=()
    blob="$(brain_git -C "$dir" hash-object -w --no-filters -- "$saved" 2>/dev/null)" || return 1
    BV_BLOB="$blob"
    if [ -n "$head" ]; then
        GIT_INDEX_FILE="$tmpd/index" brain_git -C "$dir" read-tree "$head" >/dev/null 2>&1 || return 1
        parent=(-p "$head")
    else
        GIT_INDEX_FILE="$tmpd/index" brain_git -C "$dir" read-tree --empty >/dev/null 2>&1 || return 1
    fi
    GIT_INDEX_FILE="$tmpd/index" brain_git -C "$dir" update-index --add --cacheinfo "$BV_MODE,$blob,brain.conf" >/dev/null 2>&1 || return 1
    tree="$(GIT_INDEX_FILE="$tmpd/index" brain_git -C "$dir" write-tree 2>/dev/null)" || return 1
    new="$(brain_git -C "$dir" commit-tree "$tree" "${parent[@]}" -m "$msg" 2>/dev/null)" || return 1
    brain_git -C "$dir" update-ref -m "$msg" HEAD "$new" "${head:-0000000000000000000000000000000000000000}" >/dev/null 2>&1
}

# Put the key change into the index entry: a staged version gets the change
# too; otherwise the entry becomes the new saved version (nothing lined up).
_bvalues_index() {
    local dir="$1" tmpd="$2" head_id="$3" blob="$BV_BLOB"
    if _bvalues_staged_of "$dir" "$tmpd/staged" "$head_id"; then
        _bvalues_rewrite "$tmpd/staged" "$tmpd/staged.new" || return 1
        blob="$(brain_git -C "$dir" hash-object -w --no-filters -- "$tmpd/staged.new" 2>/dev/null)" || return 1
    fi
    brain_git -C "$dir" update-index --add --cacheinfo "$BV_MODE,$blob,brain.conf" >/dev/null 2>&1
}

# The whole change, in TMPD (a private folder the caller removes).
_bvalues_change() {
    local dir="$1" conf="$2" tmpd="$3" msg="$4" head head_id='' work rc
    BV_MODE=100644
    head="$(brain_git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null)"
    if [ -n "$head" ]; then
        _bvalues_blob_of "$dir" "$head:brain.conf" "$tmpd/base"
        rc=$?
        [ "$rc" -ne 2 ] || { _bvalues_refuse 'Your saved brain settings file is not an ordinary file.'; return 1; }
        [ "$rc" -eq 0 ] && head_id="$(brain_git -C "$dir" rev-parse -q --verify "$head:brain.conf" 2>/dev/null)"
    fi
    _bvalues_rewrite "$tmpd/base" "$tmpd/saved" || { _bvalues_refuse 'I could not write the new settings.'; return 1; }
    if _brain_stream_secret <"$tmpd/saved"; then
        _bvalues_refuse 'That would save something that looks like a password or key in your brain settings.'
        return 1
    fi
    work="$(mktemp "$dir/.brain.conf.XXXXXX")" || { _bvalues_refuse 'I could not make a working file.'; return 1; }
    [ -f "$conf" ] && { cp -p -- "$conf" "$work" || { rm -f -- "$work"; return 1; }; }
    _bvalues_rewrite "$conf" "$work" || { rm -f -- "$work"; _bvalues_refuse 'I could not write the new settings.'; return 1; }
    if [ -f "$tmpd/base" ] && cmp -s -- "$tmpd/base" "$tmpd/saved"; then
        BV_BLOB="$head_id"
    elif ! _bvalues_commit_file "$dir" "$tmpd/saved" "$tmpd" "$msg" "$head"; then
        rm -f -- "$work"
        ui_warn 'I could not save that change in your brain. Nothing was changed.'
        return 1
    fi
    _bvalues_index "$dir" "$tmpd" "$head_id" || ui_warn 'The change is saved, but git may show brain.conf as changed until the next save.'
    if [ -f "$conf" ] && cmp -s -- "$conf" "$work"; then rm -f -- "$work"; return 0; fi
    mv -f -- "$work" "$conf" || { rm -f -- "$work"; ui_warn 'The change is saved, but I could not update the settings file on this computer.'; return 1; }
    return 0
}

# Under the brain lock. MESSAGE then the pairs (see _bvalues_parse).
_bvalues_put_locked() {
    local msg="$1" dir conf tmpd rc
    local -a BV_KEYS
    local -A BV_VALS BV_OPTIONAL
    shift
    _bvalues_parse "$@" || { _bvalues_refuse 'That value cannot be saved.'; return 1; }
    dir="$(brain_canonical)" || { _bvalues_refuse 'I cannot find your brain folder.'; return 1; }
    conf="$dir/brain.conf"
    _bvalues_ready "$dir" "$conf" || return 1
    if _brain_midway "$dir"; then _bvalues_refuse 'Your brain is part way through being brought together.'; return 1; fi
    brain_tidy_leftovers "$dir"
    # The private index lives in the brain's own git folder: a chat may point
    # TMPDIR at a test folder that is gone by now.
    if ! tmpd="$(brain_git -C "$dir" rev-parse --absolute-git-dir 2>/dev/null)" || ! tmpd="$(mktemp -d "$tmpd/soa-conf.XXXXXX")"; then
        _bvalues_refuse 'I could not make a working file.'
        return 1
    fi
    _bvalues_change "$dir" "$conf" "$tmpd" "$msg"
    rc=$?
    rm -rf -- "$tmpd"
    return "$rc"
}

# brain_conf_put MESSAGE KEY=VALUE [?KEY=VALUE...]: make brain.conf hold
# exactly these values and commit that one file with MESSAGE. A key marked
# with ? is only added when its value is not empty. 0 = saved (or already so),
# 1 = nothing changed (a plain line was shown), 75 = the brain was busy.
brain_conf_put() {
    local rc
    soa_with_lock brain "${SOA_BRAIN_LOCK_WAIT:-30}" _bvalues_put_locked "$@"
    rc=$?
    [ "$rc" -eq 75 ] && ui_warn 'Your brain is being updated just now. Please try again in a moment.'
    return "$rc"
}
