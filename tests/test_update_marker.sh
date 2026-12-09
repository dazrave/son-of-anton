#!/usr/bin/env bash
# The background update names the AI it is replacing right now; a chat start
# waits only for ITS OWN AI, for as long as that update runs (up to a cap), and
# never looks at the `tools` lock.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2317,SC2031,SC2030
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
t_load
ui_init
t_only_stubs claude codex
brain="$HOME/Work/brain"; mkdir -p "$brain"
config_set BRAIN_DIR "$brain"
config_set SETUP_DONE yes
mkdir -p "$(state_dir)"
marker="$(state_dir)/updating"

# A live "updater": a process of this test that stays up until it is told to stop.
start_owner() { sleep 60 & OWNER=$!; }
stop_owner() { kill "$OWNER" 2>/dev/null; wait "$OWNER" 2>/dev/null; return 0; }
write_marker() { # write_marker AI PID
    printf '%s\t%s\t%s\n' "$1" "$2" "$(_proc_start "$2")" >"$marker"
}
# elapsed CMD...: the whole seconds the command really took (a sub-second clock,
# so a call that straddles a clock-second boundary still counts as 0). It proves
# "this call did not wait": a real wait lasts a full second or more.
_now_ms() { if [ -n "${EPOCHREALTIME:-}" ]; then local t="${EPOCHREALTIME/[.,]/}"; echo $((10#${t:0:${#t}-3})); else echo $(( $(date +%s%N) / 1000000 )); fi; }
elapsed() { local t0; t0="$(_now_ms)"; "$@" >/dev/null 2>&1; echo $(( ($(_now_ms) - t0) / 1000 )); }

# Wait until nothing of an earlier run still holds the `tools` lock.
quiet() { local _; for _ in $(seq 150); do soa_with_lock tools 0 true >/dev/null 2>&1 && return 0; sleep 0.2; done; return 1; }

t_case 'no marker: no wait at all'
assert_eq "$(elapsed update_wait_for claude)" 0

start_owner
write_marker codex "$OWNER"
t_case 'another AI is being updated: this AI starts at once, with no line'
out="$(update_wait_for claude 2>&1)"
assert_eq "$?|$out" '0|'
t_case 'another AI is being updated: and it took no time'
assert_eq "$(elapsed update_wait_for claude)" 0

write_marker claude "$OWNER"
export SOA_UPDATE_WAIT=5
( sleep 2; rm -f "$marker" ) &
CLEARER=$!
t0=$SECONDS
out="$(update_wait_for claude 2>&1)"; rc=$?
took=$((SECONDS - t0))
wait "$CLEARER"
t_case 'its own AI is being updated: waits, says one plain line, then goes on'
assert_eq "$rc|$out" '0|  Updating Claude, one moment...'
t_case 'the wait lasted as long as the update, not longer than a second more'
[ "$took" -ge 1 ] && [ "$took" -le 4 ] && t_ok || t_bad "took $took s"

write_marker claude "$OWNER"
t0=$SECONDS
out="$(update_wait_for claude 2>&1)"; rc=$?
took=$((SECONDS - t0))
t_case 'update outlasts the cap: refused with one plain line'
assert_eq "$rc" 1
assert_contains "$out" 'Claude is still being updated. Try again in a minute, or pick another AI.'
t_case 'the cap is the time asked (5 s), not double'
[ "$took" -ge 5 ] && [ "$took" -le 7 ] && t_ok || t_bad "took $took s"

t_case 'a chat start with that AI during the update starts nothing and records nothing'
: >"$STUB_LOG"
_chat_go new claude '' "$(new_uuid)" 'brief' >/dev/null 2>&1 </dev/null
assert_eq "$([ -s "$STUB_LOG" ] && echo ran || echo clean)|$([ -f "$(history_file)" ] && wc -l <"$(history_file)" | tr -d ' ' || echo 0)" 'clean|0'
t_case 'the same for a project chat'
_project_chat_go solo claude '' site "$HOME/Work/p" 'brief' >/dev/null 2>&1 </dev/null
assert_eq "$([ -s "$STUB_LOG" ] && echo ran || echo clean)|$([ -f "$(history_file)" ] && wc -l <"$(history_file)" | tr -d ' ' || echo 0)" 'clean|0'
t_case 'a chat with ANOTHER AI starts at once while that update runs'
_chat_go new codex '' '' 'brief' >/dev/null 2>&1 </dev/null
assert_contains "$(cat "$STUB_LOG")" 'BIN=codex'

stop_owner
t_case 'owner process gone: the marker is ignored, no wait'
assert_eq "$(elapsed update_wait_for claude)" 0
start_owner
printf 'claude\t%s\t%s\n' "$OWNER" 'not-its-start-time' >"$marker"
t_case 'pid now belongs to another process (start time differs): no wait'
assert_eq "$(elapsed update_wait_for claude)" 0
printf 'claude\tnot-a-pid\t1\n' >"$marker"
t_case 'a garbled marker is ignored'
assert_eq "$(elapsed update_wait_for claude)" 0
printf 'Bad_Name\t%s\t%s\n' "$OWNER" "$(_proc_start "$OWNER")" >"$marker"
t_case 'a marker naming a bad AI id is ignored'
assert_eq "$(elapsed update_wait_for 'Bad_Name')" 0
stop_owner
rm -f "$marker"

# ---- the tools lock is never consulted
t_case 'the tools lock held by someone else, no marker: no wait'
soa_with_lock tools 20 sleep 3 &
LOCKER=$!
for ((i = 0; i < 100; i++)); do soa_with_lock tools 0 true && sleep 0.1 || break; done
assert_eq "$(elapsed update_wait_for claude)" 0
wait "$LOCKER"

# ---- the number is checked before any arithmetic
t_case 'update_wait_secs: whole numbers 5 to 900 are taken'
vals=''
for v in 5 10 180 900 010; do vals+="$(SOA_UPDATE_WAIT=$v update_wait_secs) "; done
assert_eq "$vals" '5 10 180 900 10 '
t_case 'update_wait_secs: anything else is 180'
vals=''
for v in '' 4 901 0 x 1.5 -5 ' 7' 1000 '5;6'; do vals+="$(SOA_UPDATE_WAIT=$v update_wait_secs) "; done
assert_eq "$vals" '180 180 180 180 180 180 180 180 180 180 '
t_case 'update_wait_secs: text that would run a command does not'
rm -f "$T_TMP/ran"
v="a[\$(touch $T_TMP/ran)]"
out="$(SOA_UPDATE_WAIT="$v" update_wait_secs)"
assert_eq "$out|$([ -e "$T_TMP/ran" ] && echo RAN || echo clean)" '180|clean'

# ---- the real updater writes and removes the marker, around each AI
hold="$T_TMP/hold"; rm -f "$hold" "$(_tools_stamp)"
export STUB_UPDATE_HOLD="$hold"
tools_update_background
t_case 'the updater names the AI it is replacing, with its own pid'
t_wait_for test -s "$marker"
IFS=$'\t' read -r mai mpid mstart <"$marker"
assert_eq "$mai|$(kill -0 "$mpid" 2>/dev/null && echo alive)|$([ "$mstart" = "$(_proc_start "$mpid")" ] && echo same)" 'claude|alive|same'
t_case 'a chat with that AI waits for the updater (marker present)'
_update_marker_live claude && t_ok || t_bad 'not live'
: >"$hold"
t_case 'when the AI update ends, the marker is gone'
t_wait_for test ! -e "$marker" && t_ok || t_bad 'still there'
t_case 'after a normal update ends, the tools lock is free within about 2 s'
lock_free=0
for _ in $(seq 10); do soa_with_lock tools 0 true >/dev/null 2>&1 && { lock_free=1; break; }; sleep 0.2; done
[ "$lock_free" = 1 ] && t_ok || t_bad 'the tools lock is still held 2 s after the update ended'

# ---- the updater is stopped part way: the update goes on, and so does the marker
started="$T_TMP/started"
quiet || t_bad 'the tools lock was never let go'
export STUB_UPDATE_STARTED="$started"
for sig in HUP TERM; do
    rm -f "$hold" "$(_tools_stamp)" "$marker" "$started"
    tools_update_background
    updater=$!
    # The update says "I am running" (and is marked by then): only now stop the updater.
    t_wait_for test -s "$started" || t_bad 'the update never started (tools lock busy?)'
    kill -"$sig" "$updater"
    t_wait_for bash -c "! kill -0 $updater 2>/dev/null"
    t_case "updater stopped with $sig: the AI update is still running, so its marker is still true"
    _update_marker_live claude && t_ok || t_bad 'marker gone or dead while the update runs'
    t_case "updater stopped with $sig: a chat start for that AI still waits (it waits, then is refused at a 5 s cap)"
    out="$(SOA_UPDATE_WAIT=5 update_wait_for claude 2>&1)"; rc=$?
    assert_eq "$rc" 1
    : >"$hold"
    t_case "updater stopped with $sig: when the update ends, the marker is dead and nothing waits"
    t_wait_for bash -c "IFS=\$'\t' read -r _ p _ <'$marker'; ! kill -0 \"\$p\" 2>/dev/null"
    assert_eq "$(elapsed update_wait_for claude)" 0
    quiet || t_bad 'the tools lock was never let go'
    rm -f "$hold" "$marker"
done

# ---- the EARLIEST moment: TERM or HUP right after the updater starts, 20 times.
# Whatever the timing: a running update always has a live marker.
bad=''
for i in $(seq 20); do
    rm -f "$hold" "$(_tools_stamp)" "$marker" "$started"
    tools_update_background
    updater=$!
    if [ $((i % 2)) = 0 ]; then kill -TERM "$updater"; else kill -HUP "$updater"; fi
    for _ in $(seq 25); do
        if [ -s "$started" ] && kill -0 "$(cat "$started" 2>/dev/null)" 2>/dev/null && ! _update_marker_live claude; then
            bad+=" run$i"; break
        fi
        sleep 0.06
    done
    : >"$hold"
    t_wait_for bash -c "! kill -0 $updater 2>/dev/null"
    quiet || t_bad 'the tools lock was never let go'
done
t_case 'the updater stopped at the earliest moment (20 runs): a running update was never unmarked'
[ -z "$bad" ] && t_ok || t_bad "unmarked while running:$bad"

# ---- the same with every marker write made slow, stopping at every point of the
# hand-over (before the first write, between the writes, after them)
source <(declare -f update_mark_set | sed '1s/update_mark_set/_real_update_mark_set/')
update_mark_set() { sleep 0.4; _real_update_mark_set "$@"; }
bad=''
for i in $(seq 0 11); do
    rm -f "$hold" "$(_tools_stamp)" "$marker" "$started"
    tools_update_background
    updater=$!
    sleep "$(printf '0.%02d' $((i * 9)))"
    kill -TERM "$updater"
    for _ in $(seq 30); do
        if [ -s "$started" ] && kill -0 "$(cat "$started" 2>/dev/null)" 2>/dev/null && ! _update_marker_live claude; then
            bad+=" run$i"; break
        fi
        sleep 0.05
    done
    : >"$hold"
    quiet || t_bad 'the tools lock was never let go'
done
t_case 'stopped at every point of a slow hand-over: a running update was never unmarked'
[ -z "$bad" ] && t_ok || t_bad "unmarked while running:$bad"
source <(declare -f _real_update_mark_set | sed '1s/_real_//')
unset -f _real_update_mark_set
rm -f "$hold" "$marker"
unset STUB_UPDATE_STARTED

# ---- Settings, "Update now" marks the AI too
quiet || t_bad 'the tools lock was never let go'
rm -f "$hold" "$(_tools_stamp)" "$marker"
( tools_update_now >/dev/null 2>&1 ) &
NOW=$!
t_case 'Update now names the AI it is replacing'
for _ in $(seq 100); do _update_marker_live claude && break; sleep 0.1; done
_update_marker_live claude && t_ok || t_bad 'no marker'
: >"$hold"
wait "$NOW"
t_case 'and the marker is dead when it ends'
assert_eq "$(elapsed update_wait_for claude)" 0
t_finish
