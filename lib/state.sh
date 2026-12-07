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
    local root="$1" proc comm cwd name
    local -a names=(claude codex)
    [ "${#SOA_AI_PROCESS_NAMES[@]}" -gt 0 ] && names=("${SOA_AI_PROCESS_NAMES[@]}")
    [ -d /proc ] || return 1
    for proc in /proc/[0-9]*; do
        comm="$(cat "$proc/comm" 2>/dev/null)" || continue
        for name in "${names[@]}"; do
            [ "$comm" = "$name" ] || continue
            cwd="$(readlink "$proc/cwd" 2>/dev/null)" || continue
            path_inside "$cwd" "$root" && return 0
        done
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
# shell functions. Returns 124 when the time ran out.
run_limited() {
    local secs="$1" pid watcher rc flag
    shift
    flag="$(mktemp)" && rm -f "$flag"
    ( "$@" ) &
    pid=$!
    ( exec 2>/dev/null; sleep "$secs"; : >"$flag"; kill "$pid" ) &
    watcher=$!
    { wait "$pid"; rc=$?; } 2>/dev/null
    if [ -e "$flag" ]; then
        rc=124
    else
        pkill -P "$watcher" 2>/dev/null
        { kill "$watcher"; wait "$watcher"; } 2>/dev/null
    fi
    rm -f "$flag"
    return "$rc"
}
