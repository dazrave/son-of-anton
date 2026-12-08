#!/usr/bin/env bash
# Your own name for the assistant (A18, round 2): layout in screen columns. A
# name of wide characters (CJK, emoji) takes two columns each, so nothing drawn
# with a name may pass 80 columns by this estimate (ASCII 1 column, every other
# character 2), and the rows of a box keep one width. Inside this test's own
# temp folder only.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2059,SC2319,SC2088
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=1
t_load
ui_init

BR="$HOME/Work/brain"
CONF="$BR/brain.conf"
rep() { local i out=''; for ((i = 0; i < $2; i++)); do out+="$1"; done; printf '%s' "$out"; }
new_brain() {
    rm -rf "$BR"; mkdir -p "$BR"; git init -q -b main "$BR"
    printf 'A=1\nNAME=%s\n' "$1" >"$CONF"
    git -C "$BR" add -A && git -C "$BR" commit -q -m first
    config_set BRAIN_DIR "$BR"
    name_load
}
# est LINE: the estimated columns (ASCII 1, anything else 2), colour codes removed.
est() {
    local s="$1" c n=0 i
    s="$(printf '%s' "$s" | sed $'s/\033\\[[0-9;]*[A-Za-z]//g')"
    for ((i = 0; i < ${#s}; i++)); do
        c="${s:i:1}"
        if [[ "$c" == [[:ascii:]] ]]; then n=$((n + 1)); else n=$((n + 2)); fi
    done
    printf '%s' "$n"
}
# boxest LINE: the same, but a two-byte character (accented letters, drawn one
# column wide) counts 1, so rows are compared by how they look.
boxest() {
    local s="$1" c n=0 i LC_ALL=C.UTF-8
    for ((i = 0; i < ${#s}; i++)); do
        c="${s:i:1}"
        if [[ "$c" == [[:ascii:]] ]]; then n=$((n + 1))
        elif [ "$(printf '%s' "$c" | wc -c)" -eq 2 ]; then n=$((n + 1))
        else n=$((n + 2)); fi
    done
    printf '%s' "$n"
}
# widest TEXT: the widest line by the estimate, ignoring the box drawing characters.
widest() {
    local l w=0 e
    while IFS= read -r l; do
        l="${l//[║╔╗╚╝═╠╣─│┌┐└┘]/ }"
        e="$(est "$l")"; [ "$e" -gt "$w" ] && w="$e"
    done <<<"$1"
    printf '%s' "$w"
}
# box_rows TEXT: the set of estimated widths of the lines of the boxes.
box_rows() {
    local l
    while IFS= read -r l; do
        case "$l" in '  ╔'*|'  ║'*|'  ╠'*|'  ╚'*)
            l="${l//[║╔╗╚╝═╠╣]/x}"
            printf '%s\n' "$(boxest "$l")" ;;
        esac
    done <<<"$1" | sort -u | tr '\n' ' ' | sed 's/ $//'
}

for kind in 界 🙂 é x; do
    n30="$(rep "$kind" 30)"
    new_brain "$n30"
    out="$( { menu_header; printf 'n00' | settings_menu; } 2>&1)"
    t_case "width [$kind]: nothing in the menu header or the Settings screen is over 80 columns"
    [ "$(widest "$out")" -le 80 ]; assert_rc $? 0
    t_case "width [$kind]: the rows of one box all have one width"
    assert_eq "$(box_rows "$out" | wc -w | tr -d ' ')" '1'
    ban="$(ui_banner brain)"
    t_case "width [$kind]: the banner is no wider than 80 and its box rows share one width"
    [ "$(widest "$ban")" -le 80 ]; assert_rc $? 0
    assert_eq "$(box_rows "$ban" | wc -w | tr -d ' ')" '1'
    INTRO_H=23 INTRO_W=79
    reveal="$(_intro_reveal </dev/null 2>&1)"
    last="${reveal##*$'\033[2J'}"
    pos="${last#$'\033['}"; col="${pos#*;}"; col="${col%%H*}"; shown="${pos#*H}"
    t_case "width [$kind]: the opening reveal starts inside the window and ends before column 80"
    [ "$col" -ge 1 ] && [ $((col + $(est "$shown") - 1)) -le 80 ]; assert_rc $? 0
    t_case "width [$kind]: and it is centred by the estimate (within 1 column)"
    d=$(( col - 1 + $(est "$shown") / 2 - (INTRO_W / 2) )); [ "$d" -lt 0 ] && d=$((-d))
    [ "$d" -le 1 ]; assert_rc $? 0
    t_case "width [$kind]: the stored name is untouched (30 characters)"
    assert_eq "$(grep '^NAME=' "$CONF")" "NAME=$n30"
done

# A short wide name is centred by columns, not characters.
new_brain '界界界界界界界界界界'
INTRO_H=23 INTRO_W=79
last="$(_intro_reveal </dev/null 2>&1)"; last="${last##*$'\033[2J'}"
pos="${last#$'\033['}"; col="${pos#*;}"; col="${col%%H*}"
t_case 'width: ten wide characters (20 columns) start at column 29 in a 79 wide window'
assert_eq "$col" '29'

# The Settings row shows a cut name; the stored one is whole.
new_brain "$(rep 界 30)"
row="$(printf '0' | settings_menu 2>&1 | grep -a 'Name')"
t_case 'width: the Settings row for a long wide name is cut with ...'
assert_contains "$row" '...'
t_case 'width: a short name is shown whole in its row'
new_brain 'Jarvis'
assert_contains "$(printf '0' | settings_menu 2>&1 | grep -a 'Name')" '"Jarvis"'

t_finish
