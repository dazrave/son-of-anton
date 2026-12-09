#!/usr/bin/env bash
# Bringing notes together (A22, review 2 D1): the stories with three
# computers, the "same note changed in two places" case, and Ctrl+C or a hard
# kill in the middle of a join.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
source "$TESTS_DIR/brain_world.sh"
t_load
ui_init

# ---- story (a): A changes its name, B sends a message ----------------------
new_world
on a brain_conf_put 'Change what I call my assistant' NAME=Jarvis >/dev/null 2>&1
msg_from b voice 'Hello from the phone'
out="$(on a brain_update_at_launch 2>&1)"
t_case 'story a: the next start brings both together by itself'
assert_contains "$out" 'Brain brought up to date: 1 update(s) from GitHub joined with 1 of yours.'
t_case 'story a: the message is now on computer A'
assert_eq "$(git -C "$BA" ls-tree --name-only HEAD messages/ | grep -c 'voice-to-helper-one')" 1
t_case 'story a: the name is still there'
assert_eq "$(grep '^NAME=' "$BA/brain.conf")" 'NAME=Jarvis'
t_case 'story a: no "could not add them safely" any more'
assert_not_contains "$out" 'could not add them safely'
t_case 'story a: it says what is waiting to be sent, correctly'
assert_contains "$out" '2 saved update(s) have not been sent to GitHub yet.'
printf 'today\n' >"$BA/notes/daily/today.md"
out="$(on a brain_save_notes <<<'yy' 2>&1)"; rc=$?
t_case 'story a: the next save sends'
assert_eq "$rc|$(online_file notes/daily/today.md)|$(online_file brain.conf)" '0|today|NAME=Jarvis'
t_case 'story a: the dead-end advice is gone'
assert_not_contains "$out" 'open'
t_case 'story a: and the next start knows everything is sent'
out="$(on a brain_update_at_launch 2>&1)"
assert_eq "$out" ''
msg_from b voice 'Second message'
t_case 'story a: a later message is simply brought in'
assert_contains "$(on a brain_update_at_launch 2>&1)" 'Brain brought up to date (1 new update(s) from GitHub).'

# ---- story (b): A and B both save different notes --------------------------
new_world
confirm_place b
printf 'from a\n' >"$BA/notes/daily/a-note.md"
on a brain_save_notes <<<'yy' >/dev/null 2>&1
printf 'from b\n' >"$BB/notes/daily/b-note.md"
out="$(on b soa_save_main 'b note' 2>&1)"; rc=$?
t_case 'story b: soa save on B brings A in, then sends'
assert_eq "$rc" 0
t_case 'story b: and says so in one line'
assert_contains "$out" 'Saved 1 note file(s). Sent 2 save(s) to'
t_case 'story b: and tells the AI to read open notes again'
assert_contains "$out" 'Brought in 1 update(s) from GitHub first'
on a brain_update_at_launch >/dev/null 2>&1
t_case 'story b: both computers end up with both notes'
assert_eq "$(cat "$BA/notes/daily/b-note.md" "$BB/notes/daily/a-note.md" 2>/dev/null | tr '\n' ' ')" 'from b from a '
t_case 'story b: and the same history'
assert_eq "$(head_of a)" "$(head_of b)"

# ---- story (c): both change the same note -----------------------------------
new_world
printf 'line one\nline two from A\nline three\n' >"$BA/notes/topics/shared.md"
on a soa_save_main 'a edit' >/dev/null 2>&1   # no approved place yet: kept on A
printf 'line one\nline two from B\nline three\n' >"$BB/notes/topics/shared.md"
on b brain_save_notes <<<'yy' >/dev/null 2>&1
confirm_place a
printf 'unsaved\n' >"$BA/notes/daily/unsaved.md"
before="$(snap_brain "$BA")"
out="$(on a brain_update_at_launch 2>&1)"
t_case 'story c: start-up names the note'
assert_contains "$out" 'notes/topics/shared.md'
t_case 'story c: start-up says nothing was lost or changed'
assert_contains "$out" 'Nothing was lost and nothing here was changed.'
t_case 'story c: start-up says what to say in a chat'
assert_contains "$out" 'Start a chat and say: bring my notes together.'
t_case 'story c: and it is true: same HEAD, index and files'
assert_eq "$(snap_brain "$BA")" "$before"
t_case 'story c: no half-done join is left'
[ ! -e "$BA/.git/MERGE_HEAD" ] && [ ! -e "$BA/.git/soa-join-auto" ] && t_ok || t_bad 'left behind'
out="$(on a brain_save_notes <<<'yy' 2>&1)"; rc=$?
t_case 'story c: Save my notes saves, then says the same and stops'
assert_eq "$rc" 1
assert_contains "$out" 'Start a chat and say: bring my notes together.'
t_case 'story c: Save my notes sent nothing'
assert_eq "$(online_file notes/daily/unsaved.md)" ''
out="$(on a soa_save_main 'more' 2>&1)"; rc=$?
t_case 'story c: soa save says the same note was changed in two places (5)'
assert_eq "$rc" 5
assert_contains "$out" 'run: soa save --join'

