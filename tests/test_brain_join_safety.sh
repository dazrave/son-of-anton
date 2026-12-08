#!/usr/bin/env bash
# A22 round 2: nothing a person or an AI wrote is thrown away without a copy,
# and "nothing was lost" is only said when it was just proved.
#  B1 --stop keeps copies first   B2 recovery never undoes later edits
#  B3 online files cannot choose how notes join; kinds with no marker lines
#     keep both versions; notes joined line by line are named
#  10 an identical new file is not in the way   7 a chat's stale copy
#  8  guards for the proof, the recovery check and the Ctrl+C shield
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
source "$TESTS_DIR/brain_world.sh"
t_load
ui_init

ss() { T_OUT="$(on a soa_save_main "$@" 2>&1)"; T_RC=$?; }
kept_root() { printf '%s/kept' "$(on a brain_state_home "$BA")"; }

# A and B change the same line of shared.md; A's change is saved, B's is online.
clash_world() {
    new_world
    confirm_place a
    printf 'line one\nline two from B\nline three\n' >"$BB/notes/topics/shared.md"
    git -C "$BB" commit -q -am 'b side' && git -C "$BB" push -q origin HEAD:main
    printf 'line one\nline two from A\nline three\n' >"$BA/notes/topics/shared.md"
    git -C "$BA" commit -q -am 'a side'
}

# ---- B1: --stop keeps a copy of resolved text, and says so first ------------------
clash_world
ss --join
t_case 'B1: --join leaves shared.md marked (6)'
assert_eq "$T_RC" 6
printf 'line one\nline two from A and B, resolved by hand\nline three\n' >"$BA/notes/topics/shared.md"
ss --join --stop
t_case 'B1: --stop works (0)'
assert_eq "$T_RC" 0
kept="$(find "$(kept_root)" -name shared.md -type f 2>/dev/null | head -n 1)"
t_case 'B1: the resolved text is in a kept folder outside the brain'
assert_contains "$(cat "$kept" 2>/dev/null)" 'resolved by hand'
t_case 'B1: the kept folder is private (700)'
assert_eq "$(stat -c %a "${kept%/notes/topics/shared.md}" 2>/dev/null)" 700
t_case 'B1: where the copies are is said BEFORE the stopped line'
assert_eq "$(printf '%s\n' "$T_OUT" | grep -n -e 'are kept in' -e '^Stopped' | cut -d: -f1 | tr '\n' ' ')" '1 2 '
assert_contains "$T_OUT" "kept in ${kept%/notes/topics/shared.md}"
t_case 'B1: the note is back to this computer'"'"'s saved version'
assert_eq "$(sed -n 2p "$BA/notes/topics/shared.md")" 'line two from A'

clash_world
ss --join
printf 'resolved again\n' >"$BA/notes/topics/shared.md"
mkdir -p "$(dirname "$(kept_root)")"; : >"$(kept_root)"
before="$(snap_brain "$BA")"
ss --join --stop
t_case 'B1: when the copy cannot be made, nothing is stopped (1)'
assert_eq "$T_RC" 1
assert_contains "$T_OUT" 'Nothing was stopped: a copy of the edited notes could not be kept.'
t_case 'B1: and nothing changed'
assert_eq "$(snap_brain "$BA")" "$before"
rm -f "$(kept_root)"

# minor 15: an auto-joined note edited during the join does not jam --stop
clash_world
printf 'B daily\n' >"$BB/notes/daily/b.md"; git -C "$BB" add -A; git -C "$BB" commit -qm bd; git -C "$BB" push -q origin HEAD:main
git -C "$BA" fetch -q origin
ss --join
printf 'B daily, edited during the join\n' >"$BA/notes/daily/b.md"
ss --join --stop
t_case '15: --stop works when an auto-joined note was edited during the join'
assert_eq "$T_RC|$(test -e "$BA/.git/MERGE_HEAD" && echo open)|$(test -e "$BA/notes/daily/b.md" && echo there)" '0||'
t_case '15: and the edit is kept'
assert_contains "$(cat "$(find "$(kept_root)" -path '*notes/daily/b.md' | tail -n 1)")" 'edited during the join'

