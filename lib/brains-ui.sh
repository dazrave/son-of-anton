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

# ---- setup: resume, never start the brain step over ------------------------------

# True when the brain has exactly one save and every file in it is one of the
# starter files (the fixed list in the template) holding the template's own
# content, whatever the save is called.
_brains_only_starter_files() {
    local dir="$1" tdir f
    local -A starter=()
    [ "$(brain_git -C "$dir" rev-list --count HEAD 2>/dev/null)" = 1 ] || return 1
    tdir="$(_brain_template_dir)"
    [ -d "$tdir" ] || return 1
    while IFS= read -r -d '' f; do starter["${f#"$tdir"/}"]=1; done < <(find "$tdir" -type f -print0)
    while IFS= read -r f; do
        [ -n "${starter[$f]:-}" ] || return 1
        cmp -s <(brain_git -C "$dir" cat-file blob "HEAD:$f" 2>/dev/null) "$tdir/$f" || return 1
    done < <(brain_git -C "$dir" ls-tree -r --name-only HEAD 2>/dev/null)
    return 0
}

# Send the saves that are left, or offer the online copy when there is none yet.
_brains_finish_online() {
    local dir="$1" name="$2" trusted=''
    # The one first version that holds only the launcher's own starter files
    # needs no extra warning (the private scan still runs), as when just made.
    _brains_only_starter_files "$dir" && trusted="$(brain_git -C "$dir" rev-parse --verify -q HEAD)"
    if [ -n "$(brain_git -C "$dir" remote 2>/dev/null)" ]; then _brain_copy_status "$dir" "$trusted"; return 0; fi
    if ! _gh_signed_in; then
        ui_note 'To keep a copy on GitHub later: Settings, Brain, Make a private copy on GitHub.'
        return 0
    fi
    ui_confirm 'Keep a private copy of this brain on GitHub?' y || return 0
    _brain_create_online "$dir" "$(_brain_clean_name "${dir##*/}")" "$trusted"
    return 0
}

# The setup step for the brain. When the usual brain is already a real brain
# (this launcher's own marks and its own git folder) it is never started over:
# keep it and carry on with what had not finished, or add a different one
# (all or nothing; this one stays on the list).
brain_setup_step() {
    local dir name
    dir="$(brain_root)" || { brain_link_step; return $?; }
    name="$(brain_name)" || { brain_link_step; return $?; }
    if [ ! -d "$dir" ]; then
        ! brains_ever_linked || ui_warn "I cannot find your brain folder: $dir"
        brain_link_step; return $?
    fi
    _brains_looks_like_brain "$dir" || { brain_link_step; return $?; }
    ui_say "Your brain is already set up: $name, in $dir."
    while :; do
        printf '\n'
        UI_MENU_DEFAULT=1 ui_menu 'Your brain' \
            '1|Keep it and carry on|' \
            '2|Choose a different one|this one stays on your list' \
            '' '0|Back|' || { [ "$UI_EOF" = 1 ] && return 1; return "$SOA_BACK"; }
        case "$UI_CHOICE" in
            1) _brains_finish_online "$dir" "$name"; return 0 ;;
            2) brains_add && return 0 ;;
            0) return "$SOA_BACK" ;;
        esac
    done
}

# ---- Settings, Brain ----------------------------------------------------------

