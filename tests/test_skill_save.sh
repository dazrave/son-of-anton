#!/usr/bin/env bash
# Skill pages are saved and sent like notes (skills is in the saved set).
# The set-up is a brain from an older launcher, taken through the real offer.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_NET_TIMEOUT=3
t_load
ui_init
git config --global user.name tester
git config --global user.email t@example.invalid

TPL="$SOA_ROOT/template/brain"
OLDTPL="$T_TMP/old-template"
mkdir -p "$OLDTPL"
cp -R "$TPL/." "$OLDTPL/"
for d in skills .claude .agents .grok .gemini; do rm -rf "${OLDTPL:?}/$d"; done

ORIGIN="$T_TMP/origin.git"
BR="$HOME/Work/skill brain"
git init -q --bare "$ORIGIN"; git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
mkdir -p "$BR"
config_set BRAIN_DIR "$BR"
SOA_BRAIN_TEMPLATE="$OLDTPL" brain_scaffold_locked
git init -q "$BR"; git -C "$BR" symbolic-ref HEAD refs/heads/main
git -C "$BR" add -A; git -C "$BR" commit -q -m 'old brain'
git -C "$BR" remote add origin "$ORIGIN"; git -C "$BR" push -q -u origin main

t_case 'skill save: the real offer adds the pages and wrappers to an old brain'
offer_out="$(printf 'y' | brain_check_folders)"
ok=1
for w in skills/grill-me.md .claude/skills/grill-me/SKILL.md .agents/skills/grill-me/SKILL.md .grok/skills/grill-me/SKILL.md .gemini/commands/grill-me.toml; do
    [ -f "$BR/$w" ] || ok=0
done
assert_eq "$ok" 1
t_case 'skill save: the interim line says what saving will and will not pick up'
assert_contains "$offer_out" 'Save my notes now will pick up the ones in skills, but not the others yet.'

printf 'my edit\n' >>"$BR/skills/grill-me.md"
printf 'mine\n' >"$BR/skills/my-own.md"
printf 'a note\n' >"$BR/notes/daily/a.md"
t_case 'skill save: the default folder for skills is skills'
assert_eq "$(brain_conf_get SKILLS_DIR | sed "s#^.*/##")" skills
out="$(printf 'yy' | brain_save_notes)"
t_case 'skill save: an edited skill page is in the list'
assert_contains "$out" 'skills/grill-me.md'
t_case 'skill save: a new skill page is in the list'
assert_contains "$out" 'skills/my-own.md'
t_case 'skill save: both skill pages reached the remote'
assert_eq "$(git -C "$ORIGIN" show main:skills/my-own.md)|$(git -C "$ORIGIN" show main:skills/grill-me.md | tail -1)" 'mine|my edit'
t_case 'skill save: the wrappers added by the offer are not saved yet (interim)'
assert_not_contains "$out" '.claude/skills'
t_case 'skill save: the wrappers stay untracked on this computer (interim)'
case "$(git -C "$BR" status --porcelain --untracked-files=all)" in *'?? .claude/skills/grill-me/SKILL.md'*) t_ok ;; *) t_bad 'not untracked' ;; esac

# The real "make a new brain" path commits every starter file, dot-folders too.
NEW="$HOME/Work/made brain"
_brain_make_in_locked "$NEW" 'made brain' "$BR" >/dev/null 2>&1
first="$(git -C "$NEW" show --name-only --format= HEAD 2>&1)"
t_case 'skill save: a new brain first commit holds every wrapper'
ok=1
for w in .claude/skills/grill-me/SKILL.md .agents/skills/grill-me/SKILL.md .grok/skills/grill-me/SKILL.md .gemini/commands/grill-me.toml skills/grill-me.md; do
    case "$first" in *"$w"*) ;; *) ok=0 ;; esac
done
assert_eq "$ok" 1

t_finish
