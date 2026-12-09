#!/usr/bin/env bash
# A22 sign-off round: the latest notes never lose text, and no line claims a
# safety it has not just proved.
#  N0 the recovery line is chosen in one place (an open join is never "put back")
#  N1 a chat's seen point is its own save, before the join that save makes
#  N2/N8/N9 the stale check: a file that holds every change since the chat's
#     seen point is saved as written; anything else is 7 (copy kept, note set
#     to the saved version, seen moved), and the retry after a re-read goes
#     through. It never edits a chat's file or joins two saves of this computer.
#  N11 git's aside copies (NAME~HEAD) are never saved after a kill
#  N3 finishing a chat's join always keeps both versions, even after a kill
#  N4 a kill before the fingerprint: "I could not tell"
#  N5 "Stopped. Everything is back as it was" only when proved
#  N6 the tidy-up never takes a file in use; the person's own attributes file is kept
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
source "$TESTS_DIR/brain_world.sh"
t_load
ui_init

ss() { T_OUT="$(on a soa_save_main "$@" 2>&1)"; T_RC=$?; }
kept_root() { printf '%s/kept' "$(on a brain_state_home "$BA")"; }
day="$(date +%Y-%m-%d)"
git_done() { [ -e "$BA/.git/MERGE_HEAD" ] && [ ! -e "$BA/.git/index.lock" ]; }

# A and B change the same line of shared.md; A's change is saved, B's is online.
clash_world() {
    new_world
    confirm_place a
    printf 'line one\nline two from B\nline three\n' >"$BB/notes/topics/shared.md"
    git -C "$BB" commit -q -am 'b side' && git -C "$BB" push -q origin HEAD:main
    printf 'line one\nline two from A\nline three\n' >"$BA/notes/topics/shared.md"
    git -C "$BA" commit -q -am 'a side'
}
# A and B both change pic.dat (not text).
pic_world() {
    new_world
    confirm_place a
    printf '\0B' >"$BB/notes/topics/pic.dat"; git -C "$BB" add -A; git -C "$BB" commit -qm b; git -C "$BB" push -q origin HEAD:main
    git -C "$BA" pull -q --no-rebase origin main 2>/dev/null
    printf '\0B2' >"$BB/notes/topics/pic.dat"; git -C "$BB" commit -qam b2; git -C "$BB" push -q origin HEAD:main
    printf '\0A2' >"$BA/notes/topics/pic.dat"; git -C "$BA" commit -qam a2
}
# What a kill left: the launcher's own join marker (NAME: auto or chat) with
# the commit before and the online save, and git's half-done join.
half_join() {
    local name="$1" head tip
    git -C "$BA" fetch -q origin
    head="$(git -C "$BA" rev-parse HEAD)"; tip="$(git -C "$BA" rev-parse origin/main)"
    printf '%s\n%s\n' "$head" "$tip" >"$BA/.git/soa-join-$name"
    git -C "$BA" merge -q --no-ff --no-edit "$tip" >/dev/null 2>&1
}

# ---- N0: Save my notes after a cut-short join that was edited since -----------------
clash_world
half_join auto
printf '%s\n' "$(on a _bjoin_print "$BA")" >>"$BA/.git/soa-join-auto"
printf 'line one\nline two from A and B\nline three\n' >"$BA/notes/topics/shared.md"
out="$(printf 'yy' | on a brain_save_notes 2>&1)"
t_case 'N0: Save my notes never says it put everything back when the join was left open'
assert_not_contains "$out" 'I put everything back as it was'
t_case 'N0: it says the join was left as it is'
assert_contains "$out" 'An earlier try at bringing your notes together was cut short, and notes were changed since, so I left them as they are.'
t_case 'N0: and the edit is still there'
assert_contains "$(cat "$BA/notes/topics/shared.md")" 'from A and B'
t_case 'N0 (static): only brain_join_recovered_line writes the recovery lines'
assert_eq "$(grep -rn 'I put everything back as it was\|so I left them as they are' "$SOA_ROOT/lib" | grep -v '^[^:]*/brain-join\.sh:' | grep -c .)" 0

# ---- N4: a kill before the fingerprint was written ------------------------------
clash_world
half_join auto
ss 'after the kill'
t_case 'N4: it says what is known: it could not tell whether notes changed'
assert_contains "$T_OUT" 'An earlier try at bringing your notes together was cut short. I could not tell whether notes were changed since, so I left them as they are.'
t_case 'N4: never that notes were changed'
assert_not_contains "$T_OUT" 'and notes were changed since'

