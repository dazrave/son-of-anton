#!/usr/bin/env bash
# Machine state: locks, records of running chats, and the activity check
# that stops the launcher pulling changes underneath a working AI.

state_dir() { printf '%s\n' "${SOA_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/son-of-anton}"; }

# soa_with_lock NAME WAIT_SECONDS COMMAND [ARGS...]
# Runs COMMAND while holding the named lock. Returns 75 if the lock stayed busy.
soa_with_lock() {
    local name="$1" wait_s="$2" dir lockfile fd rc
    shift 2
    dir="$(state_dir)/locks"
    mkdir -p "$dir" || return 1
    lockfile="$dir/$name.lock"
    if command -v flock >/dev/null 2>&1; then
        exec {fd}>>"$lockfile" || return 1
        if ! flock -w "$wait_s" "$fd"; then
            exec {fd}>&-
            return 75
        fi
        "$@"
        rc=$?
        exec {fd}>&-
        return "$rc"
    fi
    _soa_mkdir_lock "$lockfile.d" "$wait_s" "$@"
}

# Fallback for systems without flock (for example macOS): a lock directory.
_soa_mkdir_lock() {
    local lockdir="$1" wait_s="$2" tries rc
    shift 2
    tries=$((wait_s * 10))
    until mkdir "$lockdir" 2>/dev/null; do
        [ "$tries" -le 0 ] && return 75
        tries=$((tries - 1))
        sleep 0.1
    done
    "$@"
    rc=$?
    rmdir "$lockdir" 2>/dev/null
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
    local secs="$1" pid watcher rc flag had_m=0 reap="${SOA_LIMITED_REAP:-}"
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
