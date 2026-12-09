#!/usr/bin/env bash
# brain.conf parsing, safe folders, starter files (lane 2b, cases 1-4, 7, 9, 17).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1
t_load
ui_init

BR="$HOME/Work/my brain"
mkdir -p "$BR"
config_set BRAIN_DIR "$BR"
root="$(resolve_path "$BR")"

t_case 'conf: defaults with no brain.conf'
assert_eq "$(brain_conf_get NOTES_DIR)" "$root/notes/daily"
t_case 'conf: every default key resolves inside the brain'
ok=1
for k in NOTES_DIR TOPICS_DIR INCIDENTS_DIR DEVICES_DIR PROJECTS_DIR MEMORY_DIR; do
    p="$(brain_conf_get "$k")" || ok=0
    path_inside "$p" "$root" || ok=0
done
assert_eq "$ok" 1
t_case 'conf: unknown key is status 1'
brain_conf_get NOPE >/dev/null; assert_rc $? 1

t_case 'conf: a value from brain.conf is used'
printf 'NOTES_DIR=journal\n' >"$BR/brain.conf"
assert_eq "$(brain_conf_get NOTES_DIR)" "$root/journal"

t_case 'conf: values with spaces work'
printf 'NOTES_DIR=my daily notes/2026\n' >"$BR/brain.conf"
assert_eq "$(brain_conf_get NOTES_DIR)" "$root/my daily notes/2026"

t_case 'conf: a value is never run'
marker="$T_TMP/ran"
printf 'NOTES_DIR=$(touch "%s")x\nTOPICS_DIR=`touch "%s"`\n' "$marker" "$marker" >"$BR/brain.conf"
brain_conf_get NOTES_DIR >/dev/null; brain_conf_get TOPICS_DIR >/dev/null
[ -e "$marker" ] && t_bad 'command ran' || t_ok

t_case 'conf: comments and CRLF lines are handled'
printf '# NOTES_DIR=wrong\r\nNOTES_DIR=crlf\r\n' >"$BR/brain.conf"
assert_eq "$(brain_conf_get NOTES_DIR)" "$root/crlf"

t_case 'conf: an absolute value is rejected, default used'
printf 'NOTES_DIR=/etc\n' >"$BR/brain.conf"
assert_eq "$(brain_conf_get NOTES_DIR)" "$root/notes/daily"
t_case 'conf: a .. value is rejected, default used'
printf 'TOPICS_DIR=../outside\nINCIDENTS_DIR=a/../../b\n' >"$BR/brain.conf"
assert_eq "$(brain_conf_get TOPICS_DIR)" "$root/notes/topics"
t_case 'conf: a nested .. value is rejected too'
assert_eq "$(brain_conf_get INCIDENTS_DIR)" "$root/notes/incidents"

t_case 'conf: a link leading outside is rejected, default used'
mkdir -p "$T_TMP/outside"
ln -s "$T_TMP/outside" "$BR/escape"
printf 'MEMORY_DIR=escape/deep\n' >"$BR/brain.conf"
assert_eq "$(brain_conf_get MEMORY_DIR)" "$root/memory"

t_case 'conf: a dangling link leading outside is rejected'
ln -s "$T_TMP/nowhere" "$BR/dangle"
printf 'MEMORY_DIR=dangle\n' >"$BR/brain.conf"
assert_eq "$(brain_conf_get MEMORY_DIR)" "$root/memory"

t_case 'conf: the brain folder itself is rejected'
printf 'MEMORY_DIR=.\n' >"$BR/brain.conf"
assert_eq "$(brain_conf_get MEMORY_DIR)" "$root/memory"

t_case 'conf: an unsafe default (devices is a link out) is status 2'
rm -f "$BR/brain.conf"
ln -s "$T_TMP/outside" "$BR/devices"
brain_conf_get DEVICES_DIR >/dev/null
assert_rc $? 2

t_case 'scaffold: nothing is written through the unsafe link'
brain_scaffold_locked
assert_eq "$(find "$T_TMP/outside" -type f | wc -l | tr -d ' ')" 0
t_case 'scaffold: the safe parts are still added'
assert_file "$BR/AGENTS.md"
t_case 'scaffold: skipped files are counted'
assert_eq "$BRAIN_SKIPPED" 1
rm -f "$BR/devices"

t_case 'scaffold: never overwrites an existing file'
printf 'mine\n' >"$BR/AGENTS.md"
printf 'my note\n' >"$BR/notes/daily/README.md"
brain_scaffold_locked
assert_eq "$(cat "$BR/AGENTS.md")|$(cat "$BR/notes/daily/README.md")" 'mine|my note'

t_case 'scaffold: adds a missing file next to existing ones'
rm -f "$BR/GEMINI.md"
brain_scaffold_locked
assert_file "$BR/GEMINI.md"