# ---- B2: a hard kill, then a chat resolves the note, then soa save -------------------
clash_world
git_stub_on
{ ( export STUB_GIT_ON=--abort STUB_GIT_DO="stop KILL $BASHPID"; on a soa_save_main 'a' >/dev/null 2>&1 ); } 2>/dev/null
git_stub_off
t_case 'B2: the kill left the join open'
assert_file "$BA/.git/MERGE_HEAD"
printf 'line one\nline two from A and from B\nline three\n' >"$BA/notes/topics/shared.md"
ss 'brought notes together'
t_case 'B2: the AI'"'"'s resolution was NOT undone; it is saved'
assert_eq "$T_RC|$(git -C "$BA" show HEAD:notes/topics/shared.md | sed -n 2p)" '0|line two from A and from B'
t_case 'B2: soa save says the earlier try was cut short and left as it was'
assert_contains "$T_OUT" 'was cut short, and notes were changed since, so I left them as they are.'
t_case 'B2: never "nothing was lost" there'
assert_not_contains "$T_OUT" 'Nothing was lost'
t_case 'B2: and it went online, joined'
assert_eq "$(online_file notes/topics/shared.md | sed -n 2p)" 'line two from A and from B'

clash_world
git_stub_on
{ ( export STUB_GIT_ON=--abort STUB_GIT_DO="stop KILL $BASHPID"; on a soa_save_main 'a' >/dev/null 2>&1 ); } 2>/dev/null
git_stub_off
ss 'again'
t_case 'B2: nothing edited since the kill: soa save says it put everything back'
assert_contains "$T_OUT" 'was cut short. I put everything back as it was.'
t_case 'B2: and then reports the clash (5)'
assert_eq "$T_RC" 5

# 8: the recovery check (a stale launcher marker never undoes another tool's join)
clash_world
git -C "$BA" fetch -q origin
printf '%s\n%s\n' 0000000000000000000000000000000000000000 1111111111111111111111111111111111111111 >"$BA/.git/soa-join-auto"
git -C "$BA" merge -q --no-edit origin/main >/dev/null 2>&1
ss 'x'
t_case '8: a stale launcher marker never undoes a join another tool started'
assert_eq "$T_RC|$(test -e "$BA/.git/MERGE_HEAD" && echo still)" '1|still'
assert_contains "$T_OUT" 'Another tool left a change to the brain half finished'
git -C "$BA" merge --abort

# 8: the proof: if the undo leaves anything different, "nothing was lost" is never said
clash_world
git_stub_on
before="$(snap_brain "$BA")"
out="$(STUB_GIT_ON=--abort STUB_GIT_DO="after $BA/notes/daily/a.md" on a brain_update_at_launch 2>&1)"
git_stub_off
t_case '8: when something changed after all, it says something went wrong'
assert_contains "$out" 'Something went wrong while bringing your notes together.'
assert_not_contains "$out" 'Nothing was lost'

# 8: the Ctrl+C shield: Ctrl+C to the whole window never stops git half way
new_world
plain_send b notes/daily/other.md 'B other'
printf 'A own\n' >"$BA/notes/daily/own.md"; git -C "$BA" add -A; git -C "$BA" commit -q -m own
git_stub_on
: >"$T_TMP/stubgit.log"
# The launcher runs in its own window group with Ctrl+C at its default (as
# in a terminal); Ctrl+C then goes to the whole group.
printf '%s\n' 'source "$SOA_ROOT/lib/load.sh"; soa_load_libs; ui_init; brain_update_at_launch' \
    | t_stub_in "$T_TMP" launch-once
set -m
( export STUB_GIT_ON=--no-ff STUB_GIT_DO='sleep 2' STUB_GIT_LOG="$T_TMP/stubgit.log" SOA_ROOT
  SOA_CONFIG_DIR="$T_TMP/cfg/a" SOA_STATE_DIR="$T_TMP/state/a" t_sigint_default bash "$T_TMP/launch-once" >/dev/null 2>&1 ) & grp=$!
set +m
t_wait_for grep -q no-ff "$T_TMP/stubgit.log"
kill -INT -- "-$grp" 2>/dev/null
wait "$grp" 2>/dev/null
t_wait_for test ! -e "$BA/.git/index.lock"
git_stub_off
t_case '8: Ctrl+C to the whole window during a join: git finished, the join is whole'
assert_eq "$(test -e "$BA/.git/MERGE_HEAD" && echo half)|$(git -C "$BA" rev-list --parents -n1 HEAD | wc -w | tr -d ' ')" '|3'

