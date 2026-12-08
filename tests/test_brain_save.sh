#!/usr/bin/env bash
# Save my notes now (lane 2b, cases 14-16 and the safety rules around them).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_NET_TIMEOUT=3
t_load
ui_init

ORIGIN="$T_TMP/origin.git"
BR="$HOME/Work/my brain"
OTHER="$T_TMP/other"

new_world() {
    rm -rf "$ORIGIN" "$BR" "$OTHER"
    git init -q --bare "$ORIGIN"; git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
    git clone -q "$ORIGIN" "$OTHER" 2>/dev/null
    git -C "$OTHER" symbolic-ref HEAD refs/heads/main
    mkdir -p "$OTHER/notes/daily" "$OTHER/code"
    printf 'one\n' >"$OTHER/notes/daily/a.md"
    printf 'code\n' >"$OTHER/code/app.txt"
    git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m first && git -C "$OTHER" push -q -u origin main
    git clone -q "$ORIGIN" "$BR" 2>/dev/null
    config_set BRAIN_DIR "$BR"
}
count() { git -C "$BR" rev-list --count HEAD; }
files_in_head() { git -C "$BR" show --name-only --format= HEAD; }
save() { printf '%b' "$1" | brain_save_notes; }

new_world
printf 'two\n' >"$BR/notes/daily/a.md"
printf 'new\n' >"$BR/notes/daily/b.md"
printf 'changed code\n' >"$BR/code/app.txt"
before="$(count)"
t_case 'save: shows the exact files'
out="$(save 'yn')"
assert_contains "$out" 'notes/daily/b.md'
t_case 'save: lists changed existing files too'
assert_contains "$out" 'notes/daily/a.md'
t_case 'save: files outside the note folders are not offered, only named as not saved'
assert_contains "$out" $'1 other file(s) in this brain are not notes, so they were not saved:\n    code/app.txt'
t_case 'save: makes one commit'
assert_eq "$(count)" "$((before + 1))"
t_case 'save: the commit holds only the note files'
assert_eq "$(files_in_head | sort | tr '\n' ' ')" 'notes/daily/a.md notes/daily/b.md '
t_case 'save: other changes stay as they were, not staged'
assert_eq "$(git -C "$BR" status --porcelain)" ' M code/app.txt'
t_case 'save: a plain tick says what was saved'
assert_contains "$out" 'Saved 2 file(s)'

t_case 'save: answering no to the list saves nothing'
printf 'more\n' >"$BR/notes/daily/c.md"
before="$(count)"
save 'n' >/dev/null
assert_eq "$(count)" "$before"

t_case 'nothing: with nothing new it says so'
git -C "$BR" add notes/daily/c.md && git -C "$BR" commit -q -m c
assert_contains "$(save 'n')" 'Nothing new to save'

# ---- A1: staged work outside the notes ----
new_world
printf 'staged code\n' >"$BR/code/app.txt"
git -C "$BR" add code/app.txt
printf 'note\n' >"$BR/notes/daily/n.md"
before="$(count)"
out="$(save 'yn')"
t_case 'staged: refuses with a plain explanation'
assert_contains "$out" 'already lined up to be saved'
t_case 'staged: names the file it did not touch'
assert_contains "$out" 'code/app.txt'
t_case 'staged: no commit was made'
assert_eq "$(count)" "$before"
t_case 'staged: the staged change survives untouched'
assert_eq "$(git -C "$BR" diff --cached --name-status)" "$(printf 'M\tcode/app.txt')"
t_case 'staged: and its content is intact'
assert_eq "$(git -C "$BR" show :code/app.txt)" 'staged code'
t_case 'staged: the note file was not staged by the refusal'
assert_eq "$(git -C "$BR" status --porcelain notes)" '?? notes/daily/n.md'
t_case 'staged: a staged deletion outside the notes also refuses'
git -C "$BR" reset -q code/app.txt
git -C "$BR" rm -q -f code/app.txt
assert_contains "$(save 'yn')" 'already lined up'

# ---- file choice ----
new_world
printf 'ig\n' >"$BR/notes/daily/skip.tmp"
printf '*.tmp\n' >"$BR/.gitignore"
git -C "$BR" add .gitignore && git -C "$BR" commit -q -m ig
printf 'password: hunter22x\n' >"$BR/notes/daily/pw.md"
printf 'my password: <your password>\n' >"$BR/notes/daily/placeholder.md"
printf 'token = ghp_abcdefghijklmnopqrstuvwxyz\n' >"$BR/notes/daily/tok.md"
printf 'key sk-xxxxxxxxxxxxxxxxxxxxxxxx\n' >"$BR/notes/daily/sk.md"
printf 'api_key=/etc/keys/file\n' >"$BR/notes/daily/path.md"
printf 'PASSWORD: Sup3rSecret\n' >"$BR/notes/daily/upper.md"
printf 'X=1\n' >"$BR/notes/daily/.env.local"
printf 'x\n' >"$BR/notes/daily/server.pem"
printf 'x\n' >"$BR/notes/daily/my-credentials.txt"
printf -- '-----BEGIN RSA PRIVATE KEY-----\n' >"$BR/notes/daily/privkey.md"
printf 'fine\n' >"$BR/notes/daily/fine.md"
out="$(save 'yn')"
head_files="$(files_in_head | sort | tr '\n' ' ')"
t_case 'files: git-ignored files are skipped'
assert_not_contains "$head_files" 'skip.tmp'
t_case 'files: ignored files are not even listed'
assert_not_contains "$out" 'skip.tmp'
for f in pw.md tok.md upper.md .env.local server.pem my-credentials.txt privkey.md; do
    t_case "files: $f is left out"
    assert_not_contains "$head_files" "$f"
done
t_case 'files: the left-out files are named to the user'
assert_contains "$out" 'look private'
t_case 'files: placeholders and paths are not secrets'
assert_contains "$head_files" 'placeholder.md'
t_case 'files: a placeholder key (xxx) is saved'
assert_contains "$head_files" 'sk.md'
t_case 'files: a path as the value is saved'
assert_contains "$head_files" 'path.md'
t_case 'files: ordinary notes are saved'
assert_contains "$head_files" 'fine.md'
t_case 'files: left-out files are still on disk'
assert_file "$BR/notes/daily/pw.md"