t_case 'scaffold: a symlinked file in the way is left alone'
rm -f "$BR/CLAUDE.md"; ln -s "$T_TMP/outside/target" "$BR/CLAUDE.md"
brain_scaffold_locked
[ -e "$T_TMP/outside/target" ] && t_bad 'wrote through link' || t_ok
rm -f "$BR/CLAUDE.md"

t_case 'template: CLAUDE.md pulls in AGENTS.md'
assert_contains "$(cat "$SOA_ROOT/template/brain/CLAUDE.md")" '@AGENTS.md'
t_case 'template: GEMINI.md pulls in AGENTS.md'
assert_contains "$(cat "$SOA_ROOT/template/brain/GEMINI.md")" '@./AGENTS.md'
t_case 'template: AGENTS.md has the house rules'
a="$(cat "$SOA_ROOT/template/brain/AGENTS.md")"
ok=1
for w in 'dated note' 'One page per project' 'Never store secrets' 'Save notes with `soa save`'; do
    case "$a" in *"$w"*) ;; *) ok=0 ;; esac
done
assert_eq "$ok" 1
t_case 'template: AGENTS.md sends AIs to the folders in brain.conf'
assert_contains "$a" 'Read `brain.conf`'
t_case 'template: AGENTS.md gives the planned month layout'
assert_contains "$a" 'YYYY-MM/YYYY-MM-DD.md'
t_case 'template: AGENTS.md says nothing saves itself'
assert_contains "$a" 'Nothing is saved automatically'
t_case 'template: AGENTS.md never tells an AI to push, pull or commit by itself'
assert_contains "$a" 'Never
   run `git commit`, `git push` or `git pull` in this brain yourself.'
t_case 'template: AGENTS.md explains bringing notes together'
assert_contains "$a" 'soa save --join --stop'
t_case 'template: README does not imply automatic saving'
assert_contains "$(cat "$SOA_ROOT/template/brain/README.md")" 'Nothing is saved automatically'
t_case 'template: every default folder is named in AGENTS.md'
ok=1
for d in notes/daily notes/topics notes/incidents devices projects memory; do
    case "$a" in *"$d"*) ;; *) ok=0 ;; esac
done
assert_eq "$ok" 1
t_case 'template: AGENTS.md says folder settings must be plain folders inside the brain'
assert_contains "$a" 'no `..`'
t_case 'template: AGENTS.md says unsafe settings fall back to the defaults'
assert_contains "$a" 'uses the'
t_case 'template: every note folder has a README'
ok=1
for d in notes/daily notes/topics notes/incidents devices projects memory; do
    [ -f "$SOA_ROOT/template/brain/$d/README.md" ] || ok=0
done
assert_eq "$ok" 1
t_case 'template: the import syntax is cited with a URL'
assert_contains "$(cat "$SOA_ROOT/template/brain/CLAUDE.md" "$SOA_ROOT/template/brain/GEMINI.md")" 'https://'

t_case 'folders: a linked brain missing folders lists them'
rm -rf "$BR/memory" "$BR/projects"
out="$(printf 'n' | brain_check_folders)"
assert_contains "$out" 'projects'
t_case 'folders: answering no adds nothing'
[ -d "$BR/projects" ] && t_bad 'added' || t_ok
t_case 'folders: yes adds only the missing ones'
printf 'keep\n' >"$BR/devices/note.md" 2>/dev/null || { mkdir -p "$BR/devices"; printf 'keep\n' >"$BR/devices/note.md"; }
printf 'y' | brain_check_folders >/dev/null
assert_eq "$([ -d "$BR/projects" ] && [ -d "$BR/memory" ] && cat "$BR/devices/note.md")" keep
t_case 'folders: all present says so'
assert_contains "$(brain_check_folders)" 'All the usual brain folders'

t_case 'law: no hard reset, shelving, deleting untracked files or forced send'
bad="$(grep -nEi 'reset[[:space:]]+(--|-)hard|stash|git[^|]*[[:space:]]clean|push[^|]*(--force|-f[[:space:]]|--force-with-lease)|\+refs|--mirror' \
    "$SOA_ROOT/lib/brain.sh" "$SOA_ROOT/lib/setup-github.sh" || true)"
assert_eq "$bad" ''
t_case 'law: no eval in the lane files'
assert_eq "$(grep -nE '(^|[[:space:];])eval[[:space:]]' "$SOA_ROOT/lib/brain.sh" "$SOA_ROOT/lib/setup-github.sh" || true)" ''
t_case 'law: no awk or sed on user text in the lane files'
assert_eq "$(grep -nE '(^|[|[:space:]])(awk|sed)[[:space:]]' "$SOA_ROOT/lib/brain.sh" "$SOA_ROOT/lib/setup-github.sh" || true)" ''

t_finish