out="$(on a soa_save_main --join 2>&1)"; rc=$?
t_case 'join: soa save --join stops with the note marked (6)'
assert_eq "$rc" 6
assert_contains "$out" 'notes/topics/shared.md'
t_case 'join: the note really holds both versions, marked'
grep -q '^<<<<<<<' "$BA/notes/topics/shared.md" && grep -q 'from A' "$BA/notes/topics/shared.md" && grep -q 'from B' "$BA/notes/topics/shared.md" && t_ok || t_bad 'not marked'
t_case 'join: the start-up update recognises it and leaves it alone'
before="$(snap_brain "$BA")"
out="$(on a brain_update_at_launch 2>&1)"
assert_contains "$out" 'part way through being brought together in a chat'
assert_eq "$(snap_brain "$BA")" "$before"
t_case 'join: Save my notes recognises it too'
assert_contains "$(on a brain_save_notes <<<'yy' 2>&1)" 'finish bringing my notes together'
t_case 'join: soa save with a marker still in the note is refused (6)'
out="$(on a soa_save_main 'too soon' 2>&1)"; rc=$?
assert_eq "$rc" 6
assert_contains "$out" 'still have the marker lines'
t_case 'join: a marker line left behind (only one of them) is refused too'
printf 'line one\nline two from A and B\n>>>>>>> left over\nline three\n' >"$BA/notes/topics/shared.md"
on a soa_save_main 'still marked' >/dev/null 2>&1; assert_rc $? 6
t_case 'join: private text in the edited note is refused (4)'
printf 'line one\nline two from A and B\npassword = hunter2hunter\nline three\n' >"$BA/notes/topics/shared.md"
out="$(on a soa_save_main 'with secret' 2>&1)"; rc=$?
assert_eq "$rc" 4
assert_not_contains "$out" 'hunter2'
printf 'line one\nline two from A and B\nline three\n' >"$BA/notes/topics/shared.md"
out="$(on a soa_save_main 'brought notes together' 2>&1)"; rc=$?
t_case 'join: once edited, soa save finishes and sends (the note saved earlier goes too)'
assert_eq "$rc" 0
assert_contains "$out" 'Notes brought together and saved. Sent 3 save(s)'
t_case 'join: online now has the edited note and the unsaved one'
assert_eq "$(online_file notes/topics/shared.md | sed -n 2p)|$(online_file notes/daily/unsaved.md)" 'line two from A and B|unsaved'
on b brain_update_at_launch >/dev/null 2>&1
t_case 'join: everything flows again: B gets it with no question'
assert_eq "$(sed -n 2p "$BB/notes/topics/shared.md")|$(head_of b)" "line two from A and B|$(head_of a)"
t_case 'join: no marker files are left'
[ ! -e "$BA/.git/soa-join-chat" ] && [ ! -e "$BA/.git/MERGE_HEAD" ] && t_ok || t_bad 'left behind'

# ---- giving up a join --------------------------------------------------------
new_world
plain_send b notes/topics/shared.md 'B version'
printf 'A version\n' >"$BA/notes/topics/shared.md"
git -C "$BA" commit -q -am 'a version'
printf 'keep me\n' >"$BA/notes/daily/keep.md"
before="$(snap_brain "$BA")"
on a soa_save_main --join >/dev/null 2>&1
printf 'half edited\n' >"$BA/notes/topics/shared.md"
out="$(on a soa_save_main --join --stop 2>&1)"; rc=$?
t_case 'stop: soa save --join --stop puts everything back'
assert_eq "$rc|$(snap_brain "$BA")" "0|$before"
t_case 'stop: and says so'
assert_contains "$out" 'Everything is back as it was'
t_case 'stop: with nothing to stop it says so'
assert_contains "$(on a soa_save_main --join --stop 2>&1)" 'There is nothing to stop.'
t_case 'stop: a join started by another tool is never stopped or finished'
git -C "$BA" merge -q origin/main >/dev/null 2>&1 || true
git -C "$BA" fetch -q origin 2>/dev/null; git -C "$BA" merge -q origin/main >/dev/null 2>&1
on a soa_save_main --join --stop >/dev/null 2>&1; r1=$?
on a soa_save_main 'x' >/dev/null 2>&1; r2=$?
[ -e "$BA/.git/MERGE_HEAD" ] && assert_eq "$r1|$r2" '1|1' || t_bad 'no outside join to test with'
git -C "$BA" merge --abort 2>/dev/null

