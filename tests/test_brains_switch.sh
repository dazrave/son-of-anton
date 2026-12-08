#!/usr/bin/env bash
# More than one brain (lane 2i, A19): a window is in one brain; switching;
# the Tab key; the command line; history stays with its brain.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2154
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/brains_lib.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=2
git config --global user.name 'Sam Smith'
t_load
ui_init
export SOA_HOUR=9

# ---- switching changes this window and the usual brain, together ---------------
b_rows work=Work home=Home
b_window work
calls=0
eval "_real_cwm() $(declare -f _config_write_many | tail -n +2)"
_config_write_many() { calls=$((calls + 1)); _real_cwm "$@"; }
updated_in=''
brain_update_at_launch() { updated_in="$(brain_dir)"; }
brains_switch home
rc=$?
t_case 'switch: works'
assert_rc "$rc" 0
t_case 'switch: this window is in the new brain'
assert_eq "$SOA_WIN_ID|$SOA_BRAIN|$(brain_name)|$(brain_dir)" "home|home|Home|$(b_dir home)"
t_case 'switch: the usual brain for later windows is the new one'
assert_eq "$(config_get BRAIN_DIR)|$(config_get BRAIN_NAME)" "$(b_dir home)|Home"
t_case 'switch: BRAIN_DIR and BRAIN_NAME were written in ONE locked write'
assert_eq "$calls" 1
t_case 'switch: the launch-time update ran for the NEW brain'
assert_eq "$updated_in" "$(b_dir home)"
t_case 'switch: to a brain that is not on the list changes nothing'
brains_switch nosuch; rc=$?
assert_eq "$rc|$SOA_WIN_ID|$(config_get BRAIN_NAME)" '1|home|Home'
t_case 'switch: to the brain this window is in does nothing'
calls=0; brains_switch home
assert_eq "$calls|$BRAINS_NOTE" '0|'

# ---- a running chat is never touched ---------------------------------------------
b_chat_start "$(b_dir home)"
chat="$B_CHAT"
brains_switch work
t_case 'chat: a chat open in the brain left is still alive after the switch'
kill -0 "$chat" 2>/dev/null; assert_rc $? 0
t_case 'chat: and still registered under the OLD brain'
assert_eq "$(cut -f1 "$(state_dir)/running/$chat")" "$(b_dir home)"
t_case 'chat: the launcher says how many are still open, in the brain it left'
assert_eq "$BRAINS_NOTE" '1 chat is still open in Home. It carries on there.'
b_chat_end
b_chat_start "$(b_dir work)"; c1="$B_CHAT"
sleep 300 & c2=$!; chat_register "$c2" "$(b_dir work)/notes" codex
brains_switch home
t_case 'chat: two chats (one in a folder below the brain) are counted, in the plural'
assert_eq "$BRAINS_NOTE" '2 chats are still open in Work. They carry on there.'
kill -0 "$c1" 2>/dev/null && kill -0 "$c2" 2>/dev/null; assert_rc $? 0
kill "$c2" 2>/dev/null; wait "$c2" 2>/dev/null; chat_unregister "$c2"; b_chat_end
t_case 'chat: nothing open, nothing said'
brains_switch work
assert_eq "$BRAINS_NOTE" ''
t_case 'chat: a chat in another brain is not counted'
b_chat_start "$(b_dir home)"
brains_switch home; brains_switch work
assert_eq "$BRAINS_NOTE" '1 chat is still open in Home. It carries on there.'
b_chat_end

