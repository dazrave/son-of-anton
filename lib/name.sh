#!/usr/bin/env bash
# Your own name for the assistant (amendment A18): the name shown on screen
# and told to the AI in new chats, kept in the brain's brain.conf as NAME=.
# The project, the command and the installer keep the name Son of Anton.
#
# Rules this file keeps:
#  - the name is display text only: never a path, a file name, a command, a
#    flag or a format string (it is always printed with %s) and it is never
#    split or expanded. It comes out exactly as typed, apart from the cleaning
#    in _name_clean_into
#  - cleaning order: control characters removed, spaces trimmed, runs of
#    spaces made one, then the check: 1 to 30 characters (characters, not
#    bytes) with at least one letter or digit. The same cleaning is applied to
#    a NAME read from the brain; a value that fails the check falls back to
#    the default without a word
#  - an empty NAME= line means "asked, kept the default"
#  - reading is cheap: the brain is read by name_load (at the start of each
#    main menu, after a save, and whenever a brief is built) and soa_name only
#    reads the saved result
#  - saving goes through brain_conf_put (brain-values.sh)
#
# Places that keep the original name on purpose (CONTRACTS.md, section 21,
# lists them and tests/test_name_places.sh checks the list): anything that
# points the person at the product (run the installer again, --help,
# --version), messages printed before the libraries are loaded, the brain
# template's documents, and the desktop shortcut's label.

SOA_NAME_DEFAULT='Son of Anton'
SOA_NAME_MAX=30
SOA_NAME_COMMIT_MSG='Change what I call my assistant'

# Results (globals, see CONTRACTS.md).
SOA_NAME_CUSTOM=''   # the name from the brain, cleaned; empty = the default
SOA_NAME_LOADED=0
NAME_CLEAN=''        # result of _name_clean_into
NAME_WHY=''          # result of _name_why: what is wrong with NAME_CLEAN, or empty
NAME_ANSWER=''       # result of _name_ask: the cleaned answer
NAME_BLOCK=''        # result of name_block_load: the line for the opening briefs

# _name_clean_into TEXT -> NAME_CLEAN: control characters removed, spaces
# trimmed at both ends, runs of spaces made one.
_name_clean_into() {
    local s="${1//[[:cntrl:]]/}"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    while [[ "$s" == *'  '* ]]; do s="${s//  / }"; done
    NAME_CLEAN="$s"
}

# _name_why -> NAME_WHY: the plain sentence for what is wrong with NAME_CLEAN
# (already cleaned), or empty when it is fine.
_name_why() {
    NAME_WHY=''
    if [ -z "$NAME_CLEAN" ]; then
        NAME_WHY='Please type a name.'
    elif [ "${#NAME_CLEAN}" -gt "$SOA_NAME_MAX" ]; then
        NAME_WHY="That name is too long. Please use $SOA_NAME_MAX characters or fewer."
    elif [[ "$NAME_CLEAN" != *[[:alnum:]]* ]]; then
        NAME_WHY='A name needs at least one letter or number.'
    fi
}

# name_clean TEXT: print the cleaned text (for tests and callers that capture).
name_clean() { _name_clean_into "$1"; printf '%s\n' "$NAME_CLEAN"; }

# ---- reading ---------------------------------------------------------------

# Read NAME from the brain into SOA_NAME_CUSTOM (empty when it is unset, empty,
# unreadable, not valid, or the original name).
name_load() {
    local raw
    SOA_NAME_CUSTOM=''
    SOA_NAME_LOADED=1
    raw="$(brain_value_get NAME 2>/dev/null)" || return 0
    _name_clean_into "$raw"
    _name_why
    [ -z "$NAME_WHY" ] && [ "$NAME_CLEAN" != "$SOA_NAME_DEFAULT" ] && SOA_NAME_CUSTOM="$NAME_CLEAN"
    return 0
}

# name_has_choice: 0 when brain.conf holds a NAME= line, even an empty one.
name_has_choice() { brain_value_get NAME >/dev/null 2>&1; }

# soa_name: print the name to show on screen.
soa_name() {
    [ "$SOA_NAME_LOADED" = 1 ] || name_load
    printf '%s\n' "${SOA_NAME_CUSTOM:-$SOA_NAME_DEFAULT}"
}

# soa_name_title: the name as the big title shows it: the original name in
# small letters, as it always was, or the person's own name as typed.
soa_name_title() {
    if name_is_custom; then printf '%s\n' "$SOA_NAME_CUSTOM"; else printf 'son of anton\n'; fi
}

