#!/usr/bin/env bash
# Config is parsed as KEY=value, never sourced.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load

t_case 'defaults when no config file'
assert_eq "$(config_get CAREFUL)" 'ask'

t_case 'default projects home'
assert_eq "$(config_get PROJECTS_HOME)" "$HOME/Work"

t_case 'phone remote off by default'
assert_eq "$(config_get PHONE_REMOTE)" 'off'

t_case 'set then get'
config_set BRAIN_NAME 'My Notes'
assert_eq "$(config_get BRAIN_NAME)" 'My Notes'

t_case 'set keeps other keys'
config_set DEFAULT_AI claude
assert_eq "$(config_get BRAIN_NAME)|$(config_get DEFAULT_AI)" 'My Notes|claude'

t_case 'overwrite a key in place'
config_set DEFAULT_AI codex
assert_eq "$(grep -c '^DEFAULT_AI=' "$(config_file)")" '1'

t_case 'values with shell metacharacters stay literal'
config_set BRAIN_NAME 'a $(touch pwned) `x` "q" ; b'
assert_eq "$(config_get BRAIN_NAME)" 'a $(touch pwned) `x` "q" ; b'

t_case 'config is never executed'
printf 'BRAIN_NAME=$(touch %s/pwned)\n' "$T_TMP" >"$(config_file)"
config_get BRAIN_NAME >/dev/null
[ -e "$T_TMP/pwned" ] && t_bad 'config was executed' || t_ok

t_case 'unknown key rejected'
config_set 'BAD KEY' x 2>/dev/null
assert_rc $? 1

t_case 'newline in value rejected'
config_set BRAIN_NAME $'two\nlines' 2>/dev/null
assert_rc $? 1

t_case 'CAREFUL only ask or go'
config_set CAREFUL maybe 2>/dev/null
assert_rc $? 1

t_case 'CAREFUL garbage in file falls back to ask'
printf 'CAREFUL=wild\n' >"$(config_file)"
assert_eq "$(config_get CAREFUL)" 'ask'

t_case 'comments and blank lines ignored'
printf '# hello\n\nBRAIN_NAME=Zed\n' >"$(config_file)"
assert_eq "$(config_get BRAIN_NAME)" 'Zed'

t_case 'value may contain equals sign'
config_set BRAIN_NAME 'a=b'
assert_eq "$(config_get BRAIN_NAME)" 'a=b'

t_case 'slug check accepts good'
slug_ok 'my-site-2'; assert_rc $? 0
t_case 'slug check rejects dots'
slug_ok '../x'; assert_rc $? 1
t_case 'slug check rejects capitals and spaces'
slug_ok 'My Site'; assert_rc $? 1

t_case 'tsv field rejects tab'
tsv_field_ok $'a\tb'; assert_rc $? 1
t_case 'tsv field rejects newline'
tsv_field_ok $'a\nb'; assert_rc $? 1
t_case 'tsv field accepts spaces and quotes'
tsv_field_ok "it's a \"name\" with spaces"; assert_rc $? 0

t_case 'brain dir defaults inside projects home'
assert_eq "$(brain_dir)" "$HOME/Work/brain"

t_case 'brain dir with spaces'
config_set BRAIN_DIR "$HOME/my brain"
assert_eq "$(brain_dir)" "$HOME/my brain"

t_finish