# ---- odd file names ----
new_world
odd="notes/daily/it's \"a\" \\ [b] *.md"
printf 'odd\n' >"$BR/$odd"
printf 'other\n' >"$BR/notes/daily/zzz.md"
before="$(count)"
save 'yn' >/dev/null
t_case 'names: spaces, quotes, backslashes and glob characters work'
assert_eq "$(git -C "$BR" ls-tree -r -z --name-only HEAD | tr '\0' '\n' | grep -cxF "$odd")" 1
t_case 'names: the other file went in the same commit'
assert_eq "$(count)" "$((before + 1))"

# ---- sending ----
new_world
printf 'two\n' >"$BR/notes/daily/s.md"
out="$(save 'yn')"
t_case 'send: shows where it will go'
assert_contains "$out" "$ORIGIN"
t_case 'send: shows how many updates'
assert_contains "$out" 'Send 1 save(s)'
t_case 'send: answering no keeps GitHub unchanged'
assert_eq "$(git -C "$ORIGIN" rev-list --count main)" 1
t_case 'send: the unsent commit is remembered, not lost'
assert_eq "$(git -C "$BR" rev-list --count '@{u}..HEAD')" 1

printf 'three\n' >"$BR/notes/daily/s2.md"
out="$(save 'yy')"
t_case 'send: answering yes sends everything saved'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"
t_case 'send: counts every unsent commit'
assert_contains "$out" 'Send everything listed above (2 save(s))'

t_case 'send: the address hides a password'
git -C "$BR" remote set-url origin "https://user:s3cretpw@example.invalid/x.git"
printf 'q\n' >"$BR/notes/daily/q.md"
out="$(save 'yn')"
assert_not_contains "$out" 's3cretpw'
git -C "$BR" remote set-url origin "$ORIGIN"

t_case 'send: GitHub ahead of us is brought together first, then sent, never forced (A22)'
new_world
printf 'remote\n' >"$OTHER/notes/daily/r.md"
git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m r && git -C "$OTHER" push -q origin main
remote_head="$(git -C "$ORIGIN" rev-parse main)"
printf 'local\n' >"$BR/notes/daily/l.md"
out="$(save 'yy')"
assert_contains "$out" 'joined with 1 of yours'
t_case 'send: GitHub kept what it had, and got ours on top (no history rewritten)'
git -C "$ORIGIN" merge-base --is-ancestor "$remote_head" main && assert_eq "$(git -C "$ORIGIN" show main:notes/daily/l.md)" local || t_bad 'GitHub lost its save' 

t_case 'send: offline is a plain message, notes stay saved'
new_world
printf 'x\n' >"$BR/notes/daily/o.md"
mv "$ORIGIN" "$ORIGIN.away"
out="$(save 'yy')"
mv "$ORIGIN.away" "$ORIGIN"
assert_contains "$out" 'safe on this computer'
t_case 'send: offline still made the local save'
assert_eq "$(git -C "$BR" log -1 --format=%s | cut -c1-10)" 'Save notes'

t_case 'send: no remote says it is kept on this computer'
new_world
git -C "$BR" remote remove origin
printf 'x\n' >"$BR/notes/daily/o.md"
assert_contains "$(save 'y')" 'this computer only'

t_case 'send: a first send with no upstream sets it up'
new_world
git -C "$BR" branch --unset-upstream
printf 'x\n' >"$BR/notes/daily/o.md"
save 'yy' >/dev/null
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"

# ---- refusals ----
t_case 'refuse: a half-finished merge'
new_world
printf '%s\n' "$(git -C "$BR" rev-parse HEAD)" >"$BR/.git/MERGE_HEAD"
printf 'x\n' >"$BR/notes/daily/m.md"
out="$(save 'yn')"
assert_contains "$out" 'never finished'
rm -f "$BR/.git/MERGE_HEAD"

t_case 'refuse: not a git folder'
rm -rf "$BR"; mkdir -p "$BR"
save 'y' >/dev/null; assert_rc $? 1
t_case 'refuse: not a git folder explains in plain words'
assert_contains "$(save 'y')" 'not ready for saving'

t_case 'unsafe: a note folder that is a link out is left alone'
new_world
mkdir -p "$T_TMP/outside"
ln -s "$T_TMP/outside" "$BR/devices"
printf 'x\n' >"$T_TMP/outside/leak.md"
printf 'x\n' >"$BR/notes/daily/ok.md"
out="$(save 'yn')"
assert_contains "$out" 'points outside your brain'
t_case 'unsafe: nothing outside the brain was changed'
assert_eq "$(ls "$T_TMP/outside")" 'leak.md'
t_case 'unsafe: the safe folders were still saved'
assert_eq "$(files_in_head | tr '\n' ' ')" 'notes/daily/ok.md '

t_case 'first: saving works in a brand-new brain with no history'
rm -rf "$BR"; git init -q "$BR"; git -C "$BR" symbolic-ref HEAD refs/heads/main
mkdir -p "$BR/notes/daily"; printf 'x\n' >"$BR/notes/daily/first.md"
save 'y' >/dev/null
assert_eq "$(git -C "$BR" ls-tree -r --name-only HEAD 2>/dev/null)" 'notes/daily/first.md'


# ---- confirmation hook: lets a test change things while "the person decides" ----
eval "$(declare -f ui_confirm | sed '1s/^ui_confirm/real_ui_confirm/')"
CONFIRM_HOOK=''
ui_confirm() { [ -n "$CONFIRM_HOOK" ] && "$CONFIRM_HOOK" "$1"; real_ui_confirm "$@"; }
save_hooked() { CONFIRM_HOOK="$1"; printf '%b' "$2" | brain_save_notes; CONFIRM_HOOK=''; }

