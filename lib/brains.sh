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
BP_ID='' BP_DIR='' BP_NAME=''   # set by _brains_parse_line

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

# _brains_parse_line LINE: sets BP_ID, BP_DIR, BP_NAME; status 1 = bad line.
_brains_parse_line() {
    tsv_split "$1"
    [ "${#TSV_FIELDS[@]}" -eq 3 ] || return 1
    BP_ID="${TSV_FIELDS[0]}" BP_DIR="${TSV_FIELDS[1]}" BP_NAME="${TSV_FIELDS[2]}"
    slug_ok "$BP_ID" && [ "${BP_DIR:0:1}" = / ] && tsv_field_ok "$BP_DIR" && _brains_name_ok "$BP_NAME"
}

# brains_read: BRAINS_ID, BRAINS_DIR, BRAINS_NAME (bad lines and repeated ids
# are ignored, so the first row of an id wins).
brains_read() {
    local file line known
    BRAINS_ID=() BRAINS_DIR=() BRAINS_NAME=()
    file="$(brains_file)"
    [ -f "$file" ] || return 0
    known=' '
    while IFS= read -r line || [ -n "$line" ]; do
        _brains_parse_line "$line" || continue
        case "$known" in *" $BP_ID "*) continue ;; esac
        known+="$BP_ID "
        BRAINS_ID+=("$BP_ID") BRAINS_DIR+=("$BP_DIR") BRAINS_NAME+=("$BP_NAME")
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
    local file line
    file="$(brains_file)"
    [ -f "$file" ] || return 1
    while IFS= read -r line || [ -n "$line" ]; do
        _brains_parse_line "$line" || continue
        [ "$BP_ID" = "$1" ] || continue
        printf '%s\t%s\n' "$BP_DIR" "$BP_NAME"
        return 0
    done <"$file"
    return 1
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

brain_dir() {
    local row
    if [ -n "${SOA_WIN_ID:-}" ] && row="$(brains_row "$SOA_WIN_ID")"; then
        printf '%s\n' "${row%%$'\t'*}"
        return 0
    fi
    _brains_default_dir
}

brain_name() {
    local row
    if [ -n "${SOA_WIN_ID:-}" ] && row="$(brains_row "$SOA_WIN_ID")"; then
        printf '%s\n' "${row#*$'\t'}"
        return 0
    fi
    config_get BRAIN_NAME
}

