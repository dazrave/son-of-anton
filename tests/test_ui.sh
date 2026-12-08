#!/usr/bin/env bash
# Menus, questions and the plain-text fallbacks.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load
ui_init

t_case 'NO_COLOR means no escape codes'
out="$(ui_tick 'GitHub connected')"
assert_not_contains "$out" $'\e['

t_case 'tick line says what finished'
assert_contains "$out" 'GitHub connected'

t_case 'ascii fallback tick'
out="$(SOA_ASCII=1 bash -c 'source "$SOA_ROOT/lib/load.sh"; soa_load_libs; ui_init; ui_tick done')"
assert_contains "$out" '[ok] done'

t_case 'visible length ignores colour codes'
assert_eq "$(ui_visible_len $'\e[38;2;1;2;3mabc\e[0m')" '3'

t_case 'menu returns the key pressed'
printf '2' | { ui_menu 'Main' '1|New chat|start fresh' '2|Carry on|pick up' >/dev/null; printf '%s' "$UI_CHOICE"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" '2'

t_case 'menu letter keys are case-insensitive'
printf 's' | { ui_menu 'Main' '1|New chat|x' 'S|Settings|' >/dev/null; printf '%s' "$UI_CHOICE"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" 'S'

t_case 'menu ignores unknown keys'
printf 'zq1' | { ui_menu 'Main' '1|New chat|x' '0|Close|' >/dev/null; printf '%s' "$UI_CHOICE"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" '1'

t_case 'menu Enter picks the default'
printf '\n' | { UI_MENU_DEFAULT=2 ui_menu 'Main' '1|A|' '2|B|' >/dev/null; printf '%s' "$UI_CHOICE"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" '2'

t_case 'menu end of input returns back key and status 1'
: | { ui_menu 'Main' '1|A|' '0|Close|' >/dev/null; printf '%s:%s' "$?" "$UI_CHOICE"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" '1:0'

t_case 'menu shows labels and notes'
out="$(printf '1' | ui_menu 'Main' '1|New chat|start fresh' '-|Heading|' 2>&1)"
assert_contains "$out" 'New chat'

t_case 'pick numbers items and returns the index'
printf '3' | { ui_pick 'Which AI?' 1 'Claude|' 'Codex|' 'Gemini|' >/dev/null; printf '%s' "$UI_CHOICE"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" '3'

t_case 'pick Enter gives the default'
printf '\n' | { ui_pick 'Which model?' 2 'a|' 'b|' >/dev/null; printf '%s' "$UI_CHOICE"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" '2'

t_case 'pick 0 goes back'
printf '0' | { ui_pick 'Which?' 1 'a|' 'b|' >/dev/null; printf '%s' "$UI_CHOICE"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" '0'

t_case 'pick past nine uses letters'
items=(); for i in 1 2 3 4 5 6 7 8 9 10 11; do items+=("chat $i|"); done
printf 'b' | { ui_pick 'Which chat?' 1 "${items[@]}" >/dev/null; printf '%s' "$UI_CHOICE"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" '11'

t_case 'ask returns typed text'
printf 'Sam\n' | { ui_ask 'Your name?' 'friend' >/dev/null; printf '%s' "$UI_ANSWER"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" 'Sam'

t_case 'ask Enter keeps the default'
printf '\n' | { ui_ask 'Your name?' 'friend' >/dev/null; printf '%s' "$UI_ANSWER"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" 'friend'

t_case 'ask end of input is back'
: | { ui_ask 'Your name?' 'friend' >/dev/null; printf '%s' "$?"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" '1'

t_case 'ask: Esc goes back at once'
printf 'Sa\033' | { ui_ask 'Your name?' 'friend' >/dev/null; printf '%s' "$?"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" '1'

t_case 'ask shows how to go back'
assert_contains "$(printf '\n' | ui_ask 'Your name?' 'friend')" 'Esc = back'

t_case 'ask: backspace removes a letter'
printf 'Sax\177m\n' | { ui_ask 'Your name?' '' >/dev/null; printf '%s' "$UI_ANSWER"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" 'Sam'

t_case 'ask keeps spaces and quotes'
printf "it's \"a\" b\n" | { ui_ask 'Q?' '' >/dev/null; printf '%s' "$UI_ANSWER"; } >"$T_TMP/o"
assert_eq "$(cat "$T_TMP/o")" "it's \"a\" b"

t_case 'confirm y is yes'
printf 'y' | ui_confirm 'Go?' n >/dev/null
assert_rc $? 0

t_case 'confirm Enter uses default no'
printf '\n' | ui_confirm 'Go?' n >/dev/null
assert_rc $? 1

t_case 'confirm Enter uses default yes'
printf '\n' | ui_confirm 'Go?' y >/dev/null
assert_rc $? 0

t_case 'confirm end of input is no'
: | ui_confirm 'Go?' y >/dev/null
assert_rc $? 1

t_case 'progress shows the step'
assert_contains "$(ui_progress 3 5 'Your brain')" 'Step 3 of 5'

t_case 'flourish is quick'
# Measured by what it asks to wait for, not by the clock.
asked=''
_ui_sleep() { asked+="$1 "; }
ui_flourish 'Claude' >/dev/null
total="$(printf '%s\n' "$asked" | tr ' ' '\n' | awk '{ s += $1 } END { print s + 0 }')"
awk -v t="$total" 'BEGIN { exit !(t > 0 && t <= 0.4) }' && t_ok || t_bad "waits $total s"

t_case 'banner shows the brain name and the product name'
out="$(ui_banner 'Sam notes')"
assert_contains "$out" 'Sam notes'
t_case 'banner says son of anton'
assert_contains "$out" 'son of anton'

t_case 'intro does nothing when SOA_FAST=1'
assert_eq "$(ui_intro)" ''

t_case 'time ago in hours'
assert_eq "$(ui_ago $(( $(date +%s) - 7300 )))" '2 h ago'
t_case 'time ago just now'
assert_eq "$(ui_ago "$(date +%s)")" 'just now'
t_case 'time ago days'
assert_eq "$(ui_ago $(( $(date +%s) - 200000 )))" '2 days ago'

t_case 'greeting uses time of day'
assert_eq "$(SOA_HOUR=9 ui_greeting Sam)" 'Good morning, Sam.'

t_finish
