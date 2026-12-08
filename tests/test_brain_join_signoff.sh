#!/usr/bin/env bash
# A22 sign-off round: the latest notes never lose text, and no line claims a
# safety it has not just proved.
#  N0 the recovery line is chosen in one place (an open join is never "put back")
#  N1 a chat's seen point is its own save, before the join that save makes
#  N2 two chats on one note: a three-way check, and the real cause named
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

# ---- N1: the chat's own save brings a line in; its old copy must not drop it -----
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
t_case 'N1: the old copy written back never removes B'"'"'s line from the latest notes'
assert_contains "$(git -C "$BA" show HEAD:notes/topics/shared.md)" 'B wrote this first'
assert_contains "$(online_file notes/topics/shared.md)" 'B wrote this first'
t_case 'N1: and the chat'"'"'s line is saved too (the changes do not overlap: joined, exit 0)'
assert_eq "$T_RC|$(online_file notes/topics/shared.md | tail -n 1)" '0|the chat added this'
t_case 'N1: the note is named as joined automatically'
assert_contains "$T_OUT" $'These notes were changed in both places and joined automatically:\n  notes/topics/shared.md\nRead them again.'
unset SOA_CHAT_ID

# ---- N2: two chats log to the same daily note ------------------------------------
new_world
confirm_place a
SOA_CHAT_ID=101 on a brain_seen_set "$BA"
SOA_CHAT_ID=202 on a brain_seen_set "$BA"
printf 'chat one, first\n' >>"$BA/notes/daily/a.md"
printf 'chat two\n' >>"$BA/notes/daily/a.md"
T_OUT="$(SOA_CHAT_ID=202 on a soa_save_main 'chat two' 2>&1)"; T_RC=$?
t_case 'N2: chat two saves the shared daily note (0)'
assert_eq "$T_RC" 0
printf 'chat one, second\n' >>"$BA/notes/daily/a.md"
T_OUT="$(SOA_CHAT_ID=101 on a soa_save_main 'chat one' 2>&1)"; T_RC=$?
t_case 'N2: chat one'"'"'s note already holds the newer lines: it is saved (0), not refused'
assert_eq "$T_RC" 0
t_case 'N2: every line is in the latest notes'
assert_eq "$(git -C "$BA" show HEAD:notes/daily/a.md | tr '\n' '|')" 'hello|chat one, first|chat two|chat one, second|'
t_case 'N2: no "from GitHub" claim'
assert_not_contains "$T_OUT" 'from GitHub'

# two chats each add a different line at the same place (the end)
new_world
confirm_place a
SOA_CHAT_ID=101 on a brain_seen_set "$BA"
SOA_CHAT_ID=202 on a brain_seen_set "$BA"
printf 'line one\nline two\nline three\nfrom chat two\n' >"$BA/notes/topics/shared.md"
T_OUT="$(SOA_CHAT_ID=202 on a soa_save_main 'two' 2>&1)"
printf 'line one\nline two\nline three\nfrom chat one\n' >"$BA/notes/topics/shared.md"
T_OUT="$(SOA_CHAT_ID=101 on a soa_save_main 'one' 2>&1)"; T_RC=$?
t_case 'N2: two lines added at the same place are both kept (0), the earlier save'"'"'s first'
assert_eq "$T_RC|$(git -C "$BA" show HEAD:notes/topics/shared.md | tr '\n' '|')" '0|line one|line two|line three|from chat two|from chat one|'

# each chat writes its own whole copy; the changes do not overlap
new_world
confirm_place a
SOA_CHAT_ID=101 on a brain_seen_set "$BA"
SOA_CHAT_ID=202 on a brain_seen_set "$BA"
printf 'chat two on top\nline one\nline two\nline three\n' >"$BA/notes/topics/shared.md"
T_OUT="$(SOA_CHAT_ID=202 on a soa_save_main 'two' 2>&1)"
printf 'line one\nline two\nline three\nchat one below\n' >"$BA/notes/topics/shared.md"
T_OUT="$(SOA_CHAT_ID=101 on a soa_save_main 'one' 2>&1)"; T_RC=$?
t_case 'N2: whole copies that do not overlap are joined (0) and both lines saved'
assert_eq "$T_RC|$(git -C "$BA" show HEAD:notes/topics/shared.md | tr '\n' '|')" '0|chat two on top|line one|line two|line three|chat one below|'
t_case 'N2: and the note is named for reading again'
assert_contains "$T_OUT" $'joined automatically:\n  notes/topics/shared.md\nRead them again.'

# a real overlap: the same line changed by two chats
new_world
confirm_place a
SOA_CHAT_ID=101 on a brain_seen_set "$BA"
SOA_CHAT_ID=202 on a brain_seen_set "$BA"
printf 'line one\nline two by chat two\nline three\n' >"$BA/notes/topics/shared.md"
T_OUT="$(SOA_CHAT_ID=202 on a soa_save_main 'two' 2>&1)"
printf 'line one\nline two by chat one\nline three\n' >"$BA/notes/topics/shared.md"
T_OUT="$(SOA_CHAT_ID=101 on a soa_save_main 'one' 2>&1)"; T_RC=$?
t_case 'N2: a real overlap is refused (7) and names the real cause'
assert_eq "$T_RC" 7
assert_contains "$T_OUT" $'Nothing was saved: another chat (or Save my notes) on this computer changed these notes since you last read them:\n  notes/topics/shared.md'
assert_not_contains "$T_OUT" 'from GitHub'
t_case 'N2: the note holds the other side'"'"'s version, never a mix'
assert_eq "$(cat "$BA/notes/topics/shared.md")" "$(git -C "$BA" show HEAD:notes/topics/shared.md)"
t_case 'N2: the chat'"'"'s text is in the kept folder, and the folder is named'
k="$(find "$(kept_root)" -name shared.md | tail -n 1)"
assert_contains "$(cat "$k" 2>/dev/null)" 'line two by chat one'
assert_contains "$T_OUT" "Nothing is lost: your version of each is kept in ${k%/notes/topics/shared.md}"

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