# ---- B3: online rules cannot choose how notes are joined ---------------------------
# (the rule arrives first and is brought in, then the same line changes on both sides)
new_world
confirm_place a
printf '* merge=union\n' >"$BB/.gitattributes"
git -C "$BB" add .gitattributes; git -C "$BB" commit -qm attrs; git -C "$BB" push -q origin HEAD:main
on a brain_update_at_launch >/dev/null 2>&1
t_case 'B3: (set-up) the online rule file is here now'
assert_file "$BA/.gitattributes"
printf 'line one\nline two from B\nline three\n' >"$BB/notes/topics/shared.md"
git -C "$BB" commit -qam 'b side'; git -C "$BB" push -q origin HEAD:main
printf 'line one\nline two from A\nline three\n' >"$BA/notes/topics/shared.md"
ss 'a'
t_case 'B3: a ".gitattributes * merge=union" from GitHub does not join the clash silently (5)'
assert_eq "$T_RC" 5
t_case 'B3: and the launcher wrote its own rules in the git folder'
assert_contains "$(cat "$BA/.git/info/attributes" 2>/dev/null)" '* merge=text conflict-marker-size=7 -working-tree-encoding'

# not text: both kept, side by side
day="$(date +%Y-%m-%d)"
new_world
confirm_place a
printf '\0B' >"$BB/notes/topics/pic.dat"; git -C "$BB" add -A; git -C "$BB" commit -qm b; git -C "$BB" push -q origin HEAD:main
git -C "$BA" pull -q --no-rebase origin main 2>/dev/null
printf '\0B2' >"$BB/notes/topics/pic.dat"; git -C "$BB" commit -qam b2; git -C "$BB" push -q origin HEAD:main
printf '\0A2' >"$BA/notes/topics/pic.dat"; git -C "$BA" commit -qam a2
ss --join
t_case 'B3: not text: --join keeps both and has nothing to edit by hand (0)'
assert_eq "$T_RC" 0
assert_contains "$T_OUT" 'Some notes could not be joined line by line, so both versions were kept:'
assert_contains "$T_OUT" "notes/topics/pic.dat: changed in both places, and it cannot be joined line by line. This computer's version stays as notes/topics/pic.dat, and GitHub's version is now notes/topics/pic (from GitHub, $day).dat"
t_case 'B3: not text: never told to look for marker lines'
assert_not_contains "$T_OUT" '<<<<<<<'
t_case 'B3: not text: this computer'"'"'s version under its name, GitHub'"'"'s beside it'
assert_eq "$(od -An -c "$BA/notes/topics/pic.dat" | tr -d ' ')|$(od -An -c "$BA/notes/topics/pic (from GitHub, $day).dat" | tr -d ' ')" '\0A2|\0B2'
ss 'brought notes together'
t_case 'B3: not text: soa save then finishes and sends both'
assert_eq "$T_RC|$(online_file "notes/topics/pic (from GitHub, $day).dat" | od -An -c | tr -d ' ')" '0|\0B2'

# removed online, changed here
new_world
confirm_place a
git -C "$BB" rm -q notes/daily/a.md; git -C "$BB" commit -qm rm; git -C "$BB" push -q origin HEAD:main
printf 'hello, changed here\n' >"$BA/notes/daily/a.md"; git -C "$BA" commit -qam ch
ss --join
t_case 'B3: removed online, changed here: it stays, and the result says so'
assert_contains "$T_RC|$T_OUT" '0|'
assert_contains "$T_OUT" 'notes/daily/a.md: removed on GitHub but changed here. It stays here as it is.'
assert_eq "$(cat "$BA/notes/daily/a.md")" 'hello, changed here'

# removed here, changed online
new_world
confirm_place a
printf 'hello, changed online\n' >"$BB/notes/daily/a.md"; git -C "$BB" commit -qam ch; git -C "$BB" push -q origin HEAD:main
git -C "$BA" rm -q notes/daily/a.md; git -C "$BA" commit -qm rm
ss --join
t_case 'B3: removed here, changed online: GitHub'"'"'s version comes back beside'
assert_contains "$T_OUT" "notes/daily/a.md: removed here but changed on GitHub. GitHub's version is now notes/daily/a (from GitHub, $day).md"
assert_eq "$(cat "$BA/notes/daily/a (from GitHub, $day).md")|$(test -e "$BA/notes/daily/a.md" && echo back)" 'hello, changed online|'

