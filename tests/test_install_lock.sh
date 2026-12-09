#!/usr/bin/env bash
# The installer's lock (install.sh) and the launcher's lock (lib/state.sh) are
# one lock: the folder state_dir/locks, name "install" (install.lock with
# flock, install.lock.d where flock is missing). Start times are written and
# read the same way by both.
# shellcheck source=tests/helpers.sh disable=SC2030,SC2031,SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load
ui_init

INSTALL="$SOA_ROOT/install.sh"
STATE="$SOA_ROOT/lib/state.sh"
REAL_PS="$(command -v ps)"
export REAL_PS

# The installer's functions on their own (it cannot be sourced: it runs main).
fn_text() { sed -n "/^$2() {/,/^}/p" "$1"; }
{
    sed -n '/^have() /p;/^state_dir() /p' "$INSTALL"
    for f in _soa_proc_start install_lock_gone install_lock_take_over with_install_lock; do fn_text "$INSTALL" "$f"; done
} >"$T_TMP/inst.sh"
export INST_SH="$T_TMP/inst.sh"
# The same start-time functions as if /proc did not exist (macOS, busybox
# without it): only the ps path is left. Plain text substitution into a copy.
mkdir -p "$T_TMP/noproc"
fn_text "$STATE" _soa_proc_start | sed "s|/proc/|$T_TMP/noproc/|" >"$T_TMP/np_state.sh"
fn_text "$INSTALL" _soa_proc_start | sed "s|/proc/|$T_TMP/noproc/|" >"$T_TMP/np_inst.sh"
export NP_INST="$T_TMP/np_inst.sh"

NOFLOCK="$T_TMP/noflock"; mkdir -p "$NOFLOCK"
t_mirror_tools "$NOFLOCK" flock
t_stub_in "$NOFLOCK" holdsleep <<'EOS'
#!/bin/sh
echo "$$" >"$HOLD_PID"
exec sleep "$1"
EOS
export HOLD_PID="$T_TMP/hold.pid"
LOCKS="$(state_dir)/locks"
LINK="$LOCKS/install.lock.d"

# The installer's lock, in its own process. PATH_FOR: noflock or the real one.
inst() { PATH="$NOFLOCK" DRY=0 "$BASH" -c '. "$INST_SH"; with_install_lock "$@"' _ "$@"; }
inst_flock() { DRY=0 "$BASH" -c '. "$INST_SH"; with_install_lock "$@"' _ "$@"; }
nf() { PATH="$NOFLOCK" "$@"; }
link_here() { [ -L "$LINK" ]; }

# ---- one shared start-time function -------------------------------------------
t_case 'start: the two function bodies are identical'
a="$(fn_text "$STATE" _soa_proc_start)"; b="$(fn_text "$INSTALL" _soa_proc_start)"
[ -n "$a" ] && assert_eq "$a" "$b" || t_bad 'function not found'

t_case 'start: install.sh says to keep it identical'
assert_contains "$(grep -c 'keep identical to _soa_proc_start in lib/state.sh' "$INSTALL")" 1

sleep 30 >/dev/null 2>&1 & live=$!
inst_start() { PATH="${PATH_FOR:-$PATH}" "$BASH" -c '. "$INST_SH"; _soa_proc_start "$1"' _ "$1"; }

t_case 'start: both give the same string for a live process'
x="$(_soa_proc_start "$live")"; y="$(inst_start "$live")"
[ -n "$x" ] && assert_eq "$x" "$y" || t_bad "launcher [$x] installer [$y]"

t_case 'start: the string has no runs of spaces and no padding'
case "$x" in *'  '* | ' '* | *' ') t_bad "[$x]" ;; *) t_ok ;; esac

NOPS="$T_TMP/nops"; mkdir -p "$NOPS"
t_mirror_tools "$NOPS" flock ps
printf '#!/bin/sh\nexit 0\n' | t_stub_in "$NOPS" ps
t_case 'start: with no ps start time, both give the /proc field and the same string'
x="$(PATH="$NOPS" _soa_proc_start "$live")"; y="$(PATH_FOR="$NOPS" inst_start "$live")"
want="$(sed 's/.*) //' "/proc/$live/stat" | cut -d' ' -f20)"
[ -n "$want" ] && assert_eq "$x|$y" "$want|$want" || t_bad "launcher [$x] installer [$y]"

NOPAD="$T_TMP/nopad"; mkdir -p "$NOPAD"
t_mirror_tools "$NOPAD" flock ps
t_stub_in "$NOPAD" ps <<'EOS'
#!/bin/sh
# lstart as ps prints it on the 8th: the day is padded with a space.
case "$*" in
    *lstart=*)
        for last; do :; done
        kill -0 "$last" 2>/dev/null || exit 1
        echo "Tue Dec  8 10:00:00 2026"
        exit 0 ;;
