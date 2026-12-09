#!/usr/bin/env bash
# The starter-file offer on an existing brain (two computers, fixed list,
# renamed folders, one question, honest messages, odd files in the way).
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

# A brain made by an older launcher: no skills, no wrappers.
old_brain() {
    local dir="$1"
    rm -rf "$dir"; mkdir -p "$dir"
    config_set BRAIN_DIR "$dir"
    SOA_BRAIN_TEMPLATE="$OLDTPL" brain_scaffold_locked
}
old_repo() {
    old_brain "$1"
    git init -q "$1"; git -C "$1" symbolic-ref HEAD refs/heads/main
    git -C "$1" add -A; git -C "$1" commit -q -m 'old brain'
}
check() { printf '%s' "$1" | brain_check_folders; }

# ---- two computers ----
ORIGIN="$T_TMP/origin.git"
A="$HOME/Work/comp-a"; B="$HOME/Work/comp-b"
git init -q --bare "$ORIGIN"; git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
old_repo "$A"
git -C "$A" remote add origin "$ORIGIN"; git -C "$A" push -q -u origin main
git clone -q "$ORIGIN" "$B" 2>/dev/null
config_set BRAIN_DIR "$A"
check yy >/dev/null
printf 'yy' | brain_save_notes >/dev/null
config_set BRAIN_DIR "$B"
out="$(check yy)"
t_case 'two computers: the second one is not offered what is already online'
assert_not_contains "$out" 'skills/grill-me.md'
t_case 'two computers: the second one has the pages from the first, by download'
assert_file "$B/skills/grill-me.md"
t_case 'two computers: the wrappers arrive by download too'
assert_file "$B/.claude/skills/grill-me/SKILL.md"
t_case 'two computers: no warning on the next launch'
out="$(brain_update_at_launch 2>&1)"
assert_not_contains "$out" 'could not add them safely'
t_case 'two computers: the second brain has not forked'
assert_eq "$(git -C "$B" rev-list --count '@{u}..HEAD')|$(git -C "$B" rev-list --count 'HEAD..@{u}')" '0|0'
t_case 'two computers: a later save and send on the first is still accepted'
config_set BRAIN_DIR "$A"
printf 'more\n' >>"$A/skills/grill-me.md"
printf 'yy' | brain_save_notes >/dev/null
assert_eq "$(git -C "$ORIGIN" show main:skills/grill-me.md | tail -1)" more

# ---- a file already in this brain's history is not added again ----
old_repo "$A"
mkdir -p "$A/skills"; printf 'mine\n' >"$A/skills/grill-me.md"
git -C "$A" add -A; git -C "$A" commit -q -m 'has page'; rm -f "$A/skills/grill-me.md"
t_case 'history: a page deleted on purpose is not brought back'
assert_not_contains "$(check n)" 'skills/grill-me.md'

# ---- the fixed list and renamed folders ----
old_brain "$A"
printf 'NOTES_DIR=journal\n' >"$A/brain.conf"
rm -rf "$A/notes/daily"
out="$(check yy)"
t_case 'fixed list: a renamed notes folder is not brought back'
assert_eq "$([ -e "$A/notes/daily" ] && echo yes)" ''
t_case 'fixed list: the renamed folder is made instead'
assert_eq "$([ -d "$A/journal" ] && echo yes)" yes
old_brain "$A"
rm -f "$A/devices/README.md" "$A/memory/README.md" "$A/brain.conf"
out="$(check yn)"
t_case 'fixed list: no per-folder README is offered into an existing folder'
assert_not_contains "$out" 'devices/README.md'
t_case 'fixed list: brain.conf is not offered'
assert_not_contains "$out" 'brain.conf'
t_case 'fixed list: the skill page and wrappers are offered'
assert_contains "$out" '.claude/skills/grill-me/SKILL.md'
assert_contains "$out" 'skills/grill-me.md'
t_case 'fixed list: a missing rule file is offered'
rm -f "$A/CLAUDE.md"
assert_contains "$(check n)" 'CLAUDE.md'

# ---- one question ----
old_brain "$A"
rm -rf "$A/memory"
out="$(check n)"
t_case 'one question: folders and files are listed together'
assert_contains "$out" 'missing these folders and starter files'
t_case 'one question: it asks once'
assert_eq "$(printf '%s' "$out" | grep -c 'Add them now')" 1
t_case 'one question: a no adds neither the folder nor the files'
assert_eq "$([ -d "$A/memory" ] && echo yes)|$([ -e "$A/skills/grill-me.md" ] && echo yes)" '|'
t_case 'one question: a yes adds both'
check y >/dev/null
assert_eq "$([ -d "$A/memory" ] && echo yes)|$([ -e "$A/skills/grill-me.md" ] && echo yes)" 'yes|yes'
t_case 'one question: a no is remembered for this run'
old_brain "$A"
brain_check_folders <<<'n' >/dev/null
brain_check_folders <<<'y' >"$T_TMP/second.out"
assert_eq "$([ -e "$A/skills/grill-me.md" ] && echo yes)|$(grep -c 'Add them now' "$T_TMP/second.out")" '|0'
BRAIN_OFFER_DECLINED=''

