#!/usr/bin/env bash
# The saved set (lane 2l, tasks 4 to 6): note folders plus the brain's own
# top-level files, the honest "not saved" lines, "already on GitHub" only when
# proven, folders with their own git, and a note replaced by a folder.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
source "$TESTS_DIR/brain_world.sh"
t_load
ui_init

ss() { T_OUT="$(on a soa_save_main "$@" 2>&1)"; T_RC=$?; }
ssout() { T_OUT="$(on a soa_save_main "$@" 2>/dev/null)"; T_RC=$?; }
menu() { T_OUT="$(printf '%b' "$1" | on a brain_save_notes 2>&1)"; T_RC=$?; }
in_head() { git -C "$BA" show --name-only --format= HEAD; }
fresh() { new_world; confirm_place a; }

# ---- 4a: the top-level files are saved with the notes ---------------------------
fresh
printf 'NAME=Changed\n' >"$BA/brain.conf"
printf 'be kind\n' >"$BA/AGENTS.md"
printf 'x\n' >"$BA/notes/daily/n.md"
ss 'set'
t_case '4a soa save: note, brain.conf and AGENTS.md are all saved and sent'
assert_eq "$T_RC|$(online_file brain.conf)|$(online_file AGENTS.md)|$(online_file notes/daily/n.md)" '0|NAME=Changed|be kind|x'
t_case '4a soa save: the count says 3'
assert_contains "$T_OUT" 'Saved 3 note file(s).'
fresh
printf 'NAME=Menu\n' >"$BA/brain.conf"
printf 'readme\n' >"$BA/README.md"
menu 'yn'
t_case '4a menu: brain.conf and README.md are in the saved list and the save'
assert_contains "$T_OUT" 'brain.conf'
assert_eq "$(in_head | LC_ALL=C sort | tr '\n' ' ')" 'README.md brain.conf '
t_case '4a menu: a changed brain.conf alone is not "nothing new to save"'
assert_not_contains "$T_OUT" 'Nothing new to save'

fresh
printf 'my password = hunter2hunter2\n' >"$BA/AGENTS.md"
printf 'fine\n' >"$BA/notes/daily/f.md"
before="$(head_of a)"
ss 'private top'
t_case '4a private: a password in AGENTS.md refuses with 4, nothing saved'
assert_eq "$T_RC|$(head_of a)" "4|$before"
assert_contains "$T_OUT" 'AGENTS.md: something that looks like a password or key'
menu 'yn'
t_case '4a private (menu): AGENTS.md is left out and named'
assert_contains "$T_OUT" 'AGENTS.md'
assert_eq "$(in_head)" 'notes/daily/f.md'

fresh
printf 'real\n' >"$T_TMP/elsewhere.md"
ln -s "$T_TMP/elsewhere.md" "$BA/README.md"
printf 'x\n' >"$BA/notes/daily/l.md"
ss 'link'
t_case '4a: a link among the top-level files is never saved'
assert_eq "$T_RC|$(in_head)|$(online_file README.md)" '0|notes/daily/l.md|'

# ---- 4b: other changed files are named, never claimed ----------------------------
fresh
printf 'todo\n' >"$BA/todo.md"
for n in 1 2 3 4 5 6 7; do printf 'o\n' >"$BA/other$n.txt"; done
printf 'g\n' >"$BA/.gitignore"
printf 'junk\n' >"$BA/skip.log"
printf '*.log\n' >"$BA/.gitignore"
ssout 'with others'
t_case '4b: result line then the plain not-saved line, status 0, on standard output'
assert_contains "$T_OUT" $'9 other file(s) in this brain are not notes, so they were not saved:\n'
t_case '4b: up to five names, then "and N more"'
assert_contains "$T_OUT" $'\n  and 4 more'
t_case '4b: an ignored file is not counted'
assert_not_contains "$T_OUT" 'skip.log'
t_case '4b: none of them was saved'
assert_eq "$(git -C "$BA" ls-tree -r --name-only HEAD | grep -c -e todo -e other)" 0
menu 'n'
t_case '4b menu: shows the same line (nothing to save here)'
assert_contains "$T_OUT" '9 other file(s) in this brain are not notes, so they were not saved:'

# ---- 4c: "already on GitHub" only when proven --------------------------------------
fresh
printf 'todo\n' >"$BA/todo.md"
printf 'NAME=Edited\n' >"$BA/brain.conf"
ss 'story'
t_case '4c story: the edited brain.conf is saved and sent, todo.md is named'
assert_eq "$(online_file brain.conf)" 'NAME=Edited'
assert_not_contains "$T_OUT" 'Everything is already on GitHub'
assert_contains "$T_OUT" $'1 other file(s) in this brain are not notes, so they were not saved:\n  todo.md'
fresh
printf 'todo\n' >"$BA/todo.md"
ss 'only other'
t_case '4c: only an outside file changed: proven online, so it may say so'
assert_contains "$T_OUT" 'Nothing new to save. Everything is already on GitHub.'
# online has something this computer's HEAD is not part of: not proven
fresh
git -C "$BA" commit -q --allow-empty -m local
printf 'x\n' >"$BA/notes/daily/zz.md"
git -C "$BA" remote set-url origin "$T_TMP/nowhere.git"
ss ''
t_case '4c: a failed check of GitHub never says everything is on GitHub'
assert_not_contains "$T_OUT" 'Everything is already on GitHub'