esac
exec "$REAL_PS" "$@"
EOS
t_case 'start: a one-digit day gives the same single-spaced text on both sides'
x="$(PATH="$NOPAD" "$BASH" -c '. "$1"; _soa_proc_start "$2"' _ "$T_TMP/np_state.sh" "$live")"
y="$(PATH="$NOPAD" "$BASH" -c '. "$INST_SH"; . "$NP_INST"; _soa_proc_start "$1"' _ "$live")"
assert_eq "$x|$y" 'Tue Dec 8 10:00:00 2026|Tue Dec 8 10:00:00 2026'

# ---- bash 3.2 ----------------------------------------------------------------
t_case 'bash 3.2: no 4.x constructs in the installer lock code'
bad=''
for f in _soa_proc_start install_lock_gone install_lock_take_over with_install_lock; do
    fn_text "$INSTALL" "$f" | grep -v '^ *#' | grep -nE 'mapfile|readarray|\{[A-Za-z_]+\}[<>]|\$\{[A-Za-z_]+(,,|\^\^|,|\^)[^}]*\}|local +-n|declare +-[A-Za-z]*[AnN]|=~|&>>|coproc|;;&|;&' && bad="$bad $f"
done
[ -z "$bad" ] && t_ok || t_bad "found in:$bad"

t_case 'bash 3.2: the lock function keeps its variables to itself'
out="$(PATH="$NOFLOCK" DRY=0 "$BASH" -c '. "$INST_SH"; with_install_lock true; echo "[${rc+x}${tries+x}${me+x}${owner+x}${wait_s+x}${self+x}${lock+x}${takeovers+x}]"')"
assert_eq "$out" '[]'

if [ -x /bin/bash32 ] || command -v bash-3.2 >/dev/null 2>&1; then
    : # a real 3.2 would run the cases below too; none is installed on the usual machines
fi

# ---- the installer's lock without flock ---------------------------------------
t_case 'no flock: the installer lock works and is given back'
inst true; rc=$?
{ ! link_here; } && assert_rc "$rc" 0 || t_bad 'link left behind'
inst true; assert_rc $? 0

t_case 'no flock: the command status comes back'
inst sh -c 'exit 7'; assert_rc $? 7

t_case 'no flock: a dry run takes no lock'
PATH="$NOFLOCK" DRY=1 "$BASH" -c '. "$INST_SH"; with_install_lock true; [ ! -L "$1" ]' _ "$LINK"; assert_rc $? 0

t_case 'no flock: a holder killed with KILL is taken over'
rm -f "$HOLD_PID"
( inst holdsleep 30 >/dev/null 2>&1 ) & bg=$!
t_wait_for link_here; t_wait_for test -s "$HOLD_PID"
holder="$(readlink "$LINK")"; hp="${holder%% *}"
kill -KILL "$hp"; wait "$bg" 2>/dev/null
SOA_INSTALL_LOCK_WAIT=2 inst true; rc=$?
kill "$(cat "$HOLD_PID")" 2>/dev/null
assert_rc "$rc" 0

t_case 'no flock: a live holder gives 75 after the wait'
( inst holdsleep 4 ) & bg=$!
t_wait_for link_here
SOA_INSTALL_LOCK_WAIT=1 inst true; assert_rc $? 75
wait "$bg"

t_case 'no flock: a reused pid (live pid, wrong start) is taken over'
ln -s "$live 1 Jan 1970 not-its-start" "$LINK"
SOA_INSTALL_LOCK_WAIT=2 inst true; assert_rc $? 0

t_case 'no flock: the installer writes a link of the form "PID START"'
export LINK
t_stub_in "$NOFLOCK" showlink <<'EOS'
#!/bin/sh
readlink "$LINK"
EOS
out="$(inst showlink)"
[[ "$out" =~ ^[0-9]+\ .+[^\ ]$ ]] && t_ok || t_bad "[$out]"

t_case 'no flock: a holder with no start recorded and a dead pid is taken over'
ln -s "999999999 " "$LINK"
SOA_INSTALL_LOCK_WAIT=2 inst true; assert_rc $? 0

t_case 'no flock: an old takeover marker folder does not block for ever'
ln -s "999999999 x" "$LINK"
mark="$LINK.gone-$(printf '%s' '999999999 x' | cksum | cut -d' ' -f1)"
mkdir "$mark"; touch -d '5 minutes ago' "$mark"
SOA_INSTALL_LOCK_WAIT=0 inst true; assert_rc $? 0

t_case 'no flock: a link that now names another live holder is not removed'
ln -s "$$ $(_soa_proc_start "$$")" "$LINK"
keep="$(readlink "$LINK")"
PATH="$NOFLOCK" "$BASH" -c '. "$INST_SH"; install_lock_take_over "$1" "999999999 x"' _ "$LINK"
assert_eq "$(readlink "$LINK")" "$keep"
rm -f "$LINK"

