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
t_case 'save: files outside the note folders are not offered'
assert_not_contains "$out" 'code/app.txt'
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

t_case 'send: GitHub ahead of us is a plain warning, never forced'
new_world
printf 'remote\n' >"$OTHER/notes/daily/r.md"
git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m r && git -C "$OTHER" push -q origin main
remote_head="$(git -C "$ORIGIN" rev-parse main)"
printf 'local\n' >"$BR/notes/daily/l.md"
out="$(save 'yy')"
assert_contains "$out" 'GitHub has newer notes'
t_case 'send: the rejected send left GitHub untouched'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$remote_head"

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
t_case 'active: saving is refused while an AI works in the brain'
assert_contains "$out" 'An AI is working in your brain right now'
t_case 'active: and nothing was saved'
assert_eq "$(count)" "$before"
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
t_case 'exact: the send happens while the brain lock is held'
assert_eq "$(cat "$T_TMP/lockstate" 2>/dev/null)" held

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
assert_not_contains "$out" 'already on GitHub'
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
t_case 'review: it is not called "already on GitHub"'
assert_not_contains "$out" 'already on GitHub'
save 'yy' >/dev/null
t_case 'review: the whole approved history arrived at that address'
assert_eq "$(git -C "$T_TMP/empty-dest.git" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"

new_world
git init -q --bare "$T_TMP/empty-dest2.git"
git -C "$BR" config remote.origin.pushurl "$T_TMP/empty-dest2.git"
out="$(save 'n')"
t_case 'review: the fetch address having everything does not make a different send address "done"'
assert_not_contains "$out" 'already on GitHub'
t_case 'review: with nothing new it still lists all that would go'
assert_contains "$out" 'notes/daily/a.md'

new_world
git clone -q --bare "$ORIGIN" "$T_TMP/same-dest.git"
git -C "$BR" config remote.origin.pushurl "$T_TMP/same-dest.git"
t_case 'review: a send address that really holds everything is confirmed'
assert_contains "$(save 'n')" 'already on GitHub'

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
t_case 'active: an AI appearing during the send question stops the send'
assert_contains "$out" 'An AI started working in your brain'
t_case 'active: and nothing reached GitHub'
assert_eq "$(git -C "$ORIGIN" rev-list --count main)" 1
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
rm -rf "$(state_dir)/running"

# ---- long lists are shown in full ----
new_world
for n in $(seq 1 30); do printf 'n\n' >"$BR/notes/daily/file$n.md"; done
out="$(save 'ykn')"
t_case 'list: every file is shown, not only the first few'
assert_contains "$out" 'notes/daily/file30.md'
t_case 'list: a long list pauses for the person to read'
assert_contains "$out" 'Press any key for more'

t_finish