# a note on one side, a folder on the other
new_world
confirm_place a
git -C "$BB" rm -q notes/daily/a.md; mkdir -p "$BB/notes/daily/a.md"; printf 'part\n' >"$BB/notes/daily/a.md/part.md"
git -C "$BB" add -A; git -C "$BB" commit -qm folder; git -C "$BB" push -q origin HEAD:main
printf 'hello, file here\n' >"$BA/notes/daily/a.md"; git -C "$BA" commit -qam ch
ss --join
t_case 'B3: a note here, a folder online: both kept'
assert_contains "$T_OUT" "notes/daily/a.md: a note on one side and a folder on the other. This computer's version stays as notes/daily/a.md, and GitHub's version is now notes/daily/a (from GitHub, $day).md"
assert_eq "$(cat "$BA/notes/daily/a.md")|$(cat "$BA/notes/daily/a (from GitHub, $day).md/part.md")" 'hello, file here|part'
ss 'both'
t_case 'B3: and soa save finishes it'
assert_eq "$T_RC|$(test -e "$BA/.git/MERGE_HEAD" && echo open)" '0|'

# changed on both sides, different lines: joined, and named
new_world
confirm_place a
printf 'line one from B\nline two\nline three\n' >"$BB/notes/topics/shared.md"; git -C "$BB" commit -qam b; git -C "$BB" push -q origin HEAD:main
printf 'line one\nline two\nline three from A\n' >"$BA/notes/topics/shared.md"
ss 'a'
t_case 'B3: notes joined line by line are named, with "read them again"'
assert_contains "$T_OUT" $'These notes were changed in both places and joined automatically:\n  notes/topics/shared.md\nRead them again.'

# ---- 10: the same new file on both computers ------------------------------------------
new_world
confirm_place a
plain_send b notes/daily/start.md 'starter'
printf 'starter\n' >"$BA/notes/daily/start.md"
printf 'mine\n' >"$BA/notes/daily/mine.md"; git -C "$BA" add notes/daily/mine.md; git -C "$BA" commit -qm mine
out="$(on a brain_update_at_launch 2>&1)"
t_case '10: an identical new file is not in the way'
assert_contains "$out" 'joined with 1 of yours'
assert_not_contains "$out" 'not saved yet'
assert_eq "$(cat "$BA/notes/daily/start.md")" starter
new_world
plain_send b notes/daily/start.md 'starter'
printf 'different\n' >"$BA/notes/daily/start.md"
out="$(on a brain_update_at_launch 2>&1)"
t_case '10: a different one still stops, named'
assert_contains "$out" 'GitHub has newer versions of notes you have not saved yet'
assert_eq "$(cat "$BA/notes/daily/start.md")" different

# ---- 7: a chat writes its stale copy back over a joined note ---------------------------
new_world
confirm_place a
export SOA_CHAT_ID=4242
on a brain_seen_set "$BA"
plain_send b notes/topics/shared.md $'line one\nline two\nline three\nB added this'
SOA_CHAT_ID=777 on a soa_save_main 'other chat' >/dev/null 2>&1
printf 'line one\nline two\nline three, changed by chat one\n' >"$BA/notes/topics/shared.md"
ss 'stale'
t_case '7: the stale copy is refused once (7)'
assert_eq "$T_RC" 7
assert_contains "$T_OUT" $'Nothing was saved: these notes were updated from GitHub since you last read them:\n  notes/topics/shared.md'
assert_contains "$T_OUT" 'Read them again, put your change back in, then run soa save again.'
t_case '7: the chat'"'"'s copy is kept, and said so'
assert_contains "$T_OUT" 'Nothing is lost: your version of each is kept in'
assert_contains "$(cat "$(find "$(kept_root)" -name shared.md | tail -n 1)")" 'changed by chat one'
t_case '7: the newer version is back in the file, for the chat to read'
assert_contains "$(cat "$BA/notes/topics/shared.md")" 'B added this'
printf 'line one\nline two\nline three\nB added this\nchat one added this\n' >"$BA/notes/topics/shared.md"
ss 'redone'
t_case '7: the next soa save goes through, keeping both'
assert_eq "$T_RC|$(online_file notes/topics/shared.md | tail -n 2 | tr '\n' ' ')" '0|B added this chat one added this '
unset SOA_CHAT_ID
printf 'no chat\n' >>"$BA/notes/topics/shared.md"
ss 'no id'
t_case '7: with no chat id the check is skipped'
assert_eq "$T_RC" 0

