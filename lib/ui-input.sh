#!/usr/bin/env bash
# Single-key menus and simple questions. Every prompt has a default on Enter
# and a way back (0 or Esc). End of input always counts as "back".

# Read one key into UI_KEY. ENTER and ESC are named; returns 1 at end of input.
UI_EOF=0
ui_read_key() {
    local rest=''
    UI_EOF=0
    IFS= read -rsn1 UI_KEY || { UI_KEY=''; UI_EOF=1; return 1; }
    if [ "$UI_KEY" = $'\033' ]; then
        # Arrow keys and friends arrive as ESC [ x; swallow the rest.
        IFS= read -rsn1 -t 0.02 rest || rest=''
        if [ "$rest" = '[' ] || [ "$rest" = 'O' ]; then
            IFS= read -rsn4 -t 0.02 _ || true
            UI_KEY='SEQ'
        else
            UI_KEY='ESC'
        fi
    elif [ -z "$UI_KEY" ]; then
        UI_KEY='ENTER'
    fi
    return 0
}

_ui_prompt_line() { printf '\n  %s>%s ' "$UI_LIT" "$UI_RESET"; }

# ui_menu TITLE ITEM...  where ITEM is "key|Label|note", "-|Heading|" or "".
# Sets UI_CHOICE to the key (upper case for letters). UI_MENU_DEFAULT is
# the Enter key (first item when unset); UI_MENU_BACK the Esc key (0).
# UI_MENU_TAB=1 makes the Tab key answer "TAB" (the main menu uses it to go to
# the next brain); UI_MENU_HINT is one plain line shown under the box.
ui_menu() {
    local title="$1" item key label note first='' keys=' '
    shift
    ui_box_top
    ui_box_row "  ${UI_ACCENT}${title}${UI_RESET}"
    ui_box_split
    for item in "$@"; do
        IFS='|' read -r key label note <<<"$item"
        if [ -z "$item" ]; then ui_box_row
        elif [ "$key" = '-' ]; then ui_heading "$label"
        else
            ui_item "$key" "$label" "$note"
            [ -n "$first" ] || first="$key"
            keys+="${key^^} "
        fi
    done
    ui_box_bottom
    [ -z "${UI_MENU_HINT:-}" ] || ui_note "$UI_MENU_HINT"
    _ui_menu_read "$keys" "${UI_MENU_DEFAULT:-$first}" "${UI_MENU_BACK:-0}"
}

_ui_menu_read() {
    local keys="$1" def="$2" back="$3"
    _ui_prompt_line
    while :; do
        if ! ui_read_key; then UI_CHOICE="$back"; printf '\n'; return 1; fi
        case "$UI_KEY" in
            ENTER) UI_CHOICE="$def" ;;
            ESC) UI_CHOICE="$back" ;;
            SEQ) continue ;;
            $'\t') [ "${UI_MENU_TAB:-0}" = 1 ] || continue; UI_CHOICE=TAB; break ;;
            *) UI_CHOICE="${UI_KEY^^}" ;;
        esac
        [[ "$keys" == *" $UI_CHOICE "* ]] && break
    done
    printf '%s\n' "$UI_CHOICE"
    return 0
}

# Key shown for the Nth entry of a pick list: 1-9 then a-z.
_ui_pick_key() {
    local n="$1" letters='abcdefghijklmnopqrstuvwxyz'
    if [ "$n" -le 9 ]; then printf '%s' "$n"; else printf '%s' "${letters:$((n - 10)):1}"; fi
}

# ui_pick QUESTION DEFAULT_INDEX "Label|note"...
# Sets UI_CHOICE to the 1-based index, or 0 for back. At most 35 entries.
ui_pick() {
    local question="$1" def="$2" i=0 item label note
    local -a items=()
    shift 2
    for item in "$@"; do
        i=$((i + 1))
        [ "$i" -gt 35 ] && break
        IFS='|' read -r label note <<<"$item"
        [ "$i" = "$def" ] && note="${note:+$note  }(Enter)"
        items+=("$(_ui_pick_key "$i")|$label|$note")
    done
    items+=('' '0|Back|')
    UI_MENU_DEFAULT="$(_ui_pick_key "$def")" UI_MENU_BACK=0 ui_menu "$question" "${items[@]}"
    local rc=$? key="${UI_CHOICE,,}"
    if [ "$key" = 0 ]; then UI_CHOICE=0
    elif [[ "$key" =~ ^[1-9]$ ]]; then UI_CHOICE="$key"
    else
        local letters='abcdefghijklmnopqrstuvwxyz' prefix
        prefix="${letters%%"$key"*}"
        UI_CHOICE=$(( ${#prefix} + 10 ))
    fi
    return "$rc"
}

# ui_ask QUESTION DEFAULT -> UI_ANSWER. Typed one key at a time so Esc can
# go back at once. Enter keeps DEFAULT when nothing was typed. Status 1 =
# back (Esc or end of input).
ui_ask() {
    local question="$1" def="${2:-}" line=''
    printf '  %s%s%s' "$UI_BRIGHT" "$question" "$UI_RESET"
    [ -n "$def" ] && printf ' %s(Enter = %s)%s' "$UI_DIM" "$def" "$UI_RESET"
    printf '\n  %s(Esc = back)%s' "$UI_DIM" "$UI_RESET"
    _ui_prompt_line
    while :; do
        if ! ui_read_key; then UI_ANSWER="$def"; printf '\n'; return 1; fi
        case "$UI_KEY" in
            ENTER) break ;;
            ESC) UI_ANSWER="$def"; printf '\n'; return 1 ;;
            SEQ|$'\r') ;;
            $'\177'|$'\b') [ -n "$line" ] && { line="${line%?}"; printf '\b \b'; } ;;
            *) line+="$UI_KEY"; printf '%s' "$UI_KEY" ;;
        esac
    done
    printf '\n'
    UI_ANSWER="${line:-$def}"
    return 0
}

# ui_confirm QUESTION y|n -> status 0 for yes. Esc and end of input are no.
ui_confirm() {
    local question="$1" def="${2:-n}" hint='y/N'
    [ "$def" = y ] && hint='Y/n'
    printf '  %s%s%s %s[%s]%s ' "$UI_BRIGHT" "$question" "$UI_RESET" "$UI_DIM" "$hint" "$UI_RESET"
    while :; do
        if ! ui_read_key; then printf '\n'; return 1; fi
        case "$UI_KEY" in
            y|Y) printf 'yes\n'; return 0 ;;
            n|N|ESC) printf 'no\n'; return 1 ;;
            ENTER) [ "$def" = y ] && { printf 'yes\n'; return 0; }; printf 'no\n'; return 1 ;;
        esac
    done
}

# Wait for any key (used after messages). Never blocks at end of input.
ui_pause() {
    printf '  %s%s%s' "$UI_DIM" "${1:-Press any key to go on.}" "$UI_RESET"
    ui_read_key || true
    printf '\n'
}
