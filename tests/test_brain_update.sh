#!/usr/bin/env bash
# Launch-time brain update (lane 2b, cases 10-13).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_NET_TIMEOUT=2
t_load
ui_init

ORIGIN="$T_TMP/origin.git"
BR="$HOME/Work/my brain"
OTHER="$T_TMP/other"

# A GitHub stand-in, a brain that tracks it, and a second computer.
new_world() {
    rm -rf "$ORIGIN" "$BR" "$OTHER"
    git init -q --bare "$ORIGIN"; git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
    git clone -q "$ORIGIN" "$OTHER" 2>/dev/null
    git -C "$OTHER" symbolic-ref HEAD refs/heads/main
    mkdir -p "$OTHER/notes/daily"
    printf 'one\n' >"$OTHER/notes/daily/a.md"
    git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m first && git -C "$OTHER" push -q -u origin main
    git clone -q "$ORIGIN" "$BR" 2>/dev/null
    config_set BRAIN_DIR "$BR"
    chat_reap 2>/dev/null; rm -rf "$(state_dir)/running"
}
remote_change() {
    printf '%s\n' "$2" >"$OTHER/$1"
    git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m change && git -C "$OTHER" push -q origin HEAD
}
head_of() { git -C "$1" rev-parse HEAD; }

new_world
t_case 'update: nothing new says nothing'
assert_eq "$(brain_update_at_launch)" ''

t_case 'update: a change on GitHub is fast-forwarded in'
remote_change notes/daily/b.md two
out="$(brain_update_at_launch)"
assert_eq "$(cat "$BR/notes/daily/b.md" 2>/dev/null)" two
t_case 'update: says it brought the brain up to date'
assert_contains "$out" 'brought up to date'

t_case 'update: always returns 0'
brain_update_at_launch >/dev/null; assert_rc $? 0

t_case 'update: no remote means nothing done and nothing said'
new_world
git -C "$BR" remote remove origin
assert_eq "$(brain_update_at_launch)" ''

t_case 'update: no commits means nothing said'
rm -rf "$BR"; git init -q "$BR"
assert_eq "$(brain_update_at_launch)" ''

t_case 'update: detached HEAD means nothing done, nothing said'
new_world
git -C "$BR" checkout -q --detach
remote_change notes/daily/c.md three
before="$(head_of "$BR")"
out="$(brain_update_at_launch)"
assert_eq "$out|$(head_of "$BR")" "|$before"

t_case 'update: a folder that is not a git repository is ignored'
rm -rf "$BR"; mkdir -p "$BR"
assert_eq "$(brain_update_at_launch)" ''

t_case 'update: uses the branch upstream, not origin/main'
new_world
git -C "$OTHER" checkout -q -b dev && printf d >"$OTHER/dev.md"
git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m dev && git -C "$OTHER" push -q origin dev
git -C "$BR" fetch -q origin
git -C "$BR" checkout -q -b work origin/dev
remote_change main-only.md m   # goes to dev too (OTHER is on dev); then move main
git -C "$OTHER" checkout -q main && printf only >"$OTHER/only-main.md" && git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m m && git -C "$OTHER" push -q origin main
brain_update_at_launch >/dev/null
assert_eq "$([ -f "$BR/main-only.md" ] && [ ! -f "$BR/only-main.md" ] && echo yes)" yes

t_case 'update: offline is silent'
new_world
mv "$ORIGIN" "$ORIGIN.away"
assert_eq "$(brain_update_at_launch)" ''
mv "$ORIGIN.away" "$ORIGIN"

t_case 'update: a hanging network gives up after the limit, silently'
new_world
mkdir -p "$T_TMP/slowbin"
real_git="$(command -v git)"
printf '#!/usr/bin/env bash\ncase " $* " in *" fetch "*) sleep 30 ;; esac\nexec %s "$@"\n' "$real_git" | t_stub_in "$T_TMP/slowbin" git
start=$SECONDS
out="$(PATH="$T_TMP/slowbin:$PATH" brain_update_at_launch)"
took=$((SECONDS - start))
assert_eq "$out" ''
t_case 'update: the time limit really cut it short'
[ "$took" -lt 12 ] && t_ok || t_bad "took ${took}s"

t_case 'update: diverged history is brought together (A22), keeping both sides'
new_world
remote_change notes/daily/r.md remote
printf 'local\n' >"$BR/notes/daily/l.md"
git -C "$BR" add -A && git -C "$BR" commit -q -m local
before="$(head_of "$BR")"
out="$(brain_update_at_launch)"
assert_eq "$(git -C "$BR" rev-parse HEAD^1)|$(cat "$BR/notes/daily/r.md" "$BR/notes/daily/l.md" | tr '\n' ' ')" "$before|remote local "
t_case 'update: diverged history says what happened, plainly'
assert_contains "$out" 'joined with 1 of yours'

t_case 'update: an ignored file in the way is not overwritten'
new_world
printf 'ignored.cfg\n' >"$BR/.git/info/exclude"
printf 'mine\n' >"$BR/ignored.cfg"
printf 'theirs\n' >"$OTHER/ignored.cfg"
git -C "$OTHER" add -f ignored.cfg && git -C "$OTHER" commit -q -m cfg && git -C "$OTHER" push -q origin main
brain_update_at_launch >/dev/null
assert_eq "$(cat "$BR/ignored.cfg")" mine

