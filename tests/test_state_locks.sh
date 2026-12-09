#!/usr/bin/env bash
# Locks (lib/state.sh): a lock handle never leaks into programs started while
# it is held (review 1 D5, review 2 D7), and the lock folder used where flock
# is missing is taken over once its holder is gone (review 1 D4).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load
ui_init

lock_free() { soa_with_lock "$1" 0 true; }
held() { ! lock_free "$1"; }

# ---- children never inherit the lock (flock present) ----------------------
if command -v flock >/dev/null 2>&1; then
    t_case 'locks: a long-lived grandchild started under the lock does not keep it'
    started="$T_TMP/gc.pid"
    spawn() { ( exec 0</dev/null 1>/dev/null 2>&1; sleep 30 & printf '%s' "$!" >"$started" ) ; }
    soa_with_lock brain 2 spawn
    lock_free brain; assert_rc $? 0
    kill "$(cat "$started")" 2>/dev/null

    t_case 'locks: the grandchild has no open handle on the lock file'
    soa_with_lock brain 2 spawn
    gc="$(cat "$started")"
    held=0
    for f in /proc/"$gc"/fd/*; do
        case "$(readlink "$f" 2>/dev/null)" in *brain.lock*) held=1 ;; esac
    done
    assert_eq "$held" 0
    kill "$gc" 2>/dev/null

    t_case 'locks: the lock is really held while the command runs'
    inner() { lock_free brain; printf '%s' "$?"; }
    assert_eq "$(soa_with_lock brain 2 inner)" 75

    t_case 'locks: busy for the whole wait gives 75'
    ( soa_with_lock brain 5 sleep 3 ) & bg=$!
    t_wait_for held brain
    soa_with_lock brain 1 true; assert_rc $? 75
    wait "$bg"

    t_case 'locks: the status of the command comes back'
    soa_with_lock brain 2 sh -c 'exit 7'; assert_rc $? 7

    t_case 'locks: a holder killed with KILL frees the lock'
    ( soa_with_lock brain 5 sleep 30 >/dev/null 2>&1 ) & bg=$!
    t_wait_for held brain
    kill -KILL "$bg"; wait "$bg" 2>/dev/null
    soa_with_lock brain 3 true; assert_rc $? 0

    t_case 'locks: Ctrl+C reaching the lock keeper does not free a lock still in use'
    hold_and_check() { local k; for k in "${SOA_LOCK_KEEPERS[@]}"; do kill -INT "$k" 2>/dev/null; done; sleep 0.3; lock_free brain; printf '%s' "$?"; }
    assert_eq "$(soa_with_lock brain 2 hold_and_check)" 75

    t_case 'locks: a wait of 0 takes a free lock'
    soa_with_lock brain 0 true; assert_rc $? 0
fi

# ---- the lock folder where flock is missing --------------------------------
# Every system program but flock, as small wrapper scripts (never links).
mkdir -p "$T_TMP/noflock"
t_mirror_tools "$T_TMP/noflock" flock
NOFLOCK="$T_TMP/noflock"
nf() { PATH="$NOFLOCK" "$@"; }

t_case 'no flock: flock really is hidden'
nf command -v flock >/dev/null 2>&1 && t_bad 'flock still found' || t_ok

t_case 'no flock: a lock works and is given back'
nf soa_with_lock brain 1 true; rc=$?
nf soa_with_lock brain 1 true; assert_rc "$((rc + $?))" 0

t_case 'no flock: a holder killed with KILL does not keep the lock for ever'
( PATH="$NOFLOCK"; soa_with_lock brain 5 sleep 30 >/dev/null 2>&1 ) & bg=$!
t_wait_for test -L "$(state_dir)/locks/brain.lock.d"
kill -KILL "$bg"; wait "$bg" 2>/dev/null
nf soa_with_lock brain 2 true; assert_rc $? 0

t_case 'no flock: a live holder keeps it, and a waiter gives up with 75'
( PATH="$NOFLOCK"; soa_with_lock brain 5 sleep 4 ) & bg=$!
t_wait_for test -L "$(state_dir)/locks/brain.lock.d"
nf soa_with_lock brain 1 true; assert_rc $? 75
wait "$bg"

t_case 'no flock: a lock left by a process whose number was reused is taken over'
sleep 30 >/dev/null 2>&1 & other=$!
ln -s "$other 1 Jan 1970 not-its-start" "$(state_dir)/locks/brain.lock.d"
nf soa_with_lock brain 2 true; assert_rc $? 0
kill "$other" 2>/dev/null; wait "$other" 2>/dev/null

t_case 'no flock: a lock whose holder is gone is taken over'
ln -s "999999999 x" "$(state_dir)/locks/brain.lock.d"
nf soa_with_lock brain 2 true; assert_rc $? 0

t_case 'no flock: two waiters for a dead holder, exactly one holds it at a time'
ln -s "999999999 x" "$(state_dir)/locks/brain.lock.d"
inside() { mkdir "$T_TMP/inside" 2>/dev/null || { : >"$T_TMP/overlap"; return 0; }; sleep 0.5; rmdir "$T_TMP/inside"; printf 'x' >>"$T_TMP/wins"; }
rm -f "$T_TMP/overlap" "$T_TMP/wins"
( PATH="$NOFLOCK"; soa_with_lock brain 5 inside ) & w1=$!
( PATH="$NOFLOCK"; soa_with_lock brain 5 inside ) & w2=$!
wait "$w1" "$w2"
[ ! -e "$T_TMP/overlap" ] && assert_eq "$(cat "$T_TMP/wins")" xx || t_bad 'both were inside at once'

t_case 'no flock: two waiters racing a stale lock with no wait: exactly one wins'
ln -s "999999999 x" "$(state_dir)/locks/brain.lock.d"
rm -f "$T_TMP/overlap" "$T_TMP/wins"
inside2() { sleep 1; printf 'x' >>"$T_TMP/wins"; }
( PATH="$NOFLOCK"; soa_with_lock brain 0 inside2 ) & w1=$!
( PATH="$NOFLOCK"; soa_with_lock brain 0 inside2 ) & w2=$!
wait "$w1"; r1=$?; wait "$w2"; r2=$?
assert_eq "$(cat "$T_TMP/wins" 2>/dev/null)|$((r1 + r2))" 'x|75'

t_case 'no flock: the status of the command comes back'
nf soa_with_lock brain 1 sh -c 'exit 7'; assert_rc $? 7

# ---- wait values are never used in arithmetic as text -----------------------
t_case 'wait: a wait argument that is code runs nothing (no flock)'
rm -f "$T_TMP/X"
nf soa_with_lock brain 'a[$(touch "$T_TMP/X")]' true; rc=$?
[ ! -e "$T_TMP/X" ] && assert_rc "$rc" 0 || t_bad 'the wait text was run'

t_case 'wait: SOA_BRAIN_LOCK_WAIT that is code runs nothing (no flock)'
rm -f "$T_TMP/X"
SOA_BRAIN_LOCK_WAIT='a[$(touch "$T_TMP/X")]'
nf soa_with_lock brain "$SOA_BRAIN_LOCK_WAIT" true; rc=$?
[ ! -e "$T_TMP/X" ] && assert_rc "$rc" 0 || t_bad 'the wait text was run'
SOA_BRAIN_LOCK_WAIT=30

t_case 'wait: code as the wait runs nothing (flock, if present)'
rm -f "$T_TMP/X"
soa_with_lock brain 'a[$(touch "$T_TMP/X")]' true; rc=$?
[ ! -e "$T_TMP/X" ] && assert_rc "$rc" 0 || t_bad 'the wait text was run'

t_case 'wait: 08 and 007 are plain numbers (not octal)'
nf soa_with_lock brain 08 true; rc=$?
nf soa_with_lock brain 007 true; assert_rc "$((rc + $?))" 0

t_case 'soa_num: plain numbers in range stay, everything else is the default'
assert_eq "$(soa_num 5 0 10 7)|$(soa_num 0 0 10 7)|$(soa_num 11 0 10 7)|$(soa_num -1 0 10 7)|$(soa_num '' 0 10 7)|$(soa_num 1.5 0 10 7)|$(soa_num 000000009 0 99 7)|$(soa_num 1234567890 0 9999999999 7)|$(soa_num 'a[$(touch "$T_TMP/X")]' 0 10 7)" '5|0|7|7|7|7|9|7|7'

t_case 'wait: hostile text through each caller variable and directly runs nothing, flock hidden and present'
rm -f "$T_TMP/X"
hostile="a[\$(touch $T_TMP/X)]"
SOA_BRAIN_LOCK_WAIT="$hostile" SOA_OPINION_WAIT="$hostile" SOA_TIDY_WAIT="$hostile"
bad=''
for w in "$SOA_BRAIN_LOCK_WAIT" "$SOA_OPINION_WAIT" "$SOA_TIDY_WAIT" "$hostile"; do
    nf soa_with_lock brain "$w" true || bad="$bad nf"
    soa_with_lock brain "$w" true || bad="$bad fl"
    nf _soa_mkdir_lock "$(state_dir)/locks/brain.lock.d" "$w" true || bad="$bad mk"
done
[ ! -e "$T_TMP/X" ] && [ -z "$bad" ] && t_ok || t_bad "X made: $([ -e "$T_TMP/X" ] && echo yes || echo no), failures:$bad"
SOA_BRAIN_LOCK_WAIT=30 SOA_OPINION_WAIT=30 SOA_TIDY_WAIT=10

t_case 'run_limited: a hostile time runs nothing, uses 20 s and the command runs'
rm -f "$T_TMP/X"
run_limited "a[\$(touch $T_TMP/X)]" true; rc=$?
[ ! -e "$T_TMP/X" ] && assert_rc "$rc" 0 || t_bad 'the time text was run'

t_case 'wait: a bad wait becomes 30 s, plain numbers stay'
assert_eq "$(_soa_lock_wait '1;2')|$(_soa_lock_wait '')|$(_soa_lock_wait 1234567)|$(_soa_lock_wait 12)" '30|30|30|12'

# ---- start times without ps lstart (busybox) --------------------------------
NOPS="$T_TMP/nops"; mkdir -p "$NOPS"
t_mirror_tools "$NOPS" flock ps
printf '#!/bin/sh\nexit 0\n' | t_stub_in "$NOPS" ps
t_stub_in "$NOPS" holdsleep <<'EOS'
#!/bin/sh
echo "$$" >"$HOLD_PID"
exec sleep "$1"
EOS
export HOLD_PID="$T_TMP/hold.pid"

t_case 'start: with no ps start time, the /proc start is used (field 22)'
sleep 30 >/dev/null 2>&1 & other=$!
want="$(sed 's/.*) //' "/proc/$other/stat" | cut -d' ' -f20)"
assert_eq "$(PATH="$NOPS" _soa_proc_start "$other")" "$want"

t_case 'start: a command name with spaces and ")" does not shift the field'
t_stub_in "$NOPS" 'a) b (c' <<'EOS'
#!/bin/sh
sleep 30 &
wait
EOS
"$NOPS/a) b (c" >/dev/null 2>&1 & odd=$!
t_wait_for grep -q '^[0-9]* (a) b (c)' "/proc/$odd/stat"
want="$(sed 's/.*) //' "/proc/$odd/stat" | cut -d' ' -f20)"
got="$(PATH="$NOPS" _soa_proc_start "$odd")"
[[ "$got" =~ ^[0-9]+$ ]] && assert_eq "$got" "$want" || t_bad "got [$got] want [$want]"
kill "$odd" 2>/dev/null; pkill -P "$odd" 2>/dev/null; wait "$odd" 2>/dev/null

t_case 'start: no ps start time, holder killed with KILL: the next lock is not 75'
rm -f "$HOLD_PID"
( PATH="$NOPS"; soa_with_lock brain 5 holdsleep 30 >/dev/null 2>&1 ) & bg=$!
t_wait_for test -L "$(state_dir)/locks/brain.lock.d"
t_wait_for test -s "$HOLD_PID"
kill -KILL "$bg"; wait "$bg" 2>/dev/null
PATH="$NOPS" soa_with_lock brain 2 true; assert_rc $? 0
kill "$(cat "$HOLD_PID")" 2>/dev/null

t_case 'start: no ps start time, the holder records its /proc start in the link'
( PATH="$NOPS"; soa_with_lock brain 5 holdsleep 30 >/dev/null 2>&1 ) & bg=$!
t_wait_for test -L "$(state_dir)/locks/brain.lock.d"
t_wait_for test -s "$HOLD_PID"
link="$(readlink "$(state_dir)/locks/brain.lock.d")"
[[ "$link" =~ ^$bg\ [0-9]+$ ]] && t_ok || t_bad "link is [$link]"
PATH="$NOPS" soa_with_lock brain 1 true; rc=$?
kill "$bg" 2>/dev/null; kill "$(cat "$HOLD_PID")" 2>/dev/null; wait "$bg" 2>/dev/null
rm -f "$(state_dir)/locks/brain.lock.d"
t_case 'start: ... and a live holder is not taken over'
assert_rc "$rc" 75

t_case 'start: no ps start time, reused pid (live pid, wrong start) is taken over'
ln -s "$other 1 not-its-start" "$(state_dir)/locks/brain.lock.d"
PATH="$NOPS" soa_with_lock brain 2 true; assert_rc $? 0

t_case 'start: no start recorded at all and the pid is gone: taken over'
ln -s "999999999 " "$(state_dir)/locks/brain.lock.d"
nf soa_with_lock brain 2 true; assert_rc $? 0

t_case 'start: no start recorded at all and the pid is alive: not taken over'
ln -s "$other " "$(state_dir)/locks/brain.lock.d"
nf soa_with_lock brain 1 true; rc=$?
rm -f "$(state_dir)/locks/brain.lock.d"
assert_rc "$rc" 75
kill "$other" 2>/dev/null; wait "$other" 2>/dev/null

# ---- the launcher closed (HUP) while it holds the lock, no flock -------------
t_case 'no flock: a holder that gets HUP leaves a lock the next caller takes'
rm -f "$HOLD_PID"
( PATH="$NOFLOCK"; soa_with_lock brain 5 sleep 30 >/dev/null 2>&1 ) & bg=$!
t_wait_for test -L "$(state_dir)/locks/brain.lock.d"
kill -HUP "$bg"; wait "$bg" 2>/dev/null
nf soa_with_lock brain 2 true; assert_rc $? 0

# ---- the "same holder" guard on removal ---------------------------------------
t_case 'take over: a link that now names a different, live holder is NOT removed'
lockl="$(state_dir)/locks/brain.lock.d"
live="$$ $(_soa_proc_start "$$")"
rm -f "$lockl"; ln -s "$live" "$lockl"
# We checked the stale owner "999999999 x", but a fresh live holder took over meanwhile.
_soa_lock_take_over "$lockl" "999999999 x"
assert_eq "$(readlink "$lockl")" "$live"
rm -f "$lockl"

t_case 'take over: a link that still names the stale holder is removed'
ln -s "999999999 x" "$lockl"
_soa_lock_take_over "$lockl" "999999999 x"
[ ! -e "$lockl" ] && [ ! -L "$lockl" ] && t_ok || t_bad 'the link is still there'

# ---- a marker folder left by a killed waiter -----------------------------------
t_case 'take over: an old marker folder does not block takeovers for ever'
rm -f "$lockl"; ln -s "999999999 x" "$lockl"
mark="$lockl.gone-$(printf '%s' '999999999 x' | cksum | cut -d' ' -f1)"
mkdir "$mark"; touch -d '5 minutes ago' "$mark"
nf soa_with_lock brain 0 true; assert_rc $? 0

t_case 'take over: a fresh marker folder is respected (another waiter is at it)'
rm -f "$lockl"; ln -s "999999999 x" "$lockl"
mkdir "$mark"
nf soa_with_lock brain 0 true; rc=$?
rmdir "$mark"; rm -f "$lockl"
assert_rc "$rc" 75


# ---- letting go in a signal handler is bounded ---------------------------------
# A stand-in keeper the stop cannot reach (no such process) whose pipe stays
# open: soa_locks_let_go must still return within about 2 s in all, never hang.
t_case 'let go: two keepers that do not stop never hold the handler past about 3 s in all'
exec {standin1}< <(exec sleep 10)
standin1_pid=$!
exec {standin2}< <(exec sleep 10)
standin2_pid=$!
SOA_LOCK_KEEPERS=(2147483646 2147483645) SOA_LOCK_FDS=("$standin1" "$standin2")
start=$SECONDS
soa_locks_let_go
took=$((SECONDS - start))
kill "$standin1_pid" "$standin2_pid" 2>/dev/null
[ "$took" -le 3 ] && t_ok || t_bad "took $took s"
t_case 'let go: and the lists are cleared'
assert_eq "${#SOA_LOCK_KEEPERS[@]}|${#SOA_LOCK_FDS[@]}" '0|0'

# ---- the normal release waits longer: until the lock is really free ----------
# A keeper slow to let go (3 s after it is stopped): soa_with_lock returns only
# once the lock is free, so the next caller is never told "busy" by mistake.
if command -v flock >/dev/null 2>&1; then
    real_flock="$(command -v flock)"
    t_stub flock <<EOS
#!/bin/bash
args=()
while [ \$# -gt 0 ]; do
    case "\$1" in -o | -n) args+=("\$1"); shift ;; -w) args+=("\$1" "\$2"); shift 2 ;; *) break ;; esac
done
lock="\$1"; shift
exec '$real_flock' "\${args[@]}" "\$lock" bash -c '"\$@"; sleep 3' bash "\$@"
EOS
    hash -r
    soa_with_lock slowkeeper 2 true
    rc=$?
    rm -f "$T_TMP/bin/flock"; hash -r
    t_case 'normal release: a keeper slow to let go is waited for, and the lock is free at once after'
    assert_eq "$rc|$(soa_with_lock slowkeeper 0 true; echo $?)" '0|0'
fi

t_finish
