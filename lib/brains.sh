#!/usr/bin/env bash
# More than one brain (amendment A19): the list, the brain a window is in,
# and switching. The screens are in brains-ui.sh.
#
# brains.tsv (config folder): id<TAB>absolute folder<TAB>name, one per line.
# BRAIN_DIR and BRAIN_NAME in the settings file stay, meaning "the brain that
# opens when you do not say"; they are only ever written together.
#
# Rules this file keeps:
#  - every write is a new file moved into place, under the `config` lock
#  - the file is parsed line by line, never sourced; a bad line is ignored
#  - a brain name is display text: never a path, a flag or a format string
#  - a window is in ONE brain (SOA_WIN_ID, also exported as SOA_BRAIN so
#    chats and helpers started from it inherit it); other windows and later
#    switches never change it behind its back
#  - nothing here stops, signals or touches a running chat

SOA_WIN_ID=''        # the brain this window is in (empty = not settled yet)
BRAINS_ID=() BRAINS_DIR=() BRAINS_NAME=()   # set by brains_read, same order
BRAINS_AT=0          # set by brains_index
BRAINS_NOTE=''       # set by brains_switch: the "still open" line, or empty
BRAINS_CHOSEN_NAME='' # while a brain is being added: the name the person typed
BRAINS_ADD_DIR=''    # while a brain is being added: its folder
BRAINS_SUGGEST=''    # while a brain is being added: the suggested folder name
BRAINS_ADD_USED=''   # set when, inside an add, the person chose a brain already on the list
BP_ID='' BP_DIR='' BP_NAME=''   # set by _brains_parse_line
BRAINS_IGNORED=()    # ids the last brains_read left out (a folder inside or around an earlier one)
# A brain that is being added is NOT on the list until the flow has worked: this
# window carries it here instead (see brains_add in brains-ui.sh).
SOA_PENDING_ID='' SOA_PENDING_DIR='' SOA_PENDING_NAME=''

brains_file() { printf '%s/brains.tsv\n' "$(config_dir)"; }

# A name for the list: one clean line, well-formed UTF-8.
_brains_name_ok() {
    local LC_ALL=C
    [ -n "$1" ] || return 1
    tsv_field_ok "$1" || return 1
    [[ "$1" != *[[:cntrl:]]* ]] || return 1
    _name_utf8_ok "$1"
}

# A name fit for a row from any text (a folder's name, an old setting).
_brains_row_name() {
    _name_clean_into "$1"
    _brains_name_ok "$NAME_CLEAN" || NAME_CLEAN='my brain'
    printf '%s\n' "$NAME_CLEAN"
}

# The BRAIN_NAME already in the settings, byte for byte when it can stand as a name.
_brains_keep_name() {
    if _brains_name_ok "$1"; then printf '%s\n' "$1"; else _brains_row_name "$1"; fi
}

# _brains_parse_line LINE: sets BP_ID, BP_DIR, BP_NAME; status 1 = bad line.
_brains_parse_line() {
    tsv_split "$1"
    [ "${#TSV_FIELDS[@]}" -eq 3 ] || return 1
    BP_ID="${TSV_FIELDS[0]}" BP_DIR="${TSV_FIELDS[1]}" BP_NAME="${TSV_FIELDS[2]}"
    slug_ok "$BP_ID" && [ "${BP_DIR:0:1}" = / ] && tsv_field_ok "$BP_DIR" && _brains_name_ok "$BP_NAME"
}

