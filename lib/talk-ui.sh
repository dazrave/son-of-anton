#!/usr/bin/env bash
# The screens for "How your AI talks": the on/off list shared by setup and
# Settings, the "In my own words" line, and the setup step. The switches and
# the saving are in talk.sh.
#
# A number flips a row, Enter is Done (that is when it is saved), 0 goes back
# and saves nothing.

TALK_ROWS=()

# TALK_ROWS = the menu items for the current choice. MODE settings adds the
# "In my own words" row after the switches.
_talk_rows() {
    local row id label note i=0 mark key
    TALK_ROWS=()
    for row in "${SOA_TALK_SWITCHES[@]}"; do
        IFS='|' read -r id label note <<<"$row"
        i=$((i + 1))
        key="$(_ui_pick_key "$i")"
        mark='[ ]'
        _talk_is_on "$id" && mark='[x]'
        TALK_ROWS+=("$key|$mark $label|$note")
    done
    if [ "$1" = settings ]; then
        i=$((i + 1))
        note="${TALK_NOTE_TEXT:-nothing yet}"
        [ "${#note}" -gt 28 ] && note="${note:0:25}..."
        TALK_ROWS+=("$(_ui_pick_key "$i")|In my own words|$note")
    fi
    TALK_ROWS+=('' 'D|Done|press Enter to save')
    TALK_ROWS+=('0|Back|change nothing')
}

_talk_is_on() {
    local i
    for ((i = 0; i < ${#TALK_ON[@]}; i++)); do [ "${TALK_ON[i]}" = "$1" ] && return 0; done
    return 1
}

# Which entry is KEY (1-based)? 0 = none.
_talk_index_of_key() {
    local k="${1,,}" i
    for ((i = 1; i <= ${#SOA_TALK_SWITCHES[@]} + 1; i++)); do
        [ "$(_ui_pick_key "$i")" = "$k" ] && { printf '%s\n' "$i"; return 0; }
    done
    printf '0\n'
}

# One line typed by the person, kept only if it is not a back-out.
_talk_ask_note() {
    ui_note 'One line, up to 200 characters. Type - on its own to clear it.'
    ui_ask 'In my own words' '' || return 0
    case "$UI_ANSWER" in
        '') ;;
        -) TALK_NOTE_TEXT='' ;;
        *)
            [ "${#UI_ANSWER}" -gt "$SOA_TALK_NOTE_MAX" ] && ui_note "That was cut to $SOA_TALK_NOTE_MAX characters."
            TALK_NOTE_TEXT="$(_talk_clean_note "$UI_ANSWER")" ;;
    esac
    return 0
}

_talk_done() {
    if talk_save "$TALK_NOTE_TEXT" "${TALK_ON[@]}"; then
        ui_tick 'Saved. Your AI will talk this way from your next new chat.'
        return 0
    fi
    return 1
}

# talk_screen MODE: MODE is setup or settings. TALK_ON and TALK_NOTE_TEXT hold
# the starting choice. 0 = saved, 1 = backed out or could not save.
talk_screen() {
    local mode="$1" n="${#SOA_TALK_SWITCHES[@]}" idx
    local -a ids
    mapfile -t ids < <(talk_ids)
    while :; do
        printf '\n'
        [ "$mode" = settings ] && ui_note 'A change shows in your next new chat. A chat you carry on keeps what it had.'
        _talk_rows "$mode"
        UI_MENU_DEFAULT=D UI_MENU_BACK=0 ui_menu 'How should your AI talk to you?' "${TALK_ROWS[@]}"
        case "$UI_CHOICE" in
            0) ui_note 'Nothing was changed.'; return 1 ;;
            D) _talk_done; return $? ;;
        esac
        idx="$(_talk_index_of_key "$UI_CHOICE")"
        if [ "$idx" -ge 1 ] && [ "$idx" -le "$n" ]; then
            talk_flip "${ids[idx - 1]}"
        elif [ "$idx" -eq $((n + 1)) ] && [ "$mode" = settings ]; then
            _talk_ask_note
        fi
    done
}

# Settings, "How your AI talks".
talk_settings() {
    local dir
    dir="$(brain_dir)"
    if [ ! -d "$dir" ]; then
        ui_warn 'Your brain is not set up yet. Choose Brain in Settings first.'
        return 0
    fi
    talk_read
    talk_screen settings
    return 0
}

# Wizard step, right after the brain is linked or made.
talk_setup_step() {
    if [ ! -d "$(brain_dir)" ]; then
        ui_note 'Your brain is not set up yet, so this has to wait.'
        return 1
    fi
    if talk_has_choice; then
        ui_tick 'Your brain already knows how you like to be spoken to.'
        return 0
    fi
    TALK_ON=(plain)
    TALK_NOTE_TEXT=''
    talk_screen setup && return 0
    # Input that has ended is not an answer: skip, never "go back" (going back
    # would only land on this step again).
    [ "$UI_EOF" = 1 ] && return 1
    [ "$UI_CHOICE" = 0 ] && return "$SOA_BACK"
    return 1
}
