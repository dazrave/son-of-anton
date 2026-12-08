#!/usr/bin/env bash
# Look and feel: the green boxed panel, messages and small rewards.
# Input (menus, questions) lives in ui-input.sh; the intro in ui-intro.sh.
# Every helper has a plain fallback for NO_COLOR, dumb terminals and ASCII.

UI_INNER=64
UI_COLOR=0
UI_UNICODE=0

_ui_wants_color() {
    [ -n "${NO_COLOR:-}" ] && return 1
    [ "${TERM:-}" = dumb ] && return 1
    [ "${SOA_FORCE_COLOR:-0}" = 1 ] && return 0
    [ -t 1 ]
}

_ui_wants_unicode() {
    [ "${SOA_ASCII:-0}" = 1 ] && return 1
    case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in *UTF-8*|*utf8*|*UTF8*|*utf-8*) return 0 ;; esac
    return 1
}

_ui_shade() { printf '\033[38;2;%s;%s;%sm' "$1" "$2" "$3"; }

_ui_palette() {
    UI_HOT='' UI_BRIGHT='' UI_LIT='' UI_MID='' UI_DIM='' UI_DARK='' UI_ACCENT='' UI_WARN='' UI_RESET=''
    [ "$UI_COLOR" = 1 ] || return 0
    UI_HOT="$(_ui_shade 184 255 197)"
    UI_BRIGHT="$(_ui_shade 97 255 137)"
    UI_LIT="$(_ui_shade 0 255 65)"
    UI_MID="$(_ui_shade 0 189 48)"
    UI_DIM="$(_ui_shade 0 120 31)"
    UI_DARK="$(_ui_shade 0 71 18)"
    UI_ACCENT="$(_ui_shade 255 176 0)"
    UI_WARN="$(_ui_shade 255 176 0)"
    UI_RESET=$'\033[0m'
}

_ui_glyphs() {
    if [ "$UI_UNICODE" = 1 ]; then
        G_TL='╔' G_TR='╗' G_BL='╚' G_BR='╝' G_H='═' G_V='║' G_ML='╠' G_MR='╣'
        G_TICK='✓' G_WARNING='!' G_DOT='·' G_FULL='■' G_EMPTY='□' G_SHADE='░▒▓'
    else
        G_TL='+' G_TR='+' G_BL='+' G_BR='+' G_H='-' G_V='|' G_ML='+' G_MR='+'
        G_TICK='[ok]' G_WARNING='[!]' G_DOT='-' G_FULL='#' G_EMPTY='.' G_SHADE=':::'
    fi
}

# Call once before drawing. Safe to call again after the terminal changes.
ui_init() {
    if _ui_wants_color; then UI_COLOR=1; else UI_COLOR=0; fi
    if _ui_wants_unicode; then UI_UNICODE=1; else UI_UNICODE=0; fi
    _ui_palette
    _ui_glyphs
}

# Length of TEXT as seen on screen (colour codes removed).
ui_visible_len() {
    local s="$1" out=''
    while [[ "$s" == *$'\033['* ]]; do
        out+="${s%%$'\033['*}"
        s="${s#*$'\033['}"
        s="${s#*m}"
    done
    out+="$s"
    printf '%s\n' "${#out}"
}

_ui_repeat() {
    local i out=''
    for ((i = 0; i < $2; i++)); do out+="$1"; done
    printf '%s' "$out"
}

ui_clear() { [ "$UI_COLOR" = 1 ] && printf '\033[2J\033[H'; return 0; }

ui_box_top()    { printf '  %s%s%s%s%s\n' "$UI_DIM" "$G_TL" "$(_ui_repeat "$G_H" "$UI_INNER")" "$G_TR" "$UI_RESET"; }
ui_box_bottom() { printf '  %s%s%s%s%s\n' "$UI_DIM" "$G_BL" "$(_ui_repeat "$G_H" "$UI_INNER")" "$G_BR" "$UI_RESET"; }
ui_box_split()  { printf '  %s%s%s%s%s\n' "$UI_DIM" "$G_ML" "$(_ui_repeat "$G_H" "$UI_INNER")" "$G_MR" "$UI_RESET"; }

# One boxed row; CONTENT may carry colour codes.
ui_box_row() {
    local content="${1:-}" len pad
    len="$(ui_visible_len "$content")"
    pad=$((UI_INNER - len))
    [ "$pad" -lt 0 ] && pad=0
    printf '  %s%s%s%s%*s%s%s%s\n' "$UI_DIM" "$G_V" "$UI_RESET" "$content" "$pad" '' "$UI_DIM" "$G_V" "$UI_RESET"
}

ui_heading() {
    ui_box_row "  ${UI_DARK}${G_SHADE} ${UI_ACCENT}$1${UI_RESET}"
}