# ---- an AI working in the brain ----
new_world
printf 'n\n' >"$BR/notes/daily/ai.md"
sleep 30 & holder=$!
chat_register "$holder" "$BR" claude
before="$(count)"
out="$(save 'yn')"
t_case 'active: saving works while an AI works in the brain (A22)'
assert_contains "$out" 'Saved 1 file(s)'
t_case 'active: and the note was saved'
assert_eq "$(count)" "$((before + 1))"
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
rm -rf "$(state_dir)/running"
t_case 'active: once it has finished, saving works'
save 'yn' >/dev/null
assert_eq "$(count)" "$((before + 1))"

# ---- what is approved is what is saved ----
new_world
printf 'v1\n' >"$BR/notes/daily/live.md"
change_note() { [ -f "$T_TMP/changed" ] || { printf 'v2\n' >"$BR/notes/daily/live.md"; : >"$T_TMP/changed"; }; }
rm -f "$T_TMP/changed"
out="$(save_hooked change_note 'yyn')"
t_case 'changed: a note edited while deciding restarts the question'
assert_contains "$out" 'changed while you were deciding'
t_case 'changed: the new content is what was saved'
assert_eq "$(git -C "$BR" show HEAD:notes/daily/live.md)" v2

new_world
printf 'fine\n' >"$BR/notes/daily/late.md"
add_secret() { [ -f "$T_TMP/added" ] || { printf 'password: hunter22x\n' >>"$BR/notes/daily/late.md"; : >"$T_TMP/added"; }; }
rm -f "$T_TMP/added"
before="$(count)"
out="$(save_hooked add_secret 'yyn')"
t_case 'changed: a secret added after approval is not saved'
assert_eq "$(git -C "$BR" ls-tree -r --name-only HEAD | grep -c late.md)" 0
t_case 'changed: the person is told it looks private'
assert_contains "$out" 'look private'

# a note that keeps changing gives up rather than saving something unseen
new_world
printf 'a\n' >"$BR/notes/daily/busy.md"
keep_changing() { printf '%s\n' "$RANDOM$RANDOM" >"$BR/notes/daily/busy.md"; }
before="$(count)"
out="$(save_hooked keep_changing 'yyyyyy')"
t_case 'changed: notes that keep changing are never saved unseen'
assert_eq "$(count)" "$before"
t_case 'changed: and the person is told to try again'
assert_contains "$out" 'kept changing'

# ---- the send is exactly what was reviewed ----
new_world
printf 'reviewed\n' >"$BR/notes/daily/rev.md"
advance_head() {
    case "$1" in Send*) ;; *) return 0 ;; esac
    git -C "$BR" rev-parse HEAD >"$T_TMP/reviewed"
    printf 'late\n' >"$BR/notes/daily/after.md"
    git -C "$BR" add notes/daily/after.md && git -C "$BR" commit -q -m late
}
save_hooked advance_head 'yy' >/dev/null
t_case 'exact: only the reviewed save is sent when HEAD moves meanwhile'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(cat "$T_TMP/reviewed")"
t_case 'exact: the later save was not sent'
[ "$(git -C "$ORIGIN" rev-parse main)" != "$(git -C "$BR" rev-parse HEAD)" ] && t_ok || t_bad 'sent too much'

new_world
LOCKFILE="$(state_dir)/locks/brain.lock"
mkdir -p "$(dirname "$LOCKFILE")"
printf '#!/bin/sh\n( flock -n 9 && echo free || echo held ) 9>>"%s" >"%s"\n' "$LOCKFILE" "$T_TMP/lockstate" >"$ORIGIN/hooks/pre-receive"
chmod +x "$ORIGIN/hooks/pre-receive"
printf 'x\n' >"$BR/notes/daily/l.md"
save 'yy' >/dev/null
t_case 'exact: the send happens WITHOUT the brain lock (review 2 D9: a chat may start meanwhile)'
assert_eq "$(cat "$T_TMP/lockstate" 2>/dev/null)" free

new_world
printf 'x\n' >"$BR/notes/daily/moved.md"
move_dest() { case "$1" in Send*) git -C "$BR" config remote.origin.pushurl "$T_TMP/other-place.git" ;; esac; }
git init -q --bare "$T_TMP/other-place.git"
out="$(save_hooked move_dest 'yy')"
t_case 'dest: an address changed while deciding stops the send'
assert_contains "$out" 'address changed while you were deciding'
t_case 'dest: and nothing was sent to either place'
assert_eq "$(git -C "$ORIGIN" rev-list --count main)|$(git -C "$T_TMP/other-place.git" for-each-ref | wc -l | tr -d ' ')" '1|0'

# ---- the real destination ----
new_world
git clone -q --bare "$ORIGIN" "$T_TMP/pushdest.git"
git -C "$T_TMP/pushdest.git" branch extra main
git init -q --bare "$T_TMP/evil.git"
git -C "$BR" remote add evil "$T_TMP/evil.git"
git -C "$BR" config remote.origin.pushurl "$T_TMP/pushdest.git"
git -C "$BR" config remote.pushDefault evil
git -C "$BR" config branch.main.pushRemote evil
git -C "$BR" config push.default matching
git -C "$BR" config remote.origin.mirror true
git -C "$BR" config push.followTags true
git -C "$BR" tag -a v1 -m v1
printf 'x\n' >"$BR/notes/daily/dest.md"
out="$(save 'yy')"
t_case 'dest: the address shown is the real push address'
assert_contains "$out" "$T_TMP/pushdest.git"
t_case 'dest: the save arrived there'
assert_eq "$(git -C "$T_TMP/pushdest.git" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"
t_case 'dest: nothing went to the other configured places'
assert_eq "$(git -C "$T_TMP/evil.git" for-each-ref | wc -l | tr -d ' ')" 0
t_case 'dest: mirror mode did not delete other branches online'
assert_eq "$(git -C "$T_TMP/pushdest.git" rev-parse --verify -q extra >/dev/null && echo kept)" kept
t_case 'dest: tags are not sent along'
assert_eq "$(git -C "$T_TMP/pushdest.git" tag | wc -l | tr -d ' ')" 0

