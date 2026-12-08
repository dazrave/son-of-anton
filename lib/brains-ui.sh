#!/usr/bin/env bash
# More than one brain (A19): the screens. Settings, Brain; the switch screen;
# adding and taking off a brain.
#
# A brain's name is free text. It always comes LAST on its line and is never
# put in a padded row or a box (terminals disagree about character widths),
# so lists of brains are drawn as plain lines and the key is read here.
# shellcheck disable=SC2153  # BRAINS_* names are set in brains.sh

# _brains_pick QUESTION INDEX... : plain list of the brains at those places in
# BRAINS_*; sets BRAINS_PICKED to the chosen id. Status 1 = back (0, Esc, Enter
# or the end of the input).
_brains_pick() {
    local question="$1" i n=0 key keys=' '
    local -a ids=()
    shift
    printf '\n'
    ui_say "$question"
    for i in "$@"; do
        n=$((n + 1))
        [ "$n" -gt 35 ] && break
        key="$(_ui_pick_key "$n")"
        ids+=("${BRAINS_ID[i]}")
        printf '  %s[%s%s%s]%s  %s%s%s\n' "$UI_DIM" "$UI_HOT" "$key" "$UI_DIM" "$UI_RESET" "$UI_BRIGHT" "${BRAINS_NAME[i]}" "$UI_RESET"
        keys+="$key "
    done
    printf '  %s[%s0%s]%s  Back%s\n' "$UI_DIM" "$UI_HOT" "$UI_DIM" "$UI_BRIGHT" "$UI_RESET"
    _ui_prompt_line
    while :; do
        ui_read_key || { printf '\n'; return 1; }
        case "$UI_KEY" in
            ESC|ENTER) printf '\n'; return 1 ;;
            0) printf '0\n'; return 1 ;;
        esac
        if [[ "$keys" == *" ${UI_KEY,,} "* ]]; then
            printf '%s\n' "$UI_KEY"
            for ((i = 0; i < ${#ids[@]}; i++)); do
                [ "$(_ui_pick_key $((i + 1)))" = "${UI_KEY,,}" ] && BRAINS_PICKED="${ids[i]}"
            done
            return 0
        fi
    done
}

# Places in BRAINS_* of every brain except the one this window is in.
_brains_others() {
    local i
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        [ "${BRAINS_ID[i]}" = "${SOA_WIN_ID:-}" ] || printf '%s\n' "$i"
    done
}

# Main menu, B: choose another brain.
brains_switch_screen() {
    local -a others
    brains_read
    ui_say "You are in: $(brain_name)"
    mapfile -t others < <(_brains_others)
    [ "${#others[@]}" -gt 0 ] || { ui_note 'You have no other brain yet.'; return 0; }
    _brains_pick 'Which brain do you want to go to?' "${others[@]}" || return 0
    _brains_switch_and_say "$BRAINS_PICKED"
}

# Main menu, Tab: straight to the next brain.
brains_switch_next() {
    local id
    id="$(brains_next_id)" || return 0
    _brains_switch_and_say "$id"
}

# Switch, then leave one plain line (what is still open in the brain left) for
# the next screen. In Settings it is printed at once instead.
_brains_switch_and_say() {
    if ! brains_switch "$1"; then ui_warn 'I could not switch brain. Nothing was changed.'; return 1; fi
    [ -z "$BRAINS_NOTE" ] || SOA_NOTICE="$(ui_note "$BRAINS_NOTE")"
    return 0
}

# ---- Settings, Brain ----------------------------------------------------------

brain_settings() {
    local dir n
    local -a rows
    while :; do
        dir="$(brain_dir)"
        n="$(brains_count)"
        rows=('1|Link or make a different brain|'
            '2|Check my folders|adds any that are missing'
            '3|Make a private copy on GitHub|keeps your notes safe online'
            '4|Add another brain|one more, kept apart')
        [ "$n" -ge 2 ] && rows+=('5|Switch brain|go to another brain' '6|Take a brain off this computer|its folder stays')
        rows+=('' '0|Back|')
        printf '\n'
        ui_note "Brain: $(brain_name)"
        ui_note "Folder: $dir"
        ui_note "Set to send to: $(_brain_dest_line "$dir")"
        ui_menu 'Brain' "${rows[@]}" || return 0
        case "$UI_CHOICE" in
            1) brain_link_step ;;
            2) if [ -d "$dir" ]; then brain_check_folders; else ui_warn 'I cannot find your brain folder.'; fi ;;
            3) brain_make_online_copy ;;
            4) brains_add ;;
            5) [ "$n" -ge 2 ] && _brains_settings_switch ;;
            6) [ "$n" -ge 2 ] && brains_remove_screen ;;
            0) return 0 ;;
        esac
    done
}

_brains_settings_switch() {
    brains_switch_screen
    if [ -n "${SOA_NOTICE:-}" ]; then printf '%s\n' "$SOA_NOTICE"; SOA_NOTICE=''; fi
}

# ---- adding a brain -------------------------------------------------------------

