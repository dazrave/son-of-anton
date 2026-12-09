#!/usr/bin/env bash
# Every git call in a brain goes through one wrapper (A22 item 4): programs
# kept in the brain (git hooks) never run (review 2 D6), submodules are never
# sent along (D5), no background tidy-up, and a static check that the brain
# files call git only through a wrapper.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
source "$TESTS_DIR/brain_world.sh"
t_load
ui_init

# ---- D6: no hook runs at start-up or while sending ------------------------
new_world
HOOKLOG="$T_TMP/hooks.log"
for h in post-merge reference-transaction post-checkout pre-push post-commit pre-commit; do
    printf '#!/bin/sh\necho %s >>"%s"\n' "$h" "$HOOKLOG" | t_stub_in "$BA/.git/hooks" "$h"
done
plain_send b notes/daily/b.md 'from b'
: >"$HOOKLOG"
on a brain_update_at_launch >/dev/null 2>&1
t_case 'hooks: the start-up update brought the change in'
assert_eq "$(cat "$BA/notes/daily/b.md" 2>/dev/null)" 'from b'
t_case 'hooks: no program in the brain ran at start-up'
assert_eq "$(cat "$HOOKLOG")" ''

printf 'mine\n' >"$BA/notes/daily/mine.md"
: >"$HOOKLOG"
on a brain_save_notes <<<'yy' >/dev/null 2>&1
t_case 'hooks: Save my notes sent the note'
assert_eq "$(online_file notes/daily/mine.md)" mine
t_case 'hooks: no program in the brain ran while saving and sending'
assert_eq "$(cat "$HOOKLOG")" ''

# ---- D5: a submodule is never sent along ----------------------------------
new_world
SUBORIG="$T_TMP/sub.git"
git init -q --bare "$SUBORIG"; git -C "$SUBORIG" symbolic-ref HEAD refs/heads/main
git clone -q "$SUBORIG" "$T_TMP/subseed" 2>/dev/null
printf 's\n' >"$T_TMP/subseed/s.txt"
git -C "$T_TMP/subseed" add -A && git -C "$T_TMP/subseed" commit -q -m s && git -C "$T_TMP/subseed" push -q origin HEAD:main 2>/dev/null
git -C "$BA" -c protocol.file.allow=always submodule --quiet add -- "$SUBORIG" notes/topics/sub >/dev/null 2>&1
git -C "$BA" commit -q -m 'add sub'
git -C "$BA" push -q origin HEAD:main
# A new, unsent save inside the submodule, and the save that points at it.
printf 'later\n' >"$BA/notes/topics/sub/s.txt"
git -C "$BA/notes/topics/sub" commit -q -am later
git config --global submodule.recurse true
before="$(git -C "$SUBORIG" rev-parse main)"
on a brain_save_notes <<<'yy' >/dev/null 2>&1
t_case 'submodule: the brain save was sent'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(head_of a)"
t_case 'submodule: the submodule own copy was never sent to'
assert_eq "$(git -C "$SUBORIG" rev-parse main)" "$before"
git config --global --unset submodule.recurse

# ---- no background tidy-up from the launcher's git -------------------------
t_case 'wrapper: automatic tidy-ups are off, whatever the settings say'
git config --global gc.auto 1
assert_eq "$(brain_git -C "$BA" config gc.auto)|$(brain_git -C "$BA" config maintenance.auto)" '0|false'
git config --global --unset gc.auto
t_case 'wrapper: hooks, submodules, signing and prompts are off'
assert_eq "$(brain_git -C "$BA" config core.hooksPath)|$(brain_git -C "$BA" config submodule.recurse)|$(brain_git -C "$BA" config commit.gpgSign)" '/dev/null|false|false'

# ---- the static rule: no brain file calls git except through a wrapper ----
# Quoted text is removed first (so on-screen words like "git tool" are not
# counted), then comments. A line marked "not-a-brain-git" is a git call that
# never runs in a brain (the person's own name settings).
bare_git_calls() {
    local f="$1"
    {
        # git inside $( ) or <( ), before quotes are taken out
        grep -n '' "$f" | grep -v 'not-a-brain-git' | sed -E 's/^([0-9]+:)[[:space:]]*#.*/\1/' | grep -E '(\$|<)\((command )?git[[:space:]]'
        grep -n '' "$f" | grep -v 'not-a-brain-git' | sed -E "s/'[^']*'//g; s/\"[^\"]*\"//g; s/(^[0-9]+:)[[:space:]]*#.*/\1/; s/[[:space:]]#.*$//" \
            | grep -E '(^[0-9]+:|[[:space:];|&(])git[[:space:]]'
    } | grep -vE '(brain|msg)_git[[:space:]]' | grep -v ':    git -c core.hooksPath=/dev/null -c submodule.recurse=false'
}
for f in "$SOA_ROOT"/lib/brain*.sh "$SOA_ROOT/lib/setup-github.sh" "$SOA_ROOT/lib/talk.sh" "$SOA_ROOT/lib/name.sh" "$SOA_ROOT/lib/msg-store.sh"; do
    t_case "static: ${f##*/} calls git only through the wrapper"
    hits="$(bare_git_calls "$f")"
    assert_eq "$hits" ''
done
t_case 'static: the check itself finds a bare git call'
printf 'x() {\n    git -C "$d" fetch\n}\n' >"$T_TMP/bad.sh"
[ -n "$(bare_git_calls "$T_TMP/bad.sh")" ] && t_ok || t_bad 'not found'
t_case 'static: the check also finds git kept in an array, after env, and after xargs'
printf 'a() {\n    g=(git -C "$d")\n    "${g[@]}" fetch\n}\nb() { env FOO=1 git -C "$d" fetch; }\nc() { printf x | xargs git -C "$d" add; }\n' >"$T_TMP/bad2.sh"
assert_eq "$(bare_git_calls "$T_TMP/bad2.sh" | cut -d: -f1 | tr '\n' ' ')" '2 5 6 '

# ---- ssh never stops to ask ---------------------------------------------------
new_world
t_stub ssh <<'EOS'
#!/bin/sh
printf '%s\n' "$*" >>"$SSH_LOG"
exit 255
EOS
export SSH_LOG="$T_TMP/ssh.log"
: >"$SSH_LOG"
git -C "$BA" remote set-url origin 'ssh://git@example.invalid/x.git'
brain_git -C "$BA" fetch -q origin >/dev/null 2>&1
t_case 'ssh: a network call runs ssh in batch mode (never a question)'
assert_contains "$(cat "$SSH_LOG")" 'BatchMode=yes'
: >"$SSH_LOG"
GIT_SSH_COMMAND='ssh -o MyOwn=1' brain_git -C "$BA" fetch -q origin >/dev/null 2>&1
t_case 'ssh: the person'"'"'s own GIT_SSH_COMMAND is kept as it is'
assert_eq "$(grep -c BatchMode "$SSH_LOG")|$(grep -c MyOwn "$SSH_LOG")" '0|1'
: >"$SSH_LOG"
git -C "$BA" config core.sshCommand 'ssh -o Theirs=1'
brain_git -C "$BA" fetch -q origin >/dev/null 2>&1
t_case 'ssh: and so is their core.sshCommand'
assert_eq "$(grep -c BatchMode "$SSH_LOG")|$(grep -c Theirs "$SSH_LOG")" '0|1'

t_case 'static: the wrapper is the only place that runs git itself'
assert_eq "$(grep -cE '^[[:space:]]+git ' "$SOA_ROOT/lib/brain-git.sh")" 1

t_finish