# ---- the stale check (second sign-off ruling) ----------------------------------------
# base = what the chat last saw, theirs = the brain now, mine = the chat's file.
# (a) mine already has every line theirs added and none theirs removed: saved as
#     written. (b) otherwise 7: the chat's file is copied, the note is set to theirs,
#     the seen point moves, and the retry after a re-read goes through.
chat() { local id="$1"; shift; T_OUT="$(SOA_CHAT_ID="$id" on a soa_save_main "$@" 2>&1)"; T_RC=$?; }
two_chats() { new_world; confirm_place a; SOA_CHAT_ID=101 on a brain_seen_set "$BA"; SOA_CHAT_ID=202 on a brain_seen_set "$BA"; }
head_note() { git -C "$BA" show "HEAD:$1" 2>/dev/null; }

# N1 story: the chat's own save brings B's line in; it then writes its old copy back
new_world
confirm_place a
export SOA_CHAT_ID=4242
on a brain_seen_set "$BA"
plain_send b notes/topics/shared.md $'B wrote this first\nline one\nline two\nline three'
printf 'log\n' >"$BA/notes/daily/log.md"
ss 'log'
t_case 'N1: the chat'"'"'s save brought B'"'"'s line in'
assert_eq "$T_RC|$(head -n 1 "$BA/notes/topics/shared.md")" '0|B wrote this first'
printf 'line one\nline two\nline three\nthe chat added this\n' >"$BA/notes/topics/shared.md"
ss 'my old copy plus a line'
t_case 'N1: the old copy written back is refused (7): it lacks a line added since'
assert_eq "$T_RC" 7
assert_contains "$T_OUT" $'Nothing was saved: these notes were updated from GitHub since you last read them:\n  notes/topics/shared.md'
t_case 'N1: B'"'"'s line is still in the note, here and online'
assert_contains "$(cat "$BA/notes/topics/shared.md")" 'B wrote this first'
assert_contains "$(online_file notes/topics/shared.md)" 'B wrote this first'
t_case 'N1: the chat'"'"'s text is kept and the place named'
k="$(find "$(kept_root)" -name shared.md | tail -n 1)"
assert_contains "$(cat "$k" 2>/dev/null)" 'the chat added this'
assert_contains "$T_OUT" "Nothing is lost: your version of each is kept in ${k%/notes/topics/shared.md}"
printf 'the chat added this\n' >>"$BA/notes/topics/shared.md"
ss 'redone'
t_case 'N1: after reading again, the change goes through (0) with both lines'
assert_eq "$T_RC|$(online_file notes/topics/shared.md | sed -n '1p;$p' | tr '\n' '|')" '0|B wrote this first|the chat added this|'
unset SOA_CHAT_ID

# two chats log to the same daily note through the file on disk
two_chats
printf 'chat one, first\n' >>"$BA/notes/daily/a.md"
printf 'chat two\n' >>"$BA/notes/daily/a.md"
chat 202 'chat two'
t_case 'N2: chat two saves the shared daily note (0)'
assert_eq "$T_RC" 0
printf 'chat one, second\n' >>"$BA/notes/daily/a.md"
chat 101 'chat one'
t_case 'N2: chat one'"'"'s file already holds the newer lines: saved as written (0)'
assert_eq "$T_RC|$(head_note notes/daily/a.md | tr '\n' '|')" '0|hello|chat one, first|chat two|chat one, second|'
t_case 'N2: no "from GitHub" claim, no "joined automatically"'
assert_not_contains "$T_OUT" 'from GitHub'
assert_not_contains "$T_OUT" 'joined automatically'