# ---- the main menu ------------------------------------------------------------------
unset -f brain_update_at_launch; t_load
b_rows work=Work
b_window work
# Runs in THIS shell (so window state is kept); the screen is in T_TMP/menu.out.
menu_run() { printf '%b' "$1" >"$T_TMP/k"; soa_main_menu <"$T_TMP/k" >"$T_TMP/menu.out" 2>&1; }
t_case 'menu: with one brain there is no Switch row and no Tab hint'
menu_run '0'; out="$(cat "$T_TMP/menu.out")"
assert_not_contains "$out" 'Switch brain'
assert_not_contains "$out" 'Tab'
t_case 'menu: with one brain Tab does nothing (the menu stays, no switch)'
menu_run '\t0'; out="$(cat "$T_TMP/menu.out")"
assert_eq "$SOA_WIN_ID|$(grep -c 'What would you like to do' <<<"$out")" 'work|1'
b_rows work=Work home=Home
b_window work
menu_run '0'; out="$(cat "$T_TMP/menu.out")"
t_case 'menu: with two brains the row is there with its fixed text'
assert_contains "$out" '[B]  Switch brain'
assert_contains "$out" 'go to another brain'
t_case 'menu: and the hint line mentions Tab'
assert_contains "$out" 'Tab goes straight to the next brain.'
t_case 'menu: the banner shows this window brain'
assert_contains "$out" '║'
assert_contains "$out" 'Work'
b_chat_start "$(b_dir work)"
menu_run '\t0'; out="$(cat "$T_TMP/menu.out")"
t_case 'tab: goes straight to the next brain and the header shows it'
assert_eq "$SOA_WIN_ID|$(config_get BRAIN_NAME)" 'home|Home'
t_case 'tab: the next screen says what is still open in the brain left'
assert_contains "$out" '1 chat is still open in Work. It carries on there.'
b_chat_end
t_case 'tab: after the last brain it wraps to the first'
menu_run '\t0'
assert_eq "$SOA_WIN_ID" 'work'
t_case 'tab: does nothing on another menu'
printf '\t0' >"$T_TMP/k"; ui_menu 'x' '1|One|' '0|Back|' <"$T_TMP/k" >/dev/null 2>&1
assert_eq "$UI_CHOICE" '0'
t_case 'tab: and on the Settings menu'
printf '\t0' >"$T_TMP/k"; before="$SOA_WIN_ID"; settings_menu <"$T_TMP/k" >/dev/null 2>&1
assert_eq "$SOA_WIN_ID|$(config_get BRAIN_NAME)" "$before|Work"
t_case 'menu: the B key opens the switch screen and a choice switches'
menu_run 'B1\n0'; out="$(cat "$T_TMP/menu.out")"
assert_eq "$SOA_WIN_ID" 'home'
assert_contains "$out" 'You are in: Work'
b_window work; brains_set_default work

# ---- the switch screen ----------------------------------------------------------------
b_rows work=Work home=Home 'club=Club of 3'
b_window work
printf '0' >"$T_TMP/k"; brains_switch_screen <"$T_TMP/k" >"$T_TMP/sw.out" 2>&1
out="$(cat "$T_TMP/sw.out")"
t_case 'switch screen: "You are in:" and then every OTHER brain as a choice, the name last on each line'
assert_contains "$out" 'You are in: Work'
assert_contains "$out" '[1]  Home'
assert_contains "$out" '[2]  Club of 3'
assert_not_contains "$out" '[3]'
t_case 'switch screen: no line with a brain name has a box character or trailing padding'
assert_eq "$(grep -E 'Work|Home|Club' "$T_TMP/sw.out" | grep -cE '[║╔╗╚╝╠╣═|+]|[[:space:]]$')" 0
t_case 'switch screen: Back leaves everything as it was'
assert_eq "$SOA_WIN_ID|$(config_get BRAIN_NAME)" 'work|Work'
t_case 'switch screen: Esc and Enter go back too'
printf '\033' >"$T_TMP/k"; brains_switch_screen <"$T_TMP/k" >/dev/null 2>&1
printf '\n' >"$T_TMP/k"; brains_switch_screen <"$T_TMP/k" >/dev/null 2>&1
assert_eq "$SOA_WIN_ID" 'work'
t_case 'switch screen: choice 2 goes to the second brain listed'
printf '2' >"$T_TMP/k"; brains_switch_screen <"$T_TMP/k" >/dev/null 2>&1
assert_eq "$SOA_WIN_ID|$(brain_name)" 'club|Club of 3'
b_window work; brains_set_default work