# brains_read: BRAINS_ID, BRAINS_DIR, BRAINS_NAME. A bad line, a repeated id and
# a folder that is inside, around or the same place as an earlier brain are
# ignored (the earlier row wins; BRAINS_IGNORED lists the ids left out).
brains_read() {
    local file line known=' ' r i bad
    local -a real=()
    BRAINS_ID=() BRAINS_DIR=() BRAINS_NAME=() BRAINS_IGNORED=()
    file="$(brains_file)"
    [ -f "$file" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        _brains_parse_line "$line" || continue
        case "$known" in *" $BP_ID "*) continue ;; esac
        known+="$BP_ID "
        r="$(resolve_path "$BP_DIR")" || r="$BP_DIR"
        bad=0
        for ((i = 0; i < ${#real[@]}; i++)); do
            if path_inside "$r" "${real[i]}" || path_inside "${real[i]}" "$r"; then bad=1; break; fi
        done
        if [ "$bad" = 1 ]; then BRAINS_IGNORED+=("$BP_ID"); continue; fi
        BRAINS_ID+=("$BP_ID") BRAINS_DIR+=("$BP_DIR") BRAINS_NAME+=("$BP_NAME")
        real+=("$r")
    done <"$file"
}

# brains_index ID: sets BRAINS_AT to the place of ID in the arrays; status 1 = not there.
brains_index() {
    local i
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        [ "${BRAINS_ID[i]}" = "$1" ] && { BRAINS_AT=$i; return 0; }
    done
    return 1
}

brains_count() { brains_read; printf '%s\n' "${#BRAINS_ID[@]}"; }

# brains_row ID: prints "folder<TAB>name" of a listed brain. Touches no globals
# the callers keep (it runs in its own shell when captured).
brains_row() {
    brains_read
    brains_index "$1" || return 1
    printf '%s\t%s\n' "${BRAINS_DIR[BRAINS_AT]}" "${BRAINS_NAME[BRAINS_AT]}"
}

_brains_same_dir() { [ "$(resolve_path "$1")" = "$(resolve_path "$2")" ]; }

# The brain that opens when nobody says: BRAIN_DIR and BRAIN_NAME in the settings.
_brains_default_dir() {
    local dir
    dir="$(config_get BRAIN_DIR)"
    [ -n "$dir" ] || dir="$(config_get PROJECTS_HOME)/brain"
    printf '%s\n' "$dir"
}

# brains_default_id: the id of the listed brain that is the default (status 1 = none).
brains_default_id() {
    local ddir i
    ddir="$(_brains_default_dir)"
    brains_read
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        if _brains_same_dir "${BRAINS_DIR[i]}" "$ddir"; then printf '%s\n' "${BRAINS_ID[i]}"; return 0; fi
    done
    return 1
}

# ---- the folder and the name of the brain this window is in -----------------

# brain_root: the folder of this window's brain, for every caller that goes on
# to build a path from it, run git in it, cd into it, write or remove there.
# Prints it and succeeds only when there is one (absolute, not empty); a window
# whose brain is gone fails with no output. Callers check the status.
brain_root() {
    local d
    d="$(brain_dir)" || return 1
    [ -n "$d" ] && [ "${d:0:1}" = / ] || return 1
    printf '%s\n' "$d"
}

# The one plain line said when a brain is gone and nothing was changed.
brain_gone_say() {
    ui_warn 'I cannot find that brain just now, so nothing was changed. Please go back to the main menu.'
}

# This window's brain: the listed row, or the one being added. A window that
# has a brain id and no row gets NOTHING (status 1, no output): it never
# falls back to the usual brain. Only a window with no brain id uses the
# usual one (settings), before brains_settle has run.
_brains_window_row() {
    if [ -n "${SOA_PENDING_ID:-}" ] && [ "${SOA_WIN_ID:-}" = "$SOA_PENDING_ID" ]; then
        printf '%s\t%s\n' "$SOA_PENDING_DIR" "$SOA_PENDING_NAME"
        return 0
    fi
    brains_row "$SOA_WIN_ID"
}

brain_dir() {
    local row
    if [ -n "${SOA_WIN_ID:-}" ]; then
        row="$(_brains_window_row)" || return 1
        printf '%s\n' "${row%%$'\t'*}"
        return 0
    fi
    _brains_default_dir
}

brain_name() {
    local row
    if [ -n "${SOA_WIN_ID:-}" ]; then
        row="$(_brains_window_row)" || return 1
        printf '%s\n' "${row#*$'\t'}"
        return 0
    fi
    config_get BRAIN_NAME
}

# The project list of the brain this window is in (status 1 when it has none).
projects_tsv() {
    if [ -z "${SOA_WIN_ID:-}" ]; then printf '%s/projects.tsv\n' "$(config_dir)"; return 0; fi
    _brains_window_row >/dev/null || return 1
    printf '%s/brains/%s/projects.tsv\n' "$(config_dir)" "$SOA_WIN_ID"
}

# Every project list that exists, one per line: one for each listed brain, or
# the old single list when there is no brain list yet.
brains_project_files() {
    local id f n=0
    brains_read
    for id in "${BRAINS_ID[@]}"; do
        f="$(config_dir)/brains/$id/projects.tsv"
        [ -f "$f" ] && { printf '%s\n' "$f"; n=$((n + 1)); }
    done
    [ "$n" -gt 0 ] || { f="$(config_dir)/projects.tsv"; [ -f "$f" ] && printf '%s\n' "$f"; }
    return 0
}

# ---- ids and names ----------------------------------------------------------

# brains_id_from_name NAME: ASCII letters lower-cased, digits kept, anything
# else becomes a dash; runs squeezed, ends trimmed, at most 24 characters;
# nothing left becomes "brain".
brains_id_from_name() {
    local LC_ALL=C s="$1" out='' c i
    for ((i = 0; i < ${#s}; i++)); do
        c="${s:i:1}"
        case "$c" in
            [a-z0-9]) out+="$c" ;;
            [A-Z]) out+="${c,,}" ;;
            *) out+='-' ;;
        esac
    done
    while [[ "$out" == *--* ]]; do out="${out//--/-}"; done
    out="${out#-}" out="${out%-}"
    out="${out:0:24}"
    out="${out%-}"
    printf '%s\n' "${out:-brain}"
}

# brains_unique_id NAME: the id for NAME that no listed brain has and no earlier
# brain left a project folder under (-2, -3...).
brains_unique_id() {
    local base id n=2
    base="$(brains_id_from_name "$1")"
    brains_read
    id="$base"
    while brains_index "$id" || [ -e "$(config_dir)/brains/$id" ]; do id="$base-$n"; n=$((n + 1)); done
    printf '%s\n' "$id"
}

# brains_name_taken NAME [EXCEPT_ID]: 0 when another listed brain has the same
# name (ASCII letters compared without regard to case).
brains_name_taken() {
    local LC_ALL=C want="${1,,}" i
    brains_read
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        [ "${BRAINS_ID[i]}" = "${2:-}" ] && continue
        [ "${BRAINS_NAME[i],,}" = "$want" ] && return 0
    done
    return 1
}

# brains_resolve REF: an id, or an exact name (ASCII case ignored) that only one
# brain has. Prints the id; status 1 = no such brain or not clear.
brains_resolve() {
    local LC_ALL=C want="${1,,}" i hit='' n=0
    brains_read
    if slug_ok "$1" && brains_index "$1"; then printf '%s\n' "$1"; return 0; fi
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        [ "${BRAINS_NAME[i],,}" = "$want" ] && { hit="${BRAINS_ID[i]}"; n=$((n + 1)); }
    done
    [ "$n" -eq 1 ] || return 1
    printf '%s\n' "$hit"
}
