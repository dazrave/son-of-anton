#!/usr/bin/env bash
# Saving the starter files the offer adds: ignored paths, failures that leave
# nothing staged, files skipped and saved later, the online-copy and midway
# skips, tracked work never swept in, the trusted send, LFS, the saved-here record.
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
WRAPPERS=(.claude/skills/grill-me/SKILL.md .agents/skills/grill-me/SKILL.md .grok/skills/grill-me/SKILL.md .gemini/commands/grill-me.toml)

n=0
# A brain from an older launcher, a repo. With ORIGIN set it follows a bare copy.
fresh() {
    local dir="$1" withorigin="${2:-}"
    n=$((n + 1))
    rm -rf "$dir"; mkdir -p "$dir"
    config_set BRAIN_DIR "$dir"
    SOA_BRAIN_TEMPLATE="$OLDTPL" brain_scaffold_locked
    git init -q "$dir"; git -C "$dir" symbolic-ref HEAD refs/heads/main
    [ -n "${PRE_COMMIT:-}" ] && eval "$PRE_COMMIT"
    git -C "$dir" add -A; git -C "$dir" commit -q -m 'old brain'
    if [ -n "$withorigin" ]; then
        ORIGIN="$T_TMP/origin$n.git"
        git init -q --bare "$ORIGIN"; git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
        git -C "$dir" remote add origin "$ORIGIN"; git -C "$dir" push -q -u origin main
    fi
}
subject() { git -C "$1" log -1 --format=%s; }
head_files() { git -C "$1" show --name-only --format= HEAD | sort | tr '\n' ' '; }
staged() { git -C "$1" diff --cached --name-only | tr '\n' ' '; }
real_ai="$(declare -f ai_active_in)"
ai_on() { ai_active_in() { return 0; }; }
ai_off() { eval "$real_ai"; }

BR="$HOME/Work/commit brain"

# ---- S1: the person's own ignore settings ----
PRE_COMMIT='printf ".claude/\n" >"$dir/.gitignore"'
fresh "$BR"; PRE_COMMIT=''
out="$(printf 'y' | brain_check_folders)"
t_case 'ignored: the files git would take are still saved'
assert_contains "$(head_files "$BR")" '.agents/skills/grill-me/SKILL.md'
assert_contains "$(head_files "$BR")" 'skills/grill-me.md'
t_case 'ignored: the ignored wrapper is not in the save'
assert_not_contains "$(head_files "$BR")" '.claude/'
t_case 'ignored: it says plainly which file was not saved and why'
assert_contains "$out" "Not saved, because your brain's settings (.gitignore) ignore them: .claude/skills/grill-me/SKILL.md"
t_case 'ignored: it does not blame the name'
assert_not_contains "$out" 'Check your name'
t_case 'ignored: nothing is left lined up'
assert_eq "$(staged "$BR")" ''
printf 'a note\n' >"$BR/notes/daily/a.md"
out="$(printf 'y' | brain_save_notes 2>&1)"
t_case 'ignored: Save my notes still saves a note normally'
assert_not_contains "$out" 'lined up'
assert_eq "$(head_files "$BR")" 'notes/daily/a.md '

# ---- S1: a failure after the add leaves nothing staged ----
fresh "$BR"
git config --global --unset user.name; git config --global --unset user.email
git config --global user.useConfigOnly true
saved_env="$(export -p | grep -E 'GIT_(AUTHOR|COMMITTER)_')"
unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
out="$(printf 'y' | brain_check_folders 2>&1)"
git config --global user.name tester; git config --global user.email t@example.invalid
git config --global --unset user.useConfigOnly
eval "$saved_env"
t_case 'failure: nothing is left staged'
assert_eq "$(staged "$BR")" ''
t_case 'failure: no save was made'
assert_eq "$(subject "$BR")" 'old brain'
t_case 'failure: the line gives the real reason, not a guess about the name'
assert_contains "$out" 'I could not save them: Check the name and email in Settings.'
assert_not_contains "$out" 'GitHub sign-in'
t_case 'failure: Save my notes still works afterwards'
printf 'n\n' >"$BR/notes/daily/b.md"
out="$(printf 'y' | brain_save_notes 2>&1)"
assert_not_contains "$out" 'lined up'

