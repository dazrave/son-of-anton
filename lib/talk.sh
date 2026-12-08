#!/usr/bin/env bash
# How your AI talks to you (amendment A16): tone-of-voice switches kept in the
# brain's brain.conf as TALK=id,id and TALK_NOTE=one line. This file holds the
# list of switches, reading and writing the choice, and the block that goes
# into the opening briefs. The screens are in talk-ui.sh.
#
# Rules this file keeps:
#  - brain.conf is parsed, never sourced; ids are checked against the shipped
#    list below and anything else is dropped without a word
#  - the note is text only: one line, 200 characters at most, no control
#    characters. It reaches the brief as typed, never as a path or a command
#  - a change rewrites only the TALK and TALK_NOTE lines, through the shared
#    writer in brain-values.sh (brain lock, a temporary file and one mv, one
#    file committed with hooks off, put back if the commit fails)
#  - nothing here pushes anything

# One row per switch: id|Label|short note. Adding a switch later is one row
# here plus one file in briefs/talk/<id>.md.
SOA_TALK_SWITCHES=(
    'plain|Plain English|no jargon, words explained'
    'detail|Extra detail|what it does, and why'
    'summary|Just get on with it|less talk, a summary at the end'
    'short|Keep it short|brief answers, no preamble'
    'choices|Give me choices|one question, 2 to 4 options'
    'teach|Teach me as I go|a short why, so you learn'
    'honest|Tell me straight|no flattery, bad news plainly'
)

# Pairs that cannot both be on.
# When both are on, the first loses (the quieter choice wins).
SOA_TALK_OPPOSITES=('detail|summary' 'detail|short')

SOA_TALK_NOTE_MAX=200
SOA_TALK_COMMIT_MSG='Change how my AI talks to me'

# Results of talk_read and of the screens (globals, see CONTRACTS.md).
TALK_ON=()
TALK_NOTE_TEXT=''
TALK_BLOCK=''

# The shipped ids, one per line, in the order they are shown.
talk_ids() {
    local row
    for row in "${SOA_TALK_SWITCHES[@]}"; do printf '%s\n' "${row%%|*}"; done
}

# talk_label ID -> the label, or status 1 for an id that is not shipped.
talk_label() {
    local row id label
    for row in "${SOA_TALK_SWITCHES[@]}"; do
        IFS='|' read -r id label _ <<<"$row"
        [ "$id" = "$1" ] && { printf '%s\n' "$label"; return 0; }
    done
    return 1
}

# talk_note_of ID -> the short note shown on the screen.
talk_note_of() {
    local row id note
    for row in "${SOA_TALK_SWITCHES[@]}"; do
        IFS='|' read -r id _ note <<<"$row"
        [ "$id" = "$1" ] && { printf '%s\n' "$note"; return 0; }
    done
    return 1
}