# N8: chat two adds a line, the person asks chat one to remove it
two_chats
printf 'remove me\n' >>"$BA/notes/daily/a.md"
chat 202 'added'
printf 'hello\n' >"$BA/notes/daily/a.md"
chat 101 'removed the line'
t_case 'N8: the first try is refused (7), never "could not be saved"'
assert_eq "$T_RC" 7
assert_not_contains "$T_OUT" 'could not be saved'
assert_contains "$T_OUT" $'Nothing was saved: another chat (or Save my notes) on this computer changed these notes since you last read them:\n  notes/daily/a.md'
assert_contains "$T_OUT" 'Read it again, make your change again, then run soa save again.'
t_case 'N8: the chat'"'"'s version is kept and named; the note is the saved one again'
k="$(find "$(kept_root)" -path '*notes/daily/a.md' | tail -n 1)"
assert_eq "$(cat "$k" 2>/dev/null)" 'hello'
assert_contains "$T_OUT" "Nothing is lost: your version of each is kept in ${k%/notes/daily/a.md}"
assert_eq "$(cat "$BA/notes/daily/a.md")" "$(head_note notes/daily/a.md)"
printf 'hello\n' >"$BA/notes/daily/a.md"
chat 101 'removed the line'
t_case 'N8: the second try goes through (0): no loop'
assert_eq "$T_RC" 0
t_case 'N8: a 7 that printed its message leaves no "stopped part way" notice'
assert_not_contains "$T_OUT" 'stopped part way'
t_case 'N8: the line is gone here and online'
assert_eq "$(head_note notes/daily/a.md)|$(online_file notes/daily/a.md)" 'hello|hello'

# N9: a correction of a line another chat added
two_chats
printf 'meet at 3\n' >>"$BA/notes/daily/a.md"
chat 202 'meeting'
printf 'hello\nmeet at 4\n' >"$BA/notes/daily/a.md"
chat 101 'corrected'
t_case 'N9: a correction made without the newest version is refused once (7)'
assert_eq "$T_RC" 7
sed -i 's/meet at 3/meet at 4/' "$BA/notes/daily/a.md"
chat 101 'corrected'
t_case 'N9: after reading again: exactly one "meet at" line, the corrected one'
assert_eq "$T_RC|$(head_note notes/daily/a.md | grep -c 'meet at')|$(head_note notes/daily/a.md | grep 'meet at')" '0|1|meet at 4'

# a chat writes its whole stale copy (without the other chat's line)
two_chats
printf 'line one\nline two\nline three\nfrom chat two\n' >"$BA/notes/topics/shared.md"
chat 202 'two'
printf 'line one\nline two\nline three\nfrom chat one\n' >"$BA/notes/topics/shared.md"
chat 101 'one'
t_case 'stale copy: refused (7), the other chat'"'"'s line is still in the note'
assert_eq "$T_RC|$(cat "$BA/notes/topics/shared.md" | tr '\n' '|')" '7|line one|line two|line three|from chat two|'
t_case 'stale copy: the chat'"'"'s text is in the kept folder'
assert_contains "$(cat "$(find "$(kept_root)" -name shared.md | tail -n 1)")" 'from chat one'
printf 'from chat one\n' >>"$BA/notes/topics/shared.md"
chat 101 'one'
t_case 'stale copy: the retry succeeds with both lines'
assert_eq "$T_RC|$(head_note notes/topics/shared.md | tr '\n' '|')" '0|line one|line two|line three|from chat two|from chat one|'

# the other chat removed a line this chat still has
two_chats
printf 'line one\nline three\n' >"$BA/notes/topics/shared.md"
chat 202 'removed two'
printf 'line one\nline two\nline three\nmine\n' >"$BA/notes/topics/shared.md"
chat 101 'mine'
t_case 'removed since: a file that still has a line removed since is refused (7)'
assert_eq "$T_RC|$(cat "$BA/notes/topics/shared.md" | tr '\n' '|')" '7|line one|line three|'

# CRLF notes and a note with no newline at the end: the same rule
two_chats
printf 'one\r\ntwo\r\n' >"$BA/notes/topics/crlf.md"
printf 'one\ntwo' >"$BA/notes/topics/nonl.md"
chat 202 'start'
SOA_CHAT_ID=101 on a brain_seen_set "$BA"
printf 'three\r\n' >>"$BA/notes/topics/crlf.md"; printf '\nthree' >>"$BA/notes/topics/nonl.md"
chat 202 'two adds'
printf 'four\r\n' >>"$BA/notes/topics/crlf.md"; printf '\nfour' >>"$BA/notes/topics/nonl.md"
chat 101 'one adds'
t_case 'CRLF and no final newline: a file that holds the newer lines is saved byte for byte (0)'
assert_eq "$T_RC|$(head_note notes/topics/crlf.md | od -An -c | tr -s ' ' | tr -d '\n')|$(head_note notes/topics/nonl.md | tr '\n' '|')" \
    "0| o n e \\r \\n t w o \\r \\n t h r e e \\r \\n f o u r \\r \\n|one|two|three|four"