# ---- S2: skipped saves are picked up by a later check ----
fresh "$BR"
ai_on; out="$(printf 'y' | brain_check_folders)"; ai_off
t_case 'later: with an AI at work the files are added and not saved'
assert_eq "$(subject "$BR")|$(git -C "$BR" status --porcelain --untracked-files=all | grep -c '^??')" 'old brain|6'
printf 'my own tweak\n' >>"$BR/.grok/skills/grill-me/SKILL.md"
out="$(printf 'y' | brain_check_folders)"
t_case 'later: the next check offers to save them'
assert_contains "$out" 'Some starter files from an earlier offer were never saved'
t_case 'later: the saved files are committed'
assert_contains "$(head_files "$BR")" '.claude/skills/grill-me/SKILL.md'
t_case 'later: a starter file the person edited is never offered or saved'
assert_not_contains "$out" '.grok/skills/grill-me/SKILL.md'
assert_not_contains "$(head_files "$BR")" '.grok/'
t_case 'later: and it is left on disk, edit intact'
assert_contains "$(cat "$BR/.grok/skills/grill-me/SKILL.md")" 'my own tweak'

# ---- the online copy and a part-way join ----
A="$HOME/Work/comp-a"; B="$HOME/Work/comp-b"
fresh "$A" origin
ORIGIN_AB="$ORIGIN"
git clone -q "$ORIGIN_AB" "$B" 2>/dev/null
config_set BRAIN_DIR "$A"; printf 'yy' | brain_check_folders >/dev/null
config_set BRAIN_DIR "$B"
ai_on; out="$(printf 'y' | brain_check_folders 2>&1)"; ai_off
t_case 'online copy: a file already online is not added while the pull is held back'
assert_not_contains "$out" 'skills/grill-me.md'
assert_eq "$(git -C "$B" status --porcelain --untracked-files=all | grep -c '^??')" 0

fresh "$BR"
git -C "$BR" rev-parse HEAD >"$BR/.git/MERGE_HEAD"
out="$(printf 'y' | brain_check_folders 2>&1)"
rm -f "$BR/.git/MERGE_HEAD"
t_case 'midway: nothing is saved while a join is part way'
assert_eq "$(subject "$BR")" 'old brain'
t_case 'midway: it says so'
assert_contains "$out" 'part way through being brought together'

# ---- tracked and staged work is never swept in ----
fresh "$BR"
printf 'edited\n' >>"$BR/notes/daily/README.md"
printf 'staged\n' >"$BR/notes/topics/y.md"; git -C "$BR" add notes/topics/y.md
printf 'y' | brain_check_folders >/dev/null
t_case 'not swept: a tracked, edited note stays out of the starter save'
assert_not_contains "$(head_files "$BR")" 'notes/daily/README.md'
assert_contains "$(git -C "$BR" status --porcelain)" ' M notes/daily/README.md'
t_case 'not swept: an already staged note stays staged and out of it'
assert_not_contains "$(head_files "$BR")" 'notes/topics/y.md'
assert_eq "$(staged "$BR")" 'notes/topics/y.md '

# ---- the trusted send ----
fresh "$BR" origin
before="$(git -C "$ORIGIN" rev-parse main)"
out="$(printf 'y\n' | brain_check_folders 2>&1)"
t_case 'send: only this save waiting means no extra warning'
assert_not_contains "$out" 'more than the notes'
t_case 'send: and the default answer sends it'
assert_eq "$(git -C "$ORIGIN" log -1 --format=%s main)" 'Add starter files'

fresh "$BR" origin
printf 'earlier\n' >"$BR/notes/daily/e.md"; git -C "$BR" add notes/daily/e.md; git -C "$BR" commit -q -m earlier
before="$(git -C "$ORIGIN" rev-parse main)"
out="$(printf 'y\n' | brain_check_folders 2>&1)"
t_case 'send: an earlier save also waiting brings the warning'
assert_contains "$out" 'more than the notes you just saved'
t_case 'send: and the default answer then does not send'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$before"

# ---- LFS ----
PRE_COMMIT='printf "*.md filter=lfs diff=lfs merge=lfs -text\n" >"$dir/.gitattributes"'
fresh "$BR"; PRE_COMMIT=''
out="$(printf 'y' | brain_check_folders 2>&1)"
t_case 'lfs: files kept in a separate store are not saved by the offer'
assert_eq "$(subject "$BR")|$(staged "$BR")" 'old brain|'
t_case 'lfs: it says why'
assert_contains "$out" 'separate store'

# ---- recorded as made on this computer ----
fresh "$BR"
printf 'y' | brain_check_folders >/dev/null
t_case 'saved here: the save is recorded as made on this computer'
assert_contains "$(cat "$(brain_state_home "$BR")/saved-here" 2>/dev/null)" "$(git -C "$BR" rev-parse HEAD)"

t_finish