# The project list of the brain this window is in.
projects_tsv() {
    if [ -n "${SOA_WIN_ID:-}" ]; then printf '%s/brains/%s/projects.tsv\n' "$(config_dir)" "$SOA_WIN_ID"
    else printf '%s/projects.tsv\n' "$(config_dir)"; fi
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

# brains_unique_id NAME: the id for NAME that no listed brain has (-2, -3...).
brains_unique_id() {
    local base id n=2
    base="$(brains_id_from_name "$1")"
    brains_read
    id="$base"
    while brains_index "$id"; do id="$base-$n"; n=$((n + 1)); done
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

# ---- writing the list --------------------------------------------------------

# Under the config lock: write BRAINS_* as the whole list (new file, then move).
_brains_write_rows() {
    local file tmp i
    file="$(brains_file)"
    mkdir -p "$(dirname "$file")" || return 1
    tmp="$(mktemp "$file.XXXXXX")" || return 1
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        printf '%s\t%s\t%s\n' "${BRAINS_ID[i]}" "${BRAINS_DIR[i]}" "${BRAINS_NAME[i]}"
    done >"$tmp"
    mv -f "$tmp" "$file" || { rm -f "$tmp"; return 1; }
}

# Copy the old single project list to the first brain's own list (the old file stays).
_brains_copy_projects() {
    local old new tmp
    old="$(config_dir)/projects.tsv"
    new="$(config_dir)/brains/$1/projects.tsv"
    [ -f "$old" ] && [ ! -e "$new" ] || return 0
    mkdir -p "$(dirname "$new")" || return 1
    tmp="$(mktemp "$new.XXXXXX")" || return 1
    if cat -- "$old" >"$tmp"; then mv -f "$tmp" "$new"; else rm -f "$tmp"; return 1; fi
}

# Under the config lock: the default brain gets a row when it has none.
_brains_migrate_locked() {
    local ddir name id first=0 raw
    ddir="$(resolve_path "$(_brains_default_dir)")" || ddir="$(_brains_default_dir)"
    if brains_default_id >/dev/null; then
        # A brain on the list is never worked out from the Projects folder again.
        raw="$(config_read_raw BRAIN_DIR)" || raw=''
        [ -n "$raw" ] || _config_write_many BRAIN_DIR "$ddir"
        return 0
    fi
    [ "${#BRAINS_ID[@]}" -eq 0 ] && first=1
    name="$(_brains_row_name "$(config_get BRAIN_NAME)")"
    id="$(brains_unique_id "$name")"
    BRAINS_ID+=("$id") BRAINS_DIR+=("$ddir") BRAINS_NAME+=("$name")
    _brains_write_rows || return 1
    [ "$first" = 1 ] && _brains_copy_projects "$id"
    raw="$(config_read_raw BRAIN_DIR)" || raw=''
    [ -n "$raw" ] || _config_write_many BRAIN_DIR "$ddir"
    return 0
}

# Silent: a person with one brain sees nothing of this.
brains_migrate() {
    local raw
    raw="$(config_read_raw BRAIN_DIR)" || raw=''
    [ -n "$raw" ] && brains_default_id >/dev/null && return 0
    soa_with_lock config 10 _brains_migrate_locked
}

# brains_set_default ID: BRAIN_DIR and BRAIN_NAME change together, in one write.
brains_set_default() {
    soa_with_lock config 10 _brains_set_default_locked "$1"
}

_brains_set_default_locked() {
    brains_read
    brains_index "$1" || return 1
    config_value_ok BRAIN_DIR "${BRAINS_DIR[BRAINS_AT]}" || return 1
    _config_write_many BRAIN_DIR "${BRAINS_DIR[BRAINS_AT]}" BRAIN_NAME "${BRAINS_NAME[BRAINS_AT]}"
}

# brains_add_row ID DIR NAME: a new row (nothing changes if the id is taken).
brains_add_row() { soa_with_lock config 10 _brains_add_row_locked "$@"; }

_brains_add_row_locked() {
    brains_read
    brains_index "$1" && return 1
    BRAINS_ID+=("$1") BRAINS_DIR+=("$2") BRAINS_NAME+=("$3")
    _brains_write_rows
}

# brains_drop_row ID: takes the row off the list; the folder is never touched.
brains_drop_row() { soa_with_lock config 10 _brains_drop_row_locked "$1"; }

_brains_drop_row_locked() {
    local i keep_id=() keep_dir=() keep_name=()
    brains_read
    brains_index "$1" || return 0
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        [ "$i" = "$BRAINS_AT" ] && continue
        keep_id+=("${BRAINS_ID[i]}") keep_dir+=("${BRAINS_DIR[i]}") keep_name+=("${BRAINS_NAME[i]}")
    done
    BRAINS_ID=("${keep_id[@]}") BRAINS_DIR=("${keep_dir[@]}") BRAINS_NAME=("${keep_name[@]}")
    _brains_write_rows
}

# ---- keeping the list in step when the current brain is linked or renamed ----

# brains_adopt DIR NAME: the brain this window is in now lives in DIR and has
# NAME (or the name the person typed while adding one). The row changes, and so
# does the default pair when this brain is the default. Refused (plain line,
# nothing changed) for a folder or a name another brain has.
brains_adopt() {
    local dir="$1" name
    name="$(_brains_row_name "${BRAINS_CHOSEN_NAME:-$2}")"
    config_value_ok BRAIN_DIR "$dir" || { ui_warn 'I could not remember that folder.'; return 1; }
    soa_with_lock config 10 _brains_adopt_locked "$dir" "$name"
}

_brains_adopt_locked() {
    local dir="$1" name="$2" id i was_default=0 ddir
    brains_read
    id="${SOA_WIN_ID:-}"
    [ -n "$id" ] && brains_index "$id" || id="$(brains_default_id)"
    ddir="$(_brains_default_dir)"
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        [ "${BRAINS_ID[i]}" = "$id" ] && continue
        if _brains_same_dir "${BRAINS_DIR[i]}" "$dir"; then
            ui_warn "That folder is already used by another brain, so I did not use it."
            return 1
        fi
    done
    if brains_name_taken "$name" "$id"; then
        ui_warn 'Another brain already has that name. Nothing was changed.'
        return 1
    fi
    if [ -z "$id" ]; then
        id="$(brains_unique_id "$name")"
        BRAINS_ID+=("$id") BRAINS_DIR+=("$dir") BRAINS_NAME+=("$name")
        was_default=1
    else
        brains_index "$id"
        _brains_same_dir "${BRAINS_DIR[BRAINS_AT]}" "$ddir" && was_default=1
        BRAINS_DIR[BRAINS_AT]="$dir" BRAINS_NAME[BRAINS_AT]="$name"
    fi
    _brains_write_rows || return 1
    if [ "$was_default" = 1 ]; then _config_write_many BRAIN_DIR "$dir" BRAIN_NAME "$name" || return 1; fi
    return 0
}
