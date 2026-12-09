#!/usr/bin/env bash
# D7: `soa second-opinion` has its own time limit and cleans up on every exit
# path (time limit, signal, success). Nothing is left in the brain, and the
# whole process group of the second AI is gone afterwards.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2034
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/signin_world.sh"
signin_world
brain="$HOME/Work/brain"
printf 'Question\n' >"$T_TMP/ask.txt"
MSG='The second AI did not answer in time. Carry on without it, or ask again with a shorter question.'

# A Codex stand-in that starts a grandchild, records both pids, then sleeps.
slow_codex() {
    t_stub codex <<EOS
#!/usr/bin/env bash
case "\${1:-} \${2:-}" in 'login status') exit 0 ;; 'mcp list') echo '[]'; exit 0 ;; esac
case "\${1:-}" in --version) echo 9.9.9; exit 0 ;; esac
( exec sleep 300 ) &
echo "\$!" >"$T_TMP/grandchild.pid"
echo "\$\$" >"$T_TMP/child.pid"
ls -A "$brain/handoff" >"$T_TMP/handoff.during"
if [ -n "\${STUB_SLEEP:-}" ]; then sleep "\$STUB_SLEEP"; fi
cat >/dev/null
echo 'the answer'
exit 0
EOS
}
alive() { [ -s "$1" ] && kill -0 "$(cat "$1")" 2>/dev/null; }
leftovers() {
    { find "$brain" -name '.opinion*' 2>/dev/null
      find "${XDG_CACHE_HOME:-$HOME/.cache}/son-of-anton" -type f -name '*opinion*' 2>/dev/null
      find "$TMPDIR" -type f -name '*opinion*' 2>/dev/null; } | wc -l
}
second_lock_free() { soa_with_lock second 0 true; }

# ---- the limit setting ---------------------------------------------------------
t_case 'limit: default is a little under two minutes'
assert_eq "$(unset SOA_OPINION_LIMIT; _opinion_limit)" '110'
t_case 'limit: a sane setting is used'
assert_eq "$(SOA_OPINION_LIMIT=45 _opinion_limit)" '45'
for bad in abc 0 1 -5 99999 '' ' 7' '1e3' 4; do
    t_case "limit: [$bad] is not a sane setting, so the default is used"
    assert_eq "$(SOA_OPINION_LIMIT="$bad" _opinion_limit)" '110'
done
t_case 'brief: the pair brief tells the main AI the limit and what the line means'
brief="$(cat "$SOA_ROOT/briefs/pair.md")"
assert_contains "$brief" '{{OPINION_LIMIT}}'
assert_contains "$brief" "$MSG"

# ---- time runs out ----------------------------------------------------------------
slow_codex
rm -f "$T_TMP/grandchild.pid" "$T_TMP/child.pid"
start=$SECONDS
out="$(SOA_OPINION_LIMIT=5 STUB_SLEEP=120 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
took=$((SECONDS - start))
t_case 'time out: the one-line result is printed'
assert_contains "$out" "$MSG"
t_case 'time out: exit status 124'
assert_rc "$rc" 124
t_case 'time out: it ended soon after the limit (bounded)'
[ "$took" -le 19 ] && t_ok || t_bad "took $took s"
t_case 'time out: the second AI is gone'
alive "$T_TMP/child.pid" && t_bad 'still running' || t_ok
t_case 'time out: so is everything it started (the whole process group)'
alive "$T_TMP/grandchild.pid" && t_bad 'grandchild still running' || t_ok
t_case 'time out: nothing is left in the brain or the launcher folders'
assert_eq "$(leftovers)" '0'
t_case 'time out: while the second AI was running nothing of it was in the brain'
assert_eq "$(cat "$T_TMP/handoff.during")" ''
t_case 'time out: no answer file was made'
assert_eq "$(find "$brain/handoff" -mindepth 1 | wc -l)" '0'
t_case 'time out: the second-opinion lock is free again'
second_lock_free; assert_rc $? 0
t_case 'time out: the brain lock is free again'
soa_with_lock brain 0 true; assert_rc $? 0