# One line of text for a note: control characters removed, spaces trimmed at
# both ends, at most SOA_TALK_NOTE_MAX characters.
_talk_clean_note() {
    local s="${1//[[:cntrl:]]/}"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    s="${s:0:SOA_TALK_NOTE_MAX}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

# TALK_ON = the shipped ids that appear among the words given, in shipped
# order, each once. Unknown words are dropped, and of two opposites only the
# quieter one stays (so a clash never reaches a brief or a saved file).
_talk_set_from() {
    local id w
    TALK_ON=()
    while IFS= read -r id; do
        for w in "$@"; do
            [ "$w" = "$id" ] && { TALK_ON+=("$id"); break; }
        done
    done < <(talk_ids)
    _talk_drop_clashes
}

_talk_is_on() {
    local i
    for ((i = 0; i < ${#TALK_ON[@]}; i++)); do [ "${TALK_ON[i]}" = "$1" ] && return 0; done
    return 1
}

_talk_drop_clashes() {
    local pair a b i
    local -a keep
    for pair in "${SOA_TALK_OPPOSITES[@]}"; do
        IFS='|' read -r a b <<<"$pair"
        if ! _talk_is_on "$a" || ! _talk_is_on "$b"; then continue; fi
        keep=()
        for ((i = 0; i < ${#TALK_ON[@]}; i++)); do [ "${TALK_ON[i]}" = "$a" ] || keep+=("${TALK_ON[i]}"); done
        TALK_ON=("${keep[@]}")
    done
}

# The brain's own setting, read as plain text (brain-values.sh). A brain.conf
# that is a link is not read at all.
_talk_raw() { brain_value_get "$1"; }

# talk_has_choice: 0 when brain.conf holds a TALK= line, even an empty one.
talk_has_choice() { _talk_raw TALK >/dev/null; }

# Sets TALK_ON (shipped order) and TALK_NOTE_TEXT from the brain.
talk_read() {
    local raw
    local -a words=()
    TALK_ON=()
    TALK_NOTE_TEXT=''
    if raw="$(_talk_raw TALK)"; then
        IFS=, read -ra words <<<"$raw"
        _talk_set_from "${words[@]}"
    fi
    if raw="$(_talk_raw TALK_NOTE)"; then TALK_NOTE_TEXT="$(_talk_clean_note "$raw")"; fi
    return 0
}

# talk_summary -> what is on, short enough for a menu row.
talk_summary() {
    local i out='' n
    talk_read
    n="${#TALK_ON[@]}"
    for ((i = 0; i < n; i++)); do out+="${out:+, }$(talk_label "${TALK_ON[i]}")"; done
    if [ "$n" -eq 0 ]; then
        [ -n "$TALK_NOTE_TEXT" ] && out='my own words' || out='nothing chosen'
    elif [ "${#out}" -gt 32 ]; then
        out="$n things on"
    fi
    printf '%s\n' "$out"
}

# ---- the block in the opening briefs ---------------------------------------

# talk_instruction ID -> the shipped instruction as one line.
talk_instruction() {
    local file="$SOA_ROOT/briefs/talk/$1.md" text
    [ -f "$file" ] || return 1
    text="$(<"$file")" || return 1
    text="${text//$'\n'/ }"
    printf '%s' "$text"
}

# Sets TALK_BLOCK: the text for the {{TALK}} place in a brief, with its own
# blank line after it, or nothing at all when nothing is on and there is no
# note (so an empty block leaves no heading and no gap).
talk_block_load() {
    local i text lines=''
    TALK_BLOCK=''
    talk_read
    for ((i = 0; i < ${#TALK_ON[@]}; i++)); do
        text="$(talk_instruction "${TALK_ON[i]}")" || continue
        [ -n "$text" ] && lines+="- $text"$'\n'
    done
    [ -n "$TALK_NOTE_TEXT" ] && lines+="- In their own words: $TALK_NOTE_TEXT"$'\n'
    [ -n "$lines" ] || return 0
    TALK_BLOCK="How to talk to this person:"$'\n'"$lines"
    TALK_BLOCK+='This is about how you talk, not what you are allowed to do.'$'\n\n'
}

# ---- opposites -------------------------------------------------------------

# talk_opposites_of ID -> the ids that cannot be on together with it.
talk_opposites_of() {
    local pair a b
    for pair in "${SOA_TALK_OPPOSITES[@]}"; do
        IFS='|' read -r a b <<<"$pair"
        [ "$a" = "$1" ] && printf '%s\n' "$b"
        [ "$b" = "$1" ] && printf '%s\n' "$a"
    done
    return 0
}

# talk_flip ID: change TALK_ON (a new list, shipped order). Switching one on
# switches its opposites off and says so in one line.
talk_flip() {
    local id="$1" i opp off='' on=0
    local -a keep=()
    for ((i = 0; i < ${#TALK_ON[@]}; i++)); do
        if [ "${TALK_ON[i]}" = "$id" ]; then on=1; else keep+=("${TALK_ON[i]}"); fi
    done
    if [ "$on" -eq 1 ]; then _talk_set_from "${keep[@]}"; return 0; fi
    local -a next=()
    while IFS= read -r opp; do
        [ -n "$opp" ] || continue
        for ((i = 0; i < ${#keep[@]}; i++)); do
            if [ "${keep[i]}" = "$opp" ]; then off+="${off:+ and }$(talk_label "$opp")"; continue 2; fi
        done
    done < <(talk_opposites_of "$id")
    for ((i = 0; i < ${#keep[@]}; i++)); do
        _talk_is_opposite "$id" "${keep[i]}" || next+=("${keep[i]}")
    done
    _talk_set_from "${next[@]}" "$id"
    [ -n "$off" ] && ui_note "Turning on $(talk_label "$id") turned off $off, because they do not go together."
    return 0
}

_talk_is_opposite() {
    local opp
    while IFS= read -r opp; do [ "$opp" = "$2" ] && return 0; done < <(talk_opposites_of "$1")
    return 1
}

# ---- saving ------------------------------------------------------------------

# talk_save NOTE [ID...]: make exactly these switches (and this note) the
# brain's choice. 0 = saved (or already so), 1 = nothing changed (a plain
# message was shown), 75 = the brain was busy. The writing itself (brain lock,
# one-file commit, refusals, putting the file back) is brain_conf_put in
# brain-values.sh; an empty note is only written where a TALK_NOTE line exists.
talk_save() {
    local note
    note="$(_talk_clean_note "$1")"
    shift
    _talk_set_from "$@"
    brain_conf_put "$SOA_TALK_COMMIT_MSG" "TALK=$(IFS=,; printf '%s' "${TALK_ON[*]}")" "?TALK_NOTE=$note"
}
