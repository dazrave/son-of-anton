#!/usr/bin/env bash
# Machine state: locks, records of running chats, and the activity check
# that stops the launcher pulling changes underneath a working AI.

state_dir() { printf '%s\n' "${SOA_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/son-of-anton}"; }

# soa_num VALUE MIN MAX DEFAULT: prints VALUE when it is plain digits (1 to 9,
# checked with a pattern BEFORE any arithmetic) and lies within MIN..MAX,
# otherwise DEFAULT. Text such as 'a[$(command)]' never reaches arithmetic.
# MIN, MAX and DEFAULT are the caller's own numbers, never outside text.
soa_num() {
    local v="$1"
    if [[ $v =~ ^[0-9]{1,9}$ ]]; then
        v=$((10#$v))
        if [ "$v" -ge "$2" ] && [ "$v" -le "$3" ]; then printf '%s' "$v"; return 0; fi
    fi
    printf '%s' "$4"
}

# _soa_lock_wait VALUE: a lock wait in seconds: 0 to 999999, else 30.
_soa_lock_wait() { soa_num "$1" 0 999999 30; }

# soa_with_lock NAME WAIT_SECONDS COMMAND [ARGS...]
# Runs COMMAND while holding the named lock. Returns 75 if the lock stayed busy.
# Nothing COMMAND starts inherits the lock: a helper that lives on after it
# (a git credential cache, a background tidy-up) can never keep it.
soa_with_lock() {
    local name="$1" wait_s dir lockfile
    wait_s="$(_soa_lock_wait "$2")"
    shift 2
    dir="$(state_dir)/locks"
    mkdir -p "$dir" || return 1
    lockfile="$dir/$name.lock"
    if command -v flock >/dev/null 2>&1; then
        _soa_flock_run "$lockfile" "$wait_s" "$@"
        return $?
    fi
    _soa_mkdir_lock "$lockfile.d" "$wait_s" "$@"
}

# The lock is held by a small keeper process (flock --close, so even the
# keeper's own child has no handle on it), never by this shell, so no program
# started here inherits it. The keeper ignores Ctrl+C and friends (the lock
# must not vanish under a command that is still running), lets go when told,
# and lets go by itself within a second if this shell dies. Its process id is
# in SOA_LOCK_KEEPERS while the command runs (newest last), and the end of
# its pipe in SOA_LOCK_FDS (same order).
SOA_LOCK_KEEPERS=() SOA_LOCK_FDS=()
_soa_flock_run() {
    local lockfile="$1" wait_s me="$BASHPID" rfd keeper rc
    wait_s="$(_soa_lock_wait "$2")"
    local -a how=(-w "$wait_s")
    shift 2
    [ "$wait_s" = 0 ] && how=(-n)
    # shellcheck disable=SC2016  # $$ and $1 belong to the keeper's own sh
    exec {rfd}< <(trap '' INT TERM HUP QUIT; exec flock -o "${how[@]}" "$lockfile" \
        sh -c 'echo "$$"; exec >/dev/null 2>&1; while kill -0 "$1"; do sleep 1; done' sh "$me" </dev/null 2>/dev/null)
    if ! IFS= read -r -u "$rfd" keeper || ! [[ "$keeper" =~ ^[0-9]+$ ]]; then
        exec {rfd}<&-
        return 75
    fi
    SOA_LOCK_KEEPERS+=("$keeper") SOA_LOCK_FDS+=("$rfd")
    "$@"
    rc=$?
    # The normal release: a longer bound (100 reads, about 10 s), so a slow
    # machine still returns only once the lock is really free.
    _soa_lock_let_go "$keeper" "$rfd" 100
    unset 'SOA_LOCK_KEEPERS[${#SOA_LOCK_KEEPERS[@]}-1]' 'SOA_LOCK_FDS[${#SOA_LOCK_FDS[@]}-1]'
    return "$rc"
}

# _soa_lock_let_go KEEPER FD [TRIES]: end the keeper, then wait for its flock
# to end (the end of the pipe), so the lock is free by the time this returns.
# The wait is bounded: at most TRIES reads of 0.1 s (0 to 100; default 20,
# about 2 s, the budget of a signal handler about to exit; the normal release
# in _soa_flock_run passes 100, about 10 s);
# what is left is in SOA_LET_GO_LEFT. A signal handler calling this never
# hangs: past the limit it carries on regardless.
SOA_LET_GO_LEFT=0
_soa_lock_let_go() {
    local fd="$2" left rc
    left="$(soa_num "${3:-}" 0 100 20)"
    SOA_LET_GO_LEFT="$left"
    [[ "$fd" =~ ^[0-9]+$ ]] || return 0
    kill -KILL "$1" 2>/dev/null
    while [ "$left" -gt 0 ]; do
        left=$((left - 1))
        IFS= read -r -t 0.1 -u "$fd" _ 2>/dev/null
        rc=$?
        [ "$rc" -eq 0 ] || [ "$rc" -gt 128 ] || break
    done
    SOA_LET_GO_LEFT="$left"
    { exec {fd}<&-; } 2>/dev/null
    return 0
}

# soa_locks_let_go: let go of every lock this shell holds, at once (newest
# first). For a signal handler that is about to exit: the keepers would
# otherwise notice only within a second, and a caller may look straight away.
# One budget of about 2 s for all of them together.
soa_locks_let_go() {
    local i left=20
    for ((i = ${#SOA_LOCK_KEEPERS[@]} - 1; i >= 0; i--)); do
        [ -n "${SOA_LOCK_FDS[i]:-}" ] || continue
        _soa_lock_let_go "${SOA_LOCK_KEEPERS[i]}" "${SOA_LOCK_FDS[i]}" "$left"
        left="$SOA_LET_GO_LEFT"
    done
    SOA_LOCK_KEEPERS=() SOA_LOCK_FDS=()
    return 0
}

# ---- the lock where flock is missing (for example macOS) ---------------------
# The lock is a link whose text names its holder: "PID START" (START = when
# that process started, so a reused process number is not taken for the
# holder). Making a link is one step that only one process can win, and the
# holder is written in that same step.

# _soa_proc_start PID: when that process started, as one line, or nothing when
# it is gone (or this cannot be told). Where /proc exists, field 22 of
# /proc/PID/stat (read after the last ")", so a command name with spaces or ")"
# cannot shift the fields): it is exact and the same on every read. Otherwise
# ps -o lstart= normalised (runs of spaces squeezed to one, ends trimmed). ps
# is only the fallback because its lstart is worked out from the clock and
# can differ by a second or two between two reads of the same process.
# keep identical to _soa_proc_start in install.sh
_soa_proc_start() {
    local out stat IFS=' '
    local -a parts
    case "$1" in '' | *[!0-9]*) return 0 ;; esac
    if { read -r stat <"/proc/$1/stat"; } 2>/dev/null; then
        read -r -a parts <<<"${stat##*) }"
        if [ -n "${parts[19]:-}" ]; then printf '%s' "${parts[19]}"; return 0; fi
    fi
    out="$(ps -o lstart= -p "$1" 2>/dev/null)" || out=''
    read -r -a parts <<<"$out"
    printf '%s' "${parts[*]}"
    return 0
}

# Is the holder named by OWNER certainly gone? Anything unclear counts as alive.
# With a start time: gone when the process now has another start, or none and
# cannot be signalled. With no start time recorded (none could be read): gone
# when the process cannot be signalled.
_soa_lock_owner_gone() {
    local pid="${1%% *}" start now
    start="${1#"$pid"}"
    start="${start# }"
    [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    if [ -n "$start" ]; then
        now="$(_soa_proc_start "$pid")"
        if [ -n "$now" ]; then [ "$now" != "$start" ]; return; fi
    fi
    ! kill -0 "$pid" 2>/dev/null
}

# Take over LOCK from a holder that is gone. Only one waiter may do it for a
# given holder (a folder named after it, made with one mkdir), and the link is
# removed only if it still names that same holder. 0 = try to take it again.
_soa_lock_take_over() {
    local lock="$1" owner="$2" mark
    _soa_lock_owner_gone "$owner" || return 1
    mark="$lock.gone-$(printf '%s' "$owner" | cksum | cut -d' ' -f1)"
    if ! mkdir "$mark" 2>/dev/null; then
        # A waiter killed half way through leaves its folder behind: after a
        # minute it is cleared (taking over takes a moment, never a minute).
        [ -n "$(find "$mark" -maxdepth 0 -mmin +1 2>/dev/null)" ] && rmdir "$mark" 2>/dev/null && return 0
        return 1
    fi
    [ "$(readlink "$lock" 2>/dev/null)" = "$owner" ] && rm -f "$lock"
    rmdir "$mark" 2>/dev/null
    return 0
}

_soa_mkdir_lock() {
    local lock="$1" wait_s tries me owner rc takeovers=0 self="$BASHPID"
    wait_s="$(_soa_lock_wait "$2")"
    shift 2
    # (self is read here: inside $(...) BASHPID would be the substitution's own process)
    me="$self $(_soa_proc_start "$self")"
    tries=$((wait_s * 10))
    # A real folder here is a lock left by an older version: wait for it as before.
    until { [ ! -d "$lock" ] || [ -L "$lock" ]; } && ln -sn "$me" "$lock" 2>/dev/null; do
        if [ -L "$lock" ] && [ "$takeovers" -lt 5 ] && owner="$(readlink "$lock")" \
            && _soa_lock_take_over "$lock" "$owner"; then
            takeovers=$((takeovers + 1))
            continue
        fi
        [ "$tries" -le 0 ] && return 75
        tries=$((tries - 1))
        sleep 0.1
    done
    "$@"
    rc=$?
    [ "$(readlink "$lock" 2>/dev/null)" = "$me" ] && rm -f "$lock"
    return "$rc"
}

# Record a chat this launcher started: chat_register PID DIR AI
chat_register() {
    local dir
    dir="$(state_dir)/running"
    mkdir -p "$dir" || return 1
    printf '%s\t%s\n' "$2" "$3" >"$dir/$1"
}

chat_unregister() { rm -f "$(state_dir)/running/$1"; }

# Is PATH equal to ROOT or inside it?
path_inside() {
    local path="$1" root="$2"
    [ "$path" = "$root" ] && return 0
    case "$path" in "$root"/*) return 0 ;; esac
    return 1
}

_recorded_chat_in() {
    local root="$1" file pid dir
    for file in "$(state_dir)"/running/*; do
        [ -f "$file" ] || continue
        pid="${file##*/}"
        if ! [[ "$pid" =~ ^[0-9]+$ ]] || ! kill -0 "$pid" 2>/dev/null; then
            rm -f "$file"
            continue
        fi
        IFS=$'\t' read -r dir _ <"$file"
        dir="$(readlink -f "$dir" 2>/dev/null || printf '%s' "$dir")"
        path_inside "$dir" "$root" && return 0
    done
    return 1
}

_ai_process_in() {
    local root="$1" proc comm cwd name hit
    local -a names=(claude codex)
    [ "${#SOA_AI_PROCESS_NAMES[@]}" -gt 0 ] && names=("${SOA_AI_PROCESS_NAMES[@]}")
    [ -d /proc ] || return 1
    for proc in /proc/[0-9]*; do
        comm="$(cat "$proc/comm" 2>/dev/null)" || continue
        hit=0
        for name in "${names[@]}"; do
            [ "$comm" = "$name" ] && { hit=1; break; }
        done
        # A process that only counts with a command-line match (a Node program):
        # the rules of prov_<id>_process_rules, see provider_rule_matches.
        [ "$hit" = 1 ] || { declare -F provider_rule_matches >/dev/null 2>&1 && provider_rule_matches "$comm" "$proc/cmdline"; } || continue
        cwd="$(readlink "$proc/cwd" 2>/dev/null)" || continue
        path_inside "$cwd" "$root" && return 0
    done
    return 1
}

# ai_active_in DIR: 0 when any AI (ours or not) is working in DIR or below.
ai_active_in() {
    local root
    root="$(readlink -f "$1" 2>/dev/null || printf '%s' "$1")"
    _recorded_chat_in "$root" && return 0
    _ai_process_in "$root"
}

# run_limited SECONDS COMMAND [ARGS...]: like `timeout`, but also works for
# shell functions. The command runs in its own process group with no
# keyboard; on time-out the whole group gets TERM, then KILL after 2 s.
# Returns the command's status, or 124 when the time ran out.
run_limited() {
    local secs pid watcher rc flag had_m=0 reap="${SOA_LIMITED_REAP:-}"
    secs="$(soa_num "$1" 1 86400 20)"
    shift
    # The flag is for this helper only: the command must not inherit it.
    unset SOA_LIMITED_REAP
    flag="$(mktemp)" && rm -f "$flag"
    [[ "$-" == *m* ]] && had_m=1
    set -m
    ( "$@" ) </dev/null &
    pid=$!
    [ "$had_m" = 1 ] || set +m
    ( exec 2>/dev/null; sleep "$secs"; : >"$flag"; _kill_group "$pid" ) &
    watcher=$!
    # Kept so a signal handler in the caller can stop the group (see opinion.sh).
    SOA_LIMITED_PID="$pid" SOA_LIMITED_WATCHER="$watcher"
    { wait "$pid"; rc=$?; } 2>/dev/null
    if [ -e "$flag" ]; then
        rc=124
        { wait "$watcher"; } 2>/dev/null
    else
        _stop_watcher "$watcher"
        # The command ended by itself. When asked to (SOA_LIMITED_REAP=1), stop
        # whatever it left running in its group, so nothing keeps a lock open.
        [ "$reap" != 1 ] || _kill_group_if_gone "$pid"
    fi
    rm -f "$flag"
    SOA_LIMITED_PID='' SOA_LIMITED_WATCHER=''
    return "$rc"
}

# Stop run_limited's timer for good: freeze it first (so it cannot go on to
# stop the group), then end its `sleep` (which would otherwise outlive it,
# holding any lock open), then the timer itself.
_stop_watcher() {
    [ -n "$1" ] || return 0
    { kill -STOP "$1"; } 2>/dev/null
    pkill -P "$1" 2>/dev/null
    { kill -KILL "$1"; wait "$1"; } 2>/dev/null
    return 0
}

# Stop what a command left in its group, but only when the leader we started is
# really gone: a live process under that number now is somebody else's (the
# number was handed out again), so nothing is signalled.
_kill_group_if_gone() {
    kill -0 "$1" 2>/dev/null && return 0
    _kill_group "$1"
}

# TERM a process group, then KILL whatever is left after a 2 s grace period.
_kill_group() {
    local pgid="$1" i
    kill -TERM -- "-$pgid" 2>/dev/null || return 0
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        kill -0 -- "-$pgid" 2>/dev/null || return 0
        sleep 0.1
    done
    kill -KILL -- "-$pgid" 2>/dev/null
    return 0
}

# resolve_path PATH: absolute path with symlinks resolved, even when the end
# of it does not exist yet (the existing part is resolved, the rest added).
resolve_path() {
    local path="$1" rest='' dir
    [ -n "$path" ] || return 1   # an empty path is never "here": it fails and prints nothing
    case "$path" in /*) ;; *) path="$PWD/$path" ;; esac
    while [ ! -e "$path" ] && [ ! -L "$path" ] && [ "$path" != / ]; do
        rest="/${path##*/}$rest"
        path="${path%/*}"
        [ -n "$path" ] || path=/
    done
    if [ -d "$path" ]; then dir="$(cd -P "$path" 2>/dev/null && pwd)" || return 1
    else dir="$(cd -P "$(dirname "$path")" 2>/dev/null && pwd)/$(basename "$path")" || return 1
        [ -L "$path" ] && dir="$(readlink -f "$path" 2>/dev/null)"
    fi
    dir="${dir%/}"
    printf '%s%s\n' "$dir" "$rest"
}

# A folder path with "." and ".." parts removed (no resolving of links).
_normal_rel_ok() {
    case "/$1/" in */../*|*/./*) return 1 ;; esac
    case "$1" in /*|'') return 1 ;; *$'\n'*|*$'\t'*) return 1 ;; esac
    return 0
}

# brain_subdir_check REL: absolute path of brain folder REL, or status 2 when
# REL is not a safe relative path that stays inside the brain once symlinks
# are resolved. Every caller must refuse to write on status 2.
brain_subdir_check() {
    local rel="$1" root target
    _normal_rel_ok "$rel" || return 2
    root="$(resolve_path "$(brain_dir)")" || return 2
    target="$(resolve_path "$(brain_dir)/$rel")" || return 2
    path_inside "$target" "$root" || return 2
    [ "$target" != "$root" ] || return 2
    printf '%s\n' "$target"
}