t_case 'no flock: a real folder left by an older version is waited for'
mkdir "$LINK"
SOA_INSTALL_LOCK_WAIT=1 inst true; rc=$?
rmdir "$LINK"
inst true
assert_rc "$rc$?" 750

t_case 'wait: SOA_INSTALL_LOCK_WAIT that is code runs nothing'
rm -f "$T_TMP/X"
SOA_INSTALL_LOCK_WAIT="a[\$(touch $T_TMP/X)]" inst true; rc=$?
[ ! -e "$T_TMP/X" ] && assert_rc "$rc" 0 || t_bad 'the wait text was run'

t_case 'wait: 08 is a plain number (not octal)'
SOA_INSTALL_LOCK_WAIT=08 inst true; assert_rc $? 0

# ---- both ways, the launcher and the installer, flock hidden --------------------
t_case 'cross (no flock): launcher holds, installer waits and gives 75'
( nf soa_with_lock install 5 holdsleep 4 ) & bg=$!
t_wait_for link_here
SOA_INSTALL_LOCK_WAIT=1 inst true; assert_rc $? 75
wait "$bg"
t_case 'cross (no flock): ... and when the launcher is done the installer gets it'
inst true; assert_rc $? 0

t_case 'cross (no flock): installer holds, launcher waits and gives 75'
( inst holdsleep 4 ) & bg=$!
t_wait_for link_here
nf soa_with_lock install 1 true; assert_rc $? 75
wait "$bg"
t_case 'cross (no flock): ... and when the installer is done the launcher gets it'
nf soa_with_lock install 1 true; assert_rc $? 0

t_case 'cross (no flock, one-digit day, ps only): neither side takes the other live lock'
inst_np() { PATH="$NOPAD" DRY=0 "$BASH" -c '. "$INST_SH"; . "$NP_INST"; with_install_lock "$@"' _ "$@"; }
( . "$T_TMP/np_state.sh"; PATH="$NOPAD"; soa_with_lock install 5 sleep 4 ) & bg=$!
t_wait_for link_here
SOA_INSTALL_LOCK_WAIT=1 inst_np true; r1=$?
wait "$bg"
( SOA_INSTALL_LOCK_WAIT=5 inst_np sleep 4 ) & bg=$!
t_wait_for link_here
( . "$T_TMP/np_state.sh"; PATH="$NOPAD"; soa_with_lock install 1 true ); r2=$?
wait "$bg"
assert_eq "$r1|$r2" '75|75'

# ---- with flock (when it is there) ----------------------------------------------
if command -v flock >/dev/null 2>&1; then
    t_stub_in "$T_TMP/bin" fdlist <<'EOS'
#!/bin/sh
for f in /proc/$$/fd/*; do readlink "$f" 2>/dev/null; done
EOS
    t_case 'flock: the lock works and is given back'
    inst_flock true; rc=$?
    inst_flock true; assert_rc "$rc$?" 00

    t_case 'flock: the lock is really held while the command runs'
    export BASH
    t_stub_in "$T_TMP/bin" nested <<'EOS'
#!/bin/sh
DRY=0 SOA_INSTALL_LOCK_WAIT=0 "$BASH" -c '. "$INST_SH"; with_install_lock true'
echo "$?"
EOS
    assert_eq "$(inst_flock nested)" 75

    t_case 'flock: the command does not inherit the lock file'
    assert_not_contains "$(inst_flock fdlist)" 'install.lock'

    t_case 'flock: the lock is held while a child that keeps no handle lives, and the status comes back'
    inst_flock sh -c 'exit 7'; assert_rc $? 7

    t_case 'cross (flock): launcher holds, installer waits and gives 75'
    ( soa_with_lock install 5 sleep 3 ) & bg=$!
    t_wait_for test -e "$LOCKS/install.lock"
    t_wait_for sh -c '! flock -n "$1" true' _ "$LOCKS/install.lock"
    SOA_INSTALL_LOCK_WAIT=1 inst_flock true; assert_rc $? 75
    wait "$bg"
    t_case 'cross (flock): ... and then the installer gets it'
    inst_flock true; assert_rc $? 0

    t_case 'cross (flock): installer holds, launcher waits and gives 75'
    ( inst_flock sleep 3 ) & bg=$!
    t_wait_for sh -c '! flock -n "$1" true' _ "$LOCKS/install.lock"
    soa_with_lock install 1 true; assert_rc $? 75
    wait "$bg"
    t_case 'cross (flock): ... and then the launcher gets it'
    soa_with_lock install 1 true; assert_rc $? 0

    t_case 'flock: SOA_INSTALL_LOCK_WAIT that is code runs nothing'
    rm -f "$T_TMP/X"
    SOA_INSTALL_LOCK_WAIT="a[\$(touch $T_TMP/X)]" inst_flock true; rc=$?
    [ ! -e "$T_TMP/X" ] && assert_rc "$rc" 0 || t_bad 'the wait text was run'
fi

kill "$live" 2>/dev/null; wait "$live" 2>/dev/null
t_finish
