#!/usr/bin/env bash
# Your own name for the assistant (A18, round 3): the layout never depends on
# how wide the name is. A name is never inside a box, a table or a fixed-width
# row, never padded, centred or shortened. For a set of odd names every screen
# that draws a box has box rows byte-identical to the same screen with the
# original name, the name is on one plain line of its own (nothing after it),
# and a static scan (with negative fixtures) finds no line handing the name to a layout helper.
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
# One scan, one pattern list, every file (lib/*.sh and bin/soa, name.sh too).
# A line "carries the name" when it holds $(soa_name) or $SOA_NAME_CUSTOM, or a
# variable that was assigned from one of those (or from another such variable)
# earlier in the same function. A line that carries the name must not also hold
# a layout helper: a box, menu, item or banner helper, ui_visible_len, a padding
# or width printf (%*s, %-30s, %30s), a ${#...} length, or build a menu row
# (rows=( / rows+=(). What it cannot see: the name reaching a layout helper
# through a function argument (a helper called with a variable another function
# set), through eval or indirect expansion (${!x}), through an array, through a
# file written and read back, or a helper spelled in a way the list does not
# know. The dynamic test in test_name_sentinel.sh covers what is left.
LAYOUT_RE='ui_box|ui_item|ui_menu|ui_banner|ui_visible_len|_ui_repeat|%\*s|%-?[0-9]+s|\$\{#|rows\+?=\('
# Allowed lines: "file|text on the line|why". Every entry is a line that
# legitimately prints the name on its own plain line, and must still be found.
ALLOW=()

# carries TEXT: 0 when TEXT holds the name or a variable that holds it (uses TAINT).
carries() {
    local t="$1" v
    case "$t" in *'$(soa_name'*|*SOA_NAME_CUSTOM*) return 0 ;; esac
    for v in "${!TAINT[@]}"; do
        [[ "$t" =~ \$\{?\#?$v([^A-Za-z0-9_]|$) ]] && return 0
    done
    return 1
}
# scan_names FILE LABEL: print "LABEL:LINE: text" for each offending line.
scan_names() {
    local file="$1" label="$2" line n=0 var rhs a
    local -A TAINT=()
    while IFS= read -r line || [ -n "$line" ]; do
        n=$((n + 1))
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        [[ "$line" =~ ^[A-Za-z_][A-Za-z0-9_]*\(\)[[:space:]]*\{ ]] && TAINT=()
        [[ "$line" =~ ^soa_name\(\) ]] && continue
        if carries "$line" && [[ "$line" =~ $LAYOUT_RE ]]; then
            for a in "${ALLOW[@]}"; do [[ "$label|$line" == *"${a%%|*}|"*"${a#*|}"* ]] && continue 2; done
            printf '%s:%s: %s\n' "$label" "$n" "$line"
        fi
        if [[ "$line" =~ ^[[:space:]]*(local[[:space:]]+(-[a-zA-Z]+[[:space:]]+)?)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]]; then
            var="${BASH_REMATCH[3]}" rhs="${BASH_REMATCH[4]}"
            if carries "$rhs"; then TAINT["$var"]=1; fi
        fi
    done <"$file"
}
scan_real() { local f out=''; for f in "$SOA_ROOT"/lib/*.sh "$SOA_ROOT"/bin/soa; do out+="$(scan_names "$f" "${f#"$SOA_ROOT"/}")"; done; printf '%s' "$out"; }

t_case 'static: no line in lib/ or bin/ (name.sh included) hands the name to a layout helper'
assert_eq "$(scan_real)" ''

# Negative fixtures: each snippet is in the test's own folder and must be flagged.
FX="$T_TMP/fixtures"; mkdir -p "$FX"
fixture() { printf '%s\n' "$2" >"$FX/$1.sh"; }
fixture menu     'f() { ui_menu "$(soa_name)" '"'"'0|Back|'"'"'; }'
fixture banner   'f() { ui_banner "$(soa_name)"; }'
fixture box      'f() { ui_box_row "$SOA_NAME_CUSTOM"; }'
fixture length   'f() { echo "${#SOA_NAME_CUSTOM}"; }'
fixture padded   'f() { printf '"'"'%-30s|\n'"'"' "$(soa_name)"; }'
fixture padded2  'f() { printf '"'"'%*s\n'"'"' 30 "$(soa_name)"; }'
fixture rows     'f() { rows+=("N|Name|$(soa_name)"); }'
fixture twoline  $'f() {\n    local n\n    n="$(soa_name)"\n    ui_menu "$n" '"'"'0|Back|'"'"'\n}'
fixture chain    $'f() {\n    x="$(soa_name)"\n    y="$x"\n    ui_banner "${y}"\n}'
for fx in menu banner box length padded padded2 rows twoline chain; do
    t_case "static fixture [$fx]: the scan flags it"
    [ -n "$(scan_names "$FX/$fx.sh" "fixture/$fx.sh")" ]; assert_rc $? 0
done
# Clean snippets that must not be flagged (the scan is not a blunt instrument).
fixture ok1 'f() { ui_note "It is called: $(soa_name)"; }'
fixture ok2 $'f() {\n    x="$(soa_name)"\n}\ng() {\n    ui_menu "$x" '"'"'0|Back|'"'"'\n}'
fixture ok3 $'f() {\n    local n="$1"\n    ui_banner "$n"\n}'
for fx in ok1 ok2 ok3; do
    t_case "static fixture [$fx]: a clean snippet is not flagged"
    assert_eq "$(scan_names "$FX/$fx.sh" "fixture/$fx.sh")" ''
done
t_case 'static: the allow-list is only ever lines that still exist'
for a in "${ALLOW[@]}"; do grep -qF -- "${a#*|}" "$SOA_ROOT/${a%%|*}" || t_bad "stale allow entry $a"; done
t_ok

t_finish