printf 'one\r\ntwo\r\nthree\r\nfour\r\nfive\r\n' >"$BA/notes/topics/crlf.md"
chat 202 'five'
printf 'one\r\ntwo\r\nthree\r\nfour\r\nsix\r\n' >"$BA/notes/topics/crlf.md"
chat 101 'six'
t_case 'CRLF: a stale copy is refused (7) like any other note'
assert_eq "$T_RC" 7

# a note that did not exist when the chat last saw the brain (base = empty)
two_chats
printf 'from two\n' >"$BA/notes/topics/new.md"
chat 202 'new'
printf 'from one only\n' >"$BA/notes/topics/new.md"
chat 101 'new'
t_case 'new note: a file without the other chat'"'"'s lines is refused (7)'
assert_eq "$T_RC|$(cat "$BA/notes/topics/new.md")" '7|from two'
printf 'from one\n' >>"$BA/notes/topics/new.md"
chat 101 'new'
t_case 'new note: the retry holding both goes through (0)'
assert_eq "$T_RC|$(head_note notes/topics/new.md | tr '\n' '|')" '0|from two|from one|'

# a chat with no seen record: the check has nothing to compare with
two_chats
rm -f "$T_TMP/state/a/seen/303"
printf 'no record\n' >>"$BA/notes/daily/a.md"
chat 303 'no record'
t_case 'no seen record: saved (0), and the record is made'
assert_eq "$T_RC|$(test -f "$T_TMP/state/a/seen/303" && echo made)" '0|made'

# theirs adds a SECOND copy of a line mine has once: "as often", not "at least once"
two_chats
printf -- '- [ ] todo\n' >>"$BA/notes/daily/a.md"
chat 202 'one todo'
SOA_CHAT_ID=101 on a brain_seen_set "$BA"
printf -- '- [ ] todo\n' >>"$BA/notes/daily/a.md"
chat 202 'second todo'
printf -- 'hello\n- [ ] todo\nmine\n' >"$BA/notes/daily/a.md"
chat 101 'mine'
t_case 'repeated line: a file with one copy where the saved note has two is refused (7)'
assert_eq "$T_RC|$(grep -c 'todo' "$BA/notes/daily/a.md")" '7|2'

# a note with a NUL byte passes only when it is the saved version exactly
two_chats
printf 'a\0b\n' >"$BA/notes/topics/bin.md"
chat 202 'bin'
SOA_CHAT_ID=101 on a brain_seen_set "$BA"
printf 'a\0c\n' >"$BA/notes/topics/bin.md"
chat 202 'bin changed'
printf 'a\0c\nmine\n' >"$BA/notes/topics/bin.md"
chat 101 'bin mine'
t_case 'NUL note: holding the newer lines plus more is still refused (7): only an exact match passes'
assert_eq "$T_RC|$(od -An -c "$BA/notes/topics/bin.md" | tr -s ' ' | tr -d '\n')" '7| a \0 c \n'

# the saved history was rewritten since the chat's seen point (the reviewer's replay)
new_world
confirm_place a
export SOA_CHAT_ID=4242
on a brain_seen_set "$BA"
printf 'chat line\n' >>"$BA/notes/daily/a.md"
ss 'chat'
printf 'PERSON TEXT\n' >>"$BA/notes/daily/a.md"
git -C "$BA" commit -qa --amend --no-edit
git -C "$BA" push -qf origin HEAD:main 2>/dev/null
printf 'hello\nchat line\nchat more\n' >"$BA/notes/daily/a.md"
ss 'chat more'
t_case 'rewritten history: an out-of-date copy is refused (7), the cause named'
assert_eq "$T_RC" 7
assert_contains "$T_OUT" $'Nothing was saved: the saved history was rewritten since you last read these notes:\n  notes/daily/a.md'
t_case 'rewritten history: the person'"'"'s text stays, here and online'
assert_contains "$(cat "$BA/notes/daily/a.md")" 'PERSON TEXT'
assert_contains "$(online_file notes/daily/a.md)" 'PERSON TEXT'
t_case 'rewritten history: the chat'"'"'s copy is kept and named'
k="$(find "$(kept_root)" -path '*notes/daily/a.md' | tail -n 1)"
assert_contains "$(cat "$k" 2>/dev/null)" 'chat more'
assert_contains "$T_OUT" "Nothing is lost: your version of each is kept in ${k%/notes/daily/a.md}"
printf 'chat more\n' >>"$BA/notes/daily/a.md"
ss 'chat more'
t_case 'rewritten history: the retry after reading again goes through with both'
assert_eq "$T_RC|$(online_file notes/daily/a.md | tr '\n' '|')" '0|hello|chat line|PERSON TEXT|chat more|'
unset SOA_CHAT_ID

