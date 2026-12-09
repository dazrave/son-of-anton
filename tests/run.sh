#!/usr/bin/env bash
# Runs every check: syntax, shellcheck (when installed) and all test files.
# Usage: tests/run.sh [--keep] [--shard N/M] [--no-static] [--list] [test_name_pattern]
#   --keep       keep the run folder (all the soa-test.* folders) and print its path
#   --shard N/M  run only share N of M of the test files (static checks run in share 1)
#   --no-static  skip the syntax and shellcheck steps
#   --list       print the test files this run would use and stop
# Between test files the runner checks that nothing a test must never touch has
# changed (see tests/README.md, "What the guard checks").
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REAL_HOME="${HOME:-}"
pattern=''
keep=0
shard=''
static=1
list_only=0
while [ $# -gt 0 ]; do
    case "$1" in
        --keep) keep=1 ;;
        --no-static) static=0 ;;
        --list) list_only=1 ;;
        --shard)
            shift
            shard="${1:-}"
            ;;
        --shard=*) shard="${1#--shard=}" ;;
        -*) echo "unknown option: $1" >&2; exit 2 ;;
        *) pattern="$1" ;;
    esac
    shift
done

# ---- which test files (sorted, then split by size so the shares are even)
shard_n=1
shard_m=1
if [ -n "$shard" ]; then
    if ! [[ "$shard" =~ ^([0-9]+)/([0-9]+)$ ]]; then echo "bad --shard value [$shard], expected N/M" >&2; exit 2; fi
    shard_n="${BASH_REMATCH[1]}"
    shard_m="${BASH_REMATCH[2]}"
    if [ "$shard_m" -lt 1 ] || [ "$shard_n" -lt 1 ] || [ "$shard_n" -gt "$shard_m" ]; then echo "bad --shard value [$shard]" >&2; exit 2; fi
fi

# Seconds the slow files take on a quiet machine (from a full run; "took N s"
# lines show new ones). They weigh more than their line count suggests.
declare -A SLOW_SECONDS=(
    [test_install.sh]=397 [test_runner.sh]=333 [test_brain_save.sh]=132 [test_brain_update.sh]=71
    [test_github.sh]=38 [test_state.sh]=35 [test_msg_cmd.sh]=33 [test_name_screens.sh]=25
    [test_name_briefs.sh]=20 [test_integration_installer.sh]=20
)

# Every test file, the same on every machine: heaviest first (lines plus 12
# per known second), each given to the share with the least weight so far
# (ties go to the lower share number).
shard_files() {
    local f lines i best
    local -a weight=()
    for ((i = 1; i <= shard_m; i++)); do weight[i]=0; done
    while read -r lines f; do
        best=1
        for ((i = 2; i <= shard_m; i++)); do [ "${weight[i]}" -lt "${weight[best]}" ] && best="$i"; done
        weight[best]=$((weight[best] + lines + 1))
        [ "$best" -eq "$shard_n" ] && printf '%s\n' "$f"
    done < <(
        find "$ROOT/tests" -maxdepth 1 -name 'test_*.sh' -type f | while IFS= read -r f; do
            printf '%08d %s\n' "$((99999999 - $(wc -l <"$f") - 12 * ${SLOW_SECONDS[${f##*/}]:-0}))" "$f"
        done | LC_ALL=C sort | while read -r key f; do printf '%d %s\n' "$((99999999 - 10#$key))" "$f"; done
    ) | LC_ALL=C sort
}

if [ "$list_only" -eq 1 ]; then
    while IFS= read -r t; do
        [ -n "$pattern" ] && [[ "$t" != *"$pattern"* ]] && continue
        printf '%s\n' "$t"
    done < <(shard_files)
    exit 0
fi

# ---- refuse to start with a blind guard
# The guard watches places under the real home. With no home it would watch
# "/.config/..." (absent) and pass green whatever a test did.
if [ -z "$REAL_HOME" ] || [ ! -d "$REAL_HOME" ]; then
    echo "FAIL guard: HOME is empty or not an existing folder ([$REAL_HOME]); the guard would watch the wrong places. Set HOME to the real home folder and run again." >&2
    exit 2
fi
# An inherited SOA_GUARD_* variable moves what the guard watches. It is only
# accepted when SOA_GUARD_OVERRIDE_OK=1 is also set (the runner's own
# self-tests do), and then every watched place is printed.
guard_override_names=()
while IFS= read -r v; do
    case "$v" in SOA_GUARD_OVERRIDE_OK | SOA_GUARD_UNTRACKED_MAX) ;; *) guard_override_names+=("$v") ;; esac
done < <(compgen -v | grep -E '^SOA_GUARD_')
if [ "${#guard_override_names[@]}" -gt 0 ] && [ "${SOA_GUARD_OVERRIDE_OK:-}" != 1 ]; then
    echo "FAIL guard: ${guard_override_names[*]} is set, so the guard would not watch the real places. Unset it, or set SOA_GUARD_OVERRIDE_OK=1 if that is what you mean (the runner's own self-tests do). No test was run." >&2
    exit 2
fi

