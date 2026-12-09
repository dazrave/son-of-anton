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

printf 'unsaved edit\n' >"$BR/notes/daily/a.md"
t_case 'skill save: the real offer adds the pages and wrappers to an old brain'
offer_out="$(printf 'yy' | brain_check_folders)"
ok=1
for w in skills/grill-me.md .claude/skills/grill-me/SKILL.md .agents/skills/grill-me/SKILL.md .grok/skills/grill-me/SKILL.md .gemini/commands/grill-me.toml; do
    [ -f "$BR/$w" ] || ok=0
done
assert_eq "$ok" 1
t_case 'skill save: the added files are kept as one save, by explicit path'
files="$(git -C "$BR" show --name-only --format= HEAD | sort | tr '\n' ' ')"
assert_contains "$files" '.claude/skills/grill-me/SKILL.md'
assert_contains "$files" 'skills/grill-me.md'
assert_not_contains "$files" 'notes/daily/a.md'
t_case 'skill save: an unsaved note is not swept into that save'
assert_eq "$(git -C "$BR" status --porcelain --untracked-files=all)" '?? notes/daily/a.md'
t_case 'skill save: the wrappers reached the online copy after the yes'
assert_eq "$(git -C "$ORIGIN" show main:.gemini/commands/grill-me.toml | head -1 | cut -c1-11)" 'description'
t_case 'skill save: it says the new files are saved'
assert_contains "$offer_out" 'Saved the new files on this computer.'

printf 'my edit\n' >>"$BR/skills/grill-me.md"
printf 'mine\n' >"$BR/skills/my-own.md"
t_case 'skill save: the default folder for skills is skills'
assert_eq "$(brain_conf_get SKILLS_DIR | sed "s#^.*/##")" skills
out="$(printf 'yy' | brain_save_notes)"
t_case 'skill save: an edited skill page is in the list'
assert_contains "$out" 'skills/grill-me.md'
t_case 'skill save: a new skill page is in the list'
assert_contains "$out" 'skills/my-own.md'
t_case 'skill save: both skill pages reached the remote'
assert_eq "$(git -C "$ORIGIN" show main:skills/my-own.md)|$(git -C "$ORIGIN" show main:skills/grill-me.md | tail -1)" 'mine|my edit'

# A no to sending still keeps the save here.
fresh_old() {
    rm -rf "$BR"; mkdir -p "$BR"; config_set BRAIN_DIR "$BR"
    SOA_BRAIN_TEMPLATE="$OLDTPL" brain_scaffold_locked
    git init -q "$BR"; git -C "$BR" symbolic-ref HEAD refs/heads/main
    git -C "$BR" add -A; git -C "$BR" commit -q -m 'old brain'
}
fresh_old
ORIGIN2="$T_TMP/origin2.git"
git init -q --bare "$ORIGIN2"; git -C "$ORIGIN2" symbolic-ref HEAD refs/heads/main
git -C "$BR" remote add origin "$ORIGIN2"; git -C "$BR" push -q -u origin main
ORIGIN="$ORIGIN2"
before="$(git -C "$ORIGIN" rev-parse main)"
printf 'yn' | brain_check_folders >/dev/null
t_case 'skill save: saying no to sending keeps the save here and sends nothing'
assert_eq "$(git -C "$ORIGIN" rev-parse main)|$(git -C "$BR" log -1 --format=%s)" "$before|Add starter files"

# Not a git folder: files stay, one plain line.
fresh_old; rm -rf "$BR/.git"
out="$(printf 'y' | brain_check_folders)"
t_case 'skill save: a brain that is not set up for saving says the files stay here'
assert_contains "$out" 'This brain is not set up for saving, so they stay here.'

# An AI at work: nothing is saved yet, and it says so.
fresh_old
real_ai="$(declare -f ai_active_in)"
ai_active_in() { return 0; }
out="$(printf 'y' | brain_check_folders)"
eval "$real_ai"
t_case 'skill save: while an AI works, the files are added but not saved'
assert_contains "$out" 'An AI is working in your brain, so the new files are on this computer but not saved yet.'
assert_eq "$(git -C "$BR" log -1 --format=%s)" 'old brain'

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
