#!/usr/bin/env bash
# `soa save` (A22 item 2): every outcome and its exit status, private text,
# busy, several chats at once, started early from bin/soa with no questions.
# Also review 2 D8 (Back at "Which GitHub copy") and D9 (no lock held while
# sending).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
source "$TESTS_DIR/brain_world.sh"
t_load
ui_init

held_a() { ! on a soa_with_lock brain 0 true; }
ss() { T_OUT="$(on a soa_save_main "$@" 2>&1)"; T_RC=$?; }

# ---- no approved place yet ----------------------------------------------------
new_world
printf 'one\n' >"$BA/notes/daily/one.md"
ss 'first note'
t_case 'no place: saved, kept on this computer, status 0'
assert_eq "$T_RC|$(git -C "$BA" log -1 --format=%s)" '0|first note'
t_case 'no place: the line says why it was kept here'
assert_eq "$T_OUT" 'Saved 1 note file(s). Kept on this computer: the person has not yet approved where this brain is sent from this computer. They can do that once in Settings, Save my notes now.'
t_case 'no place: nothing went online'
assert_eq "$(online_file notes/daily/one.md)" ''

# ---- a person-approved send remembers the place ----------------------------------
on a brain_save_notes <<<'y' >/dev/null 2>&1
t_case 'place: the menu save sent, after a yes'
assert_eq "$(online_file notes/daily/one.md)" one
printf 'two\n' >"$BA/notes/daily/two.md"
ss 'second note'
t_case 'place: after that, soa save sends'
assert_eq "$T_RC|$(online_file notes/daily/two.md)" '0|two'
t_case 'place: saved and sent line'
assert_eq "$T_OUT" "Saved 1 note file(s). Sent 1 save(s) to $ORIGIN."
ss 'nothing'
t_case 'nothing: nothing new to save, status 0'
assert_eq "$T_RC|$T_OUT" '0|Nothing new to save. Everything is already on GitHub.'
mv "$ORIGIN" "$ORIGIN.away"
ss 'nothing, offline'
mv "$ORIGIN.away" "$ORIGIN"
t_case 'nothing, GitHub not reached: never claims it is already on GitHub'
assert_not_contains "$T_OUT" 'already on GitHub'
assert_contains "$T_OUT" 'Nothing new to save.'

t_case 'place: a changed address is not the approved place'
git -C "$BA" remote set-url origin "$T_TMP/other.git"
git init -q --bare "$T_TMP/other.git"
printf 'three\n' >"$BA/notes/daily/three.md"
ss 'third'
assert_contains "$T_RC|$T_OUT" '0|Saved 1 note file(s). Kept on this computer: the person has not yet approved'
[ -z "$(git -C "$T_TMP/other.git" for-each-ref)" ] && t_ok || t_bad 'sent to an address never approved'
git -C "$BA" remote set-url origin "$ORIGIN"

t_case 'offline: saved, kept here, and says GitHub could not be reached'
mv "$ORIGIN" "$ORIGIN.away"
printf 'four\n' >"$BA/notes/daily/four.md"
ss 'fourth'
assert_eq "$T_RC|$T_OUT" '0|Saved 1 note file(s). Kept on this computer: GitHub could not be reached just now. It will go with the next save.'
mv "$ORIGIN.away" "$ORIGIN"
ss ''
t_case 'offline: the next soa save sends what was kept'
assert_eq "$T_RC|$(online_file notes/daily/four.md)" '0|four'
assert_contains "$T_OUT" 'Nothing new to save. Sent 2 save(s)'

# ---- private text ----------------------------------------------------------------
printf 'my password = hunter2hunter2\n' >"$BA/notes/daily/secret.md"
printf 'fine\n' >"$BA/notes/daily/fine.md"
before="$(git -C "$BA" rev-parse HEAD)"
ss 'with a secret'
t_case 'private: refused with status 4'
assert_eq "$T_RC" 4
t_case 'private: nothing at all was saved'
assert_eq "$(git -C "$BA" rev-parse HEAD)" "$before"
t_case 'private: names the note and the kind of thing'
assert_contains "$T_OUT" 'notes/daily/secret.md: something that looks like a password or key'
t_case 'private: never shows the text itself'
assert_not_contains "$T_OUT" 'hunter2'
t_case 'private: tells the AI to tell the person'
assert_contains "$T_OUT" 'Tell the person. Do not try to get around this check.'
printf 'ghp_abcdefghijklmnopqrstuvwxyz12\n' >"$BA/notes/daily/secret.md"
ss 'token'
t_case 'private: a token is named as a token'
assert_contains "$T_OUT" 'something that looks like an access key or token'
rm -f "$BA/notes/daily/secret.md"