# the seen point names a save that no longer exists at all
two_chats
printf '%s\t%s\n' 0123456789abcdef0123456789abcdef01234567 "$BA" >"$T_TMP/state/a/seen/101"
printf 'unseen base\n' >>"$BA/notes/daily/a.md"
chat 101 'gone base'
t_case 'a seen point that is gone: a changed note is refused (7), copy kept'
assert_eq "$T_RC|$(cat "$BA/notes/daily/a.md")" '7|hello'
assert_contains "$(cat "$(find "$(kept_root)" -path '*notes/daily/a.md' | tail -n 1)")" 'unseen base'
printf 'unseen base\n' >>"$BA/notes/daily/a.md"
chat 101 'gone base'
t_case 'a seen point that is gone: the retry goes through (0)'
assert_eq "$T_RC|$(head_note notes/daily/a.md | tail -n 1)" '0|unseen base'

# a kill after the note is set and before the seen point moves: the copy is still named
killed_after_set() {
    two_chats
    printf 'from two\n' >>"$BA/notes/daily/a.md"
    chat 202 'two'
    printf 'hello\nfrom one\n' >"$BA/notes/daily/a.md"
    { ( brain_seen_set() { kill -s KILL "$BASHPID"; }; SOA_CHAT_ID=101 on a soa_save_main 'one' >/dev/null 2>&1 ); } 2>/dev/null
    k="$(find "$(kept_root)" -path '*notes/daily/a.md' | tail -n 1)"
}
killed_after_set
t_case 'killed after the set: the note is the saved version, the copy is kept'
assert_eq "$(cat "$BA/notes/daily/a.md")|$(cat "$k" 2>/dev/null)" $'hello\nfrom two|hello\nfrom one'
chat 101 'again'
t_case 'killed after the set: the next save names the kept copy first'
assert_contains "$T_OUT" $'Your earlier save was stopped part way. Your version of these notes is kept in '"${k%/notes/daily/a.md}"$':\n  notes/daily/a.md'
chat 101 'again'
t_case 'killed after the set: and only once'
assert_not_contains "$T_OUT" 'stopped part way'
killed_after_set
T_OUT="$( (cd "$BA" && on a brain_seen_start 101) 2>&1)"
t_case 'killed after the set: the chat'"'"'s start names the kept copy'
assert_contains "$T_OUT" "Your earlier save was stopped part way. Your version of these notes is kept in ${k%/notes/daily/a.md}"

# a kill after the copy and before the set, then a save by someone else:
# the interrupted step is finished first, so the other side's text stays
killed_before_set() {
    two_chats
    printf 'from two\n' >>"$BA/notes/daily/a.md"
    chat 202 'two'
    printf 'hello\nfrom one\n' >"$BA/notes/daily/a.md"
    { ( _bguard_set_to_head() { kill -s KILL "$BASHPID"; }; SOA_CHAT_ID=101 on a soa_save_main 'one' >/dev/null 2>&1 ); } 2>/dev/null
    k="$(find "$(kept_root)" -path '*notes/daily/a.md' | tail -n 1)"
}
killed_before_set
t_case 'killed before the set: the chat'"'"'s version is still on disk, and kept'
assert_eq "$(cat "$BA/notes/daily/a.md")|$(cat "$k" 2>/dev/null)" $'hello\nfrom one|hello\nfrom one'
out="$(printf 'yy' | on a brain_save_notes 2>&1)"
t_case 'killed before the set, then Save my notes: the other side'"'"'s text stays, here and online'
assert_eq "$(cat "$BA/notes/daily/a.md")|$(head_note notes/daily/a.md)|$(online_file notes/daily/a.md)" $'hello\nfrom two|hello\nfrom two|hello\nfrom two'
t_case 'killed before the set: the chat'"'"'s version is still in the kept folder'
assert_eq "$(cat "$k" 2>/dev/null)" $'hello\nfrom one'
killed_before_set
chat 303 'another chat'
t_case 'killed before the set, then another chat'"'"'s soa save: the other side'"'"'s text stays'
assert_eq "$(head_note notes/daily/a.md)|$(online_file notes/daily/a.md)" $'hello\nfrom two|hello\nfrom two'
t_case 'killed before the set: another chat does not take the notice'
chat 101 'again'
assert_contains "$T_OUT" 'Your earlier save was stopped part way.'
killed_before_set
printf 'hello\nfrom one\nwritten since\n' >"$BA/notes/daily/a.md"
chat 303 'written since'
t_case 'killed before the set: a note written since is left to the usual rules'
assert_eq "$(head_note notes/daily/a.md | tail -n 1)" 'written since'

