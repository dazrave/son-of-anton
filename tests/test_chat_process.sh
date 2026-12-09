#!/usr/bin/env bash
# A chat on the default path behaves as it always did around the AI process:
# status passed through, the same input and output, Ctrl-C reaches the AI only,
# a closed terminal (HUP/TERM to the group) stops the AI, and no launcher lock
# other than the chat's own test-folder lock is held while the AI runs.
# Written to run unchanged against an older copy of the launcher, so the two can
# be compared.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load
ui_init
exec </dev/null
brain="$HOME/Work/brain"
config_set BRAIN_DIR "$brain"
mkdir -p "$brain"

start_chat() { session_build new claude '' '' '' && session_run; }

# ---- the AI's exit status and its input and output ----------------------------------
t_stub claude <<EOS
#!/usr/bin/env bash
t0="\$(readlink /proc/\$\$/fd/0)"; t1="\$(readlink /proc/\$\$/fd/1)"
printf '%s\n%s\n' "\$t0" "\$t1" >"$T_TMP/fds.targets"
echo "to-stdout"; echo "to-stderr" >&2
exit "\${STUB_CHAT_RC:-0}"
EOS
printf 'typed\n' >"$T_TMP/in.f"
STUB_CHAT_RC=7 start_chat <"$T_TMP/in.f" >"$T_TMP/out.f" 2>"$T_TMP/err.f"; rc=$?
t_case 'status: the AI exit status is passed back unchanged'
assert_rc "$rc" 7
t_case 'terminal: the AI has the same input and output as the launcher'
assert_eq "$(head -n 2 "$T_TMP/fds.targets" | tr '\n' ' ')" "$T_TMP/in.f $T_TMP/out.f "
t_case 'output: the launcher printed nothing of its own on standard output'
assert_eq "$(cat "$T_TMP/out.f")" 'to-stdout'

# ---- locks held while the AI runs ---------------------------------------------------------
t_stub claude <<EOS
#!/usr/bin/env bash
held=''
for f in "$(state_dir)"/locks/*.lock "$HOME"/.cache/son-of-anton/scratch/.locks/*.lock; do
    [ -e "\$f" ] || continue
    ( exec 9>>"\$f"; flock -n -x 9 ) || held="\$held \${f##*/}"
done
echo "\$held" | tr ' ' '\n' | grep -v '^\$' | sed -E 's/^[0-9]{8}-[0-9]{6}-[0-9]+/SCRATCH/' | sort >"$T_TMP/locks.held"
exit 0
EOS
start_chat >/dev/null 2>&1
t_case 'locks: the brain lock is not held while the AI runs'
assert_eq "$(grep -c '^brain.lock$' "$T_TMP/locks.held")" '0'
t_case 'locks: no other state lock (history, config, second, ...) is held either'
assert_eq "$(grep -vc '^SCRATCH' "$T_TMP/locks.held")" '0'
echo "# locks held while the AI ran: $(tr '\n' ' ' <"$T_TMP/locks.held")"