# ---- earlier saves travel only in plain sight ----
new_world
printf 'old\n' >"$BR/notes/daily/old.md"; printf 'oldcode\n' >"$BR/code/old.txt"
git -C "$BR" add -A && git -C "$BR" commit -q -m 'older save'
printf 'today\n' >"$BR/notes/daily/today.md"
remote_before="$(git -C "$ORIGIN" rev-parse main)"
out="$(save 'y\n')"
t_case 'earlier: the earlier saves are listed in plain words'
assert_contains "$out" 'These earlier saves will be sent too'
t_case 'earlier: with their files, even outside the notes'
assert_contains "$out" 'code/old.txt'
t_case 'earlier: Enter alone does not send them'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$remote_before"
t_case 'earlier: a clear yes sends them'
save 'y' >/dev/null; printf 'again\n' >"$BR/notes/daily/again.md"
save 'yy' >/dev/null
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"

new_world
printf 'password: hunter22x\n' >"$BR/notes/daily/leak.md"
git -C "$BR" add -f notes/daily/leak.md && git -C "$BR" commit -q -m 'oops'
git -C "$BR" rm -q notes/daily/leak.md && git -C "$BR" commit -q -m 'removed it'
printf 'today\n' >"$BR/notes/daily/today.md"
remote_before="$(git -C "$ORIGIN" rev-parse main)"
out="$(save 'yy')"
t_case 'outgoing: a secret in an earlier save (deleted later) stops the send'
assert_contains "$out" 'nothing was sent'
t_case 'outgoing: the file is named'
assert_contains "$out" 'notes/daily/leak.md'
t_case 'outgoing: nothing reached GitHub'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$remote_before"

new_world
printf 'old\n' >"$BR/notes/daily/old.md"
git -C "$BR" add -A && git -C "$BR" commit -q -m 'older save'
out="$(save 'n')"
t_case 'earlier: with nothing new to save, the earlier saves are still reviewed'
assert_contains "$out" 'Nothing new to save'
t_case 'earlier: and listed'
assert_contains "$out" 'notes/daily/old.md'

t_case 'failure: a send that did not happen is not reported as success'
new_world
printf 'x\n' >"$BR/notes/daily/o.md"
mv "$ORIGIN" "$ORIGIN.away"
printf 'yy' | brain_save_notes >/dev/null
rc=$?
mv "$ORIGIN.away" "$ORIGIN"
assert_rc "$rc" 1

# ---- no upstream: a specific destination ----
new_world
git -C "$BR" checkout -q -b feature
printf 'f\n' >"$BR/notes/daily/f.md"
out="$(save 'yn')"
t_case 'upstream: a branch that is not online yet says so'
assert_contains "$out" 'is not there yet'
t_case 'upstream: it is not reported as already sent'
assert_not_contains "$out" 'Everything is already at'
t_case 'upstream: the destination is shown with its branch'
assert_contains "$out" '(branch feature)'
save 'y' >/dev/null
printf 'g\n' >"$BR/notes/daily/g.md"
save 'yy' >/dev/null
t_case 'upstream: a yes makes the branch online'
assert_eq "$(git -C "$ORIGIN" rev-parse feature 2>/dev/null)" "$(git -C "$BR" rev-parse HEAD)"
t_case 'upstream: and remembers where it went'
assert_eq "$(git -C "$BR" rev-parse --abbrev-ref 'feature@{u}' 2>/dev/null)" 'origin/feature'

new_world
git init -q --bare "$T_TMP/second.git"
git -C "$BR" remote add second "$T_TMP/second.git"
git -C "$BR" checkout -q -b elsewhere
printf 'e\n' >"$BR/notes/daily/e.md"
out="$(save 'y2y')"
t_case 'upstream: with several GitHub copies the person chooses one'
assert_contains "$out" 'Which GitHub copy'
t_case 'upstream: the chosen copy gets the save'
assert_eq "$(git -C "$T_TMP/second.git" rev-parse elsewhere 2>/dev/null)" "$(git -C "$BR" rev-parse HEAD)"
t_case 'upstream: the other copy gets nothing'
assert_eq "$(git -C "$ORIGIN" rev-parse --verify -q elsewhere >/dev/null && echo got)" ''

# ---- renames ----
new_world
git -C "$BR" mv notes/daily/a.md notes/daily/a2.md
before="$(count)"
save 'yn' >/dev/null
t_case 'rename: both halves are saved'
assert_eq "$(git -C "$BR" ls-tree -r --name-only HEAD | grep -c 'notes/daily/a')" 1
t_case 'rename: the new name is in, the old one is out'
assert_eq "$(git -C "$BR" ls-tree -r --name-only HEAD | grep 'notes/daily/a')" 'notes/daily/a2.md'
t_case 'rename: nothing is left half done'
assert_eq "$(git -C "$BR" status --porcelain)" ''

new_world
git -C "$BR" mv notes/daily/a.md notes/daily/b.md
printf 'password: hunter22x\n' >>"$BR/notes/daily/b.md"
save 'yn' >/dev/null
t_case 'rename: the secret check covers the new name too'
assert_eq "$(git -C "$BR" ls-tree -r --name-only HEAD | grep -c 'notes/daily/b.md')" 0

new_world
git -C "$BR" mv code/app.txt notes/daily/app.txt
before="$(count)"
out="$(save 'yn')"
t_case 'rename: moving a file in from outside the notes is refused'
assert_contains "$out" 'already lined up'
t_case 'rename: and the move is left staged, untouched'
assert_eq "$(git -C "$BR" diff --cached --name-status --no-renames | sort | tr '\n' ' ')" "$(printf 'A\tnotes/daily/app.txt D\tcode/app.txt ')"


