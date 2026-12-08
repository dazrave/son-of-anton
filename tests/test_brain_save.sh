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
assert_contains "$out" 'send 1 saved update(s)'
t_case 'send: answering no keeps GitHub unchanged'
assert_eq "$(git -C "$ORIGIN" rev-list --count main)" 1
t_case 'send: the unsent commit is remembered, not lost'
assert_eq "$(git -C "$BR" rev-list --count '@{u}..HEAD')" 1

printf 'three\n' >"$BR/notes/daily/s2.md"
out="$(save 'yy')"
t_case 'send: answering yes sends everything saved'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$BR" rev-parse HEAD)"
t_case 'send: counts every unsent commit'
assert_contains "$out" 'send 2 saved update(s)'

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

t_finish
