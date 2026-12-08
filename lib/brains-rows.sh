#!/usr/bin/env bash
# More than one brain (A19), part 1b: writing the list (add, drop, migrate,
# adopt). Reading the list and the window's brain are in brains.sh. Every write
# is a new file moved into place, under the `config` lock.
# shellcheck disable=SC2153  # BRAINS_* names are set in brains.sh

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
    ddir="$(_brains_default_dir)"
    if brains_default_id >/dev/null; then
        # A brain on the list is never worked out from the Projects folder again.
        raw="$(config_read_raw BRAIN_DIR)" || raw=''
        [ -n "$raw" ] || _config_write_many BRAIN_DIR "$ddir"
        return 0
    fi
    [ "${#BRAINS_ID[@]}" -eq 0 ] && first=1
    name="$(_brains_keep_name "$(config_get BRAIN_NAME)")"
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

# Is folder DIR the same place as, inside, or around any listed brain other
# than EXCEPT_ID? Prints that brain's name. Status 0 = yes.
brains_dir_clash() {
    local dir="$1" except="${2:-}" i r me
    me="$(resolve_path "$dir")" || me="$dir"
    brains_read
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        [ "${BRAINS_ID[i]}" = "$except" ] && continue
        r="$(resolve_path "${BRAINS_DIR[i]}")" || r="${BRAINS_DIR[i]}"
        if path_inside "$me" "$r" || path_inside "$r" "$me"; then printf '%s\n' "${BRAINS_NAME[i]}"; return 0; fi
    done
    return 1
}

# brains_adopt DIR NAME: the brain this window is in now lives in DIR and has
# NAME (or the name the person typed while adding one). The row changes, and so
# does the default pair when this brain is the default. Refused (plain line,
# nothing changed) for a folder or name another brain has, a folder inside or
# around another brain's, and a window whose brain is not on the list. A brain
# that is still being added only changes the window's pending entry.
brains_adopt() {
    local dir="$1" name
    [ "${dir:0:1}" = / ] || { ui_warn 'I could not use that folder.'; return 1; }
    name="$(_brains_row_name "${BRAINS_CHOSEN_NAME:-$2}")"
    config_value_ok BRAIN_DIR "$dir" || { ui_warn 'I could not remember that folder.'; return 1; }
    soa_with_lock config 10 _brains_adopt_locked "$dir" "$name"
}

# Why a folder or a name cannot be used for brain ID (empty = fine).
_brains_adopt_check() {
    local dir="$1" name="$2" id="$3" other
    if other="$(brains_dir_clash "$dir" "$id")"; then
        printf 'That folder is the same as, inside, or around the brain %s, so I did not use it.\n' "$other"
        return 0
    fi
    if brains_name_taken "$name" "$id"; then printf 'Another brain already has that name. Nothing was changed.\n'; fi
    return 0
}

_brains_adopt_locked() {
    local dir="$1" name="$2" id was_default=0 ddir why
    brains_read
    id="${SOA_WIN_ID:-}"
    if [ -z "$id" ]; then id="$(brains_default_id)" || id=''
    elif [ "$id" != "${SOA_PENDING_ID:-}" ] && ! brains_index "$id"; then
        ui_warn 'This window is in a brain that was taken off the list, so nothing was changed.'
        return 1
    fi
    why="$(_brains_adopt_check "$dir" "$name" "$id")"
    if [ -n "$why" ]; then ui_warn "$why"; return 1; fi
    if [ -n "$id" ] && [ "$id" = "${SOA_PENDING_ID:-}" ]; then
        SOA_PENDING_DIR="$dir" SOA_PENDING_NAME="$name"
        return 0
    fi
    ddir="$(_brains_default_dir)"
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
    brains_record_origin "$id" "$dir"
    return 0
}

# Setup made or linked a brain at least once (the silent first-start row for the
# default folder does not count). New file, then move; under the config lock.
brains_ever_linked() { [ -f "$(config_dir)/brain-linked" ]; }
# Called only once the brain exists (made, linked or downloaded), never before.
brains_mark_linked() {
    local f tmp
    f="$(config_dir)/brain-linked"
    [ -f "$f" ] && return 0
    tmp="$(mktemp "$f.XXXXXX")" || return 0
    if printf 'yes\n' >"$tmp"; then mv -f "$tmp" "$f" || rm -f "$tmp"; else rm -f "$tmp"; fi
    return 0
}

# The online address of a brain is kept with it (config/brains/ID/origin) so a
# deleted folder can be brought back. Plain addresses only: nothing with
# sign-in details in it is ever written. New file, then move.
brains_record_origin() {
    local id="$1" dir="$2" url f tmp
    url="$(git -C "$dir" remote get-url origin 2>/dev/null)" || return 0
    case "$url" in '' | *://*@* | *[[:cntrl:]]*) return 0 ;; esac
    tsv_field_ok "$url" || return 0
    f="$(config_dir)/brains/$id/origin"
    mkdir -p "$(dirname "$f")" || return 0
    tmp="$(mktemp "$f.XXXXXX")" || return 0
    if printf '%s\n' "$url" >"$tmp"; then mv -f "$tmp" "$f" || rm -f "$tmp"; else rm -f "$tmp"; fi
    return 0
}

# brains_origin_of ID: the recorded online address (nothing, status 1, when none).
brains_origin_of() {
    local f url
    f="$(config_dir)/brains/$1/origin"
    [ -f "$f" ] && [ ! -L "$f" ] || return 1
    IFS= read -r url <"$f" || [ -n "$url" ] || return 1
    [ -n "$url" ] || return 1
    printf '%s\n' "$url"
}