# name_is_custom: 0 when the person has chosen a name of their own.
name_is_custom() {
    [ "$SOA_NAME_LOADED" = 1 ] || name_load
    [ -n "$SOA_NAME_CUSTOM" ]
}

# Sets NAME_BLOCK: the text for the {{NAME_LINE}} place in a brief, with its
# own blank line after it, or nothing at all for the original name (so the
# brief is exactly what it always was). Reads the brain fresh.
name_block_load() {
    NAME_BLOCK=''
    name_load
    [ -n "$SOA_NAME_CUSTOM" ] || return 0
    NAME_BLOCK="The person calls this assistant \"$SOA_NAME_CUSTOM\". Answer to that name."$'\n\n'
}

# ---- saving ------------------------------------------------------------------

# name_save TEXT: make this the brain's name (the original name is saved as an
# empty NAME=, "asked, kept the default"). 0 = saved (or already so), 1 = nothing changed (a plain line was
# shown), 75 = the brain was busy.
name_save() {
    local value rc
    _name_clean_into "$1"
    _name_why
    if [ -n "$NAME_WHY" ]; then ui_warn "$NAME_WHY Nothing was changed."; return 1; fi
    value="$NAME_CLEAN"
    [ "$value" = "$SOA_NAME_DEFAULT" ] && value=''
    brain_conf_put "$SOA_NAME_COMMIT_MSG" "NAME=$value"
    rc=$?
    name_load
    return "$rc"
}

# ---- asking --------------------------------------------------------------------

# _name_ask: ask until the answer is a good name. Sets NAME_ANSWER (cleaned).
# 0 = answered, 1 = back (Esc, 0, or the end of the input; UI_EOF says which).
_name_ask() {
    local def
    def="$(soa_name)"
    while :; do
        ui_ask 'What would you like to call it?' "$def" || return 1
        [ "$UI_ANSWER" = 0 ] && [ "$def" != 0 ] && return 1
        _name_clean_into "$UI_ANSWER"
        _name_why
        if [ -z "$NAME_WHY" ]; then NAME_ANSWER="$NAME_CLEAN"; return 0; fi
        ui_warn "$NAME_WHY"
    done
}

_name_saved_line() {
    if name_is_custom; then ui_tick "From now on I am called $(soa_name)."
    else ui_tick "I will keep the name $(soa_name)."; fi
}

# Settings, "Name".
name_settings() {
    local current
    local -a rows
    if [ ! -d "$(brain_dir)" ]; then
        ui_warn 'Your brain is not set up yet. Choose Brain in Settings first.'
        return 0
    fi
    name_load
    while :; do
        printf '\n'
        current="$(soa_name)"
        ui_note "Right now your assistant is called $current."
        rows=('1|Change it|type a new name')
        name_is_custom && rows+=("2|Back to $SOA_NAME_DEFAULT|use the original name")
        rows+=('' '0|Back|')
        UI_MENU_BACK=0 UI_MENU_DEFAULT=1 ui_menu 'What I am called' "${rows[@]}" || return 0
        case "$UI_CHOICE" in
            1) _name_settings_change ;;
            2) name_save "$SOA_NAME_DEFAULT" && _name_saved_line ;;
            0) return 0 ;;
        esac
    done
}

_name_settings_change() {
    ui_note 'One line, up to 30 characters. Esc goes back.'
    _name_ask || { ui_note 'Nothing was changed.'; return 0; }
    name_save "$NAME_ANSWER" && _name_saved_line
    return 0
}

# Wizard step, right after the brain is linked or made. Nothing is written
# until the person answers.
name_setup_step() {
    if [ ! -d "$(brain_dir)" ]; then
        ui_note 'Your brain is not set up yet, so this has to wait.'
        return 1
    fi
    name_load
    if name_has_choice; then
        ui_tick "Your brain calls this $(soa_name)."
        return 0
    fi
    ui_note 'You can change this later in Settings. Esc or 0 goes back.'
    if ! _name_ask; then
        # Input that has ended is not an answer: skip, never "go back" (going
        # back would only land on this step again).
        [ "$UI_EOF" = 1 ] && return 1
        return "$SOA_BACK"
    fi
    name_save "$NAME_ANSWER" || return 1
    _name_saved_line
    return 0
}