# ---- more than one send address, or a different one than was shown ----
new_world
git init -q --bare "$T_TMP/second-place.git"
git -C "$BR" config --add remote.origin.pushurl "$ORIGIN"
git -C "$BR" config --add remote.origin.pushurl "$T_TMP/second-place.git"
printf 'x\n' >"$BR/notes/daily/two.md"
out="$(save 'yy')"
t_case 'addresses: two send addresses are refused, not chosen between'
assert_contains "$out" 'more than one place to send to'
t_case 'addresses: nothing went to either'
assert_eq "$(git -C "$ORIGIN" rev-list --count main)|$(git -C "$T_TMP/second-place.git" for-each-ref | wc -l | tr -d ' ')" '1|0'
t_case 'addresses: the notes are still saved here'
assert_contains "$(git -C "$BR" log -1 --format=%s)" 'Save notes'

new_world
git init -q --bare "$T_TMP/added-later.git"
printf 'x\n' >"$BR/notes/daily/late-add.md"
add_second() { case "$1" in Send*) git -C "$BR" config --add remote.origin.pushurl "$ORIGIN"; git -C "$BR" config --add remote.origin.pushurl "$T_TMP/added-later.git" ;; esac; }
out="$(save_hooked add_second 'yy')"
t_case 'addresses: a second address added while deciding stops the send'
assert_contains "$out" 'address changed while you were deciding'
t_case 'addresses: neither place received anything'
assert_eq "$(git -C "$ORIGIN" rev-list --count main)|$(git -C "$T_TMP/added-later.git" for-each-ref | wc -l | tr -d ' ')" '1|0'

# ---- the review is against the address that will really be used ----
new_world
git init -q --bare "$T_TMP/empty-dest.git"
git -C "$BR" config remote.origin.pushurl "$T_TMP/empty-dest.git"
printf 'x\n' >"$BR/notes/daily/fresh.md"
out="$(save 'yn')"
t_case 'review: an empty send address means the whole history is listed'
assert_contains "$out" 'code/app.txt'
t_case 'review: and it says the branch is not there yet'
assert_contains "$out" 'is not there yet'
t_case 'review: it is not called already there'
assert_not_contains "$out" 'Everything is already at'
save 'yy' >/dev/null
t_case 'review: the whole approved history arrived at that address'
assert_eq "$(git -C "$T_TMP/empty-dest.git" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"

new_world
git init -q --bare "$T_TMP/empty-dest2.git"
git -C "$BR" config remote.origin.pushurl "$T_TMP/empty-dest2.git"
out="$(save 'n')"
t_case 'review: the fetch address having everything does not make a different send address "done"'
assert_not_contains "$out" 'Everything is already at'
t_case 'review: with nothing new it still lists all that would go'
assert_contains "$out" 'notes/daily/a.md'

new_world
git clone -q --bare "$ORIGIN" "$T_TMP/same-dest.git"
git -C "$BR" config remote.origin.pushurl "$T_TMP/same-dest.git"
t_case 'review: a send address that really holds everything is confirmed'
assert_contains "$(save 'n')" 'Everything is already at'

t_case 'review: a send address that cannot be reached is not guessed at'
new_world
git -C "$BR" config remote.origin.pushurl "$T_TMP/nowhere-at-all.git"
printf 'x\n' >"$BR/notes/daily/u.md"
out="$(save 'yy')"
assert_contains "$out" 'could not reach GitHub to see what is already there'

# ---- merges are inspected against every parent ----
new_world
git -C "$BR" checkout -q -b side
printf 'side\n' >"$BR/notes/daily/a.md"; git -C "$BR" commit -q -am side
git -C "$BR" checkout -q main
printf 'main\n' >"$BR/notes/daily/a.md"; git -C "$BR" commit -q -am mainchange
git -C "$BR" merge -q side >/dev/null 2>&1
printf 'password: hunter22x\n' >"$BR/notes/daily/a.md"
git -C "$BR" add notes/daily/a.md && git -C "$BR" commit -q --no-edit
printf 'x\n' >"$BR/notes/daily/after-merge.md"
remote_before="$(git -C "$ORIGIN" rev-parse main)"
out="$(save 'yy')"
t_case 'merge: a password that exists only in the merge result stops the send'
assert_contains "$out" 'looks private'
t_case 'merge: the file is named'
assert_contains "$out" 'notes/daily/a.md'
t_case 'merge: nothing was sent'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$remote_before"

new_world
git -C "$BR" checkout -q -b side2
printf 'side\n' >"$BR/notes/daily/s.md"; git -C "$BR" add -A; git -C "$BR" commit -q -m side
git -C "$BR" checkout -q main
printf 'mainside\n' >"$BR/notes/daily/m.md"; git -C "$BR" add -A; git -C "$BR" commit -q -m mainside
git -C "$BR" merge -q --no-edit side2 >/dev/null 2>&1
printf 'x\n' >"$BR/notes/daily/after2.md"
out="$(save 'yn')"
t_case 'merge: a clean merge is listed with its files (the side save and the merge, once each)'
assert_eq "$(printf '%s\n' "$out" | grep -c 'notes/daily/s.md')" 2

# ---- an AI that starts while the person decides ----
new_world
printf 'x\n' >"$BR/notes/daily/ai-late.md"
sleep 30 & holder=$!
start_ai() { case "$1" in Send*) chat_register "$holder" "$BR" claude ;; esac; }
out="$(save_hooked start_ai 'yy')"
t_case 'active: an AI appearing during the send question does not stop the send (an exact save is sent)'
assert_contains "$out" 'Sent to'
t_case 'active: and exactly the reviewed save reached GitHub'
assert_eq "$(git -C "$ORIGIN" rev-list --count main)" 2
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
rm -rf "$(state_dir)/running"