# ---- three chats at once: each "Sent N" counts only what it really sent -------------
new_world
confirm_place a
for n in 1 2 3; do printf 'chat %s\n' "$n" >"$BA/notes/daily/chat$n.md"; done
for n in 1 2 3; do ( on a soa_save_main "chat $n" >"$T_TMP/c$n.out" 2>&1 ) & done
wait
sent=0
for n in 1 2 3; do
    k="$(sed -n 's/.*Sent \([0-9]*\) save(s).*/\1/p' "$T_TMP/c$n.out")"
    sent=$((sent + ${k:-0}))
done
t_case 'three at once: the "Sent N" numbers add up to the saves that reached GitHub'
assert_eq "$sent" "$(( $(git -C "$ORIGIN" rev-list --count main) - 1 ))"

# ---- leftovers from a kill are cleaned at the next run --------------------------------
new_world
printf 'half\n' >"$BA/.brain.conf.Ab12Cd"
mkdir -p "$BA/.git/soa-conf.Zz98Yy"; : >"$BA/.git/soa-conf.Zz98Yy/index"
touch -d '5 minutes ago' "$BA/.brain.conf.Ab12Cd" "$BA/.git/soa-conf.Zz98Yy"
printf 'mine\n' >"$BA/.brain.conf.notes-of-mine"
printf 'x\n' >"$BA/notes/daily/x.md"
ss 'x'
t_case 'leftovers: the working copy and the private index a kill left are gone'
assert_eq "$(test -e "$BA/.brain.conf.Ab12Cd" && echo conf)$(test -e "$BA/.git/soa-conf.Zz98Yy" && echo idx)" ''
t_case 'leftovers: a file of another shape is never touched'
assert_file "$BA/.brain.conf.notes-of-mine"

# ---- hostile numbers from the environment run nothing -----------------------------
new_world
confirm_place a
printf 'n\n' >"$BA/notes/daily/n.md"
T_OUT="$(SOA_NET_TIMEOUT="a[\$(touch $T_TMP/pwned1)]" SOA_SAVE_LOCK_WAIT="a[\$(touch $T_TMP/pwned2)]" \
    SOA_BRAIN_LOCK_WAIT="a[\$(touch $T_TMP/pwned3)]" on a soa_save_main 'n' 2>&1)"; T_RC=$?
t_case 'numbers: hostile SOA_NET_TIMEOUT / SOA_SAVE_LOCK_WAIT / SOA_BRAIN_LOCK_WAIT run nothing'
assert_eq "$(find "$T_TMP" -maxdepth 1 -name '*pwned*' | wc -l)" 0
t_case 'numbers: and the defaults are used (the save is sent)'
assert_eq "$T_RC|$(online_file notes/daily/n.md)" '0|n'
t_case 'numbers: soa_net_secs falls back to 20 for anything but a plain number'
assert_eq "$(SOA_NET_TIMEOUT='9 * 9' soa_net_secs 3)|$(SOA_NET_TIMEOUT=7 soa_net_secs 3)" '60|21'

# ---- 8: soa save's own guards -----------------------------------------------------
new_world
confirm_place a
printf 'my password = hunter2hunter2\n' >"$BA/notes/daily/s.md"
git -C "$BA" add -A; git -C "$BA" commit -qm 'saved by another tool'
printf 'fine\n' >"$BA/notes/daily/fine.md"
ss 'fine'
t_case '8: private text in a save waiting to go: status 4, nothing sent'
assert_eq "$T_RC|$(online_file notes/daily/s.md)" '4|'
assert_contains "$T_OUT" 'something waiting to go looks private'

clash_world
ss --join
ss 'not edited yet'
t_case '8: soa save while marker lines are left: status 6, nothing saved'
assert_eq "$T_RC|$(test -e "$BA/.git/MERGE_HEAD" && echo open)" '6|open'
assert_contains "$T_OUT" 'Nothing was saved: these notes still have the marker lines in them:'

t_finish
