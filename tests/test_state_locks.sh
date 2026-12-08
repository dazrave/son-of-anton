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
    t_wait_for test -n "$(ls "$(state_dir)/locks" 2>/dev/null)"
    sleep 0.5
    soa_with_lock brain 1 true; assert_rc $? 75
    wait "$bg"

    t_case 'locks: the status of the command comes back'
    soa_with_lock brain 2 sh -c 'exit 7'; assert_rc $? 7

    t_case 'locks: a holder killed with KILL frees the lock'
    ( soa_with_lock brain 5 sleep 30 >/dev/null 2>&1 ) & bg=$!
    sleep 0.5
    kill -KILL "$bg"; wait "$bg" 2>/dev/null
    soa_with_lock brain 3 true; assert_rc $? 0

    t_case 'locks: Ctrl+C reaching the lock keeper does not free a lock still in use'
    hold_and_check() { local k; for k in "${SOA_LOCK_KEEPERS[@]}"; do kill -INT "$k" 2>/dev/null; done; sleep 0.3; lock_free brain; printf '%s' "$?"; }
    assert_eq "$(soa_with_lock brain 2 hold_and_check)" 75

    t_case 'locks: a wait of 0 takes a free lock'
    soa_with_lock brain 0 true; assert_rc $? 0
fi

# ---- the lock folder where flock is missing --------------------------------
no_flock_path() {
    local dir f
    mkdir -p "$T_TMP/noflock"
    for dir in /usr/local/bin /usr/bin /bin; do
        for f in "$dir"/*; do
            [ "${f##*/}" = flock ] || [ -e "$T_TMP/noflock/${f##*/}" ] || ln -s "$f" "$T_TMP/noflock/${f##*/}" 2>/dev/null
        done
    done
    printf '%s' "$T_TMP/noflock"
}
NOFLOCK="$(no_flock_path)"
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
sleep 0.5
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

t_finish
