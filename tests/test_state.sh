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
( soa_with_lock demo 5 sleep 2 ) &
holder=$!
sleep 0.5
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
printf '#!/usr/bin/env bash\nprintf codex >/proc/self/comm\nsleep "$1"\n' >"$T_TMP/fake/codex"
chmod +x "$T_TMP/fake/codex"
( cd "$brain/sub" && exec "$T_TMP/fake/codex" 30 ) &
proc=$!
sleep 0.3
ai_active_in "$brain"
assert_rc $? 0
{ kill "$proc"; wait "$proc"; } 2>/dev/null

t_case 'a folder whose name only starts the same does not count'
mkdir -p "$brain-other"
( cd "$brain-other" && exec "$T_TMP/fake/codex" 30 ) &
proc=$!
sleep 0.3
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
[ "$rc" -eq 124 ] && [ $(( $(date +%s) - start )) -lt 4 ] && t_ok || t_bad "rc=$rc"

t_finish