# ---- 5: a folder with its own git is never added as a pointer -----------------------
fresh
mkdir -p "$BA/notes/topics/inner"
git -C "$BA/notes/topics/inner" init -q
printf 'inside\n' >"$BA/notes/topics/inner/i.md"
printf 'x\n' >"$BA/notes/daily/five.md"
ss 'nested'
t_case '5: the real note is saved and sent, the inner folder is not'
assert_eq "$T_RC|$(online_file notes/daily/five.md)|$(git -C "$ORIGIN" ls-tree -r refs/heads/main | grep -c 160000)" '0|x|0'
assert_contains "$T_OUT" 'Saved 1 note file(s).'
t_case '5: it says the folder has its own history'
assert_contains "$T_OUT" 'This folder has its own history, so its notes cannot be saved from here: notes/topics/inner.'
t_case '5: with nothing else to save it never says everything is on GitHub'
ss 'again'
assert_not_contains "$T_OUT" 'Everything is already on GitHub'
assert_contains "$T_OUT" 'notes/topics/inner.'
t_case '5 menu: says the same and saves nothing of it'
menu 'n'
assert_contains "$T_OUT" 'This folder has its own history, so its notes cannot be saved from here: notes/topics/inner.'
# a pointer already tracked: refused, nothing saved
fresh
mkdir -p "$BA/notes/topics/gl"
git -C "$BA/notes/topics/gl" init -q
git -C "$BA/notes/topics/gl" commit -q --allow-empty -m one
git -C "$BA" update-index --add --cacheinfo "160000,$(git -C "$BA/notes/topics/gl" rev-parse HEAD),notes/topics/gl"
git -C "$BA" commit -q -m 'pointer'
git -C "$BA/notes/topics/gl" commit -q --allow-empty -m two
printf 'x\n' >"$BA/notes/daily/five.md"
before="$(head_of a)"
ss 'pointer'
t_case '5: a tracked pointer that changed is refused, status 1, nothing saved'
assert_eq "$T_RC|$(head_of a)" "1|$before"
assert_contains "$T_OUT" 'its own history'
assert_eq "$(git -C "$BA" diff --cached --name-only)" ''
menu 'yn'
t_case '5 menu: refused too, nothing saved'
assert_eq "$(head_of a)" "$before"
assert_contains "$T_OUT" 'its own history'

# ---- 6: a note replaced by a folder ---------------------------------------------------
fresh
printf 'old\n' >"$BA/notes/topics/x.md"
ss 'file'
rm -f "$BA/notes/topics/x.md"; mkdir "$BA/notes/topics/x.md"
printf 'part\n' >"$BA/notes/topics/x.md/part.md"
ss 'folder'
t_case '6 soa save: works, the old file is recorded as removed'
assert_eq "$T_RC|$(online_file notes/topics/x.md/part.md)" '0|part'
assert_eq "$(git -C "$BA" ls-tree -r --name-only HEAD | grep -c '^notes/topics/x.md$')" 0
t_case '6 soa save: does not blame the name and email'
assert_not_contains "$T_OUT" 'name and email'
fresh
printf 'old\n' >"$BA/notes/topics/x.md"
menu 'yn'
rm -f "$BA/notes/topics/x.md"; mkdir "$BA/notes/topics/x.md"
printf 'part\n' >"$BA/notes/topics/x.md/part.md"
menu 'yn'
t_case '6 menu: works too'
assert_eq "$(git -C "$BA" ls-tree -r --name-only HEAD | grep 'x.md')" 'notes/topics/x.md/part.md'

# ---- 6: what really failed is said -----------------------------------------------------
fresh
printf 'x\n' >"$BA/notes/daily/q.md"
t_stub git <<EOS
#!/bin/bash
for a in "\$@"; do
    if [ "\$a" = commit ]; then echo 'fatal: the bananas ran out' >&2; exit 1; fi
done
exec "$REAL_GIT" "\$@"
EOS
hash -r
ss 'odd'
t_case '6 soa save: another failure shows git'"'"'s own words, not the name and email line'
assert_eq "$T_RC" 1
assert_contains "$T_OUT" 'The notes could not be saved: the bananas ran out'
assert_not_contains "$T_OUT" 'name and email'
menu 'y'
t_case '6 menu: same'
assert_contains "$T_OUT" 'the bananas ran out'
git_stub_off
t_case '6 soa save: a missing name and email keeps the identity message'
T_OUT="$(GIT_AUTHOR_NAME='' GIT_COMMITTER_NAME='' on a soa_save_main 'who' 2>&1)"; T_RC=$?
assert_eq "$T_RC" 1
assert_contains "$T_OUT" 'Check the name and email in Settings.'

t_finish
