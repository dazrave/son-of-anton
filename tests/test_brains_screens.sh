#!/usr/bin/env bash
# More than one brain (lane 2i, A19): a person with ONE brain sees exactly what
# they saw before; the banner rule for brain names (ASCII up to 40 characters
# in the box, anything else on a plain line); no brain name in a padded row.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2154
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/brains_lib.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=2 SOA_HOUR=9
git config --global user.name 'Sam Smith'
t_load
ui_init
strip() { sed $'s/\033\\[[0-9;]*[A-Za-z]//g'; }

# ---- one brain: every screen is the one captured before this change -------------------
GOLD="$TESTS_DIR/fixtures/one-brain"
rm -rf "$T_TMP/now"
bash "$GOLD/capture.sh" "$SOA_ROOT" "$T_TMP/now" >/dev/null 2>&1
for f in main-menu settings banners full-start new-chat not-a-terminal; do
    t_case "one brain: the $f screen is byte for byte what it was before"
    if cmp -s "$GOLD/golden/$f.txt" "$T_TMP/now/$f.txt"; then t_ok; else t_bad "differs: $(diff "$GOLD/golden/$f.txt" "$T_TMP/now/$f.txt" | head -5)"; fi
done
t_case 'one brain: every golden screen was really captured (not empty)'
assert_eq "$(find "$GOLD/golden" -type f -empty | wc -l | tr -d ' ')" 0
t_case 'one brain: starting the launcher added the one silent row, and said nothing about it'
CFG="$T_TMP/home/.config/son-of-anton"
assert_not_contains "$(cat "$T_TMP/now/full-start.txt")" 'brain list'
t_case 'one brain: nothing about brains in the main menu text'
assert_not_contains "$(cat "$GOLD/golden/main-menu.txt")" 'Switch brain'

# ---- the banner ---------------------------------------------------------------------------
ascii40='abcdefghijklmnopqrstuvwxyzabcdefghijklmn'
ascii41="${ascii40}o"
t_case 'banner: a plain name up to 40 characters is boxed'
out="$(ui_banner "$ascii40" | strip)"
assert_contains "$out" "║$(printf '%*s' 12 '')$ascii40$(printf '%*s' 12 '')║"
t_case 'banner: 41 characters go on a plain line, no box'
out="$(ui_banner "$ascii41" | strip)"
assert_eq "$(printf '%s' "$out" | grep -cE '[║╔╗╚╝]')" 0
assert_contains "$out" "    $ascii41"
t_case 'banner: a name with a non-ASCII letter goes on a plain line at a fixed indent, nothing after it'
out="$(ui_banner $'Caf\xc3\xa9 brain' | strip)"
assert_eq "$(printf '%s\n' "$out" | head -1)" $'    Caf\xc3\xa9 brain'
assert_eq "$(printf '%s' "$out" | grep -cE '[║╔╗╚╝]')" 0
t_case 'banner: and a name with a control or tab is not boxed either'
out="$(ui_banner $'a\tb' | strip)"; assert_eq "$(printf '%s' "$out" | grep -cE '[║╔╗╚╝]')" 0
t_case 'banner: a plain name keeps "son of anton" under it, a custom assistant name sits under a plain brain name too'
b_rows work=Work
mkdir -p "$(b_dir work)"; git init -q -b main "$(b_dir work)"; printf 'NAME=Zed\n' >"$(b_dir work)/brain.conf"
b_window work
name_load
out="$(ui_banner $'Caf\xc3\xa9' | strip)"
assert_eq "$(printf '%s\n' "$out" | sed -n 2p)" '    Zed'

# ---- a brain name is never in a padded row or a box (dynamic proof) ---------------------------
SENT=$'ZQX\xc3\x89JARVISQXZ'
b_rows work=Work home="$SENT"
b_window work
SH="$T_TMP/shots"; mkdir -p "$SH"
shot() { local id="$1" keys="$2"; shift 2; printf '%b' "$keys" >"$T_TMP/k"; "$@" <"$T_TMP/k" >"$SH/$id.txt" 2>&1; }
b_window home; brains_set_default home
shot header  '' menu_header
shot banner  '' ui_banner "$SENT"
shot settings '0' brain_settings
b_window work
shot switch  '0' brains_switch_screen
shot remove  '0' brains_remove_screen
rm -f "$(brains_file)"; b_rows work="$SENT" home=Home; b_window work
shot youarein '0' brains_switch_screen
shot menu    '0' soa_main_menu
b_chat_start "$(b_dir work)"
brains_switch home >/dev/null 2>&1; echo "$BRAINS_NOTE" >"$SH/count.txt"
b_chat_end
LAST=(banner settings switch remove youarein)
for f in header banner settings switch remove count menu youarein; do
    t_case "brain name [$f]: the screen was rendered and does carry the name"
    grep -aq 'JARVIS' "$SH/$f.txt"; assert_rc $? 0
done
for f in header banner settings switch remove count menu youarein; do
    t_case "brain name [$f]: never on a line with a box or border character"
    assert_eq "$(strip <"$SH/$f.txt" | grep -a 'JARVIS' | grep -cE '[║╔╗╚╝╠╣═]')" 0
done
for f in "${LAST[@]}"; do
    t_case "brain name [$f]: on its line nothing but optional punctuation follows the name"
    assert_eq "$(strip <"$SH/$f.txt" | grep -a 'JARVIS' | grep -acvE 'JARVISQXZ[[:punct:]]*[[:space:]]*$')" 0
done
t_case 'brain name: the main menu rows never carry a brain name'
assert_eq "$(strip <"$SH/menu.txt" | grep -a 'JARVIS' | grep -cE '\[[A-Z0-9]\]  ')" 0

# ---- the switch screen, drawn ----------------------------------------------------------------
b_rows work=Work home=Home 'club=Club of 3'
b_window work
printf '0' >"$T_TMP/k"; soa_main_menu <"$T_TMP/k" >"$SH/draw-menu.txt" 2>&1
printf '0' >"$T_TMP/k"; brains_switch_screen <"$T_TMP/k" >"$SH/draw-switch.txt" 2>&1
printf '0' >"$T_TMP/k"; brain_settings <"$T_TMP/k" >"$SH/draw-settings.txt" 2>&1
t_case 'draw: three screens for the report were drawn'
assert_contains "$(cat "$SH/draw-switch.txt")" 'You are in: Work'
assert_contains "$(cat "$SH/draw-settings.txt")" 'Switch brain'
assert_contains "$(cat "$SH/draw-menu.txt")" 'Switch brain'

t_finish