# ---- honest messages ----
if [ "$(id -u)" -ne 0 ]; then
    old_brain "$A"
    chmod a-w "$A" "$A/skills" 2>/dev/null
    out="$(check y 2>&1)"; chmod u+w "$A"
    t_case 'messages: a brain that cannot be written gives one plain line'
    assert_contains "$out" 'Check that your brain folder can be written to'
    assert_not_contains "$out" 'mkdir:'
    t_case 'messages: and no "Added 0"'
    assert_not_contains "$out" 'Added 0'
fi
old_brain "$A"
real_lock="$(declare -f soa_with_lock)"
soa_with_lock() { return 75; }
out="$(check y 2>&1)"
eval "$real_lock"
t_case 'messages: a busy brain gives one line'
assert_eq "$(printf '%s\n' "$out" | grep -c 'busy')" 1
assert_not_contains "$out" 'could not add'

# ---- things in the way are never overwritten ----
OUT="$T_TMP/outside"; mkdir -p "$OUT"; printf 'out\n' >"$OUT/target"
way() { # NAME setup-command
    old_brain "$A"; mkdir -p "$A/skills"
    eval "$2"
    check y >/dev/null 2>&1
}
way a 'printf "mine\n" >"$A/skills/grill-me.md"'
t_case 'in the way: an existing page is left as it is'
assert_eq "$(cat "$A/skills/grill-me.md")" mine
way b 'mkdir "$A/skills/grill-me.md"'
t_case 'in the way: a folder where the page goes is left alone'
assert_eq "$([ -d "$A/skills/grill-me.md" ] && echo dir)" dir
way c 'printf "x\n" >"$A/real"; ln -s ../real "$A/skills/grill-me.md"'
t_case 'in the way: a link to a file inside is left alone'
assert_eq "$(cat "$A/real")" x
way d 'ln -s "$OUT/target" "$A/skills/grill-me.md"'
t_case 'in the way: a link to a file outside is not written through'
assert_eq "$(cat "$OUT/target")" out
way e 'ln -s "$OUT/nothing" "$A/skills/grill-me.md"'
t_case 'in the way: a dangling link is not written through'
assert_eq "$([ -e "$OUT/nothing" ] && echo made)" ''
old_brain "$A"; rm -rf "$A/skills"; ln -s "$OUT" "$A/skills"
check y >/dev/null 2>&1
t_case 'in the way: a skills folder that is a link out is not written into'
assert_eq "$(find "$OUT" -type f | wc -l | tr -d ' ')" 1
old_brain "$A"; rm -rf "$A/.claude"; ln -s "$OUT" "$A/.claude"
check y >/dev/null 2>&1
t_case 'in the way: a wrapper folder that is a link out is not written into'
assert_eq "$(find "$OUT" -type f | wc -l | tr -d ' ')" 1
way f 'mkdir -p "$A/Skills"; printf "up\n" >"$A/Skills/grill-me.md"'
t_case 'in the way: a page that differs only in case is left as it is'
assert_eq "$(cat "$A/Skills/grill-me.md")" up

# ---- skills is a fixed folder ----
old_brain "$A"
printf 'SKILLS_DIR=elsewhere\n' >"$A/brain.conf"
t_case 'fixed folder: brain.conf cannot rename skills'
assert_eq "$(brain_conf_get SKILLS_DIR | sed 's#^.*/##')" skills
t_case 'fixed folder: skills is in the saved set'
_brain_note_rels "$A"
case " ${BRAIN_NOTE_RELS[*]} " in *" skills "*) t_ok ;; *) t_bad "not in ${BRAIN_NOTE_RELS[*]}" ;; esac
t_case 'fixed folder: a skills link leading outside is refused like any other'
old_brain "$A"; ln -s "$OUT" "$A/skills"
_brain_note_rels "$A"
case " ${BRAIN_UNSAFE[*]} " in *" SKILLS_DIR "*) t_ok ;; *) t_bad "unsafe is ${BRAIN_UNSAFE[*]}" ;; esac
case " ${BRAIN_NOTE_RELS[*]} " in *" skills "*) t_bad 'still saved' ;; *) t_ok ;; esac
t_case 'fixed folder: the template does not offer a SKILLS_DIR setting'
assert_not_contains "$(cat "$TPL/brain.conf")" SKILLS_DIR
t_case 'fixed folder: AGENTS.md says skills is saved'
assert_contains "$(cat "$TPL/AGENTS.md")" '`skills` folder'

# ---- Codex wording ----
t_case 'codex: no file tells a person to type /grill-me in Codex'
bad=0
for f in "$TPL/README.md" "$TPL/AGENTS.md" "$TPL/.agents/skills/grill-me/SKILL.md"; do
    grep -q 'Codex' "$f" 2>/dev/null || [ "$f" = "$TPL/.agents/skills/grill-me/SKILL.md" ] || bad=1
done
grep -q 'type \$grill-me' "$TPL/README.md" || bad=1
grep -q 'Codex, \$grill-me\|(Codex)' "$TPL/AGENTS.md" "$TPL/.agents/skills/grill-me/SKILL.md" || bad=1
assert_eq "$bad" 0

t_finish