# Ask for the new brain's name until it is good and new. Sets BRAINS_NEW_NAME.
_brains_ask_name() {
    ui_note 'One line, up to 30 characters. Esc goes back.'
    while :; do
        ui_ask 'What do you want to call this brain?' '' || return 1
        _name_clean_into "$UI_ANSWER"
        _name_why
        if [ -n "$NAME_WHY" ]; then ui_warn "$NAME_WHY"; continue; fi
        if brains_name_taken "$NAME_CLEAN"; then
            ui_warn 'You already have a brain with that name. Please pick another.'
            continue
        fi
        BRAINS_NEW_NAME="$NAME_CLEAN"
        return 0
    done
}

# Does DIR hold something that already looks like a brain?
_brains_looks_like_brain() { [ -f "$1/brain.conf" ] || _brain_is_repo "$1"; }

# May a new brain use folder DIR? Says why not (plain line) and fails if not.
_brains_dir_usable() {
    local dir="$1" i
    brains_read
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        if _brains_same_dir "${BRAINS_DIR[i]}" "$dir"; then
            ui_warn "That folder already belongs to another brain, so I will not use it: $dir"
            return 1
        fi
    done
    if [ -L "$dir" ]; then ui_warn "That folder is a link, so I will not use it: $dir"; return 1; fi
    [ -e "$dir" ] || return 0
    [ -d "$dir" ] || { ui_warn "Something that is not a folder is already there: $dir"; return 1; }
    [ -z "$(ls -A -- "$dir" 2>/dev/null)" ] && return 0
    _brains_looks_like_brain "$dir" && return 0
    ui_warn "That folder already has other things in it, so I will not use it: $dir"
    return 1
}

# Put the window (and the exported brain) back on brain ID.
_brains_window_to() {
    SOA_WIN_ID="$1"
    if [ -n "$1" ]; then export SOA_BRAIN="$1"; else unset SOA_BRAIN; fi
}

# Back out of a half-made brain: the row goes, the window goes back. A folder
# that was made is never deleted; say where it is.
_brains_add_undo() {
    local id="$1" prev="$2" made="$3"
    _brains_window_to "$prev"
    brains_drop_row "$id"
    [ -z "$made" ] || ui_note "A folder was made and I left it as it is: $made"
}

# Settings, Brain, "Add another brain".
brains_add() {
    local id dir prev made='' rc
    local BRAINS_NEW_NAME=''
    printf '\n'
    _brains_ask_name || { ui_note 'No brain was added.'; return 1; }
    id="$(brains_unique_id "$BRAINS_NEW_NAME")"
    dir="$(config_get PROJECTS_HOME)/$id-brain"
    _brains_dir_usable "$dir" || return 1
    prev="${SOA_WIN_ID:-}"
    [ -e "$dir" ] || made="$dir"
    brains_add_row "$id" "$dir" "$BRAINS_NEW_NAME" || { ui_warn 'I could not add it. Nothing was changed.'; return 1; }
    _brains_window_to "$id"
    BRAIN_DEST=''
    BRAINS_CHOSEN_NAME="$BRAINS_NEW_NAME" BRAINS_ADD_DIR="$dir" BRAINS_SUGGEST="$id-brain" brain_link_step
    rc=$?
    if [ "$rc" -eq 0 ] && brains_set_default "$id"; then
        ui_tick "You are now in $BRAINS_NEW_NAME."
        return 0
    fi
    [ -z "$made" ] || [ -e "$made" ] || made=''
    [ -z "$made" ] && [ -n "${BRAIN_DEST:-}" ] && [ -e "$BRAIN_DEST" ] && made="$BRAIN_DEST"
    _brains_add_undo "$id" "$prev" "$made"
    ui_note 'No brain was added.'
    return 1
}

# ---- taking a brain off ------------------------------------------------------------

# brains_remove ID: takes the brain off the list. Its folder and everything in
# it stay. Refused for this window's brain and for one with a chat open.
brains_remove() {
    local id="$1" dir name open
    brains_read
    brains_index "$id" || return 1
    dir="${BRAINS_DIR[BRAINS_AT]}" name="${BRAINS_NAME[BRAINS_AT]}"
    if [ "$id" = "${SOA_WIN_ID:-}" ]; then ui_warn 'Switch to another brain first.'; return 1; fi
    open="$(chats_open_in "$dir")"
    if [ "$open" -gt 0 ]; then
        ui_warn "A chat is still open in $name. Please close it first."
        return 1
    fi
    ui_note "Folder: $dir"
    ui_say 'Your notes stay in that folder. Nothing is deleted.'
    ui_confirm "Take $name off this computer's list?" n || { ui_note 'Nothing was changed.'; return 1; }
    brains_drop_row "$id" || { ui_warn 'I could not change the list. Nothing was changed.'; return 1; }
    _brains_fix_default "$id"
    ui_tick "$name is off the list. Its folder was not touched."
}

# If the usual brain was the one taken off, the usual brain becomes this window's.
_brains_fix_default() {
    local ddir i
    ddir="$(_brains_default_dir)"
    brains_read
    brains_index "${SOA_WIN_ID:-}" || return 0
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        _brains_same_dir "${BRAINS_DIR[i]}" "$ddir" && return 0
    done
    brains_set_default "$SOA_WIN_ID"
}

brains_remove_screen() {
    local -a others
    brains_read
    mapfile -t others < <(_brains_others)
    [ "${#others[@]}" -gt 0 ] || { ui_note 'You have no other brain.'; return 0; }
    _brains_pick 'Which brain should come off this computer?' "${others[@]}" || return 0
    brains_remove "$BRAINS_PICKED"
}