# ---- description is cleaned ---------------------------------------------------------
printf 'x\n' >"$BA/notes/daily/x.md"
ss -- $'-e a\nb\x01 %s %n '"$(printf 'y%.0s' {1..150})"
t_case 'description: one line, no control characters, at most 100 characters'
msg="$(git -C "$BA" log -1 --format=%B)"
assert_eq "$(printf '%s' "$msg" | wc -l | tr -d ' ')|${#msg}" '0|100'
t_case 'description: kept as plain text (a % stays a %)'
assert_contains "$msg" '-e a b %s %n y'
t_case 'usage: an unknown option is used wrongly (2)'
ss --force; assert_rc "$T_RC" 2
t_case 'usage: two descriptions are used wrongly (2)'
ss one two; assert_rc "$T_RC" 2

# ---- busy and several chats at once ---------------------------------------------------
( on a soa_with_lock brain 10 sleep 4 ) & holder=$!
t_wait_for held_a
printf 'busy\n' >"$BA/notes/daily/busy.md"
T_OUT="$(SOA_SAVE_LOCK_WAIT=1 on a soa_save_main 'busy' 2>&1)"; T_RC=$?
t_case 'busy: a plain "try again in a moment" with status 75'
assert_eq "$T_RC" 75
assert_contains "$T_OUT" 'Run soa save again in a moment.'
wait "$holder"
for n in 1 2 3; do printf 'chat %s\n' "$n" >"$BA/notes/daily/chat$n.md"; done
for n in 1 2 3; do ( on a soa_save_main "chat $n" >"$T_TMP/chat$n.out" 2>&1; printf '%s' "$?" >"$T_TMP/chat$n.rc" ) & done
wait
t_case 'several chats at once: each finishes with 0 (no clash, no damage)'
assert_eq "$(cat "$T_TMP"/chat?.rc)" '000'
t_case 'several chats at once: every note is online'
assert_eq "$(online_file notes/daily/chat1.md)$(online_file notes/daily/chat2.md)$(online_file notes/daily/chat3.md)$(online_file notes/daily/busy.md)" 'chat 1chat 2chat 3busy'

# ---- started early by bin/soa, with no questions ------------------------------------
printf 'cli\n' >"$BA/notes/daily/cli.md"
printf 'typed ahead' >"$T_TMP/typed"
{ out="$(SOA_CONFIG_DIR="$T_TMP/cfg/a" SOA_STATE_DIR="$T_TMP/state/a" "$SOA_ROOT/bin/soa" save 'from the command' 2>&1)"; rc=$?; IFS= read -r rest; } <"$T_TMP/typed"
t_case 'bin/soa: soa save runs and sends'
assert_eq "$rc|$(online_file notes/daily/cli.md)" '0|cli'
t_case 'bin/soa: it read nothing from the keyboard'
assert_eq "$rest" 'typed ahead'
t_case 'bin/soa: no update check, no menu, no "open it in a terminal"'
assert_not_contains "$out" 'terminal'

# ---- outside the note folders --------------------------------------------------------
printf 'code\n' >"$BA/script.sh"
git -C "$BA" add script.sh; git -C "$BA" commit -q -m 'outside'
printf 'y\n' >"$BA/notes/daily/y.md"
ss 'y'
t_case 'outside: a waiting save that holds more than notes is kept for the person'
assert_contains "$T_RC|$T_OUT" '0|Saved 1 note file(s). Kept on this computer: some saves waiting to go hold more than notes'
assert_eq "$(online_file script.sh)" ''

# ---- D8: Back at "Which GitHub copy should the notes go to?" -------------------------
new_world
git -C "$BA" remote add second "$T_TMP/second.git"
git -C "$BA" branch -q --unset-upstream
printf 'd8\n' >"$BA/notes/daily/d8.md"
out="$(on a brain_save_notes <<<'y0' 2>&1)"; rc=$?
t_case 'D8: Back at the choice does not say the brain is not linked'
assert_not_contains "$out" 'not linked'
t_case 'D8: Back returns "not done" (1)'
assert_eq "$rc" 1

# ---- D9: no lock is held while the notes travel ----------------------------------------
new_world
git_stub_on
printf 'slow\n' >"$BA/notes/daily/slow.md"
: >"$T_TMP/stubgit.log"
( export STUB_GIT_ON=push STUB_GIT_DO='sleep 4' STUB_GIT_LOG="$T_TMP/stubgit.log"; on a brain_save_notes <<<'yy' >"$T_TMP/slow.out" 2>&1 ) & slow=$!
t_wait_for grep -q push "$T_TMP/stubgit.log"
t_case 'D9: while a slow send runs, a chat can start in another window'
SOA_BRAIN_LOCK_WAIT=1 on a soa_with_lock brain 1 true; assert_rc $? 0
wait "$slow"
t_case 'D9: and the slow send still went through'
assert_eq "$(online_file notes/daily/slow.md)" slow
printf 'slow2\n' >"$BA/notes/daily/slow2.md"
( export STUB_GIT_ON=push STUB_GIT_DO='sleep 4' STUB_GIT_LOG="$T_TMP/stubgit.log"; on a soa_save_main slow2 >/dev/null 2>&1 ) & slow=$!
t_wait_for test "$(grep -c push "$T_TMP/stubgit.log")" -ge 2
t_case 'D9: the same for soa save'
on a soa_with_lock brain 1 true; assert_rc $? 0
wait "$slow"
git_stub_off

t_finish