# (d) nothing left to save is never "could not be saved"
two_chats
printf 'x\n' >>"$BA/notes/daily/a.md"
chat 202 'x'
chat 101 'nothing new'
t_case 'nothing to save: 0 and the honest line, never "could not be saved"'
assert_eq "$T_RC" 0
assert_not_contains "$T_OUT" 'could not be saved'
assert_contains "$T_OUT" 'Nothing new to save.'

# ---- N3: a kill during soa save --join (binary clash), then soa save ---------------
pic_world
git_stub_on
{ ( export STUB_GIT_ON=--no-rerere-autoupdate STUB_GIT_DO="signal KILL $BASHPID"; on a soa_save_main --join >/dev/null 2>&1 ); } 2>/dev/null
git_stub_off
t_wait_for git_done
t_case 'N3: the kill left the chat'"'"'s join open, not yet settled'
assert_eq "$(test -e "$BA/.git/MERGE_HEAD" && echo open)|$(wc -l <"$BA/.git/soa-join-chat")" 'open|2'
ss 'finish'
t_case 'N3: soa save finishes it (0)'
assert_eq "$T_RC" 0
t_case 'N3: both versions are in the save'
assert_eq "$(git -C "$BA" show HEAD:notes/topics/pic.dat | od -An -c | tr -d ' ')|$(git -C "$BA" show "HEAD:notes/topics/pic (from GitHub, $day).dat" | od -An -c | tr -d ' ')" '\0A2|\0B2'
t_case 'N3: and online'
assert_eq "$(online_file "notes/topics/pic (from GitHub, $day).dat" | od -An -c | tr -d ' ')" '\0B2'
t_case 'N3: it says both versions were kept'
assert_contains "$T_OUT" 'Some notes could not be joined line by line, so both versions were kept:'

# killed during the keep-both writes
pic_world
git_stub_on
{ ( export STUB_GIT_ON=checkout-index STUB_GIT_DO="stop KILL $BASHPID"; on a soa_save_main --join >/dev/null 2>&1 ); } 2>/dev/null
git_stub_off
ss 'finish'
t_case 'N3: killed during the keep-both writes: soa save finishes it (0)'
assert_eq "$T_RC" 0
t_case 'N3: both versions are in the save, and nothing was deleted'
assert_eq "$(git -C "$BA" show HEAD:notes/topics/pic.dat | od -An -c | tr -d ' ')|$(git -C "$BA" show "HEAD:notes/topics/pic (from GitHub, $day).dat" | od -An -c | tr -d ' ')" '\0A2|\0B2'
assert_eq "$(git -C "$BA" log --diff-filter=D --format=%h -- "notes/topics/pic (from GitHub, $day).dat" | grep -c .)" 0
t_case 'N3: the file beside is on disk'
assert_file "$BA/notes/topics/pic (from GitHub, $day).dat"
t_case 'N3: and only one copy beside (no second name for the same version)'
assert_eq "$(find "$BA/notes/topics" -name 'pic (from GitHub*' | grep -c .)" 1
printf 'more\n' >"$BA/notes/daily/more.md"
ss 'more'
t_case 'N3: a later save never deletes it'
assert_eq "$T_RC|$(git -C "$BA" ls-files -- "notes/topics/pic (from GitHub, $day).dat")" "0|notes/topics/pic (from GitHub, $day).dat"

# a settled join whose file beside went missing from disk before the finish
pic_world
ss --join
rm -f "$BA/notes/topics/pic (from GitHub, $day).dat"
ss 'finish'
t_case 'N3: a file beside that went missing before the finish is written back and saved, never removed'
assert_eq "$T_RC|$(git -C "$BA" show "HEAD:notes/topics/pic (from GitHub, $day).dat" | od -An -c | tr -d ' ')" '0|\0B2'
assert_eq "$(git -C "$BA" log --diff-filter=D --format=%h -- "notes/topics/pic (from GitHub, $day).dat" | grep -c .)" 0