# ---- the run folder: every soa-test.* folder of every test file lands here
RUN_BASE="${TMPDIR:-/tmp}"
RUN_DIR="$(mktemp -d "$RUN_BASE/soa-run.XXXXXX")" || { echo 'cannot make the run folder' >&2; exit 2; }
# From here on the run folder is spelled by its physical path only (no link in
# TMPDIR is ever followed again): physical parent, name and identity.
RUN_DIR="$(cd -P -- "$RUN_DIR" && pwd -P)" || exit 2
RUN_PARENT="${RUN_DIR%/*}"
[ -n "$RUN_PARENT" ] || RUN_PARENT=/
RUN_NAME="${RUN_DIR##*/}"
RUN_ID="$(stat -c %d:%i -- "$RUN_DIR")" || exit 2

# Remove the run folder only if it is still the one that was made: not a link,
# the same device and inode, found by its relative name from inside its
# recorded physical parent (never by a freshly resolved absolute path).
remove_run_dir() {
    [ -n "${RUN_NAME:-}" ] || return 0
    case "$RUN_NAME" in soa-run.*) ;; *) return 0 ;; esac
    (
        cd -P -- "$RUN_PARENT" 2>/dev/null && [ "$(pwd -P)" = "$RUN_PARENT" ] || { echo "run folder not removed (its parent changed): $RUN_PARENT/$RUN_NAME" >&2; exit 0; }
        [ -e "./$RUN_NAME" ] || [ -L "./$RUN_NAME" ] || exit 0
        if [ -L "./$RUN_NAME" ] || [ "$(stat -c %d:%i -- "./$RUN_NAME" 2>/dev/null)" != "$RUN_ID" ]; then
            echo "run folder not removed (it is no longer the folder that was made): $RUN_PARENT/$RUN_NAME" >&2
            exit 0
        fi
        # Folders only (never through a link), so the removal can get in; one file system.
        find "./$RUN_NAME" -xdev -type d -exec chmod u+rwx -- {} \; 2>/dev/null
        rm -rf --one-file-system -- "./$RUN_NAME"
    )
}
# run_dir_intact: the run folder is still the one that was made (not a link,
# same identity, and its parent still resolves to the recorded path). Checked
# before every write the guard makes into it.
run_dir_intact() {
    (
        cd -P -- "$RUN_PARENT" 2>/dev/null && [ "$(pwd -P)" = "$RUN_PARENT" ] &&
            [ ! -L "./$RUN_NAME" ] && [ "$(stat -c %d:%i -- "./$RUN_NAME" 2>/dev/null)" = "$RUN_ID" ]
    )
}

finish_run_dir() {
    if [ "$keep" -eq 1 ]; then
        echo "== kept run folder: $RUN_DIR"
    else
        remove_run_dir
    fi
}
trap finish_run_dir EXIT
export TMPDIR="$RUN_DIR"
# With --keep the sandboxes stay too, so a failure can be looked at afterwards.
[ "$keep" -eq 1 ] && export SOA_TEST_KEEP=1

# ---- the test file in flight, and what it may leave behind
test_pid=''

# Without /proc (a Mac) the leftover check cannot work: say so once, never
# pretend it ran.
have_proc=1
[ -r /proc/self/stat ] || have_proc=0
[ "$have_proc" -eq 1 ] || echo 'leftover check is off: this system has no /proc, so processes a test file leaves behind are not looked for'

# The token of the test file in flight: unique to this run and file, put in the
# file's own environment at start (so every process it forks carries it).
test_mark=''
mark_index=0

# proc_stat_fields PID: the stat fields after the command name into the array
# _pf (_pf[0] is the state, _pf[1] the parent pid, _pf[19] the start time).
proc_stat_fields() {
    local line
    _pf=()
    { line="$(<"/proc/$1/stat")"; } 2>/dev/null || return 1
    read -ra _pf <<<"${line##*) }"
}

# proc_children PID: the pids whose parent is PID.
proc_children() {
    local p pid
    for p in /proc/[0-9]*; do
        pid="${p#/proc/}"
        proc_stat_fields "$pid" && [ "${_pf[1]:-}" = "$1" ] && printf '%s\n' "$pid"
    done
}

# env_matches TOKEN FILE: the environment file holds SOA_TEST_MARK=TOKEN as a
# whole entry, or a path of one of this run's sandboxes (the path must be
# followed by "/" or end the value, so soa-test.AB never matches soa-test.ABC).
env_matches() {
    local token="$1" file="$2" e rest name
    {
        while IFS= read -r -d '' e; do
            [ -n "$token" ] && [ "$e" = "SOA_TEST_MARK=$token" ] && return 0
            rest="$e"
            while [[ "$rest" == *"$RUN_DIR/soa-test."* ]]; do
                rest="${rest#*"$RUN_DIR/soa-test."}"
                name="${rest%%[!A-Za-z0-9]*}"
                case "${rest:${#name}:1}" in '' | /) return 0 ;; esac
            done
        done <"$file"
    } 2>/dev/null
    return 1
}

