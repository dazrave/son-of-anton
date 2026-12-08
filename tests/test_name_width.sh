#!/usr/bin/env bash
# Your own name for the assistant (A18, round 3): the layout never depends on
# how wide the name is. A name is never inside a box, a table or a fixed-width
# row, never padded, centred or shortened. For a set of odd names every screen
# that draws a box has box rows byte-identical to the same screen with the
# original name, the name is on one plain line of its own (nothing after it),
# and a static check finds no call site that hands the name to a layout helper.
# Inside this test's own temp folder only.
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
    printf 'A=1\n%s' "${1:+NAME=$1$'\n'}" >"$CONF"
    git -C "$BR" add -A && git -C "$BR" commit -q -m first
    config_set BRAIN_DIR "$BR"
    name_load
}
# box_lines TEXT: only the lines that are part of a box, as they are.
box_lines() { printf '%s\n' "$1" | grep -a '^  [╔║╠╚]'; }
screens() { { menu_header; printf '0' | settings_menu; ui_banner 'my brain'; } 2>&1; }

NAMES=("$(rep 界 30)" "$(rep ⌚ 12)" $'\U1F468‍\U1F469‍\U1F467' "$(rep é 30)" "$(rep x 30)" 'Jarvis')
new_brain ''
base="$(screens)"
base_box="$(box_lines "$base")"
base_name_screen="$(printf 'n00' | settings_menu 2>&1)"
base_name_box="$(box_lines "$base_name_screen" | grep -av 'Back to')"

for n in "${NAMES[@]}"; do
    new_brain "$n"
    tag="${n:0:6}"
    out="$(screens)"
    t_case "layout [$tag]: every box row of the menu header, the banner and Settings is byte-identical to the original name's"
    assert_eq "$(box_lines "$out")" "$base_box"
    t_case "layout [$tag]: the name is on one plain line of its own under the banner box, indented 4, nothing after it"
    printf '%s\n' "$out" | grep -qxF -- "    $n"; assert_rc $? 0
    t_case "layout [$tag]: no box row of the screens holds any of the name"
    case "$(box_lines "$out")" in *"$n"*) t_bad 'the name is inside a box' ;; *) t_ok ;; esac
    nscreen="$(printf 'n00' | settings_menu 2>&1)"
    t_case "layout [$tag]: the Name screen: box rows the same as the original's (apart from the Back row)"
    assert_eq "$(box_lines "$nscreen" | grep -av 'Back to')" "$base_name_box"
    t_case "layout [$tag]: and the name is on its own line, last on it"
    printf '%s\n' "$nscreen" | grep -qxF -- "  It is called: $n"; assert_rc $? 0
    t_case "layout [$tag]: the opening screen draws the name plain at a fixed column, nothing after it but the colour reset"
    INTRO_H=23 INTRO_W=79
    reveal="$(_intro_reveal </dev/null 2>&1)"
    assert_eq "$reveal" "$(printf '\033[2J\033[11;5H%s%s%s' "$UI_HOT" "$n" "$UI_RESET")"
    t_case "layout [$tag]: the name stored is the name typed, whole"
    assert_eq "$(grep '^NAME=' "$CONF")" "NAME=$n"
done

# The original name draws exactly as it did before the name could change: the
# same formula as the code on main, written out here.
new_brain ''
INTRO_H=23 INTRO_W=79
exp_banner="$(
    name='my brain'; len=${#name}
    left=$(( (UI_INNER - len) / 2 )); right=$(( UI_INNER - len - left ))
    ui_box_top
    printf '  %s%s%s%*s%s%s%*s%s%s%s\n' "$UI_DIM" "$G_V" "$UI_RESET" "$left" '' "$UI_HOT" "$name" "$right" '' "$UI_DIM" "$G_V" "$UI_RESET"
    ui_box_bottom
    printf '  %*s%s%s%s\n' $(( (UI_INNER + 2 - 12) / 2 )) '' "$UI_MID" 'son of anton' "$UI_RESET")"
t_case 'original name: the banner is byte for byte what main draws'
assert_eq "$(ui_banner 'my brain')" "$exp_banner"
RANDOM=7; a="$(_intro_reveal </dev/null 2>&1)"
t_case 'original name: the opening screen ends on son of anton at column 33, as on main'
assert_eq "${a##*$'\033[2J'}" "$(printf '\033[11;33H%s%s%s' "$UI_HOT" 'son of anton' "$UI_RESET")"

# ---- the static check ----------------------------------------------------------------
# Detection: every line of lib/ and bin/ that mentions the name ($(soa_name) or
# $SOA_NAME_CUSTOM) must not also call a layout helper (a box, menu or item
# helper, ui_visible_len, a width or padding printf such as %*s or %-Ns, or
# a ${#...} length), and no menu or box row string may hold the name.
t_case 'static: no line that uses the name also pads, centres, measures or boxes it'
hits="$(cd "$SOA_ROOT" && grep -nE 'soa_name\)|SOA_NAME_CUSTOM|\$\(soa_name' lib/*.sh bin/soa \
    | grep -vE '^lib/name\.sh:' \
    | grep -E 'ui_box|ui_item|ui_menu|ui_banner|ui_visible_len|_ui_repeat|%\*s|%-?[0-9]+s|\$\{#|printf .%[0-9*]' )"
assert_eq "$hits" ''
t_case 'static: and lib/name.sh does not build a row or box from the name either'
hits="$(cd "$SOA_ROOT" && grep -nE 'soa_name\)|SOA_NAME_CUSTOM' lib/name.sh \
    | grep -E 'rows\+?=|ui_box|ui_item|ui_visible_len|%\*s|%-?[0-9]+s' )"
assert_eq "$hits" ''
t_case 'static: the old width and cutting helpers are gone'
assert_eq "$(cd "$SOA_ROOT" && grep -l '_name_width\|_name_fit\|_name_chars\|name_row_note\|_name_in_line' lib/*.sh | wc -l | tr -d ' ')" '0'

t_finish
