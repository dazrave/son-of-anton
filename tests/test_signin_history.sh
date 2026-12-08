#!/usr/bin/env bash
# Sign-in sets (A20): history knows which set a chat was started in (S5). Carry
# on, "last time" and resume only offer chats from the current set; old lines
# with no such field count as the default sign-ins.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2034
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/signin_world.sh"
signin_world
ID_DEF='aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee'
ID_WORK='11111111-2222-4333-8444-555555555555'
fields() { awk -F '\t' '{ print NF }' "$(history_file)" | sort -u | tr '\n' ' '; }

signin_set_create work Work >/dev/null 2>&1
history_add 100 claude '' solo "$ID_DEF" '' >/dev/null
signin_set_select work
history_add 200 claude '' solo "$ID_WORK" '' >/dev/null
signin_set_select default

t_case 'a default line has exactly eight columns (no trailing tab); a set line has nine'
assert_eq "$(fields)" '8 9 '
t_case 'a default chat has no set column'
assert_eq "$(awk -F '\t' '$7 == "'"$ID_DEF"'" { print NF }' "$(history_file)")" '8'
t_case 'a chat in a set records the set id'
assert_eq "$(awk -F '\t' '$7 == "'"$ID_WORK"'" { print $9 }' "$(history_file)")" 'work'

t_case 'default: last chat is the default one, though the set chat is newer'
tsv_split "$(history_last '' -)"
assert_eq "${TSV_FIELDS[6]}" "$ID_DEF"
signin_set_select work
t_case 'in the set: last chat is the set one'
tsv_split "$(history_last '' -)"
assert_eq "${TSV_FIELDS[6]}" "$ID_WORK"
t_case 'in another set: no chat is offered'
signin_set_create other Other >/dev/null 2>&1
signin_set_select other
assert_eq "$(history_last '' -)" ''
t_case '"last time" on the menu is empty in a set with no chats'
assert_eq "$(menu_last_time)" ''

t_case 'resume: a chat recorded in another set is refused'
: >"$STUB_LOG"
out="$(_chat_go resume claude '' "$ID_WORK" '' 2>&1)"; rc=$?
assert_contains "$out" 'belongs to another sign-in set'
t_case 'resume: ... and nothing started'
assert_eq "$(grep -c '^BIN=' "$STUB_LOG")" '0'
signin_set_select work
t_case 'resume: the same chat in its own set starts'
: >"$STUB_LOG"
_chat_go resume claude '' "$ID_WORK" '' >/dev/null 2>&1
assert_eq "$(grep -c '^BIN=' "$STUB_LOG")" '1'
t_case 'resume: a default chat is refused inside a set'
: >"$STUB_LOG"
out="$(_chat_go resume claude '' "$ID_DEF" '' 2>&1)"
assert_contains "$out" 'belongs to another sign-in set'
signin_set_select default
t_case 'resume: a set chat is refused in the default sign-ins'
out="$(_chat_go resume claude '' "$ID_WORK" '' 2>&1)"
assert_contains "$out" 'belongs to another sign-in set'
t_case 'resume: an id the history does not know is not blocked'
: >"$STUB_LOG"
_chat_go resume claude '' '99999999-2222-4333-8444-555555555555' '' >/dev/null 2>&1
assert_eq "$(grep -c '^BIN=' "$STUB_LOG")" '1'

t_case 'an old line with eight columns counts as the default'
brain="$(brain_canonical)"
printf 'old1\t99999999999\t%s\tclaude\t\tsolo\t77777777-2222-4333-8444-555555555555\t\n' "$brain" >>"$(history_file)"
tsv_split "$(history_last '' -)"
assert_eq "${TSV_FIELDS[6]}" '77777777-2222-4333-8444-555555555555'
t_case 'and it is not offered inside a set'
signin_set_select work
tsv_split "$(history_last '' -)"
assert_eq "${TSV_FIELDS[6]}" "$ID_WORK"
t_case 'a second opinion made in the default is not skipped-over in a set (sets stay apart)'
signin_set_select default
history_add 400 claude '' second "$ID_DEF" '' >/dev/null
signin_set_select work
assert_eq "$(history_second_since claude 0)" ''

t_finish