# (d) a change lined up earlier, then the file put back as saved: nothing left
new_world
confirm_place a
printf 'lined up\n' >>"$BA/notes/daily/a.md"
git -C "$BA" add notes/daily/a.md
git -C "$BA" show HEAD:notes/daily/a.md >"$BA/notes/daily/a.md"
ss 'nothing really'
t_case 'nothing left after lining up: 0, never "could not be saved", no new save'
assert_eq "$T_RC|$(git -C "$BA" rev-list --count HEAD)|$(git -C "$BA" status --porcelain -- notes/daily/a.md)" "0|$(git -C "$BB" rev-list --count HEAD)|"
assert_not_contains "$T_OUT" 'could not be saved'

# a kill inside the step that names the file beside, or the kind of clash:
# the join stops and is put back as before (nothing is read as "removed
# online"), and joining again keeps both versions
folder_clash() {
    new_world
    confirm_place a
    git -C "$BB" rm -q notes/daily/a.md; mkdir -p "$BB/notes/daily/a.md"; printf 'part\n' >"$BB/notes/daily/a.md/part.md"
    git -C "$BB" add -A; git -C "$BB" commit -qm folder; git -C "$BB" push -q origin HEAD:main
    printf 'hello, file here\n' >"$BA/notes/daily/a.md"; git -C "$BA" commit -qam ch
}
killed_join_checks() {
    t_case "$1 killed: the join stops (1), put back as before, and says so"
    assert_eq "$T_RC|$T_OUT" '1|Stopped. Everything is back as it was.'
    assert_eq "$(git -C "$BA" show HEAD:notes/daily/a.md)|$(test -e "$BA/.git/MERGE_HEAD" && echo open)" 'hello, file here|'
    ss --join
    ss 'finish'
    t_case "$1 killed: joining again keeps both versions"
    assert_eq "$T_RC|$(git -C "$BA" show HEAD:notes/daily/a.md)|$(git -C "$BA" show "HEAD:notes/daily/a (from GitHub, $day).md/part.md" 2>/dev/null)" '0|hello, file here|part'
}
folder_clash
T_OUT="$( (_bjoin_beside() { kill -s KILL "$BASHPID"; }; on a soa_save_main --join) 2>&1)"; T_RC=$?
killed_join_checks 'naming the file beside'
folder_clash
T_OUT="$( (_bjoin_kind() { kill -s KILL "$BASHPID"; }; on a soa_save_main --join) 2>&1)"; T_RC=$?
killed_join_checks 'naming the kind of clash'
folder_clash
T_OUT="$( (_bjoin_beside() { :; }; on a soa_save_main --join) 2>&1)"; T_RC=$?
killed_join_checks 'an empty name for the file beside'
folder_clash
T_OUT="$( (_bjoin_kind() { printf 'odd'; }; on a soa_save_main --join) 2>&1)"; T_RC=$?
killed_join_checks 'an unknown kind of clash'

# N11: a kill right after keep-both's first step (git's aside copy NAME~HEAD on disk)
new_world
confirm_place a
git -C "$BB" rm -q notes/daily/a.md; mkdir -p "$BB/notes/daily/a.md"; printf 'part\n' >"$BB/notes/daily/a.md/part.md"
git -C "$BB" add -A; git -C "$BB" commit -qm folder; git -C "$BB" push -q origin HEAD:main
printf 'hello, file here\n' >"$BA/notes/daily/a.md"; git -C "$BA" commit -qam ch
git_stub_on
{ ( export STUB_GIT_ON=--ignore-unmatch STUB_GIT_DO="killafter $BASHPID"; on a soa_save_main --join >/dev/null 2>&1 ); } 2>/dev/null
git_stub_off
ss 'finish'
t_case 'N11: after a kill in keep-both, soa save finishes (0)'
assert_eq "$T_RC" 0
t_case 'N11: no aside copy (NAME~...) is saved, here or online'
assert_eq "$(git -C "$BA" ls-tree -r --name-only HEAD | grep -c '~')|$(git -C "$ORIGIN" ls-tree -r --name-only main | grep -c '~')" '0|0'
t_case 'N11: and none is left on disk'
assert_eq "$(find "$BA/notes" -name '*~*' | grep -c .)" 0
t_case 'N11: both versions are saved'
assert_eq "$(git -C "$BA" show HEAD:notes/daily/a.md)|$(git -C "$BA" show "HEAD:notes/daily/a (from GitHub, $day).md/part.md")" 'hello, file here|part'