# ---- a signal --------------------------------------------------------------------
for sig in TERM HUP INT; do
    rm -f "$T_TMP/grandchild.pid" "$T_TMP/child.pid" "$T_TMP/soa.pid"
    SOA_OPINION_LIMIT=60 STUB_SLEEP=120 t_sigint_default bash -c 'echo $$ >"$1"; shift; exec "$@"' x "$T_TMP/soa.pid" "$SOA_ROOT/bin/soa" second-opinion --ai codex --ask "$T_TMP/ask.txt" >"$T_TMP/sig.out" 2>&1 &
    job=$!
    t_wait_for test -s "$T_TMP/soa.pid"
    pid="$(cat "$T_TMP/soa.pid")"
    t_wait_for test -s "$T_TMP/child.pid"
    kill -"$sig" "$pid" 2>/dev/null
    t_wait_for bash -c "! kill -0 $pid 2>/dev/null"
    wait "$job" 2>/dev/null; rc=$?
    t_case "signal $sig: the command ended with a failing status"
    [ "$rc" -ne 0 ] && t_ok || t_bad "status $rc"
    t_case "signal $sig: the second AI and what it started are gone"
    t_wait_for bash -c "! kill -0 \$(cat $T_TMP/child.pid) 2>/dev/null && ! kill -0 \$(cat $T_TMP/grandchild.pid) 2>/dev/null"; assert_rc $? 0
    t_case "signal $sig: nothing is left behind"
    assert_eq "$(leftovers)" '0'
    t_case "signal $sig: the lock is free"
    second_lock_free; assert_rc $? 0
done

# ---- success ---------------------------------------------------------------------
rm -f "$T_TMP/grandchild.pid" "$T_TMP/child.pid"
out="$(SOA_OPINION_LIMIT=30 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
t_case 'success: status 0'
assert_rc "$rc" 0
t_case 'success: the answer is printed'
assert_contains "$out" 'the answer'
t_case 'success: the answer is saved in the brain'
assert_eq "$(cat "$brain/handoff/OPINION-brain.md")" 'the answer'
t_case 'success: no time-out line'
assert_not_contains "$out" 'did not answer in time'
t_case 'success: nothing but the answer is left in the brain'
assert_eq "$(ls -A "$brain/handoff")" 'OPINION-brain.md'
t_case 'success: and nothing in the launcher folders'
assert_eq "$(leftovers)" '0'
t_case 'success: the grandchild the stub left is not our concern, but the group is cleaned'
t_wait_for bash -c "! kill -0 \$(cat $T_TMP/grandchild.pid) 2>/dev/null"
alive "$T_TMP/grandchild.pid" && t_bad 'a leftover process survived' || t_ok

# ---- B1: what the second AI leaves running is stopped when it answers -----------------
rm -f "$T_TMP/grandchild.pid" "$T_TMP/child.pid"
out="$(SOA_OPINION_LIMIT=30 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
t_case 'B1: the answer came back'
assert_rc "$rc" 0
t_case 'B1: what the second AI left running is gone at once (no waiting)'
alive "$T_TMP/grandchild.pid" && t_bad 'a left-over process is still running' || t_ok
t_case 'B1: so the next second opinion starts at once'
second_lock_free; assert_rc $? 0
start=$SECONDS
out="$(SOA_OPINION_LIMIT=30 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
assert_rc "$rc" 0
t_case 'B1: ... and it did not wait for anything'
assert_not_contains "$out" 'still running'

# ---- S6: one limit means one limit ----------------------------------------------------
for lock in second brain; do
    marker="$T_TMP/hold-$lock"
    : >"$marker"
    ( soa_with_lock "$lock" 0 t_wait_for bash -c "[ ! -e '$marker' ]" ) &
    holder=$!
    t_wait_for bash -c "[ -e '$marker' ]"
    start=$SECONDS
    out="$(SOA_OPINION_LIMIT=25 SOA_OPINION_WAIT=60 SOA_BRAIN_LOCK_WAIT=30 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
    took=$((SECONDS - start))
    rm -f "$marker"; wait "$holder" 2>/dev/null
    t_case "S6 $lock busy for ever: the command still returns within the limit"
    [ "$took" -le 28 ] && t_ok || t_bad "took $took s"
    t_case "S6 $lock busy for ever: it gives up while the second AI would still have its minimum time (half of a short limit)"
    [ "$took" -le 19 ] && t_ok || t_bad "took $took s"
    t_case "S6 $lock busy for ever: it fails with a plain busy line"
    [ "$rc" -ne 0 ] && t_ok || t_bad "status $rc"
done