# A menu line: [key]  Label        note
ui_item() {
    local key="$1" label="$2" note="${3:-}" gap
    gap=$((24 - ${#label}))
    [ "$gap" -lt 2 ] && gap=2
    ui_box_row "$(printf '   %s[%s%s%s]%s  %s%*s%s%s%s' "$UI_DIM" "$UI_HOT" "$key" "$UI_DIM" "$UI_RESET" \
        "$UI_BRIGHT$label" "$gap" '' "$UI_DIM" "$note" "$UI_RESET")"
}

# A brain name that is safe to centre in a box: printable ASCII, 0 to 40
# characters. Anything else (terminals disagree about the width of other
# characters) goes on a plain line of its own instead.
_ui_name_boxable() {
    local LC_ALL=C
    [[ "$1" =~ ^[[:print:]]{0,40}$ ]]
}

# Brain name in a box with "son of anton" beneath.
ui_banner() {
    local name="$1" len left right
    if _ui_name_boxable "$name"; then
        len=${#name}
        left=$(( (UI_INNER - len) / 2 ))
        right=$(( UI_INNER - len - left ))
        [ "$left" -lt 0 ] && left=0
        [ "$right" -lt 0 ] && right=0
        ui_box_top
        printf '  %s%s%s%*s%s%s%*s%s%s%s\n' "$UI_DIM" "$G_V" "$UI_RESET" "$left" '' "$UI_HOT" "$name" "$right" '' "$UI_DIM" "$G_V" "$UI_RESET"
        ui_box_bottom
    else
        # Not measured, centred, padded or boxed: a plain line at a fixed indent.
        printf '    %s%s%s\n' "$UI_HOT" "$name" "$UI_RESET"
    fi
    if name_is_custom; then
        # The person's own name goes on a plain line of its own, started at a
        # fixed indent, nothing after it: it is never measured, centred or padded.
        printf '    %s%s%s\n' "$UI_MID" "$SOA_NAME_CUSTOM" "$UI_RESET"
    else
        printf '  %*s%s%s%s\n' $(( (UI_INNER + 2 - 12) / 2 )) '' "$UI_MID" 'son of anton' "$UI_RESET"
    fi
}

ui_say()  { printf '  %s%s%s\n' "$UI_BRIGHT" "$1" "$UI_RESET"; }
ui_note() { printf '  %s%s%s\n' "$UI_DIM" "$1" "$UI_RESET"; }
ui_tick() { printf '  %s%s%s %s%s%s\n' "$UI_LIT" "$G_TICK" "$UI_RESET" "$UI_BRIGHT" "$1" "$UI_RESET"; }
ui_warn() { printf '  %s%s %s%s\n' "$UI_WARN" "$G_WARNING" "$1" "$UI_RESET"; }

# Shown wherever a later piece of work will plug in.
ui_coming_soon() { ui_note "$1 is coming soon."; }

# Step N of TOTAL with a bar that fills.
ui_progress() {
    local n="$1" total="$2" label="${3:-}"
    printf '  %sStep %s of %s%s  %s%s%s%s%s  %s%s%s\n' "$UI_ACCENT" "$n" "$total" "$UI_RESET" \
        "$UI_LIT" "$(_ui_repeat "$G_FULL" "$n")" "$UI_DARK" "$(_ui_repeat "$G_EMPTY" $((total - n)))" "$UI_RESET" \
        "$UI_BRIGHT" "$label" "$UI_RESET"
}

_ui_sleep() { [ "${SOA_FAST:-0}" = 1 ] || sleep "$1"; }

# "Link established" moment when an AI is added. Under 0.3 s.
ui_flourish() {
    local who="$1" i
    printf '  %s' "$UI_DIM"
    for i in 1 2 3 4 5 6; do printf '%s' "$G_DOT"; _ui_sleep 0.03; done
    printf '%s %slink established%s %s%s%s\n' "$UI_RESET" "$UI_LIT" "$UI_RESET" "$UI_BRIGHT" "$who" "$UI_RESET"
}

# "Good evening, Sam." SOA_HOUR overrides the clock in tests.
ui_greeting() {
    local hour part
    hour="${SOA_HOUR:-$(date +%H)}"
    hour=$((10#$hour))
    if [ "$hour" -lt 12 ]; then part=morning
    elif [ "$hour" -lt 18 ]; then part=afternoon
    else part=evening; fi
    printf 'Good %s, %s.\n' "$part" "$1"
}

# Friendly age of an epoch time.
ui_ago() {
    local secs
    secs=$(( $(date +%s) - $1 ))
    if [ "$secs" -lt 60 ]; then printf 'just now\n'
    elif [ "$secs" -lt 3600 ]; then printf '%s min ago\n' $((secs / 60))
    elif [ "$secs" -lt 86400 ]; then printf '%s h ago\n' $((secs / 3600))
    elif [ "$secs" -lt 172800 ]; then printf 'yesterday\n'
    else printf '%s days ago\n' $((secs / 86400)); fi
}
