#!/usr/bin/env bash
# A name or tone change saves only its own line of brain.conf (review 2 D4):
# other unsaved edits in brain.conf stay unsaved and untouched.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
source "$TESTS_DIR/brain_world.sh"
t_load
ui_init

new_world
printf 'NAME=Anton\nNOTES_DIR=journal\napi_key = abcd1234efgh\n' >"$BA/brain.conf"
on a brain_conf_put 'Change what I call my assistant' NAME=Jarvis >/dev/null 2>&1; rc=$?
t_case 'keys: the change is saved'
assert_eq "$rc|$(git -C "$BA" show HEAD:brain.conf)" '0|NAME=Jarvis'
t_case 'keys: the save holds only the changed line (no other unsaved edits)'
assert_eq "$(git -C "$BA" diff HEAD~1 HEAD -- brain.conf | grep -c '^[+-][^+-]')" 2
t_case 'keys: nothing private-looking was saved'
assert_not_contains "$(git -C "$BA" show HEAD:brain.conf)" 'api_key'
t_case 'keys: the working file keeps the other edits, with the new name'
assert_eq "$(cat "$BA/brain.conf")" $'NAME=Jarvis\nNOTES_DIR=journal\napi_key = abcd1234efgh'
t_case 'keys: those edits are still waiting to be saved'
assert_eq "$(git -C "$BA" status --porcelain -- brain.conf)" ' M brain.conf'
t_case 'keys: the index matches the save for brain.conf (nothing lined up)'
assert_eq "$(git -C "$BA" diff --cached --name-only)" ''

t_case 'keys: a new key is added to both, at the end'
on a brain_conf_put 'Change how my AI talks to me' TALK=short >/dev/null 2>&1
assert_eq "$(git -C "$BA" show HEAD:brain.conf)|$(tail -n1 "$BA/brain.conf")" $'NAME=Jarvis\nTALK=short|TALK=short'

t_case 'keys: a staged edit of brain.conf gets the key too and stays staged'
printf 'NAME=Jarvis\nTALK=short\nEXTRA=1\n' >"$BA/brain.conf"
git -C "$BA" add brain.conf
on a brain_conf_put 'Change what I call my assistant' NAME=Friday >/dev/null 2>&1
assert_eq "$(git -C "$BA" show HEAD:brain.conf)|$(git -C "$BA" show :brain.conf | tr '\n' ' ')" $'NAME=Friday\nTALK=short|NAME=Friday TALK=short EXTRA=1 '
git -C "$BA" reset -q -- brain.conf

t_case 'keys: a value that looks private is refused and nothing changes'
before="$(snap_brain "$BA")"
on a brain_conf_put 'Change what I call my assistant' 'NAME=token: abcdef123456' >/dev/null 2>&1; rc=$?
assert_eq "$rc|$(snap_brain "$BA")" "1|$before"

t_case 'keys: a brain with no saved brain.conf saves just the key'
new_world
git -C "$BA" rm -q --cached brain.conf; git -C "$BA" commit -q -m 'untrack conf'
printf 'NAME=Anton\nOTHER=x\n' >"$BA/brain.conf"
on a brain_conf_put 'Change what I call my assistant' NAME=Jarvis >/dev/null 2>&1
assert_eq "$(git -C "$BA" show HEAD:brain.conf)|$(cat "$BA/brain.conf" | tr '\n' ' ')" 'NAME=Jarvis|NAME=Jarvis OTHER=x '

t_finish
