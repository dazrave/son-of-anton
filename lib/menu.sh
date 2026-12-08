#!/usr/bin/env bash
# Start-up order and the main menu. Every item calls one named function.

# First word of the person's name for the greeting.
_greet_name() {
    local name
    name="$(git config --global user.name 2>/dev/null)"
    name="${name%% *}"
    printf '%s\n' "${name:-${USER:-friend}}"
}

# "Last time: Claude · website · 2 h ago" from the launcher's history.
menu_last_time() {
    local last started ai project label
    last="$(history_last)"
    [ -n "$last" ] || return 0
    tsv_split "$last"
    started="${TSV_FIELDS[1]}" ai="${TSV_FIELDS[3]}" project="${TSV_FIELDS[4]}"
    provider_known "$ai" || return 0
    label="$(provider_call "$ai" label)"
    printf 'Last time: %s %s %s%s\n' "$label" "$G_DOT" "${project:+$project $G_DOT }" "$(ui_ago "$started")"
}

menu_header() {
    local last
    ui_clear
    name_load
    printf '\n'
    ui_banner "$(brain_name)"
    printf '\n'
    ui_say "$(ui_greeting "$(_greet_name)")"
    last="$(menu_last_time)"
    [ -n "$last" ] && ui_note "$last"
    if [ -n "${SOA_NOTICE:-}" ]; then
        printf '%s\n' "$SOA_NOTICE"
        SOA_NOTICE=''
    fi
    printf '\n'
}

# Draw the main menu once and read a key into UI_CHOICE. Status 1 = no input.
menu_show() {
    local -a helpers_row=() brain_row=()
    local hint='' tab=0
    declare -F helpers_menu >/dev/null && helpers_row=('6|Helpers|AIs that wait for your messages')
    # With one brain nothing here changes. With two or more: a row and the Tab key.
    if declare -F brains_count >/dev/null && [ "$(brains_count)" -ge 2 ]; then
        brain_row=('B|Switch brain|go to another brain')
        hint='Tab goes straight to the next brain.' tab=1
    fi
    UI_MENU_TAB="$tab" UI_MENU_HINT="$hint" UI_MENU_BACK=0 UI_MENU_DEFAULT=1 ui_menu 'What would you like to do?' \
        '1|New chat|start fresh' \
        '2|Carry on|pick up the last chat' \
        '3|Older chats|open any earlier chat' \
        '4|Work on a project|the AI reads up first' \
        '5|Pair up|a second AI checks the work' \
        "${helpers_row[@]}" \
        "${brain_row[@]}" \
        '' \
        'S|Settings|' \
        '0|Close|'
}

# Run one menu choice. Status 1 means close.
menu_dispatch() {
    case "$1" in
        [1-6]) brains_window_check || return 0 ;;
    esac
    case "$1" in
        1) chat_new ;;
        2) chat_carry_on ;;
        3) chat_older ;;
        4) projects_menu ;;
        5) pair_menu ;;
        6) helpers_menu; return 0 ;;
        B) brains_switch_screen; return 0 ;;
        TAB) brains_switch_next; return 0 ;;
        S) settings_menu; return 0 ;;
        0) return 1 ;;
    esac
    printf '\n'
    ui_pause
    return 0
}

soa_main_menu() {
    while :; do
        brains_window_check
        menu_header
        menu_show || return 0
        menu_dispatch "$UI_CHOICE" || return 0
    done
}

# Everything that happens between opening the launcher and the menu.
soa_start() {
    local no_update="$1"
    [ "$no_update" = 1 ] || tools_update_background
    brain_update_at_launch
    ui_intro
    if [ "$(config_get SETUP_DONE)" != yes ]; then
        setup_wizard
    elif [ -z "$(first_ready_ai)" ]; then
        # setup_ai_first_run asks "You have no AI set up yet..." itself.
        setup_ai_first_run
    fi
    declare -F space_launch_check >/dev/null && space_launch_check
    soa_main_menu
    ui_say 'See you soon.'
}

# `soa --setup-only`: the first-time wizard and nothing else.
# Status 0 = setup is done (now or before), non-zero = it was cancelled.
soa_setup_only() {
    if [ "$(config_get SETUP_DONE)" = yes ]; then
        ui_say 'Setup is already done.'
        return 0
    fi
    setup_wizard
}
