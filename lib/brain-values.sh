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
#    lock, on the brain folder resolved once at the start, through a
#    temporary file beside brain.conf and one mv, and is committed at once as
#    that one file with hooks off. If the commit fails the file is put back
#    exactly as it was.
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

# Commit only brain.conf, hooks off, the same way Save my notes does. A file
# the brain has never held is added first (and taken out again by the caller
# if the commit fails).
_bvalues_commit() {
    local dir="$1" msg="$2"
    if ! git -C "$dir" --literal-pathspecs ls-files --error-unmatch -- brain.conf >/dev/null 2>&1; then
        git -C "$dir" --literal-pathspecs add -- brain.conf >/dev/null 2>&1 || return 1
    fi
    git -C "$dir" -c core.hooksPath=/dev/null --literal-pathspecs commit --only --no-verify --quiet \
        -m "$msg" -- brain.conf >/dev/null 2>&1
}

# Put brain.conf back as it was: BAK is a copy of it, or empty when there was none.
_bvalues_put_back() {
    local dir="$1" conf="$2" bak="$3" was_tracked="$4"
    if [ -n "$bak" ]; then mv -f -- "$bak" "$conf"; else rm -f -- "$conf"; fi
    [ "$was_tracked" = 1 ] || git -C "$dir" --literal-pathspecs rm --cached --force -q -- brain.conf >/dev/null 2>&1
    return 0
}

# Under the brain lock. MESSAGE then the pairs (see _bvalues_parse).
_bvalues_put_locked() {
    local msg="$1" dir conf tmp bak='' tracked=1
    local -a BV_KEYS
    local -A BV_VALS BV_OPTIONAL
    shift
    _bvalues_parse "$@" || { _bvalues_refuse 'That value cannot be saved.'; return 1; }
    dir="$(brain_canonical)" || { _bvalues_refuse 'I cannot find your brain folder.'; return 1; }
    conf="$dir/brain.conf"
    _bvalues_ready "$dir" "$conf" || return 1
    tmp="$(mktemp "$dir/.brain.conf.XXXXXX")" || { _bvalues_refuse 'I could not make a working file.'; return 1; }
    [ -f "$conf" ] && { cp -p -- "$conf" "$tmp" || { rm -f -- "$tmp"; return 1; }; }
    if ! _bvalues_rewrite "$conf" "$tmp"; then
        rm -f -- "$tmp"; _bvalues_refuse 'I could not write the new settings.'; return 1
    fi
    if [ -f "$conf" ] && cmp -s -- "$conf" "$tmp"; then rm -f -- "$tmp"; return 0; fi
    git -C "$dir" --literal-pathspecs ls-files --error-unmatch -- brain.conf >/dev/null 2>&1 || tracked=0
    if [ -f "$conf" ]; then
        bak="$(mktemp "$dir/.brain.conf.XXXXXX")" || { rm -f -- "$tmp"; return 1; }
        cp -p -- "$conf" "$bak" || { rm -f -- "$tmp" "$bak"; return 1; }
    fi
    mv -f -- "$tmp" "$conf" || { rm -f -- "$tmp" "$bak"; _bvalues_refuse 'I could not write the new settings.'; return 1; }
    if _bvalues_commit "$dir" "$msg"; then rm -f -- "$bak"; return 0; fi
    _bvalues_put_back "$dir" "$conf" "$bak" "$tracked"
    ui_warn 'I could not save that change in your brain. Nothing was changed.'
    return 1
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