# runner_leftovers: "pid command" for every process of this user that carries
# the current file's token, or whose environment or working folder points into
# one of this run's sandboxes. The runner itself is never listed.
runner_leftovers() {
    local p pid cmd
    local -A seen=()
    [ "$have_proc" -eq 1 ] || return 0
    while IFS= read -r p; do
        pid="${p#/proc/}"
        [ -n "$pid" ] && [ "$pid" != "$$" ] && [ "$pid" != "$BASHPID" ] && seen[$pid]=1
    done < <(find /proc -maxdepth 2 -path '/proc/[0-9]*/cwd' -uid "$EUID" -lname "$RUN_DIR/soa-test.*" -printf '%h\n' 2>/dev/null)
    for p in /proc/[0-9]*; do
        pid="${p#/proc/}"
        [ "$pid" = "$$" ] || [ "$pid" = "$BASHPID" ] && continue
        [ -O "$p" ] || continue
        env_matches "$test_mark" "$p/environ" && seen[$pid]=1
    done
    for pid in "${!seen[@]}"; do
        [ -d "/proc/$pid" ] || continue
        cmd="$(tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null | cut -c1-80)"
        printf '%s %s\n' "$pid" "$cmd"
    done
}

# default_signals COMMAND...: run COMMAND with INT and QUIT at their defaults.
# The test file is started from a background subshell (so the runner can pass
# signals on), and a background job begins with INT ignored, which nothing
# inside it can undo with trap. A test file must see the same dispositions as
# when it is run directly.
default_signals() {
    if command -v perl >/dev/null 2>&1; then
        perl -e '$SIG{INT} = "DEFAULT"; $SIG{QUIT} = "DEFAULT"; exec @ARGV or exit 127' -- "$@"
    elif command -v python3 >/dev/null 2>&1; then
        python3 -c 'import os, signal, sys; signal.signal(signal.SIGINT, signal.SIG_DFL); signal.signal(signal.SIGQUIT, signal.SIG_DFL); os.execvp(sys.argv[1], sys.argv[1:])' "$@"
    else
        "$@"
    fi
}

# kill_leftovers: stop what runner_leftovers lists, by pid (TERM, then KILL).
# A pid is only KILLed if it is still the same process (same start time) and
# still carries the token or a sandbox path.
kill_leftovers() {
    local line pid pids=() starts=() i p n live
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        pid="${line%% *}"
        pids+=("$pid")
        proc_stat_fields "$pid" && starts+=("${_pf[19]:-}") || starts+=('')
    done < <(runner_leftovers)
    [ "${#pids[@]}" -gt 0 ] || return 0
    kill -TERM "${pids[@]}" 2>/dev/null
    for i in 1 2 3 4 5 6 7 8 9 10; do
        live=0
        for p in "${pids[@]}"; do kill -0 "$p" 2>/dev/null && live=1; done
        [ "$live" -eq 0 ] && return 0
        sleep 0.1
    done
    for n in "${!pids[@]}"; do
        p="${pids[$n]}"
        proc_stat_fields "$p" && [ "${_pf[19]:-}" = "${starts[$n]}" ] && env_matches "$test_mark" "/proc/$p/environ" && kill -KILL "$p" 2>/dev/null
    done
    return 0
}

# stop_test_file: pass the signal on to the running test file so it cleans up
# after itself, give it a few seconds, then stop whatever is left of it.
stop_test_file() {
    local c i
    [ -n "$test_pid" ] || return 0
    for c in $(proc_children "$test_pid"); do kill -TERM "$c" 2>/dev/null; done
    for i in $(seq 1 50); do
        kill -0 "$test_pid" 2>/dev/null || break
        sleep 0.1
    done
    kill_leftovers
}
on_signal() { stop_test_file; exit "$1"; }
trap 'on_signal 130' INT
trap 'on_signal 129' HUP
trap 'on_signal 143' TERM

# ---- the guard: things no test may change, checked between test files.
# Every place can be moved with a variable so the guard itself can be tested
# against stand-ins. The values are read once, here, by this process: a test
# file runs in its own process and cannot change them. The guard only reads
# (find, stat, cksum, git with optional locks off).
readonly GUARD_CHECKOUT="${SOA_GUARD_CHECKOUT:-$ROOT}"
readonly GUARD_STUBS="${SOA_GUARD_STUBS:-$ROOT/tests/stubs}"
readonly GUARD_HOME="${SOA_GUARD_HOME:-$REAL_HOME}"
readonly GUARD_GITCONFIG="${SOA_GUARD_GITCONFIG:-$REAL_HOME/.gitconfig:${XDG_CONFIG_HOME:-$REAL_HOME/.config}/git/config}"
# More untracked files than this: hash their names, sizes and times, not contents.
GUARD_UNTRACKED_MAX="${SOA_GUARD_UNTRACKED_MAX:-3000}"

# The launcher's real folders when the developer's shell moves them with
# XDG_*_HOME, SOA_CONFIG_DIR or SOA_STATE_DIR: watched as well as the ones under HOME.
GUARD_EXTRA_HOME=()
for v in XDG_CONFIG_HOME XDG_STATE_HOME XDG_DATA_HOME XDG_CACHE_HOME; do
    [ -n "${!v:-}" ] && GUARD_EXTRA_HOME+=("${!v}/son-of-anton")