# ---- story (d): a helper works in A while B sends and the person saves in A --
new_world
sleep 60 >/dev/null 2>&1 & helper=$!
on a chat_register "$helper" "$BA" claude
printf 'note while helper works\n' >"$BA/notes/daily/d.md"
on a brain_conf_put 'Change how my AI talks to me' TALK=short >/dev/null 2>&1
msg_from b voice 'one'
msg_from b voice 'two'
before="$(snap_brain "$BA")"
out="$(on a brain_update_at_launch 2>&1)"
t_case 'story d: start-up leaves the brain alone while the helper works'
assert_contains "$out" 'An AI is working in your brain'
assert_eq "$(snap_brain "$BA")" "$before"
out="$(on a brain_save_notes <<<'yy' 2>&1)"; rc=$?
t_case 'story d: the person can still save, bring together and send'
assert_eq "$rc|$(online_file notes/daily/d.md)" '0|note while helper works'
t_case 'story d: and is told to have the AI read its notes again'
assert_contains "$out" 'ask it to read them again'
t_case 'story d: both messages are still online'
assert_eq "$(git -C "$ORIGIN" ls-tree --name-only main messages/ | grep -c voice-to-helper-one)" 2
kill "$helper" 2>/dev/null; wait "$helper" 2>/dev/null

# ---- unsaved changes in the way ----------------------------------------------
new_world
plain_send b notes/daily/a.md 'changed on b'
printf 'local unsaved\n' >"$BA/notes/daily/a.md"
before="$(snap_brain "$BA")"
out="$(on a brain_update_at_launch 2>&1)"
t_case 'in the way: an unsaved note GitHub also changed is never overwritten'
assert_eq "$(snap_brain "$BA")" "$before"
assert_contains "$out" 'notes/daily/a.md'

# ---- Ctrl+C and a hard kill in the middle of a join --------------------------
clash_world() {
    new_world
    plain_send b notes/topics/shared.md 'B side'
    printf 'A side\n' >"$BA/notes/topics/shared.md"
    git -C "$BA" commit -q -am 'a side'
}
git_stub_on
export STUB_GIT_ON=--no-ff STUB_GIT_LOG="$T_TMP/stubgit.log"

clash_world
before="$(snap_brain "$BA")"
{ ( export STUB_GIT_DO="signal TERM $BASHPID"; on a brain_update_at_launch >/dev/null 2>&1; echo survived >"$T_TMP/after" ); rc=$?; } 2>/dev/null
t_case 'signal: TERM during a join that clashes: the launcher stops (143)'
assert_eq "$rc|$(cat "$T_TMP/after" 2>/dev/null)" '143|'
t_case 'signal: and nothing is half done or changed'
assert_eq "$(snap_brain "$BA")" "$before"
t_case 'signal: and no marker is left'
[ ! -e "$BA/.git/soa-join-auto" ] && t_ok || t_bad 'marker left'

new_world
plain_send b notes/daily/other.md 'B other'
printf 'A own\n' >"$BA/notes/daily/own.md"; git -C "$BA" add -A; git -C "$BA" commit -q -m own
{ ( export STUB_GIT_DO="signal INT $BASHPID"; on a brain_update_at_launch >/dev/null 2>&1 ); } 2>/dev/null
t_case 'signal: Ctrl+C during a clean join: the join is whole, never half'
[ ! -e "$BA/.git/MERGE_HEAD" ] && [ "$(git -C "$BA" rev-list --parents -n1 HEAD | wc -w)" -eq 3 ] && t_ok || t_bad 'half done'

clash_world
before="$(snap_brain "$BA")"
{ ( export STUB_GIT_DO="signal KILL $BASHPID"; on a brain_update_at_launch >/dev/null 2>&1 ); } 2>/dev/null
t_wait_for test -e "$BA/.git/MERGE_HEAD"
t_wait_for test ! -e "$BA/.git/index.lock"
t_case 'kill: a hard kill can leave a join half done (git runs on)'
assert_file "$BA/.git/soa-join-auto"
git_stub_off
out="$(on a brain_update_at_launch 2>&1)"
# Killed while git was still running: what git left was never fingerprinted,
# so nothing is undone (it might hold edits): it waits as a chat's join.
t_case 'kill (git still running): the next start undoes nothing and says why'
assert_contains "$out" 'was cut short. I could not tell whether notes were changed since, so I left them as they are.'
t_case 'kill (git still running): it waits as a join for a chat, never "nothing was lost"'
assert_contains "$out" 'Start a chat and say: finish bringing my notes together.'
assert_not_contains "$out" 'Nothing was lost'
t_case 'kill (git still running): the marked note is still as git left it'
grep -q '^<<<<<<<' "$BA/notes/topics/shared.md" && t_ok || t_bad 'markers gone'

# Killed after git stopped (the fingerprint is written) and before the undo.
clash_world
before="$(snap_brain "$BA")"
git_stub_on
{ ( export STUB_GIT_ON=--abort STUB_GIT_DO="stop KILL $BASHPID"; on a brain_update_at_launch >/dev/null 2>&1 ); } 2>/dev/null
git_stub_off
t_case 'kill (after git stopped): the join is left open with its fingerprint'
assert_eq "$(test -e "$BA/.git/MERGE_HEAD" && sed -n 3p "$BA/.git/soa-join-auto" | grep -c ' ')" 1
out="$(on a brain_update_at_launch 2>&1)"
t_case 'kill (after git stopped, nothing edited): the next start puts it back as it was'
assert_contains "$out" 'was cut short. I put everything back as it was.'
t_case 'kill (after git stopped, nothing edited): everything is as before'
assert_eq "$(snap_brain "$BA" | grep -v MERGE_HEAD)" "$before"

t_finish