# ---- a left-over of the AI, in its own session, holds no launcher lock -------------------
t_stub claude <<EOS
#!/usr/bin/env bash
setsid sleep 300 </dev/null >/dev/null 2>&1 &
echo "\$!" >"$T_TMP/leftover.pid"
exit 0
EOS
rm -f "$T_TMP/leftover.pid"
start_chat >/dev/null 2>&1
t_wait_for test -s "$T_TMP/leftover.pid"
leftover="$(cat "$T_TMP/leftover.pid")"
t_case 'left-over: the AI left a process of its own running after the chat ended'
kill -0 "$leftover" 2>/dev/null && t_ok || t_bad 'it is not there'
held=0
for f in /proc/"$leftover"/fd/*; do
    target="$(readlink "$f" 2>/dev/null)" || continue
    case "$target" in "$(state_dir)"/*|"$HOME"/.cache/son-of-anton/*) held=$((held + 1)) ;; esac
done
t_case 'left-over: it holds no descriptor into the launcher state or locks folders'
assert_eq "$held" '0'
t_case 'left-over: so the chat locks are free at once'
free=1
for f in "$(state_dir)"/locks/*.lock "$HOME"/.cache/son-of-anton/scratch/.locks/*.lock; do
    [ -e "$f" ] || continue
    ( exec 9>>"$f"; flock -n -x 9 ) || free=0
done
assert_eq "$free" '1'
kill "$leftover" 2>/dev/null

# ---- Ctrl-C reaches the AI, not the launcher -------------------------------------------------
t_stub claude <<EOS
#!/usr/bin/env bash
trap 'echo got-int >>"$T_TMP/int.seen"' INT
: >"$T_TMP/ai.started"
while [ ! -e "$T_TMP/ai.go" ]; do sleep 0.1; done
exit 3
EOS
rm -f "$T_TMP/int.seen" "$T_TMP/ai.started" "$T_TMP/ai.go"
set -m
( start_chat >"$T_TMP/ci.out" 2>&1; echo "$?" >"$T_TMP/ci.rc" ) &
job=$!
set +m
t_wait_for test -e "$T_TMP/ai.started"
kill -INT -- "-$job" 2>/dev/null
t_wait_for test -s "$T_TMP/int.seen"
: >"$T_TMP/ai.go"
wait "$job" 2>/dev/null
t_case 'Ctrl-C: the AI received it'
assert_eq "$(cat "$T_TMP/int.seen" 2>/dev/null)" 'got-int'
t_case 'Ctrl-C: the launcher did not die first: it returned the AI status'
assert_eq "$(cat "$T_TMP/ci.rc" 2>/dev/null)" '3'
t_case 'Ctrl-C: and printed nothing'
assert_eq "$(cat "$T_TMP/ci.out")" ''

# ---- a closed terminal (HUP) and TERM to the whole group stop the AI --------------------
t_stub claude <<EOS
#!/usr/bin/env bash
echo "\$\$" >"$T_TMP/ai.pid"
sleep 120 &
echo "\$!" >"$T_TMP/ai.child"
wait
EOS
for sig in HUP TERM; do
    rm -f "$T_TMP/ai.pid" "$T_TMP/ai.child"
    set -m
    ( start_chat >/dev/null 2>&1 ) &
    job=$!
    set +m
    t_wait_for test -s "$T_TMP/ai.child"
    kill -"$sig" -- "-$job" 2>/dev/null
    t_wait_for bash -c "! kill -0 $job 2>/dev/null"
    t_case "$sig to the chat's group: the AI is stopped"
    t_wait_for bash -c "! kill -0 \$(cat $T_TMP/ai.pid) 2>/dev/null"; assert_rc $? 0
    t_case "$sig to the chat's group: what the AI started is stopped too"
    t_wait_for bash -c "! kill -0 \$(cat $T_TMP/ai.child) 2>/dev/null"; assert_rc $? 0
    t_case "$sig to the chat's group: no chat record is left once finished chats are cleared"
    chat_reap
    assert_eq "$(find "$(state_dir)/running" -type f 2>/dev/null | wc -l)" '0'
done

# ---- TERM to the chat's recorded process ALONE (not the group) ----------------------------
# The recorded process is the launcher's own, which waits for the AI (this was
# already so when the key step wrapped the AI): the AI is not stopped by it.
rm -f "$T_TMP/ai.pid" "$T_TMP/ai.child"
( start_chat >/dev/null 2>&1 ) &
job=$!
t_wait_for test -s "$T_TMP/ai.child"
rec="$(find "$(state_dir)/running" -type f -printf '%f\n' 2>/dev/null | head -n 1)"
kill -TERM "$rec" 2>/dev/null
t_wait_for bash -c "! kill -0 $rec 2>/dev/null"
t_case 'TERM to the recorded chat process alone: the AI itself keeps running (same as before)'
kill -0 "$(cat "$T_TMP/ai.pid")" 2>/dev/null && t_ok || t_bad 'the AI was stopped'
kill "$(cat "$T_TMP/ai.pid")" "$(cat "$T_TMP/ai.child")" 2>/dev/null
wait "$job" 2>/dev/null

t_finish