done
for v in SOA_CONFIG_DIR SOA_STATE_DIR; do
    [ -n "${!v:-}" ] && GUARD_EXTRA_HOME+=("${!v}")
done

# With any SOA_GUARD_* override in use, say what is being watched, one line per place.
if [ "${#guard_override_names[@]}" -gt 0 ]; then
    echo "guard override in use (SOA_GUARD_OVERRIDE_OK=1): ${guard_override_names[*]}"
    echo "guard watches the working checkout: $GUARD_CHECKOUT"
    echo "guard watches the checked-in stubs: $GUARD_STUBS"
    echo "guard watches the real home: $GUARD_HOME"
    echo "guard watches the global git config: $GUARD_GITCONFIG"
fi

# Every git call of the guard goes through here: nothing from the caller's
# environment can point it at another repository or another config.
guard_git() {
    env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES \
        -u GIT_COMMON_DIR -u GIT_NAMESPACE -u GIT_CEILING_DIRECTORIES -u GIT_CONFIG -u GIT_CONFIG_SYSTEM \
        -u GIT_CONFIG_PARAMETERS -u GIT_PREFIX -u GIT_INDEX_VERSION -u GIT_REPLACE_REF_BASE -u GIT_QUARANTINE_PATH \
        -u GIT_CONFIG_COUNT GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_OPTIONAL_LOCKS=0 \
        git -C "$GUARD_CHECKOUT" "$@"
}

# A regular file's content is hashed up to this size; above it only its size,
# mode and time are recorded (and the record says so).
GUARD_HASH_MAX=67108864

# The guard creates, removes and moves no files at all: a snapshot is a piece
# of text on standard output, held by the runner in a variable. On failure a
# function prints a line "!FAIL message" and returns 1.

# guard_exists PATH: 0 the name is there, 1 it is genuinely absent, 2 cannot
# tell. Absent only when the parent folder can be listed and the name is not in
# it (or the parent is itself genuinely absent). Never reads error text.
guard_exists() {
    local p="$1" parent name list rc
    [ "$p" = / ] && return 0
    p="${p%/}"
    parent="${p%/*}"
    [ -n "$parent" ] || parent=/
    name="${p##*/}"
    if list="$(LC_ALL=C find -H "$parent" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null)"; then
        case $'\n'"$list"$'\n' in *$'\n'"$name"$'\n'*) return 0 ;; esac
        return 1
    fi
    guard_exists "$parent"; rc=$?
    [ "$rc" -eq 1 ] && return 1
    return 2
}