# ---- no pull while an AI is active ----
t_case 'active: a recorded chat in the brain blocks the pull'
new_world
remote_change notes/daily/d.md four
sleep 30 & holder=$!
chat_register "$holder" "$BR" claude
before="$(head_of "$BR")"
out="$(brain_update_at_launch)"
assert_eq "$(head_of "$BR")" "$before"
t_case 'active: a recorded chat gives a plain warning'
assert_contains "$out" 'An AI is working in your brain'
t_case 'active: a recorded chat in a sub-folder also blocks'
mkdir -p "$BR/projects"
chat_register "$holder" "$BR/projects" claude
brain_update_at_launch >/dev/null
assert_eq "$(head_of "$BR")" "$before"
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
rm -rf "$(state_dir)/running"

t_case 'active: a process named claude in the brain blocks the pull'
# A copy of bash named claude (a copy of sleep fails on systems whose
# coreutils check their own name). Wait until it is visibly in place.
rm -f "$T_TMP/bin/claude"; cp "$(command -v bash)" "$T_TMP/bin/claude"
( cd "$BR" && exec claude -c 'sleep 60; :' ) & proc=$!
want="$(resolve_path "$BR")"
ready=0
for _ in $(seq 1 200); do
    if [ "$(cat "/proc/$proc/comm" 2>/dev/null)" = claude ] && [ "$(readlink "/proc/$proc/cwd" 2>/dev/null)" = "$want" ]; then ready=1; break; fi
    sleep 0.05
done
[ "$ready" = 1 ] && t_ok || t_bad 'the stand-in process never showed up in /proc'
t_case 'active: the stand-in is seen by ai_active_in'
ai_active_in "$BR" && t_ok || t_bad 'not detected'
brain_update_at_launch >/dev/null
t_case 'active: and nothing was pulled'
assert_eq "$(head_of "$BR")" "$before"
kill "$proc" 2>/dev/null; wait "$proc" 2>/dev/null
rm -f "$T_TMP/bin/claude"

t_case 'active: once the AI is gone the pull happens'
brain_update_at_launch >/dev/null
assert_eq "$([ -f "$BR/notes/daily/d.md" ] && echo yes)" yes

t_case 'lock: held while the activity check runs'
new_world
remote_change notes/daily/e.md five
RES="$T_TMP/lockres"
ai_active_in() { soa_with_lock brain 0 true; echo "$?" >"$RES"; return 1; }
brain_update_at_launch >/dev/null
assert_eq "$(cat "$RES")" 75
unset -f ai_active_in
t_load

t_case 'lock: busy lock means skip quietly'
new_world
remote_change notes/daily/f.md six
before="$(head_of "$BR")"
mkdir -p "$(state_dir)/locks"
( flock 9; sleep 6 ) 9>>"$(state_dir)/locks/brain.lock" & lh=$!
sleep 0.3
out="$(brain_update_at_launch)"
assert_eq "$out|$(head_of "$BR")" "|$before"
kill "$lh" 2>/dev/null; wait "$lh" 2>/dev/null

# ---- warnings ----
t_case 'warn: a half-finished merge is noticed'
new_world
remote_change notes/daily/g.md seven
git -C "$BR" fetch -q
printf 'a half merge\n' >"$BR/.git/MERGE_HEAD.tmp"
printf '%s\n' "$(head_of "$BR")" >"$BR/.git/MERGE_HEAD"
out="$(brain_update_at_launch)"
assert_contains "$out" 'update to your brain was never finished'
t_case 'warn: a half-finished merge stops the pull'
assert_eq "$([ -f "$BR/notes/daily/g.md" ] && echo pulled)" ''
rm -f "$BR/.git/MERGE_HEAD" "$BR/.git/MERGE_HEAD.tmp"

t_case 'warn: a half-finished rebase is noticed'
mkdir -p "$BR/.git/rebase-merge"
assert_contains "$(brain_update_at_launch)" 'never finished'
rmdir "$BR/.git/rebase-merge"

t_case 'warn: notes not saved'
new_world
printf 'draft\n' >"$BR/notes/daily/new.md"
before="$(head_of "$BR")"
out="$(brain_update_at_launch)"
assert_contains "$out" '1 note file(s) have not been saved'
t_case 'warn: never commits on its own'
assert_eq "$(head_of "$BR")" "$before"

t_case 'warn: ignored and private-looking files do not count as unsaved notes'
new_world
printf '*.tmp\n' >"$BR/.git/info/exclude"
printf 'x\n' >"$BR/notes/daily/scratch.tmp"
printf 'password: hunter22x\n' >"$BR/notes/daily/pw.md"
assert_not_contains "$(brain_update_at_launch)" 'have not been saved'

t_case 'warn: saved notes not sent to GitHub'
new_world
printf 'x\n' >"$BR/notes/daily/x.md"
git -C "$BR" add -A && git -C "$BR" commit -q -m local
assert_contains "$(brain_update_at_launch)" '1 saved update(s) have not been sent'

t_case 'warn: behind GitHub when the pull is not possible'
new_world
remote_change notes/daily/h.md eight
printf 'conflict-in-the-way\n' >"$BR/notes/daily/h.md"
out="$(brain_update_at_launch)"
assert_contains "$out" 'newer versions of notes you have not saved yet'
t_case 'warn: my unsaved file in the way survives'
assert_eq "$(cat "$BR/notes/daily/h.md")" conflict-in-the-way

t_finish