# ---- a refused second opinion leaves no history line ------------------------------
hist_lines() { [ -f "$(history_file)" ] && awk -F '\t' '$6 == "second"' "$(history_file)" | wc -l || echo 0; }
rm -f "$(history_file)" "$T_TMP/reg.once"
# The first record (the brain's own, while it is being prepared) works; the one
# made as the second AI is about to start is refused, as when the brain is busy.
out="$(chat_register() { if [ -e "$T_TMP/reg.once" ]; then return 75; fi; : >"$T_TMP/reg.once"; return 0; }; SOA_OPINION_LIMIT=30 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
t_case 'refused: the brain was busy, so the command fails with the busy status'
assert_rc "$rc" 74
t_case 'refused: the busy message is shown'
assert_contains "$out" 'Your brain is being updated just now'
t_case 'refused: no second-opinion line is left in the history'
assert_eq "$(hist_lines)" '0'
t_case 'refused: nothing is left in the launcher folders'
assert_eq "$(leftovers)" '0'
rm -f "$(history_file)"
out="$(SOA_OPINION_LIMIT=30 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
t_case 'control: a normal second opinion records exactly one history line'
assert_eq "$(hist_lines)" '1'

# ---- no safe place for the answer: refused, plainly, nothing asked --------------------
: >"$T_TMP/not-a-folder"
: >"$STUB_LOG"
out="$(XDG_CACHE_HOME="$T_TMP/not-a-folder" soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
t_case 'no cache folder: refused with a plain line'
assert_contains "$out" 'no safe place to keep the answer'
t_case 'no cache folder: exit status 2'
assert_rc "$rc" 2
t_case 'no cache folder: the second AI was not asked'
assert_eq "$(grep -c '^BIN=' "$STUB_LOG" 2>/dev/null)" '0'
t_case 'no cache folder: nothing was made in the root folder'
assert_eq "$(find / -maxdepth 1 -name 'opinion-answer.*' 2>/dev/null | wc -l)" '0'

# ---- R1: a helper in a NEW session does not hold any launcher lock ---------------------
t_stub codex <<EOS
#!/usr/bin/env bash
case "\${1:-} \${2:-}" in 'login status') exit 0 ;; 'mcp list') echo '[]'; exit 0 ;; esac
case "\${1:-}" in --version) echo 9.9.9; exit 0 ;; esac
setsid sleep 300 </dev/null >/dev/null 2>&1 &
echo "\$!" >"$T_TMP/stray.pid"
seen=''; for f in /proc/\$\$/fd/*; do [ -e "\$f" ] || continue; n=\${f##*/}; [ "\$n" -gt 2 ] 2>/dev/null && [ "\$n" -ne 255 ] && seen="\$seen\$n "; done
echo "\$seen" >"$T_TMP/fds.seen"
cat >/dev/null
echo 'the answer'
EOS
rm -f "$T_TMP/stray.pid"
out="$(SOA_OPINION_LIMIT=30 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
t_wait_for test -s "$T_TMP/stray.pid"
t_case 'R1: the answer came back'
assert_rc "$rc" 0
t_case 'R1: the helper in its own session is still alive (the launcher does not signal it)'
alive "$T_TMP/stray.pid" && t_ok || t_bad 'it was stopped'
t_case 'R1: yet the second-opinion lock is free at once'
second_lock_free; assert_rc $? 0
t_case 'R1: the brain lock is free too'
soa_with_lock brain 0 true; assert_rc $? 0
t_case 'R1: the scratch lock of the chat is not held by the helper either'
assert_eq "$(for f in /proc/"$(cat "$T_TMP/stray.pid")"/fd/*; do readlink "$f"; done 2>/dev/null | grep -c '\.lock')" '0'
t_case 'R1: the second AI itself was given no inherited descriptor above 2'
assert_eq "$(tr -d ' \n' <"$T_TMP/fds.seen")" ''
t_case 'R1: so the next second opinion starts at once'
start=$SECONDS
out="$(SOA_OPINION_LIMIT=30 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
assert_rc "$rc" 0
[ $((SECONDS - start)) -le 10 ] && t_ok || t_bad 'it waited'
# Only the helpers this test made are stopped, by their own pids.
[ -s "$T_TMP/stray.pid" ] && kill "$(cat "$T_TMP/stray.pid")" 2>/dev/null