# ---- N5: "Stopped. Everything is back as it was" only when proved -------------------
clash_world
ss --join
ss --join --stop
t_case 'N5: an untouched join stopped: proved, so it is said'
assert_contains "$T_OUT" 'Stopped. Everything is back as it was before soa save --join.'
clash_world
ss --join
printf 'a note written during the join\n' >"$BA/notes/daily/during.md"
ss --join --stop
t_case 'N5: something else changed during the join: never "Everything is back"'
assert_not_contains "$T_OUT" 'Everything is back'
assert_contains "$T_OUT" 'Stopped. The notes in question are back as they were in the last save.'
t_case 'N5: and the other note is left alone'
assert_file "$BA/notes/daily/during.md"
# a put-back that fails is never called a stop: B's new note cannot be removed
clash_world
printf 'B new\n' >"$BB/notes/daily/bnew.md"; git -C "$BB" add -A; git -C "$BB" commit -qm bn; git -C "$BB" push -q origin HEAD:main
ss --join
chmod a-w "$BA/notes/daily"
ss --join --stop
chmod u+w "$BA/notes/daily"
t_case 'N5: the stop that could not put a note back says so, and never "Stopped."'
assert_eq "$T_RC" 1
assert_not_contains "$T_OUT" 'Stopped.'
assert_contains "$T_OUT" 'It could not be put back as it was. Tell the person.'

# ---- N6: the tidy-up never takes a file in use ---------------------------------------
new_world
mkdir -p "$T_TMP/state/a/seen"
printf 'old\n' >"$T_TMP/state/a/seen/11.tmp.12"; touch -d '5 minutes ago' "$T_TMP/state/a/seen/11.tmp.12"
printf 'new\n' >"$T_TMP/state/a/seen/21.tmp.22"
printf 'half\n' >"$BA/.brain.conf.Ab12Cd"; touch -d '5 minutes ago' "$BA/.brain.conf.Ab12Cd"
printf 'in use\n' >"$BA/.brain.conf.Xy34Zw"
printf 'mine\n' >"$BA/.brain.conf.toolong1"; touch -d '5 minutes ago' "$BA/.brain.conf.toolong1"
printf 'mine\n' >"$BA/.brain.conf.ab-cd_"; touch -d '5 minutes ago' "$BA/.brain.conf.ab-cd_"
on a brain_tidy_leftovers "$BA"
t_case 'N6: an old seen record half-written by a kill is removed'
assert_eq "$(test -e "$T_TMP/state/a/seen/11.tmp.12" && echo there)" ''
t_case 'N6: a seen record being written just now is never removed'
assert_file "$T_TMP/state/a/seen/21.tmp.22"
t_case 'N6: an old working copy is removed, one in use is not'
assert_eq "$(test -e "$BA/.brain.conf.Ab12Cd" && echo old)|$(test -e "$BA/.brain.conf.Xy34Zw" && echo new)" '|new'
t_case 'N6: files of nearly the same shape are never touched'
assert_file "$BA/.brain.conf.toolong1"
assert_file "$BA/.brain.conf.ab-cd_"

# ---- the person's own info/attributes is kept once, and said ---------------------
clash_world
mkdir -p "$BA/.git/info"; printf '*.psd binary\n' >"$BA/.git/info/attributes"
ss --join
t_case 'attributes: a copy of the person'"'"'s own file is kept, and the join says where'
k="$(find "$(kept_root)" -name 'attributes' -type f | head -n 1)"
assert_eq "$(cat "$k" 2>/dev/null)" '*.psd binary'
assert_contains "$T_OUT" "Your own .git/info/attributes file was replaced by the launcher's. A copy of yours is kept in ${k%/attributes}"
ss --join --stop
printf '*.psd binary\n*.ai binary\n' >"$BA/.git/info/attributes"
ss --join
t_case 'attributes: only once per brain'
assert_eq "$(find "$(kept_root)" -name 'attributes' -type f | grep -c .)" 1

# ---- no raw tool errors on screen -----------------------------------------------------
clash_world
ss --join
printf 'resolved\n' >"$BA/notes/topics/shared.md"
mkdir -p "$(dirname "$(kept_root)")"; : >"$(kept_root)"
ss --join --stop
t_case 'screen: a kept folder that cannot be made gives the plain line only'
assert_not_contains "$T_OUT" 'mkdir'
assert_contains "$T_OUT" 'Nothing was stopped: a copy of the edited notes could not be kept.'
rm -f "$(kept_root)"

t_finish
