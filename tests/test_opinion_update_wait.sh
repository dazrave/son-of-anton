#!/usr/bin/env bash
# A second opinion waits while ITS AI is being updated by a live updater (inside
# the one time limit), refuses plainly when it is still updating at the cap, and
# does not wait at all for a dead marker.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2034,SC2031,SC2030
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/signin_world.sh"
signin_world
printf 'Question\n' >"$T_TMP/ask.txt"
marker="$(state_dir)/updating"
mkdir -p "$(state_dir)"
STUB_ANSWER='the answer'; export STUB_ANSWER
hist() { [ -f "$(history_file)" ] && awk -F '\t' '$6 == "second"' "$(history_file)" | wc -l || echo 0; }
start_owner() { sleep 120 & OWNER=$!; }
stop_owner() { kill "$OWNER" 2>/dev/null; wait "$OWNER" 2>/dev/null; return 0; }
write_marker() { printf '%s\t%s\t%s\n' "$1" "$2" "$(_proc_start "$2")" >"$marker"; }
second_lock_free() { soa_with_lock second 0 true; }
plain='Codex is still being updated. Try again in a minute, or pick another AI.'

# ---- a dead marker: no wait at all --------------------------------------------------
sleep 1 & dead=$!; wait "$dead" 2>/dev/null
write_marker codex "$dead"
rm -f "$(history_file)"; : >"$STUB_LOG"
start=$SECONDS
out="$(SOA_OPINION_LIMIT=40 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
t_case 'dead marker: the second opinion runs, no wait'
assert_rc "$rc" 0
[ $((SECONDS - start)) -le 4 ] && t_ok || t_bad "took $((SECONDS - start)) s"
t_case 'dead marker: no "Updating" line'
assert_not_contains "$out" 'Updating Codex'

# ---- a live update that ends: wait, then run ----------------------------------------------
start_owner
write_marker codex "$OWNER"
( sleep 2; rm -f "$marker" ) &
clearer=$!
rm -f "$(history_file)"; : >"$STUB_LOG"
start=$SECONDS
out="$(SOA_UPDATE_WAIT=30 SOA_OPINION_LIMIT=60 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
took=$((SECONDS - start))
wait "$clearer" 2>/dev/null
t_case 'live update that ends: says one plain line, waits, then runs'
assert_rc "$rc" 0
assert_contains "$out" 'Updating Codex, one moment...'
assert_contains "$out" 'the answer'
t_case 'live update that ends: it waited for the update (about two seconds)'
[ "$took" -ge 1 ] && [ "$took" -le 8 ] && t_ok || t_bad "took $took s"
t_case 'live update that ends: the AI started and one history line was written'
assert_eq "$(grep -c '^BIN=codex' "$STUB_LOG")|$(hist)" '1|1'

# ---- still updating at the cap: refused, nothing recorded ------------------------------------
write_marker codex "$OWNER"
rm -f "$(history_file)"; : >"$STUB_LOG"
start=$SECONDS
out="$(SOA_UPDATE_WAIT=5 SOA_OPINION_LIMIT=60 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
took=$((SECONDS - start))
t_case 'still updating at the cap: refused with the plain line'
assert_contains "$out" "$plain"
t_case 'still updating at the cap: a failing status'
[ "$rc" -ne 0 ] && t_ok || t_bad "status $rc"
t_case 'still updating at the cap: it waited the cap, not more'
[ "$took" -ge 4 ] && [ "$took" -le 9 ] && t_ok || t_bad "took $took s"
t_case 'still updating at the cap: the AI never started and no history line was left'
assert_eq "$(grep -c '^BIN=' "$STUB_LOG")|$(hist)" '0|0'
t_case 'still updating at the cap: the second-opinion lock is free'
second_lock_free; assert_rc $? 0
t_case 'still updating at the cap: nothing left in the launcher folders'
assert_eq "$(find "${XDG_CACHE_HOME:-$HOME/.cache}/son-of-anton" -type f -name '*opinion*' 2>/dev/null | wc -l)" '0'

# ---- the wait counts inside the one limit ------------------------------------------------------
start=$SECONDS
out="$(SOA_UPDATE_WAIT=900 SOA_OPINION_LIMIT=25 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
took=$((SECONDS - start))
t_case 'inside the limit: a 900 s wait cannot outlast a 25 s limit'
[ "$took" -le 28 ] && [ "$rc" -ne 0 ] && t_ok || t_bad "took $took s, status $rc"

# ---- a signal during the wait acts within about a second ----------------------------------------
for sig in TERM INT; do
    rm -f "$T_TMP/soa.pid" "$T_TMP/up.out"
    SOA_UPDATE_WAIT=300 SOA_OPINION_LIMIT=600 t_sigint_default bash -c 'echo $$ >"$1"; shift; exec "$@"' x "$T_TMP/soa.pid" "$SOA_ROOT/bin/soa" second-opinion --ai codex --ask "$T_TMP/ask.txt" >"$T_TMP/up.out" 2>&1 &
    job=$!
    t_wait_for grep -q 'Updating Codex' "$T_TMP/up.out"
    pid="$(cat "$T_TMP/soa.pid")"
    start=$SECONDS
    kill -"$sig" "$pid" 2>/dev/null
    t_wait_for bash -c "! kill -0 $pid 2>/dev/null"
    wait "$job" 2>/dev/null
    t_case "$sig during the update wait: it ends within about a second"
    [ $((SECONDS - start)) -le 3 ] && t_ok || t_bad "took $((SECONDS - start)) s"
    t_case "$sig during the update wait: lock free, nothing recorded"
    second_lock_free; assert_rc $? 0
    assert_eq "$(hist)" '0'
done
rm -f "$marker"
stop_owner

t_finish