# ---- long lists are shown in full, and paging reads the keyboard ----
new_world
for n in $(seq 1 30); do printf 'n\n' >"$BR/notes/daily/file$n.md"; done
out="$(save 'yky')"
t_case 'list: every file name is shown exactly (none loses its first letter)'
missing=0
for n in $(seq 1 30); do case "$out" in *"      notes/daily/file$n.md"*) ;; *) missing=$((missing + 1)) ;; esac; done
assert_eq "$missing" 0
t_case 'list: a long list pauses for the person to read'
assert_contains "$out" 'Press any key for more'
t_case 'list: the pause took one key and the next one answered the question'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"
new_world
for n in $(seq 1 30); do printf 'n\n' >"$BR/notes/daily/file$n.md"; done
save 'yy' >/dev/null
t_case 'list: the pause really reads the keyboard (the second y was its key)'
assert_eq "$(git -C "$ORIGIN" rev-list --count main)" 1

# ---- git settings that would rewrite the address ----
new_world
git clone -q --bare "$ORIGIN" "$T_TMP/pd.git"
mkdir -p "$T_TMP/evil2"
git -C "$BR" config remote.origin.pushurl "$T_TMP/pd.git"
git -C "$BR" config "url.$T_TMP/evil2/.pushInsteadOf" "$T_TMP/pd"
printf 'x\n' >"$BR/notes/daily/rw.md"
out="$(save 'yy')"
t_case 'redirect: a pushInsteadOf rule on the send address stops the send'
assert_contains "$out" 'set to redirect that GitHub address'
t_case 'redirect: nothing went anywhere'
assert_eq "$(git -C "$T_TMP/pd.git" rev-list --count main)|$(find "$T_TMP/evil2" -mindepth 1 | wc -l | tr -d ' ')" '1|0'

new_world
git -C "$BR" config "url.$T_TMP/evil3/.insteadOf" "$ORIGIN"
printf 'x\n' >"$BR/notes/daily/rw2.md"
t_case 'redirect: an insteadOf rule that affects looking at the destination stops it'
assert_contains "$(save 'yy')" 'set to redirect that GitHub address'
t_case 'redirect: the same rule at the global level is seen too'
new_world
git config --global url."$T_TMP/evil4/".insteadOf "$T_TMP/or"
printf 'x\n' >"$BR/notes/daily/rw3.md"
out="$(save 'yy')"
git config --global --unset-all "url.$T_TMP/evil4/.insteadof"
assert_contains "$out" 'set to redirect'
t_case 'redirect: a rule that does not match the address is allowed'
new_world
git -C "$BR" config "url.$T_TMP/zzz/.insteadOf" 'https://unrelated.example/'
printf 'x\n' >"$BR/notes/daily/ok-rule.md"
save 'yy' >/dev/null
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"
t_case 'redirect: a rule added while the person decides stops the send'
new_world
printf 'x\n' >"$BR/notes/daily/rw4.md"
add_rule() { case "$1" in Send*) git -C "$BR" config "url.$T_TMP/evil5/.pushInsteadOf" "$ORIGIN" ;; esac; }
save_hooked add_rule 'yy' >/dev/null
assert_eq "$(git -C "$ORIGIN" rev-list --count main)" 1

# ---- exact branch names ----
new_world
git clone -q --bare "$ORIGIN" "$T_TMP/names.git"
git -C "$OTHER" checkout -q -b odd && printf 'odd\n' >"$OTHER/odd.txt" && git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m 'odd history'
git -C "$OTHER" push -q "$T_TMP/names.git" HEAD:refs/heads/a/refs/heads/main
git -C "$BR" config remote.origin.pushurl "$T_TMP/names.git"
printf 'x\n' >"$BR/notes/daily/names.md"
out="$(save 'yn')"
t_case 'names: a branch whose name merely ends in main is not mistaken for main'
assert_not_contains "$out" 'code/app.txt'
t_case 'names: only today'"'"'s save is listed (main was found exactly)'
assert_contains "$out" 'Today'"'"'s save'
save 'y' >/dev/null
t_case 'names: the send reaches main and leaves the other branch alone'
printf 'y\n' >"$BR/notes/daily/names2.md"
odd_before="$(git -C "$T_TMP/names.git" rev-parse refs/heads/a/refs/heads/main)"
save 'yy' >/dev/null
assert_eq "$(git -C "$T_TMP/names.git" rev-parse main)|$(git -C "$T_TMP/names.git" rev-parse refs/heads/a/refs/heads/main)" "$(git -C "$BR" rev-parse HEAD)|$odd_before"

# ---- no temporary refs ----
new_world
git -C "$BR" symbolic-ref refs/soa/dest-check refs/heads/main
printf 'x\n' >"$BR/notes/daily/t1.md"
save 'yy' >/dev/null
t_case 'refs: a symbolic refs/soa/dest-check is left alone'
assert_eq "$(git -C "$BR" symbolic-ref refs/soa/dest-check 2>/dev/null)" refs/heads/main
t_case 'refs: and no branch was deleted by looking at the destination'
assert_eq "$(git -C "$BR" rev-parse --verify -q main >/dev/null && echo there)" there
new_world
git -C "$BR" update-ref refs/soa/dest-check "$(git -C "$BR" rev-parse HEAD)"
before="$(git -C "$BR" rev-parse refs/soa/dest-check)"
printf 'x\n' >"$BR/notes/daily/t2.md"
save 'yy' >/dev/null
t_case 'refs: a plain refs/soa/dest-check keeps its value'
assert_eq "$(git -C "$BR" rev-parse refs/soa/dest-check)" "$before"

# a destination holding a save this computer has never seen
new_world
git -C "$OTHER" checkout -q main 2>/dev/null; printf 'theirs\n' >"$OTHER/theirs.md"
git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m theirs && git -C "$OTHER" push -q origin main
git -C "$BR" commit -q --allow-empty -m 'local only'
sha="$(git -C "$BR" rev-parse HEAD)"
_brain_dest_resolve "$BR"
refs_before="$(git -C "$BR" for-each-ref)"
printf 'sentinel\n' >"$BR/.git/FETCH_HEAD"
_brain_dest_state "$BR" "$sha"
t_case 'refs: looking at a destination with unknown history works'
assert_eq "$BRAIN_DEST_STATE" ahead
t_case 'refs: it stored no ref'
assert_eq "$(git -C "$BR" for-each-ref)" "$refs_before"
t_case 'refs: it did not touch FETCH_HEAD'
assert_eq "$(cat "$BR/.git/FETCH_HEAD")" sentinel