# ---- N-1: the launcher's own helper flag does not reach the second AI --------------------
t_stub codex <<EOS
#!/usr/bin/env bash
case "\${1:-} \${2:-}" in 'login status') exit 0 ;; 'mcp list') echo '[]'; exit 0 ;; esac
case "\${1:-}" in --version) echo 9.9.9; exit 0 ;; esac
printf '%s\n' "\${SOA_LIMITED_REAP-unset}" >"$T_TMP/reap.seen"
cat >/dev/null
echo 'the answer'
EOS
rm -f "$T_TMP/reap.seen"
out="$(SOA_OPINION_LIMIT=30 soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
t_case 'N-1: the answer came back'
assert_rc "$rc" 0
t_case 'N-1: the second AI never saw SOA_LIMITED_REAP'
assert_eq "$(cat "$T_TMP/reap.seen" 2>/dev/null)" 'unset'

rm -f "$(history_file)"
# ---- S8: a signal during a wait acts within about a second --------------------------------
stuck_probe_codex() {
    t_stub codex <<EOS
#!/usr/bin/env bash
case "\${1:-} \${2:-}" in 'login status') exit 0 ;; 'mcp list') echo "\$\$" >"$T_TMP/mcp.pid"; exec sleep 60 ;; esac
case "\${1:-}" in --version) echo 9.9.9; exit 0 ;; esac
cat >/dev/null; echo 'the answer'
EOS
}
for sig in TERM INT; do
    # (a) waiting for another second opinion
    slow_codex
    marker="$T_TMP/hold-s8"; : >"$marker"
    ( soa_with_lock second 0 t_wait_for bash -c "[ ! -e '$marker' ]" ) &
    holder=$!
    t_wait_for bash -c "! soa_with_lock second 0 true"
    rm -f "$T_TMP/soa.pid" "$T_TMP/s8.out"
    SOA_OPINION_LIMIT=90 t_sigint_default bash -c 'echo $$ >"$1"; shift; exec "$@"' x "$T_TMP/soa.pid" "$SOA_ROOT/bin/soa" second-opinion --ai codex --ask "$T_TMP/ask.txt" >"$T_TMP/s8.out" 2>&1 &
    job=$!
    t_wait_for grep -q 'waiting for it to finish' "$T_TMP/s8.out"
    pid="$(cat "$T_TMP/soa.pid")"
    start=$SECONDS
    kill -"$sig" "$pid" 2>/dev/null
    t_wait_for bash -c "! kill -0 $pid 2>/dev/null"
    wait "$job" 2>/dev/null; rc=$?
    took=$((SECONDS - start))
    t_case "S8 $sig during the lock wait: it ends within about a second"
    [ "$took" -le 3 ] && t_ok || t_bad "took $took s"
    t_case "S8 $sig during the lock wait: with a failing status"
    [ "$rc" -ne 0 ] && t_ok || t_bad "status $rc"
    t_case "S8 $sig during the lock wait: nothing is left behind"
    assert_eq "$(leftovers)" '0'
    rm -f "$marker"; wait "$holder" 2>/dev/null
    # (b) during the Codex add-ons check
    stuck_probe_codex
    rm -f "$T_TMP/soa.pid" "$T_TMP/s8.out" "$T_TMP/mcp.pid"
    SOA_OPINION_LIMIT=90 t_sigint_default bash -c 'echo $$ >"$1"; shift; exec "$@"' x "$T_TMP/soa.pid" "$SOA_ROOT/bin/soa" second-opinion --ai codex --ask "$T_TMP/ask.txt" >"$T_TMP/s8.out" 2>&1 &
    job=$!
    t_wait_for test -s "$T_TMP/mcp.pid"
    pid="$(cat "$T_TMP/soa.pid")"
    start=$SECONDS
    kill -"$sig" "$pid" 2>/dev/null
    t_wait_for bash -c "! kill -0 $pid 2>/dev/null"
    wait "$job" 2>/dev/null; rc=$?
    took=$((SECONDS - start))
    t_case "S8 $sig during the add-ons check: it ends within about a second"
    [ "$took" -le 3 ] && t_ok || t_bad "took $took s"
    t_case "S8 $sig during the add-ons check: the stuck check is stopped too"
    t_wait_for bash -c "! kill -0 \$(cat $T_TMP/mcp.pid) 2>/dev/null"; assert_rc $? 0
    t_case "S8 $sig during the add-ons check: nothing is left and the locks are free"
    assert_eq "$(leftovers)" '0'
    second_lock_free; assert_rc $? 0
    t_case "S8 $sig during the add-ons check: no history line"
    assert_eq "$(hist_lines)" '0'
done
slow_codex

t_finish