# ---- two windows ----------------------------------------------------------------------
b_rows work=Work home=Home
b_window work
( b_window home; brains_switch home; brains_set_default home ) >/dev/null 2>&1
t_case 'two windows: window 1 stays in its brain when window 2 switches'
assert_eq "$SOA_WIN_ID|$(brain_name)|$(brain_dir)" "work|Work|$(b_dir work)"
t_case 'two windows: a window opened later starts in the brain window 2 chose'
SOA_BRAIN='' ; unset SOA_BRAIN
( brains_settle >/dev/null 2>&1; printf '%s' "$SOA_WIN_ID" >"$T_TMP/new.id" )
assert_eq "$(cat "$T_TMP/new.id")" 'home'

# ---- a brain taken off the list from another window ---------------------------------------
b_rows work=Work home=Home
b_window home
brains_drop_row home
t_case 'removed elsewhere: the window notices, says so in one line and moves to the usual brain'
SOA_NOTICE=''; brains_window_check; rc=$?
assert_eq "$rc|$SOA_WIN_ID" '1|work'
assert_contains "$SOA_NOTICE" 'That brain was taken off the list in another window. You are now in Work.'
t_case 'removed elsewhere: and it does not complain again'
brains_window_check; assert_rc $? 0
t_case 'removed elsewhere: the menu says so before it draws'
b_rows work=Work home=Home
b_window home; brains_drop_row home; : >"$STUB_LOG"
t_only_stubs claude
printf '0' >"$T_TMP/k"; soa_main_menu <"$T_TMP/k" >"$T_TMP/menu.out" 2>&1
assert_contains "$(cat "$T_TMP/menu.out")" 'taken off the list in another window'
t_case 'removed elsewhere: pressing New chat after it happened starts nothing in the wrong brain'
b_rows work=Work home=Home
b_window home; brains_drop_row home; : >"$STUB_LOG"; SOA_NOTICE=''
menu_dispatch 1 </dev/null >/dev/null 2>&1
assert_eq "$(t_stub_log)|$SOA_WIN_ID" '|work'

# ---- history stays with its brain ----------------------------------------------------------
b_rows work=Work home=Home
t_only_stubs claude
b_window work; history_add 1000 claude '' solo '' '' >/dev/null
b_window home; history_add 2000 claude '' solo '' '' >/dev/null
t_case 'history: Carry on and the "Last time" line only see the brain this window is in'
b_window work
assert_eq "$(history_last | cut -f2)|$(menu_last_time | grep -c 'Last time')" '1000|1'
b_window home
assert_eq "$(history_last | cut -f2)" '2000'
t_case 'history: a brain with no chats has none to carry on with'
b_rows work=Work home=Home fresh=Fresh
b_window fresh
assert_eq "$(history_last)" ''
t_case 'history: and no Last time line'
assert_eq "$(menu_last_time)" ''
mk_chat() {   # DIR ID TITLE: a chat file the way Claude keeps it for that folder
    local d; d="$HOME/.claude/projects/$(printf '%s' "$1" | sed 's/[^A-Za-z0-9]/-/g')"
    mkdir -p "$d"; printf '{"type":"user","message":{"content":"%s"}}\n' "$3" >"$d/$2.jsonl"
}
mk_chat "$(b_dir work)" 11111111-1111-4111-8111-111111111111 'only in work'
mk_chat "$(b_dir home)" 22222222-2222-4222-8222-222222222222 'only in home'
t_case 'history: Older chats lists only the chats of the brain this window is in'
b_window work
printf '0' >"$T_TMP/k"; chat_older <"$T_TMP/k" >"$T_TMP/older.out" 2>&1
assert_contains "$(cat "$T_TMP/older.out")" 'only in work'
assert_not_contains "$(cat "$T_TMP/older.out")" 'only in home'
b_window home
printf '0' >"$T_TMP/k"; chat_older <"$T_TMP/k" >"$T_TMP/older.out" 2>&1
assert_contains "$(cat "$T_TMP/older.out")" 'only in home'
assert_not_contains "$(cat "$T_TMP/older.out")" 'only in work'

t_finish