# guard_file_facts PATH [DEPTH]: type, size, mode, time (to the nanosecond) of
# what PATH resolves to, and its content hash when it is a regular file within
# the limit. A link whose target is genuinely missing is "dangling"; a target
# that cannot be inspected is a failure.
guard_file_facts() {
    local p="$1" depth="${2:-0}" size rc t facts
    if facts="$(stat -L -c 'target %n %F %s %a %y' -- "$p" 2>/dev/null)"; then
        printf '%s\n' "$facts"
        if [ -f "$p" ]; then
            size="$(stat -L -c %s -- "$p")" || { printf '!FAIL could not inspect %s\n' "$p"; return 1; }
            if [ "$size" -le "$GUARD_HASH_MAX" ]; then
                printf 'content %s ' "$p"
                cksum <"$p" || { printf '!FAIL could not inspect %s\n' "$p"; return 1; }
            else
                printf 'content %s not hashed (%s bytes is over the limit)\n' "$p" "$size"
            fi
        fi
        return 0
    fi
    guard_exists "$p"; rc=$?
    if [ "$rc" -eq 1 ]; then printf 'dangling %s\n' "$p"; return 0; fi
    if [ "$rc" -eq 0 ] && [ "$depth" -lt 10 ] && t="$(readlink -- "$p")" && [ -n "$t" ]; then
        case "$t" in /*) ;; *) t="${p%/*}/$t" ;; esac
        guard_file_facts "$t" "$((depth + 1))"
        return
    fi
    printf '!FAIL could not inspect %s\n' "$p"
    return 1
}

# guard_place_one PATH [DEPTH-ARGS...]: one place, see guard_place.
guard_place_one() {
    local p="$1" l self tree links
    shift
    self="$(find "$p" -maxdepth 0 -printf 'self %p %y %l\n' 2>/dev/null)" || return 1
    tree="$(find -H "$p" "$@" -printf '%p %y %s %m %T@ %l\n' 2>/dev/null)" || return 1
    links="$(find -H "$p" "$@" -type l -printf '%p\n' 2>/dev/null)" || return 1
    printf '%s\n' "$self"
    printf '%s\n' "$tree" | LC_ALL=C sort
    if [ -L "$p" ]; then guard_file_facts "$p" || return 1; fi
    while IFS= read -r l; do
        [ -n "$l" ] || continue
        guard_file_facts "$l" || return 1
    done < <(printf '%s\n' "$links" | LC_ALL=C sort)
    if [ -f "$p" ] && [ ! -L "$p" ]; then guard_file_facts "$p" || return 1; fi
    return 0
}

# guard_place [-maxdepth N] PATH...: for each place, the entry itself (a link
# is recorded as a link), what it points at (guard_file_facts), and the tree
# at its resolved location (command-line links followed; every link inside it
# shown with its target's facts). A place is "absent" only when guard_exists
# says it genuinely is; anything that cannot be inspected fails.
guard_place() {
    local depth=() p rc o
    if [ "${1:-}" = -maxdepth ]; then depth=(-maxdepth "$2"); shift 2; fi
    for p in "$@"; do
        guard_exists "$p"; rc=$?
        if [ "$rc" -eq 1 ]; then printf 'absent %s\n' "$p"; continue; fi
        if [ "$rc" -ne 0 ]; then printf '!FAIL could not inspect %s\n' "$p"; return 1; fi
        o="$(guard_place_one "$p" "${depth[@]}")" || { printf '%s\n!FAIL could not inspect %s\n' "$o" "$p"; return 1; }
        printf '%s\n' "$o"
    done
}

# guard_dir_facts DIR: names, kinds and modes of everything under DIR, and a
# content hash of every file; or "absent". A failure to inspect is a failure.
guard_dir_facts() {
    local d="$1" skip="${2:-}" rc names files f
    guard_exists "$d"; rc=$?
    if [ "$rc" -eq 1 ]; then printf 'absent %s\n' "$d"; return 0; fi
    [ "$rc" -eq 0 ] || { printf '!FAIL could not inspect %s\n' "$d"; return 1; }
    names="$(find -H "$d" -mindepth 1 -printf '%P %y %m\n' 2>/dev/null)" || { printf '!FAIL could not inspect %s\n' "$d"; return 1; }
    files="$(find -H "$d" -type f -printf '%P\n' 2>/dev/null)" || { printf '!FAIL could not inspect %s\n' "$d"; return 1; }
    printf '%s\n' "$names" | LC_ALL=C sort | { grep -av "^${skip:-@@none@@} " || true; }
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        [ "$f" = "$skip" ] && continue
        printf 'content %s ' "$f"
        cksum <"$d/$f" || { printf '!FAIL could not inspect %s/%s\n' "$d" "$f"; return 1; }
    done < <(printf '%s\n' "$files" | LC_ALL=C sort)
}

# guard_git_facts: the checkout's own git state, always compared strictly: the
# HEAD of this worktree and the value of its checked-out branch, its own git
# folder (config.worktree, info/ except info/refs, a rebase, merge, cherry-pick,
# revert or bisect left in progress), the hooks folder (names, modes and
# content hashes), core.hooksPath, objects/info/alternates and whether main or
# master still exists. The shared state is in guard_git_shared.
guard_git_facts() {
    local common gitdir n rc
    if ! { gitdir="$(guard_git rev-parse --absolute-git-dir 2>/dev/null)" && common="$(guard_git rev-parse --git-common-dir 2>/dev/null)"; }; then
        printf '!FAIL git could not read the working checkout\n'
        return 1
    fi
    case "$common" in /*) ;; *) common="$GUARD_CHECKOUT/$common" ;; esac
    printf 'git HEAD: '
    cat -- "$gitdir/HEAD" || { printf '!FAIL could not inspect %s/HEAD\n' "$gitdir"; return 1; }
    printf 'git current branch: '
    guard_git symbolic-ref -q HEAD 2>/dev/null || echo detached
    printf 'git current branch value: '
    guard_git rev-parse -q --verify HEAD 2>/dev/null || echo none
    printf 'git worktree config: '
    if [ -e "$gitdir/config.worktree" ]; then cksum <"$gitdir/config.worktree" || { printf '!FAIL could not inspect %s/config.worktree\n' "$gitdir"; return 1; }; else echo absent; fi
    printf 'git worktree info:\n'; guard_dir_facts "$gitdir/info" refs || return 1
    printf 'git in progress:\n'
    for n in rebase-merge rebase-apply MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG BISECT_START; do
        guard_exists "$gitdir/$n"; rc=$?
        [ "$rc" -eq 2 ] && { printf '!FAIL could not inspect %s/%s\n' "$gitdir" "$n"; return 1; }
        if [ "$rc" -eq 0 ]; then printf '%s\n' "$n"; fi
    done
    printf 'git hooks:\n'; guard_dir_facts "$common/hooks" || return 1
    # Always checked, even with other worktrees: where hooks come from, where objects
    # come from, and whether the default branch still exists (too dangerous to skip).
    printf 'git core.hooksPath: '
    guard_git config --get core.hooksPath 2>/dev/null || echo unset
    printf 'git alternates: '
    if [ -e "$common/objects/info/alternates" ]; then cksum <"$common/objects/info/alternates" || { printf '!FAIL could not inspect %s/objects/info/alternates\n' "$common"; return 1; }; else echo absent; fi
    printf 'git default branches:\n'
    for n in main master; do
        if guard_git rev-parse -q --verify "refs/heads/$n" >/dev/null 2>&1; then printf '%s\n' "$n"; fi
    done
}

# guard_git_shared: the state every worktree of the repository shares: config,
# info/ (not info/refs, which gc rewrites), the names of
# branches, tags, notes, replace, bisect and original refs, the stash and the
# worktree list. Only compared when the repository has exactly one worktree: with
# neighbours doing ordinary git work (a branch, a tag, a worktree, an upstream, a
# stash, gc) it would fail for reasons that are not the test's. Then it says
# "multiple" and nothing is compared. Left out because it changes on its own: the
# index, FETCH_HEAD, ORIG_HEAD, logs/, objects/, packed-refs (its refs are in the
# list), refs/remotes (a fetch moves them), gc files and lock files.
guard_git_shared() {
    local common n
    if [ ! -e "$GUARD_CHECKOUT/.git" ]; then echo none; return 0; fi
    common="$(guard_git rev-parse --git-common-dir 2>/dev/null)" || { printf '!FAIL git could not read the working checkout\n'; return 1; }
    case "$common" in /*) ;; *) common="$GUARD_CHECKOUT/$common" ;; esac
    n="$(guard_git worktree list --porcelain 2>/dev/null | grep -ac '^worktree ')" || { printf '!FAIL git could not read the working checkout\n'; return 1; }
    if [ "$n" -ne 1 ]; then echo multiple; return 0; fi
    echo single
    printf 'git config: '
    stat -c '%a %s' -- "$common/config" | tr '\n' ' ' || { printf '!FAIL could not inspect %s/config\n' "$common"; return 1; }
    cksum <"$common/config" || { printf '!FAIL could not inspect %s/config\n' "$common"; return 1; }
    printf 'git info:\n'; guard_dir_facts "$common/info" refs || return 1
    printf 'git ref names:\n'
    guard_git for-each-ref --format='%(refname)' refs/heads refs/tags refs/stash refs/notes refs/replace refs/bisect refs/original 2>/dev/null || { printf '!FAIL git could not read the working checkout\n'; return 1; }
    printf 'git stash value: '
    guard_git rev-parse -q --verify refs/stash 2>/dev/null || echo none
    printf 'git worktrees:\n'
    guard_git worktree list --porcelain 2>/dev/null | grep -a '^worktree ' || true
}

# guard_checkout: succeeds only if git answered properly and every untracked
# file could be hashed (more than GUARD_UNTRACKED_MAX is a failure: raise
# SOA_GUARD_UNTRACKED_MAX; nothing is skipped silently).
guard_checkout() {
    local n head rc st idx dif unt
    guard_exists "$GUARD_CHECKOUT/.git"; rc=$?
    if [ "$rc" -eq 1 ]; then guard_place "$GUARD_CHECKOUT"; return; fi
    if [ "$rc" -ne 0 ]; then printf '!FAIL could not inspect %s\n' "$GUARD_CHECKOUT/.git"; return 1; fi
    head="$(guard_git rev-parse HEAD 2>/dev/null)" && [ -n "$head" ] ||
        { printf '!FAIL git could not read the working checkout\n'; return 1; }
    n="$(guard_git ls-files -o --exclude-standard -z | tr -cd '\0' | wc -c)" ||
        { printf '!FAIL git could not read the working checkout\n'; return 1; }
    if [ "${n:-0}" -gt "$GUARD_UNTRACKED_MAX" ]; then
        printf '!FAIL the checkout has %s untracked files, more than the limit of %s; set SOA_GUARD_UNTRACKED_MAX to a larger number, or remove them\n' "$n" "$GUARD_UNTRACKED_MAX"
        return 1
    fi
    if ! { st="$(guard_git status --porcelain -uall 2>/dev/null)" && idx="$(guard_git ls-files -s 2>/dev/null)" &&
        dif="$(guard_git diff HEAD 2>/dev/null | cksum)" &&
        unt="$(guard_git ls-files -o --exclude-standard -z 2>/dev/null | (cd "$GUARD_CHECKOUT" && xargs -0 -r cksum --) 2>/dev/null)"; }; then
        printf '!FAIL git could not read the working checkout\n'
        return 1
    fi
    printf 'head %s\n%s\n%s\n%s\nuntracked contents:\n%s\n' "$head" "$st" "$idx" "$dif" "$unt"
    guard_git_facts
}

guard_stubs() {
    local files
    guard_place "$GUARD_STUBS" || return 1
    files="$(find -H "$GUARD_STUBS" -type f -print 2>/dev/null)" || { printf '!FAIL could not inspect %s\n' "$GUARD_STUBS"; return 1; }
    printf '%s\n' "$files" | LC_ALL=C sort | tr '\n' '\0' | xargs -0 -r cat -- 2>/dev/null | cksum ||
        { printf '!FAIL could not inspect %s\n' "$GUARD_STUBS"; return 1; }
}

guard_gitconfig() {
    local p
    local IFS=:
    for p in $GUARD_GITCONFIG; do
        [ -n "$p" ] || continue
        guard_place -maxdepth 0 "$p" || return 1
    done
}

# guard_part LABEL COMMAND...: one labelled section on standard output, or the
# single line "!ERR message" and status 1.
guard_part() {
    local label="$1" s rc msg
    shift
    s="$("$@")"; rc=$?
    if [ "$rc" -ne 0 ]; then
        msg="$(printf '%s\n' "$s" | grep -a '^!FAIL ' | head -1)"
        msg="${msg#!FAIL }"
        printf '!ERR %s\n' "${msg:-a command failed}"
        return 1
    fi
    printf '## %s\n%s\n' "$label" "$s"
}

# guard_take: the whole snapshot on standard output (sections "## label"), or
# a single "!ERR message" line and status 1. Run it in $( ), so nothing it sets
# outlives it; it writes no files.
guard_take() {
    set -o pipefail
    guard_part checkout guard_checkout || return 1
    guard_part gitshared guard_git_shared || return 1
    guard_part stubfolder guard_stubs || return 1
    guard_part home-folders guard_place "$GUARD_HOME/.config/son-of-anton" "$GUARD_HOME/.local/state/son-of-anton" \
        "$GUARD_HOME/.local/share/son-of-anton" "$GUARD_HOME/.cache/son-of-anton" "${GUARD_EXTRA_HOME[@]}" || return 1
    guard_part home-soa guard_place -maxdepth 0 "$GUARD_HOME/.local/bin/soa" || return 1
    guard_part home-local-bin guard_place -maxdepth 1 "$GUARD_HOME/.local/bin" || return 1
    guard_part git-config guard_gitconfig || return 1
}

guard_label() {
    case "$1" in
        checkout | gitshared) echo 'the working checkout' ;;
        stubfolder) echo 'the checked-in tests/stubs folder' ;;
        home-folders) echo "the launcher's folders in the real home" ;;
        home-soa) echo 'the soa program in the real ~/.local/bin' ;;
        home-local-bin) echo 'the real ~/.local/bin folder' ;;
        git-config) echo 'the real global git config' ;;
        *) echo "$1" ;;
    esac
}

# guard_section LABEL TEXT: the lines of one section of a snapshot.
guard_section() { printf '%s\n' "$2" | awk -v want="## $1" '$0 == want { on = 1; next } /^## / { on = 0 } on'; }

# guard_err_of OUTPUT: the message of the "!ERR" line of a failed snapshot.
guard_err_of() { printf '%s\n' "$1" | grep -a '^!ERR ' | tail -1 | cut -c6-; }

# The last snapshot, held in memory by the runner.
GUARD_BEFORE=''
GUARD_ERR=''

# guard_baseline: take the first snapshot; status 1 (GUARD_ERR says why) if it
# could not look.
guard_baseline() {
    local now rc
    now="$(guard_take)"; rc=$?
    if [ "$rc" -ne 0 ]; then GUARD_ERR="$(guard_err_of "$now")"; return 1; fi
    GUARD_BEFORE="$now"
    case "$(guard_section gitshared "$now")" in
        multiple*) echo "other worktrees share this repository: only this worktree's own git state is checked" ;;
    esac
}

# guard_compare TESTNAME: report what changed since the last snapshot, then
# make the new state the snapshot (so one escape is reported once). Returns 1
# on a change, 2 when the guard could not look, 3 when the run folder was
# replaced. Runs in the runner's own shell; writes no files.
guard_compare() {
    local name="$1" now trc label a b bad=0
    run_dir_intact || { echo "FAIL guard: the run folder was replaced during $name; stopping, nothing was written"; return 3; }
    now="$(guard_take)"; trc=$?
    if [ "$trc" -ne 0 ]; then
        echo "FAIL guard: could not look after $name ($(guard_err_of "$now"))"
        return 2
    fi
    for label in checkout gitshared stubfolder home-folders home-soa home-local-bin git-config; do
        a="$(guard_section "$label" "$GUARD_BEFORE")"
        b="$(guard_section "$label" "$now")"
        # With other worktrees sharing the repository, the shared state is not compared.
        [ "$label" = gitshared ] && case "$a" in multiple* | none*) continue ;; esac
        if [ "$a" != "$b" ]; then
            bad=1
            echo "FAIL guard: $name changed $(guard_label "$label"):"
            diff <(printf '%s\n' "$a") <(printf '%s\n' "$b") | head -6 | sed 's/^/    /'
        fi
    done
    GUARD_BEFORE="$now"
    return "$bad"
}

failed=0

if [ "$static" -eq 1 ] && [ "$shard_n" -eq 1 ]; then
    shell_files() {
        printf '%s\n' "$ROOT/bin/soa"
        local f
        for f in "$ROOT"/*.sh "$ROOT"/scripts/*.sh "$ROOT"/linux/*.sh "$ROOT"/windows/*.sh "$ROOT"/ci/*.sh; do
            [ -f "$f" ] && printf '%s\n' "$f"
        done
        find "$ROOT/lib" "$ROOT/providers" "$ROOT/tests" -name '*.sh' -type f | sort
        find "$ROOT/tests/stubs" -type f | sort
    }

    echo '== syntax (bash -n)'
    while IFS= read -r f; do
        bash -n "$f" || { echo "syntax error: $f"; failed=1; }
    done < <(shell_files)

    SHELLCHECK="$(command -v shellcheck || true)"
    [ -z "$SHELLCHECK" ] && [ -x "$HOME/.local/bin/shellcheck" ] && SHELLCHECK="$HOME/.local/bin/shellcheck"
    if [ -n "$SHELLCHECK" ]; then
        echo '== shellcheck'
        mapfile -t files < <(shell_files)
        (cd "$ROOT" && "$SHELLCHECK" -x -s bash "${files[@]}") || failed=1
    else
        echo '== shellcheck not installed; skipped'
    fi
fi

echo '== tests'
total_pass=0
total_fail=0
if ! guard_baseline; then
    echo "FAIL guard: could not look before the first test ($GUARD_ERR). No test was run."
    exit 1
fi
while IFS= read -r t; do
    [ -n "$t" ] || continue
    [ -n "$pattern" ] && [[ "$t" != *"$pattern"* ]] && continue
    t_start=$SECONDS
    # Run from the run folder, not from the checkout, so a stray relative path
    # in a test cannot land in the checkout. Output is read as it arrives, so a
    # signal reaches the runner at once.
    mark_index=$((mark_index + 1))
    test_mark="$$.${EPOCHREALTIME:-$SECONDS}.$mark_index.$RANDOM$RANDOM"
    exec {tfd}< <(cd "$RUN_DIR" || exit 99; SOA_TEST_MARK="$test_mark" SOA_TEST_MARK_OWNER='' default_signals bash "$t" 2>&1 </dev/null; echo "__SOA_RC__=$?")
    test_pid=$!
    out=''
    rc_seen=''
    while :; do
        IFS= read -r -t 1 -u "$tfd" line; rd=$?
        if [ "$rd" -eq 0 ]; then out+="$line"$'\n'; continue; fi
        [ "$rd" -gt 128 ] || break
        out+="$line"
        # The file has finished but something it started still holds its output
        # open: wait a few seconds, then stop waiting for the end of the output.
        if [[ "$out" == *__SOA_RC__=* ]]; then
            [ -n "$rc_seen" ] || rc_seen=$SECONDS
            [ $((SECONDS - rc_seen)) -ge 3 ] && break
        fi
    done
    exec {tfd}<&-
    if [[ "$out" == *__SOA_RC__=* ]]; then
        rc="${out##*__SOA_RC__=}"; rc="${rc%%$'\n'*}"
        out="${out%__SOA_RC__=*}"
    else
        rc=255
        out+=$'\nFAIL guard: no exit status came back from '"$(basename "$t")"
    fi
    [[ "$rc" =~ ^[0-9]+$ ]] || rc=255
    kill -0 "$test_pid" 2>/dev/null && wait "$test_pid" 2>/dev/null
    test_pid=''
    out="${out%"${out##*[!$'\n']}"}"
    [ $((SECONDS - t_start)) -ge 20 ] && echo "  ($(basename "$t") took $((SECONDS - t_start)) s)"
    printf '%s\n' "$out" | grep -av '^ok ' || true
    p="$(printf '%s\n' "$out" | grep -ac '^ok ')"
    f="$(printf '%s\n' "$out" | grep -ac '^FAIL ')"
    total_pass=$((total_pass + p))
    total_fail=$((total_fail + f))
    [ "$rc" -ne 0 ] && [ "$f" -eq 0 ] && { echo "  $(basename "$t") exited with $rc"; total_fail=$((total_fail + 1)); }
    # A file is only trusted if it says how it ended: its own summary line from t_finish (the last
    # summary line of its output, named after the file), no
    # FAIL or "not ok" line, whatever its exit status (a non-zero exit already fails). A file that never calls t_finish
    # would otherwise exit 0 with failing checks.
    last_summary="$(grep -aE '^[^ ]+: [0-9]+ passed, [0-9]+ failed$' <<<"$out" | tail -1)"
    if [ "$rc" -eq 0 ] && [[ "$last_summary" != "$(basename "$t"): "* ]]; then
        echo "FAIL guard: $(basename "$t") printed no summary line of its own as its last one (it ended without calling t_finish), so its result cannot be trusted"
        total_fail=$((total_fail + 1))
    fi
    notok="$(grep -acE '^not ok' <<<"$out")"
    if [ "$notok" -gt 0 ]; then
        echo "FAIL guard: $(basename "$t") printed $notok \"not ok\" line(s)"
        total_fail=$((total_fail + 1))
    fi
    # Blame only what is still alive after a bounded wait (up to 5 s, checked every
    # 0.1 s), so a child that is merely still exiting does not fail the file.
    left="$(runner_leftovers)"
    poll_start=$SECONDS
    while [ -n "$left" ] && [ $((SECONDS - poll_start)) -lt 5 ]; do
        sleep 0.1
        left="$(runner_leftovers)"
    done
    if [ -n "$left" ]; then
        echo "FAIL guard: $(basename "$t") left a process running in its sandbox: $(printf '%s\n' "$left" | tr '\n' ';')"
        total_fail=$((total_fail + 1))
        kill_leftovers
    fi
    test_mark=''
    guard_compare "$(basename "$t")"; grc=$?
    if [ "$grc" -ne 0 ]; then
        total_fail=$((total_fail + 1))
        # Could not look, or the run folder was replaced: no later test file runs uninspected.
        [ "$grc" -ge 2 ] && break
    fi
done < <(shard_files)
echo "== total: $total_pass passed, $total_fail failed"
[ "$total_fail" -eq 0 ] && [ "$failed" -eq 0 ]
