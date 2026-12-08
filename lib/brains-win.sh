#!/usr/bin/env bash
# More than one brain (A19), part 2: which brain a window is in, and switching.
# The list and its rules are in brains.sh; the screens are in brains-ui.sh.
# shellcheck disable=SC2153  # BRAINS_* names are set in brains.sh

# Plain list of the brains, one name per line (to standard error).
_brains_say_list() {
    local i
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do ui_note "  ${BRAINS_NAME[i]}" >&2; done
}

# One plain line when the list had a brain left out because its folder is
# inside, around or the same place as an earlier brain's.
_brains_say_ignored() {
    [ "${#BRAINS_IGNORED[@]}" -gt 0 ] || return 0
    ui_warn 'One brain on the list has a folder inside another brain'"'"'s folder (or the same one), so I left it out.' >&2
}

# brains_settle [BRAIN_OPTION]: decide the brain this window is in and export
# SOA_BRAIN so chats, helpers and second opinions started from it inherit it.
# --brain wins, then an inherited SOA_BRAIN, then the default. A bad --brain
# or (when SOA_BRAIN_STRICT=1, for soa msg and soa second-opinion) a bad
# inherited SOA_BRAIN is refused with status 1: never another brain's folder.
brains_settle() {
    local ref="${1:-}" id inherited="${SOA_BRAIN:-}"
    brains_migrate
    brains_read
    _brains_say_ignored
    if [ -n "$ref" ]; then
        if ! id="$(brains_resolve "$ref")"; then
            ui_warn "I do not know a brain called $(_brain_show "$ref"). These are your brains:" >&2
            _brains_say_list
            return 1
        fi
    elif [ -n "$inherited" ]; then
        if slug_ok "$inherited" && brains_index "$inherited"; then id="$inherited"
        elif [ "${SOA_BRAIN_STRICT:-0}" = 1 ]; then
            printf 'This chat belongs to a brain that is not on this computer'"'"'s list now, so I did nothing.\n' >&2
            return 1
        else
            ui_warn 'The brain this window was started for is not on the list, so I opened your usual brain.'
            id=''
        fi
    fi
    [ -n "${id:-}" ] || id="$(brains_default_id)" || id=''
    SOA_WIN_ID="$id"
    if [ -n "$id" ]; then export SOA_BRAIN="$id"; else unset SOA_BRAIN; fi
    return 0
}

# brains_window_check: the ONE place that notices a window whose brain was
# taken off the list from another window. Status 1 (and SOA_NOTICE holds one
# line) when it was: the window moves to the usual brain and nothing else
# happens this time. Runs at the top of the main menu loop, before menu
# choices 1 to 6, on entering Settings, and before every action in Settings and
# the Brain screen. A brain that is still being added counts as there.
brains_window_check() {
    local id
    [ -n "${SOA_WIN_ID:-}" ] || return 0
    [ "$SOA_WIN_ID" != "${SOA_PENDING_ID:-}" ] || return 0
    ( brains_row "$SOA_WIN_ID" ) >/dev/null && return 0
    brains_migrate
    id="$(brains_default_id)" || id=''
    SOA_WIN_ID="$id"
    if [ -n "$id" ]; then export SOA_BRAIN="$id"; else unset SOA_BRAIN; fi
    SOA_NOTICE="$(ui_warn "That brain was taken off the list in another window. You are now in $(brain_name).")"
    return 1
}

# For the Settings screens: check, and when the window had to move, say so at
# once. Status 1 = leave this screen (the main menu comes back in the new brain).
brains_window_guard() {
    brains_window_check && return 0
    printf '%s\n' "$SOA_NOTICE"
    SOA_NOTICE=''
    return 1
}

# Commands that leave before the menu (soa save and the like) must settle the
# brain strictly first, so they never act on the usual brain by accident:
#   brains_settle_strict || exit 1
brains_settle_strict() { SOA_BRAIN_STRICT=1 brains_settle "$@"; }

# chats_open_in DIR: how many chats this launcher knows are open in DIR or below.
chats_open_in() {
    local root file pid dir n=0
    root="$(resolve_path "$1")" || { printf '0\n'; return 0; }
    for file in "$(state_dir)"/running/*; do
        [ -f "$file" ] || continue
        pid="${file##*/}"
        [[ "$pid" =~ ^[0-9]+$ ]] || continue
        kill -0 "$pid" 2>/dev/null || continue
        IFS=$'\t' read -r dir _ <"$file"
        path_inside "$(resolve_path "$dir")" "$root" && n=$((n + 1))
    done
    printf '%s\n' "$n"
}

# The line said after a switch; nothing when no chat is open in the brain left.
_brains_left_note() {
    local n="$1" name="$2"
    case "$n" in
        0) return 0 ;;
        1) printf '1 chat is still open in %s. It carries on there.\n' "$name" ;;
        *) printf '%s chats are still open in %s. They carry on there.\n' "$n" "$name" ;;
    esac
}

# brains_switch ID: this window and the default for later windows move to ID,
# then the usual launch-time update runs for it. A chat that is open is never
# touched. BRAINS_NOTE holds the "still open" line (empty when none). Status 1
# = nothing changed (unknown brain, or the settings could not be written).
brains_switch() {
    local id="$1" old_dir old_name n
    BRAINS_NOTE=''
    brains_read
    brains_index "$id" || return 1
    [ "$id" = "${SOA_WIN_ID:-}" ] && return 0
    old_dir="$(brain_dir)" old_name="$(brain_name)"
    n="$(chats_open_in "$old_dir")"
    brains_set_default "$id" || return 1
    SOA_WIN_ID="$id"
    export SOA_BRAIN="$id"
    brain_update_at_launch
    BRAINS_NOTE="$(_brains_left_note "$n" "$old_name")"
    return 0
}

# brains_next_id: the brain after this window's one, in list order.
brains_next_id() {
    local i
    brains_read
    [ "${#BRAINS_ID[@]}" -ge 2 ] || return 1
    brains_index "${SOA_WIN_ID:-}" || BRAINS_AT=-1
    i=$(((BRAINS_AT + 1) % ${#BRAINS_ID[@]}))
    printf '%s\n' "${BRAINS_ID[i]}"
}
