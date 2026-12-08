#!/usr/bin/env bash
# The short falling-code intro. Under 1.5 s, any key skips, SOA_FAST=1 or a
# plain terminal turns it off. It must never block or break the launcher.

_intro_size() {
    local size
    size="$(stty size 2>/dev/null)" || size='24 80'
    INTRO_H="${size%% *}"
    INTRO_W="${size##* }"
    [[ "$INTRO_H" =~ ^[0-9]+$ ]] && [ "$INTRO_H" -ge 12 ] || INTRO_H=24
    [[ "$INTRO_W" =~ ^[0-9]+$ ]] && [ "$INTRO_W" -ge 40 ] || INTRO_W=80
    INTRO_H=$((INTRO_H - 1))
    INTRO_W=$((INTRO_W - 1))
}

# Milliseconds since an arbitrary start (bash 5 clock, else whole seconds).
_intro_now_ms() {
    if [ -n "${EPOCHREALTIME:-}" ]; then
        local t="${EPOCHREALTIME/[.,]/}"
        printf '%s\n' $((10#${t:0:${#t}-3}))
    else
        printf '%s\n' $(( $(date +%s) * 1000 ))
    fi
}

_intro_frame() {
    local f="$1" i k row out='' glyphs='01ABCDEFZ7=+*#%<>' shades
    shades=("$UI_HOT" "$UI_BRIGHT" "$UI_LIT" "$UI_MID")
    for ((i = 0; i < INTRO_W; i += 2)); do
        (( f % INTRO_SPEED[i] == 0 )) || continue
        for k in 0 1 2 3; do
            row=$(( INTRO_HEAD[i] - k * 2 ))
            (( row >= 1 && row <= INTRO_H )) || continue
            out+=$'\033['"$row;$((i + 1))H${shades[k]}${glyphs:RANDOM % ${#glyphs}:1}"
        done
        row=$(( INTRO_HEAD[i] - INTRO_LEN[i] ))
        (( row >= 1 && row <= INTRO_H )) && out+=$'\033['"$row;$((i + 1))H "
        INTRO_HEAD[i]=$(( INTRO_HEAD[i] + 1 ))
        (( row > INTRO_H )) && INTRO_HEAD[i]=0
    done
    printf '%s' "$out"
}

_intro_rain() {
    local i f=0 start
    INTRO_HEAD=() INTRO_LEN=() INTRO_SPEED=()
    for ((i = 0; i < INTRO_W; i += 2)); do
        INTRO_HEAD[i]=$(( -(RANDOM % INTRO_H) ))
        INTRO_LEN[i]=$(( INTRO_H / 3 + RANDOM % (INTRO_H / 2) ))
        INTRO_SPEED[i]=$(( 1 + RANDOM % 2 ))
    done
    start="$(_intro_now_ms)"
    printf '\033[2J\033[?25l'
    while (( $(_intro_now_ms) - start < 1100 )); do
        _intro_frame "$f"
        f=$((f + 1))
        IFS= read -rsn1 -t 0.03 _ && return 1
    done
    return 0
}

_intro_reveal() {
    local word='son of anton' noise='01#%&*+=/<>?' pass i out row col
    row=$(( INTRO_H / 2 ))
    if name_is_custom; then
        # A name of the person's own: plain, on its own line at a fixed indent,
        # nothing after it (never measured or centred, never scrambled).
        printf '\033[2J\033[%s;5H%s%s%s' "$row" "$UI_HOT" "$SOA_NAME_CUSTOM" "$UI_RESET"
        IFS= read -rsn1 -t 0.5 _ && return 1
        return 0
    fi
    col=$(( (INTRO_W - ${#word}) / 2 ))
    for pass in 3 2 1 0; do
        out=''
        for ((i = 0; i < ${#word}; i++)); do
            if [ "${word:i:1}" != ' ' ] && (( RANDOM % 4 < pass )); then
                out+="${noise:RANDOM % ${#noise}:1}"
            else
                out+="${word:i:1}"
            fi
        done
        printf '\033[2J\033[%s;%sH%s%s%s' "$row" "$col" "$UI_HOT" "$out" "$UI_RESET"
        IFS= read -rsn1 -t 0.07 _ && return 1
    done
    IFS= read -rsn1 -t 0.15 _ && return 1
    return 0
}

ui_intro() {
    [ "${SOA_FAST:-0}" = 1 ] && return 0
    [ "$UI_COLOR" = 1 ] && [ -t 0 ] && [ -t 1 ] || return 0
    _intro_size
    _intro_rain && _intro_reveal
    printf '%s\033[2J\033[H\033[?25h' "$UI_RESET"
    return 0
}
