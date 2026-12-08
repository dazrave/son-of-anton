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
NAME_LENGTH=0        # result of _name_length
NAME_WIDTH=0         # result of _name_width
NAME_CHARS=()        # result of _name_chars
NAME_CB=1            # result of _name_char_bytes
NAME_FIT=''          # result of _name_fit
NAME_ANSWER=''       # result of _name_ask: the cleaned answer
NAME_BLOCK=''        # result of name_block_load: the line for the opening briefs

# The text is treated as UTF-8 bytes with the locale pinned to C, so the same
# name gets the same answer on every computer (under a UTF-8 locale bash counts
# characters and knows accented letters; under C it counts bytes and does not).
# A character is one byte that is not a UTF-8 continuation byte (0x80 to 0xBF).

# _name_clean_into TEXT -> NAME_CLEAN: control characters removed (0x00 to 0x1F,
# 0x7F, and the two-byte C1 controls), the bidirectional formatting characters
# removed (U+061C, U+200E, U+200F, U+202A to U+202E, U+2066 to U+2069), spaces
# trimmed at both ends, runs of spaces made one. The zero-width joiner and the
# variation selectors stay: emoji and some scripts need them.
_name_clean_into() {
    local LC_ALL=C s="$1"
    s="${s//[[:cntrl:]]/}"
    s="${s//$'\xc2'[$'\x80'-$'\x9f']/}"
    s="${s//$'\xd8\x9c'/}"
    s="${s//$'\xe2\x80'[$'\x8e\x8f\xaa'-$'\xae']/}"
    s="${s//$'\xe2\x81'[$'\xa6'-$'\xa9']/}"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    while [[ "$s" == *'  '* ]]; do s="${s//  / }"; done
    NAME_CLEAN="$s"
}

# _name_length TEXT -> NAME_LENGTH: the number of characters (see above).
_name_length() {
    local LC_ALL=C s="$1"
    s="${s//[$'\x80'-$'\xbf']/}"
    NAME_LENGTH="${#s}"
}

# _name_why -> NAME_WHY: the plain sentence for what is wrong with NAME_CLEAN
# (already cleaned), or empty when it is fine. A letter is an ASCII letter or
# digit or any byte 0x80 or above (every non-ASCII character counts).
_name_why() {
    local LC_ALL=C
    NAME_WHY=''
    _name_length "$NAME_CLEAN"
    if [ -z "$NAME_CLEAN" ]; then
        NAME_WHY='Please type a name.'
    elif [ "$NAME_LENGTH" -gt "$SOA_NAME_MAX" ]; then
        NAME_WHY="That name is too long. Please use $SOA_NAME_MAX characters or fewer."
    elif [[ "$NAME_CLEAN" != *[[:alnum:]]* && "$NAME_CLEAN" != *[$'\x80'-$'\xff']* ]]; then
        NAME_WHY='A name needs at least one letter or number.'
    fi
}

# ---- how wide it is on screen ----------------------------------------------
# An estimate that is never too small: an ASCII character is 1 column, any
# other character 2 (accented letters are really 1, so they only end up a
# little off centre; wide characters and emoji really are 2).

# _name_width TEXT -> NAME_WIDTH.
_name_width() {
    local LC_ALL=C s="$1" chars ascii
    chars="${s//[$'\x80'-$'\xbf']/}"
    ascii="${chars//[$'\x80'-$'\xff']/}"
    NAME_WIDTH=$(( ${#ascii} + 2 * (${#chars} - ${#ascii}) ))
}

# _name_chars TEXT -> NAME_CHARS (array, one whole character each).
_name_chars() {
    local LC_ALL=C s="$1" i=0 n
    NAME_CHARS=()
    while [ "$i" -lt "${#s}" ]; do
        _name_char_bytes "${s:i:1}"; n="$NAME_CB"
        NAME_CHARS+=("${s:i:n}")
        i=$((i + n))
    done
}

# How many bytes the character that starts with this byte has.
_name_char_bytes() {
    case "$1" in
        [$'\xf0'-$'\xff']) NAME_CB=4 ;;
        [$'\xe0'-$'\xef']) NAME_CB=3 ;;
        [$'\xc0'-$'\xdf']) NAME_CB=2 ;;
        *) NAME_CB=1 ;;
    esac
}

# _name_fit TEXT MAX -> NAME_FIT: TEXT, or when it would be wider than MAX
# columns by the estimate above, the start of it followed by "...". Only for
# showing: the name that is stored is never changed.
_name_fit() {
    local LC_ALL=C text="$1" max="$2" c w=0 cw
    NAME_FIT="$text"
    _name_width "$text"
    [ "$NAME_WIDTH" -gt "$max" ] || return 0
    NAME_FIT=''
    _name_chars "$text"
    for c in "${NAME_CHARS[@]}"; do
        if [ "${#c}" -gt 1 ]; then cw=2; else cw=1; fi
        [ $((w + cw + 3)) -le "$max" ] || break
        NAME_FIT+="$c"; w=$((w + cw))
    done
    NAME_FIT+='...'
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

# One go at the question. A long current name is not repeated in the hint (it
# would wrap the line): Enter still keeps it. UI_ANSWER = what was typed.
_name_ask_line() {
    local def="$1"
    _name_fit "$def" 30
    if [ "$NAME_FIT" = "$def" ]; then ui_ask 'What would you like to call it?' "$def"; return; fi
    ui_note "Enter keeps $NAME_FIT"
    ui_ask 'What would you like to call it?' '' || return 1
    [ -n "$UI_ANSWER" ] || UI_ANSWER="$def"
}

# _name_ask: ask until the answer is a good name. Sets NAME_ANSWER (cleaned).
# 0 = answered, 1 = back (Esc, or the end of the input; UI_EOF says which). A
# typed 0 is a name like any other.
_name_ask() {
    local def
    def="$(soa_name)"
    while :; do
        _name_ask_line "$def" || return 1
        _name_clean_into "$UI_ANSWER"
        _name_why
        if [ -z "$NAME_WHY" ]; then NAME_ANSWER="$NAME_CLEAN"; return 0; fi
        ui_warn "$NAME_WHY"
    done
}

# The name as it goes into a sentence of my own: cut to 38 columns by the
# estimate, so the line stays inside an 80 column window.
_name_in_line() {
    _name_fit "$(soa_name)" 38
    printf '%s\n' "$NAME_FIT"
}

# name_row_note: the Settings row note: the name in quotes, cut to 24 columns by the estimate.
name_row_note() {
    _name_fit "$(soa_name)" 24
    printf '"%s"\n' "$NAME_FIT"
}

_name_saved_line() {
    if name_is_custom; then ui_tick "From now on I am called $(_name_in_line)."
    else ui_tick "I will keep the name $(_name_in_line)."; fi
}

# Settings, "Name".
name_settings() {
    local -a rows
    if [ ! -d "$(brain_dir)" ]; then
        ui_warn 'Your brain is not set up yet. Choose Brain in Settings first.'
        return 0
    fi
    name_load
    while :; do
        printf '\n'
        ui_note "Right now your assistant is called $(_name_in_line)."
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
        ui_tick "Your brain calls this $(_name_in_line)."
        return 0
    fi
    ui_note 'You can change this later in Settings. Esc goes back.'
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
