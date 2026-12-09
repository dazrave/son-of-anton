#!/usr/bin/env bash
# Locks, running-chat records and "is an AI active in this folder".
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load

t_case 'state dir under XDG state'
assert_eq "$(state_dir)" "$HOME/.local/state/son-of-anton"

t_case 'lock runs the command and passes its status'
soa_with_lock demo 2 bash -c 'exit 3'
assert_rc $? 3

t_case 'second holder waits then gives up with 75'
( soa_with_lock demo 5 bash -c ': >"$1"; sleep 2' _ "$T_TMP/demo-held" ) &
holder=$!
t_wait_for test -e "$T_TMP/demo-held"
soa_with_lock demo 0 true
assert_rc $? 75
wait "$holder"

t_case 'lock is free again afterwards'
soa_with_lock demo 1 true
assert_rc $? 0

brain="$T_TMP/brain with space"
mkdir -p "$brain/sub"

t_case 'nothing active in an empty folder'
ai_active_in "$brain"
assert_rc $? 1

t_case 'a recorded chat that is alive counts'
sleep 30 &
live=$!
chat_register "$live" "$brain" claude
ai_active_in "$brain"
assert_rc $? 0

t_case 'recorded chat in another folder does not count'
mkdir -p "$T_TMP/elsewhere"
ai_active_in "$T_TMP/elsewhere"
assert_rc $? 1

t_case 'unregister clears it'
chat_unregister "$live"
ai_active_in "$brain"
assert_rc $? 1
{ kill "$live"; wait "$live"; } 2>/dev/null

t_case 'a dead recorded chat is ignored and tidied'
chat_register 999999 "$brain" claude
ai_active_in "$brain"
rc=$?
[ ! -e "$(state_dir)/running/999999" ] && [ "$rc" -eq 1 ] && t_ok || t_bad "rc=$rc"

t_case 'an unrecorded AI process working in a subfolder counts'
mkdir -p "$T_TMP/fake"
# A process that names itself "codex" (as the real Codex CLI shows up).
printf '#!/usr/bin/env bash\nprintf codex >/proc/self/comm\n: >"$2"\nsleep "$1"\n' | t_stub_in "$T_TMP/fake" codex
( cd "$brain/sub" && exec "$T_TMP/fake/codex" 30 "$T_TMP/fake1" ) &
proc=$!
t_wait_for test -e "$T_TMP/fake1"
ai_active_in "$brain"
assert_rc $? 0
{ kill "$proc"; wait "$proc"; } 2>/dev/null

t_case 'a folder whose name only starts the same does not count'
mkdir -p "$brain-other"
( cd "$brain-other" && exec "$T_TMP/fake/codex" 30 "$T_TMP/fake2" ) &
proc=$!
t_wait_for test -e "$T_TMP/fake2"
ai_active_in "$brain"
assert_rc $? 1
{ kill "$proc"; wait "$proc"; } 2>/dev/null

t_case 'run_limited runs shell functions'
f_ok() { return 7; }
run_limited 5 f_ok
assert_rc $? 7

t_case 'run_limited stops a command that runs too long'
start=$(date +%s)
run_limited 1 sleep 10
rc=$?
[ "$rc" -eq 124 ] && [ $(( $(date +%s) - start )) -lt 9 ] && t_ok || t_bad "rc=$rc"

t_case 'run_limited kills children the command started'
spawner() { sleep 30 & printf '%s' "$!" >"$T_TMP/child.pid"; wait; }
run_limited 1 spawner
rc=$?
sleep 0.2
child="$(cat "$T_TMP/child.pid")"
[ "$rc" -eq 124 ] && ! kill -0 "$child" 2>/dev/null && t_ok || t_bad "rc=$rc child alive"

t_case 'run_limited uses KILL when TERM is ignored'
stubborn() { trap '' TERM; sleep 30 & printf '%s' "$!" >"$T_TMP/child2.pid"; trap '' TERM; while :; do sleep 0.1; done; }
start=$(date +%s)
run_limited 1 stubborn
rc=$?
sleep 0.2
[ "$rc" -eq 124 ] && [ $(( $(date +%s) - start )) -lt 25 ] && ! kill -0 "$(cat "$T_TMP/child2.pid")" 2>/dev/null && t_ok || t_bad "rc=$rc"

t_case 'resolve_path follows links'
mkdir -p "$T_TMP/real/inner"
ln -s "$T_TMP/real" "$T_TMP/link"
assert_eq "$(resolve_path "$T_TMP/link/inner")" "$(cd -P "$T_TMP/real/inner" && pwd)"
t_case 'resolve_path keeps a missing tail'
assert_eq "$(resolve_path "$T_TMP/link/not/yet")" "$(cd -P "$T_TMP/real" && pwd)/not/yet"

b="$T_TMP/the brain"
mkdir -p "$b/notes" "$T_TMP/outside"
config_set BRAIN_DIR "$b"
t_case 'brain folder check gives the full path'
assert_eq "$(brain_subdir_check notes/daily)" "$(cd -P "$b" && pwd)/notes/daily"
t_case 'brain folder check refuses ..'
brain_subdir_check '../outside' >/dev/null; assert_rc $? 2
t_case 'brain folder check refuses a full path'
brain_subdir_check "$T_TMP/outside" >/dev/null; assert_rc $? 2
t_case 'brain folder check refuses a link leading out'
ln -s "$T_TMP/outside" "$b/devices"
brain_subdir_check devices >/dev/null; assert_rc $? 2
t_case 'brain folder check refuses a dangling link leading out'
ln -s "$T_TMP/outside/missing" "$b/memory"
brain_subdir_check memory/x >/dev/null; assert_rc $? 2

# ---- run_limited reaping: only a group whose leader we started is stopped ---------------
if command -v setsid >/dev/null 2>&1; then
    # A stranger that happens to be a group leader now: our command ends at once,
    # but the number it ran under is not that stranger's, so nothing may touch it.
    t_case 'reap: a live process is never signalled just because its number came up'
    ( setsid sleep 60 </dev/null >/dev/null 2>&1 & echo $! >"$T_TMP/stranger.pid" )
    t_wait_for test -s "$T_TMP/stranger.pid"
    stranger="$(cat "$T_TMP/stranger.pid")"
    _kill_group_if_gone "$stranger" 2>/dev/null
    kill -0 "$stranger" 2>/dev/null && t_ok || t_bad 'the stranger was stopped'
    kill "$stranger" 2>/dev/null
fi


t_finish