brain_settings() {
    local dir n
    local -a rows
    while :; do
        brains_window_guard || return 0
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
        [ "$UI_CHOICE" = 0 ] || brains_window_guard || return 0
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

# Does DIR hold a brain made by this launcher? It has one of the launcher's own
# marker files (brain.conf, or the starter AGENTS.md) AND is its own git top
# level. Any other git project does not count.
_brains_looks_like_brain() {
    { [ -f "$1/brain.conf" ] || [ -f "$1/AGENTS.md" ]; } && _brain_is_repo "$1"
}

# May a new brain use folder DIR? Says why not (plain line) and fails if not.
_brains_dir_usable() {
    local dir="$1" other
    if other="$(brains_dir_clash "$dir")"; then
        ui_warn "That folder is the same as, inside, or around the brain $other, so I will not use it: $dir"
        return 1
    fi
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

# Back out of a half-made brain: the pending entry goes and the window goes
# back. The list was never touched. A folder that was made is never deleted;
# say where it is.
_brains_add_undo() {
    local prev="$1" made="$2"
    SOA_PENDING_ID='' SOA_PENDING_DIR='' SOA_PENDING_NAME=''
    _brains_window_to "$prev"
    [ -z "$made" ] || ui_note "A folder was made and I left it as it is: $made"
}

# Closed window, Ctrl-C or kill while a brain is being added: nothing was put
# on the list, so there is nothing to take back; just stop honestly.
_brains_add_abort() {
    trap - INT TERM HUP
    declare -F soa_locks_let_go >/dev/null && soa_locks_let_go
    SOA_PENDING_ID='' SOA_PENDING_DIR='' SOA_PENDING_NAME=''
    exit "$1"
}

# The flow worked: now (and only now) the brain goes on the list and becomes
# this window's and the usual brain.
_brains_add_commit() {
    local id="$1" dir="$SOA_PENDING_DIR" name="$SOA_PENDING_NAME"
    brains_add_row "$id" "$dir" "$name" || return 1
    brains_mark_linked
    SOA_PENDING_ID='' SOA_PENDING_DIR='' SOA_PENDING_NAME=''
    brains_set_default "$id" || { brains_drop_row "$id"; return 1; }
}

# Settings, Brain, "Add another brain". All or nothing: the brain is on the
# list only after the whole flow has worked.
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
    SOA_PENDING_ID="$id" SOA_PENDING_DIR="$dir" SOA_PENDING_NAME="$BRAINS_NEW_NAME"
    _brains_window_to "$id"
    BRAIN_DEST='' BRAINS_ADD_USED=''
    trap '_brains_add_abort 130' INT
    trap '_brains_add_abort 143' TERM
    trap '_brains_add_abort 129' HUP
    BRAINS_CHOSEN_NAME="$BRAINS_NEW_NAME" BRAINS_ADD_DIR="$dir" BRAINS_SUGGEST="$id-brain" brain_link_step
    rc=$?
    trap - INT TERM HUP
    if [ "$rc" -eq 0 ] && [ -n "$BRAINS_ADD_USED" ]; then
        # Chose a brain already on the list: nothing was added, the window is in it.
        SOA_PENDING_ID='' SOA_PENDING_DIR='' SOA_PENDING_NAME=''
        ui_tick "You are now in $BRAINS_ADD_USED."
        BRAINS_ADD_USED=''
        return 0
    fi
    if [ "$rc" -eq 0 ] && _brains_add_commit "$id"; then
        ui_tick "You are now in $BRAINS_NEW_NAME."
        return 0
    fi
    [ -z "$made" ] || [ -e "$made" ] || made=''
    [ -z "$made" ] && [ -n "${BRAIN_DEST:-}" ] && [ -e "$BRAIN_DEST" ] && made="$BRAIN_DEST"
    _brains_add_undo "$prev" "$made"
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
        ui_warn "Please close the chat that is still open in this brain first: $name"
        return 1
    fi
    ui_note "Folder: $dir"
    ui_say 'Your notes stay in that folder. Nothing is deleted.'
    ui_confirm "Take this brain off this computer's list: $name" n || { ui_note 'Nothing was changed.'; return 1; }
    brains_drop_row "$id" || { ui_warn 'I could not change the list. Nothing was changed.'; return 1; }
    _brains_set_aside "$id"
    _brains_fix_default "$id"
    ui_tick "Taken off the list, its folder was not touched: $name"
}

# The brain's own project list is moved aside (never deleted) so a later brain
# with the same name cannot inherit it: brains/ID to brains/.removed-ID-DATE.
_brains_set_aside() {
    local from to n=2
    from="$(config_dir)/brains/$1"
    [ -e "$from" ] || return 0
    to="$(config_dir)/brains/.removed-$1-$(date +%Y-%m-%d)"
    while [ -e "$to" ]; do to="$(config_dir)/brains/.removed-$1-$(date +%Y-%m-%d)-$n"; n=$((n + 1)); done
    mv -- "$from" "$to" || ui_note "I could not move the old project list aside. It is still in $from"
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