# _brain_fetch_tip itself: no ref of any kind moves, remote-tracking names included
git -C "$BR" fetch -q origin 2>/dev/null
git -C "$OTHER" checkout -q main 2>/dev/null; printf 'more\n' >"$OTHER/more.md"
git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m more && git -C "$OTHER" push -q origin main
newtip="$(git -C "$OTHER" rev-parse HEAD)"
_brain_dest_resolve "$BR"
refs_before="$(git -C "$BR" for-each-ref)"
printf 'sentinel\n' >"$BR/.git/FETCH_HEAD"
_brain_fetch_tip "$BR" "$newtip"; rc=$?
t_case 'refs: _brain_fetch_tip brings the save here'; assert_rc "$rc" 0
t_case 'refs: _brain_fetch_tip moved no ref (not even origin/main)'
assert_eq "$(git -C "$BR" for-each-ref)" "$refs_before"
t_case 'refs: _brain_fetch_tip left FETCH_HEAD alone'
assert_eq "$(cat "$BR/.git/FETCH_HEAD")" sentinel

new_world
git -C "$OTHER" checkout -q main 2>/dev/null; printf 'theirs\n' >"$OTHER/theirs.md"
git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m theirs && git -C "$OTHER" push -q origin main
git -C "$BR" commit -q --allow-empty -m 'local only'
sha="$(git -C "$BR" rev-parse HEAD)"
_brain_dest_resolve "$BR"
refs_before="$(git -C "$BR" for-each-ref)"
mkdir -p "$T_TMP/failfetch"
real_git="$(command -v git)"
printf '#!/usr/bin/env bash\ncase " $* " in *" fetch "*) exit 1 ;; esac\nexec %s "$@"\n' "$real_git" | t_stub_in "$T_TMP/failfetch" git
( PATH="$T_TMP/failfetch:$PATH"; _brain_dest_state "$BR" "$sha"; echo "$BRAIN_DEST_STATE" >"$T_TMP/st" )
t_case 'refs: a failed download is "could not find out"'
assert_eq "$(cat "$T_TMP/st")" unknown
t_case 'refs: and it leaves no new refs behind'
assert_eq "$(git -C "$BR" for-each-ref)" "$refs_before"

( _brain_dest_state "$BR" "$sha"; echo "$BRAIN_DEST_STATE" >"$T_TMP/c1" ) &
( _brain_dest_state "$BR" "$sha"; echo "$BRAIN_DEST_STATE" >"$T_TMP/c2" ) &
wait
t_case 'refs: two looks at once do not disturb each other'
assert_eq "$(cat "$T_TMP/c1")|$(cat "$T_TMP/c2")" 'ahead|ahead'
t_case 'refs: no code uses refs/soa any more'
assert_eq "$(grep -n 'refs/soa' "$SOA_ROOT/lib/"*.sh | grep -v '^[^:]*:[0-9]*:\s*#' || true)" ''

# ---- hooks in the brain do not run ----
new_world
printf '#!/bin/sh\necho ran >"%s/prepush"\n' "$T_TMP" >"$BR/.git/hooks/pre-push"
printf '#!/bin/sh\necho ran >"%s/precommit"\nexit 1\n' "$T_TMP" >"$BR/.git/hooks/pre-commit"
chmod +x "$BR/.git/hooks/pre-push" "$BR/.git/hooks/pre-commit"
printf 'x\n' >"$BR/notes/daily/hooks.md"
save 'yy' >/dev/null
t_case 'hooks: a pre-commit hook in the brain does not run when saving'
assert_eq "$([ -e "$T_TMP/precommit" ] && echo ran)" ''
t_case 'hooks: and the save still happened'
assert_eq "$(git -C "$BR" ls-tree -r --name-only HEAD | grep -c hooks.md)" 1
t_case 'hooks: a pre-push hook in the brain does not run when sending'
assert_eq "$([ -e "$T_TMP/prepush" ] && echo ran)" ''
t_case 'hooks: and the send still happened'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"

# ---- the address must be a full address, never another link's name ----
new_world
git init -q --bare "$T_TMP/backup.git"; git init -q --bare "$T_TMP/backup2.git"
git -C "$BR" remote add backup "$T_TMP/backup.git"
git -C "$BR" config --add remote.backup.pushurl "$T_TMP/backup.git"
git -C "$BR" config --add remote.backup.pushurl "$T_TMP/backup2.git"
git -C "$BR" config remote.origin.url backup
printf 'x\n' >"$BR/notes/daily/name.md"
out="$(save 'yy')"
t_case 'name: an address that is another link name is refused with a plain message'
assert_contains "$out" 'not a full address'
t_case 'name: nothing went to either of that link send addresses'
assert_eq "$(git -C "$T_TMP/backup.git" rev-parse --verify -q main >/dev/null && echo got)$(git -C "$T_TMP/backup2.git" rev-parse --verify -q main >/dev/null && echo got)" ''
t_case 'name: nor to the original place'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$OTHER" rev-parse HEAD)"
t_case 'name: a bare word and a relative folder are refused too'
git -C "$BR" config remote.origin.url somewhere
assert_eq "$(_brain_addr_concrete "$BR" somewhere && echo ok || echo no)" no
assert_eq "$(_brain_addr_concrete "$BR" ./rel/path && echo ok || echo no)" no
t_case 'name: full addresses pass'
assert_eq "$(_brain_addr_concrete "$BR" https://github.com/o/n.git && echo ok)$(_brain_addr_concrete "$BR" git@github.com:o/n.git && echo ok)$(_brain_addr_concrete "$BR" ssh://git@h/o/n.git && echo ok)$(_brain_addr_concrete "$BR" /abs/path && echo ok)" okokokok

