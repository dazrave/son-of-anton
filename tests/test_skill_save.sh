#!/usr/bin/env bash
# Skill pages are saved and sent like notes (the skills folder is in the saved set).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_NET_TIMEOUT=3
t_load
ui_init

ORIGIN="$T_TMP/origin.git"
BR="$HOME/Work/skill brain"
rm -rf "$ORIGIN" "$BR"
git init -q --bare "$ORIGIN"; git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
git clone -q "$ORIGIN" "$BR" 2>/dev/null
git -C "$BR" symbolic-ref HEAD refs/heads/main
config_set BRAIN_DIR "$BR"
brain_scaffold_locked
git -C "$BR" add -A && git -C "$BR" commit -q -m 'Start my brain' && git -C "$BR" push -q -u origin main

printf 'my edit\n' >>"$BR/skills/grill-me.md"
printf 'mine\n' >"$BR/skills/my-own.md"
printf 'a note\n' >"$BR/notes/daily/a.md"
printf 'tweak\n' >>"$BR/.claude/skills/grill-me/SKILL.md"

t_case 'skill save: the default key is the skills folder'
assert_eq "$(brain_conf_get SKILLS_DIR | sed "s#^.*/##")" skills
out="$(printf 'yy' | brain_save_notes)"
t_case 'skill save: an edited skill page is in the list'
assert_contains "$out" 'skills/grill-me.md'
t_case 'skill save: a new skill page is in the list'
assert_contains "$out" 'skills/my-own.md'
t_case 'skill save: the wrapper dot-folders are not part of the routine save'
assert_not_contains "$out" '.claude/skills'
t_case 'skill save: both skill pages reached the remote'
assert_eq "$(git -C "$ORIGIN" show main:skills/my-own.md)|$(git -C "$ORIGIN" show main:skills/grill-me.md | tail -1)" 'mine|my edit'
t_case 'skill save: the wrapper edit was left alone'
assert_eq "$(git -C "$BR" status --porcelain)" ' M .claude/skills/grill-me/SKILL.md'

# The real "make a new brain" path commits every starter file, dot-folders too.
NEW="$HOME/Work/made brain"
git config --global user.name tester; git config --global user.email t@example.invalid
_brain_make_in_locked "$NEW" 'made brain' "$BR" >/dev/null 2>&1
first="$(git -C "$NEW" show --name-only --format= HEAD 2>&1)"
t_case 'skill save: a new brain first commit holds every wrapper'
ok=1
for w in .claude/skills/grill-me/SKILL.md .agents/skills/grill-me/SKILL.md .grok/skills/grill-me/SKILL.md .gemini/commands/grill-me.toml skills/grill-me.md; do
    case "$first" in *"$w"*) ;; *) ok=0 ;; esac
done
assert_eq "$ok" 1

t_finish