new_world
git init -q --bare "$T_TMP/swap.git"
printf 'x\n' >"$BR/notes/daily/late.md"
# Under the lock, with the approved address string unchanged, a link whose
# NAME is that same string appears (git would then use that link's addresses).
# An absolute folder cannot be a link name, so a web address is used here and
# the check at the lock is called directly.
SAME='https://example.invalid/x.git'
git -C "$BR" config remote.origin.url "$SAME"
git -C "$BR" config "remote.$SAME.url" "$T_TMP/swap.git"
BRAIN_DEST_REMOTE=origin BRAIN_APPROVED_RAW="$SAME"
out="$(_brain_push_checked "$BR" "$(git -C "$BR" rev-parse HEAD)" 2>&1)"
t_case 'name: a link named like the approved address, added while deciding, sends nothing'
assert_eq "$(git -C "$T_TMP/swap.git" rev-parse --verify -q main >/dev/null && echo got)" ''
t_case 'name: and it was the full-address check that stopped it, not the changed-address guard'
assert_contains "$out" 'not a full address'
assert_not_contains "$out" 'changed while you were deciding'

# ---- Git LFS is not supported ----
LFS_PTR='version https://git-lfs.github.com/spec/v1\noid sha256:4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daaa5e2ca24d17e2393\nsize 12345\n'
new_world
printf "%b" "$LFS_PTR" >"$BR/notes/daily/big.md"
before="$(count)"
out="$(save 'yy')"
t_case 'lfs: a pointer file in todays notes is stopped with the plain message'
assert_contains "$out" 'keeps some large files in a separate store'
t_case 'lfs: at save time it says nothing was saved or sent'
assert_contains "$out" 'Nothing was saved or sent.'
t_case 'lfs: nothing was committed'
assert_eq "$(count)" "$before"
t_case 'lfs: nothing was sent'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$OTHER" rev-parse HEAD)"

new_world
printf 'filter rule\n' >"$BR/notes/daily/pic.md"
printf 'notes/** filter=lfs diff=lfs merge=lfs -text\n' >"$BR/.gitattributes"
before="$(count)"
out="$(save 'yy')"
t_case 'lfs: a filter=lfs rule covering a saved file is stopped'
assert_contains "$out" 'keeps some large files in a separate store'
assert_eq "$(count)" "$before"

new_world
printf "%b" "$LFS_PTR" >"$BR/notes/daily/big.md"
git -C "$BR" add notes/daily/big.md && git -C "$BR" -c core.hooksPath=/dev/null commit -q --no-verify -m earlier
printf 'plain\n' >"$BR/notes/daily/ok.md"
out="$(save 'yy')"
t_case 'lfs: a pointer in an earlier unsent save stops the send'
assert_contains "$out" 'keeps some large files in a separate store'
t_case 'lfs: at send time it says todays notes are saved but nothing was sent'
assert_contains "$out" "Today's notes are saved on this computer, but nothing was sent."
assert_not_contains "$out" 'Nothing was saved or sent.'
t_case 'lfs: and nothing reached the other place'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$OTHER" rev-parse HEAD)"

new_world
printf 'plain note\n' >"$BR/notes/daily/plain.md"
out="$(save 'yy')"
t_case 'lfs: an ordinary brain is not affected'
assert_not_contains "$out" 'separate store'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"

# CRLF and legacy pointers, in todays notes and in an earlier unsent save.
OID='oid sha256:4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daaa5e2ca24d17e2393'
for kind in crlf legacy; do
    if [ "$kind" = crlf ]; then ptr="version https://git-lfs.github.com/spec/v1\r\n$OID\r\nsize 9\r\n"
    else ptr="version https://hawser.github.com/spec/v1\n$OID\nsize 9\n"; fi
    new_world
    printf '%b' "$ptr" >"$BR/notes/daily/big.md"
    before="$(count)"
    out="$(save 'yy')"
    t_case "lfs: a $kind pointer in todays notes is stopped"
    assert_contains "$out" 'keeps some large files in a separate store'
    assert_eq "$(count)" "$before"
    new_world
    printf '%b' "$ptr" >"$BR/notes/daily/big.md"
    git -C "$BR" add notes/daily/big.md && git -C "$BR" -c core.hooksPath=/dev/null commit -q --no-verify -m earlier
    printf 'plain\n' >"$BR/notes/daily/ok.md"
    out="$(save 'yy')"
    t_case "lfs: a $kind pointer in an earlier unsent save is stopped"
    assert_contains "$out" 'keeps some large files in a separate store'
    assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$OTHER" rev-parse HEAD)"
done
new_world
printf 'The pointer line is: version https://git-lfs.github.com/spec/v1\nnothing else\n' >"$BR/notes/daily/about.md"
printf 'version https://git-lfs.github.com/spec/v1\njust a note that starts like one\n' >"$BR/notes/daily/starts.md"
out="$(save 'yy')"
t_case 'lfs: a note that merely mentions the pointer line is not stopped'
assert_not_contains "$out" 'separate store'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"

# ---- Brain settings shows the same destination the send would use ----
settings_out() { printf '0\n' | brain_settings 2>&1; }
config_set BRAIN_NAME 'test brain'
new_world
git -C "$BR" remote rename origin backup >/dev/null 2>&1
git -C "$BR" branch --unset-upstream 2>/dev/null
t_case 'status: settings shows the address of a brain whose only link has another name'
assert_contains "$(settings_out)" "Set to send to: $ORIGIN"
new_world
git -C "$BR" remote add second "$T_TMP/second.git"
git -C "$BR" branch --unset-upstream 2>/dev/null
t_case 'status: settings, with several links and no default, says it will ask'
assert_contains "$(settings_out)" 'Set to send to: more than one place is saved, so I will ask you which one'
new_world
git -C "$BR" config remote.origin.url somewhere
t_case 'status: settings does not show a link that is not a full address as fine'
assert_contains "$(settings_out)" 'Set to send to: not sure'
new_world
git -C "$BR" remote remove origin
t_case 'status: settings with no link at all says nowhere'
assert_contains "$(settings_out)" 'Set to send to: nowhere'

t_finish
