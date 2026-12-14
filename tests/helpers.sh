#!/usr/bin/env bash
# Shared test helpers. Sourced by every tests/test_*.sh file.
# Each test file runs in its own throwaway HOME with stub AIs first on PATH.

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOA_ROOT="$(cd "$TESTS_DIR/.." && pwd)"
export SOA_ROOT

T_PASS=0
T_FAIL=0
T_NAME=''

T_JQ="$(command -v jq || true)"
T_SANDBOXES=()
# What each sandbox folder was when it was made (physical path, device:inode,
# physical parent). Only the helpers read these; the writers and the removal
# compare against them, so a sandbox that was swapped for a link or for another
# folder is never written into or removed.
declare -gA _T_PHYS=() _T_ID=() _T_PARENT=()
# The last command of a pipeline runs in this shell, so t_stub (the end of
# "printf ... | t_stub NAME") can count a failure.
shopt -s lastpipe

t_sandbox() {
    # A second sandbox in the same test file must not be made inside the first
    # one (which t_cleanup has removed), so the outside folder is remembered.
    : "${T_BASE_TMP:=${TMPDIR:-/tmp}}"
    T_TMP="$(mktemp -d "$T_BASE_TMP/soa-test.XXXXXX")" || { echo 'cannot make a temporary folder' >&2; exit 1; }
    [ -d "$T_TMP" ] || { echo 'cannot make a temporary folder' >&2; exit 1; }
    T_SANDBOXES+=("$T_TMP")
    _T_PHYS["$T_TMP"]="$(cd -P -- "$T_TMP" && pwd -P)" || { echo 'cannot resolve the temporary folder' >&2; exit 1; }
    _T_ID["$T_TMP"]="$(stat -c %d:%i -- "$T_TMP")" || { echo 'cannot read the temporary folder identity' >&2; exit 1; }
    _T_PARENT["$T_TMP"]="$(cd -P -- "$T_TMP/.." && pwd -P)" || exit 1
    # Any bare mktemp in the code under test stays inside this test's own folder.
    mkdir -p "$T_TMP/tmp"
    export TMPDIR="$T_TMP/tmp"
    export HOME="$T_TMP/home"
    mkdir -p "$HOME/Work" "$T_TMP/bin"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache"
    # Every place the shortcut step (or anything else) may write is inside the
    # sandbox, whatever the machine running the tests has set: the apps menu,
    # the Desktop, and the desktop session bus (gio would tell the real one).
    export XDG_DATA_HOME="$HOME/.local/share" XDG_DESKTOP_DIR="$HOME/Desktop" DBUS_SESSION_BUS_ADDRESS='disabled:'
    unset SOA_CONFIG_DIR SOA_STATE_DIR CLAUDE_CONFIG_DIR CODEX_HOME
    export SOA_FAST=1 NO_COLOR=1 SOA_INPUT=pipe LC_ALL=C.UTF-8
    export STUB_LOG="$T_TMP/stub.log"
    export PATH="$T_TMP/bin:$TESTS_DIR/stubs:/usr/local/bin:/usr/bin:/bin"
    # A small wrapper, never a link: a stub written by mistake at this path
    # replaces the wrapper, not the real program the link would have led to.
    [ -n "$T_JQ" ] && t_wrap_tool "$T_JQ" "$T_TMP/bin" jq
    # Tests that exercise updates can supply their own list of mise tools.
    t_stub mise <<'EOS'
#!/bin/sh
[ "$1" = ls ] && echo '{}'
EOS
    # Core tests use their own copies of the providers and lane stubs, so
    # files added by later lanes cannot change what these tests see.
    mkdir -p "$T_TMP/providers"
    cp "$SOA_ROOT/providers/claude.sh" "$SOA_ROOT/providers/codex.sh" "$T_TMP/providers/"
    export SOA_PROVIDERS_DIR="$T_TMP/providers"
    export SOA_EXTRA_LIB="$TESTS_DIR/fixtures/lanes.sh"
    # Before: nothing here touched git's own settings, so GIT_DIR, GIT_WORK_TREE,
    # GIT_INDEX_FILE, GIT_CONFIG_GLOBAL and friends set on the machine running
    # the tests stayed live (a test's git write could land in a real repository,
    # and the system git config was still read). Now every variable that moves
    # where git reads or writes is cleared, the global config is a file inside
    # the sandbox and the system config is switched off.
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES \
        GIT_COMMON_DIR GIT_NAMESPACE GIT_CEILING_DIRECTORIES GIT_CONFIG GIT_CONFIG_SYSTEM \
        GIT_CONFIG_PARAMETERS GIT_PREFIX GIT_INDEX_VERSION GIT_REPLACE_REF_BASE GIT_QUARANTINE_PATH
    local _gv
    for _gv in $(compgen -v | grep -E '^GIT_CONFIG_(COUNT|KEY_[0-9]+|VALUE_[0-9]+)$'); do unset "$_gv"; done
    export GIT_CONFIG_GLOBAL="$T_TMP/gitconfig" GIT_CONFIG_NOSYSTEM=1
    : >"$GIT_CONFIG_GLOBAL"
    export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid
    export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
    : >"$STUB_LOG"
}

# Remove one sandbox folder: only a real folder (not a link) that is still the
# one that was made (same device and inode), named soa-test.*, removed by its
# relative name from inside its recorded physical parent, never by a path that
# is resolved afresh. Any mismatch removes nothing and says so.
_t_rm_sandbox() {
    local d="${1:-}" name parent
    [ "${SOA_TEST_KEEP:-}" = 1 ] && return 0
    [ -n "$d" ] || return 0
    [ -n "${_T_ID[$d]:-}" ] || return 0
    [ -e "$d" ] || [ -L "$d" ] || return 0
    name="${_T_PHYS[$d]##*/}"
    parent="${_T_PARENT[$d]}"
    case "$name" in soa-test.*) ;; *) echo "not removed (odd name): $d" >&2; return 0 ;; esac
    if [ -L "$d" ] || [ "$(stat -c %d:%i -- "$d" 2>/dev/null)" != "${_T_ID[$d]}" ]; then
        echo "not removed (the sandbox folder was swapped): $d" >&2
        return 0
    fi
    (
        cd -P -- "$parent" 2>/dev/null && [ "$(pwd -P)" = "$parent" ] &&
            [ ! -L "./$name" ] && [ "$(stat -c %d:%i -- "./$name" 2>/dev/null)" = "${_T_ID[$d]}" ] || {
            echo "not removed (the folder around it changed): $d" >&2
            exit 0
        }
        # Folders only (never through a link), so the removal can get in; stay on one file system.
        find "./$name" -xdev -type d -exec chmod u+rwx -- {} \; 2>/dev/null
        rm -rf --one-file-system -- "./$name"
    )
    return 0
}

# _t_descendants PID: the pids of everything PID started, children first
# found, then their own children. Only the process tree of this test file is
# looked at; nothing is matched by name.
_t_descendants() {
    local root="$1" f line rest pid ppid changed=1 fields=()
    local -A parent=() inset=()
    for f in /proc/[0-9]*/stat; do
        pid="${f#/proc/}"; pid="${pid%/stat}"
        { line="$(<"$f")"; } 2>/dev/null || continue
        rest="${line##*) }"
        read -ra fields <<<"$rest"
        parent[$pid]="${fields[1]}"
    done
    inset[$root]=1
    while [ "$changed" -eq 1 ]; do
        changed=0
        for pid in "${!parent[@]}"; do
            ppid="${parent[$pid]}"
            if [ -z "${inset[$pid]:-}" ] && [ -n "${inset[$ppid]:-}" ]; then inset[$pid]=1; changed=1; fi
        done
    done
    # Not the root itself, and not the subshell that is running this listing.
    for pid in "${!inset[@]}"; do [ "$pid" = "$root" ] || [ "$pid" = "$BASHPID" ] || printf '%s\n' "$pid"; done
}

# The shell the runner started owns the token sweep: it records its own pid the
# first time helpers.sh is loaded (the runner clears the variable for each file).
# A nested shell, even a detached one, inherits another owner and never sweeps.
if [ -n "${SOA_TEST_MARK:-}" ] && [ -z "${SOA_TEST_MARK_OWNER:-}" ]; then
    SOA_TEST_MARK_OWNER=$$
    export SOA_TEST_MARK_OWNER
fi

# _t_marked: the pids of every process of this user that carries this test
# file's token (SOA_TEST_MARK, put in its environment by the runner), including
# forked subshells whose parent has gone. Nothing without the exact token.
_t_marked() {
    local p pid e
    [ -n "${SOA_TEST_MARK:-}" ] || return 0
    # Only the shell the runner started (the owner) sweeps by token.
    [ "${SOA_TEST_MARK_OWNER:-}" = "$$" ] || return 0
    for p in /proc/[0-9]*; do
        pid="${p#/proc/}"
        [ "$pid" = "$$" ] || [ "$pid" = "$BASHPID" ] && continue
        [ -O "$p" ] || continue
        { while IFS= read -r -d '' e; do
            [ "$e" = "SOA_TEST_MARK=$SOA_TEST_MARK" ] && { printf '%s\n' "$pid"; break; }
        done <"$p/environ"; } 2>/dev/null
    done
}

# t_wait_background [SECONDS]: wait (default 30 s) until everything this test
# file started, background jobs and detached helpers alike, has finished on its
# own. A test that starts background work calls this before it ends; if
# something is still running it is a failure, not a leftover.
t_wait_background() {
    local limit="${1:-30}" start=$SECONDS
    while [ -n "$(_t_descendants "$$")" ]; do
        if [ $((SECONDS - start)) -ge "$limit" ]; then
            t_bad "background work still running after ${limit}s: $(_t_descendants "$$" | tr '\n' ' ')"
            return 1
        fi
        sleep 0.1
    done
    return 0
}

# _t_reap_jobs: stop and reap every process this test file started and that is
# still running (its background jobs and whatever they started), before
# anything is removed. TERM first, KILL for what is left after a short wait.
# The pids come from the file's own process tree, never from a name pattern.
_t_starttime() {
    local line f
    { line="$(<"/proc/$1/stat")"; } 2>/dev/null || return 1
    read -ra f <<<"${line##*) }"
    printf '%s' "${f[19]:-}"
}

# _t_reap_jobs [sweep]: with "sweep" (the end of the file) it also looks for
# processes carrying the file's token; a mid-file t_cleanup does not, which keeps
# the many cleanups of a long file cheap.
_t_reap_jobs() {
    local p tries _t_pids=() _t_live=()
    local -A _t_seen=() _t_start=()
    # Never from a shell someone is typing in (a test file sourced by hand).
    [[ $- == *i* ]] && return 0
    while IFS= read -r p; do
        [ -n "$p" ] && [ "$p" != "$$" ] && [ "$p" != "$BASHPID" ] && [ -z "${_t_seen[$p]:-}" ] && { _t_seen[$p]=1; _t_pids+=("$p"); }
    done < <(_t_descendants "$$")
    while IFS= read -r p; do
        [ -n "$p" ] && [ "$p" != "$$" ] && [ "$p" != "$BASHPID" ] && [ -z "${_t_seen[$p]:-}" ] && { _t_seen[$p]=1; _t_pids+=("$p"); }
    done < <([ "${1:-}" = sweep ] && _t_marked)
    [ "${#_t_pids[@]}" -gt 0 ] || return 0
    for p in "${_t_pids[@]}"; do _t_start[$p]="$(_t_starttime "$p")"; done
    kill -TERM "${_t_pids[@]}" 2>/dev/null
    for tries in 1 2 3 4 5 6 7 8 9 10; do
        _t_live=()
        for p in "${_t_pids[@]}"; do kill -0 "$p" 2>/dev/null && _t_live+=("$p"); done
        [ "${#_t_live[@]}" -eq 0 ] && break
        sleep 0.1
    done
    # KILL only a process that is still the same one (same start time).
    for p in "${_t_live[@]}"; do
        [ "$(_t_starttime "$p")" = "${_t_start[$p]}" ] && kill -KILL "$p" 2>/dev/null
    done
    wait 2>/dev/null
    return 0
}

# A forked subshell never cleans up (it would stop the test's own jobs and remove its sandbox).
t_cleanup() { [ "$BASHPID" = "$_T_OWNER_PID" ] || return 0; _t_reap_jobs; _t_rm_sandbox "${T_TMP:-}"; }

# Every sandbox this test file made goes when the file ends, however it ends.
# Only the test's own shell removes sandboxes: a background subshell that is
# stopped by a signal can run this trap too (seen under load), and it would
# delete the sandbox out from under the test.
_T_OWNER_PID=$$
_t_cleanup_all() {
    local d
    # A forked subshell never cleans up, and never sweeps (the sweep would stop the
    # test's own background jobs); SOA_TEST_MARK_OWNER keeps nested shells out of _t_marked.
    [ "$BASHPID" = "$_T_OWNER_PID" ] || return 0
    _t_reap_jobs sweep
    for d in "${T_SANDBOXES[@]}"; do _t_rm_sandbox "$d"; done
}
trap _t_cleanup_all EXIT

# --- stubs: the only sanctioned way to make a program inside a sandbox ------

# Why a stub write was refused is printed as a test failure; returns 1.
_t_stub_refuse() { t_bad "stub refused: $1"; return 1; }

# _t_root_ok: succeed only when T_TMP is still the sandbox folder t_sandbox
# made: not a link, the same device and inode, the same physical path. On
# success _T_ROOT holds that physical path.
_t_root_ok() {
    _T_ROOT=''
    [ -n "${T_TMP:-}" ] || return 1
    [ -n "${_T_ID[$T_TMP]:-}" ] || return 1
    [ ! -L "$T_TMP" ] && [ -d "$T_TMP" ] || return 1
    [ "$(stat -c %d:%i -- "$T_TMP" 2>/dev/null)" = "${_T_ID[$T_TMP]}" ] || return 1
    [ "$(cd -P -- "$T_TMP" 2>/dev/null && pwd -P)" = "${_T_PHYS[$T_TMP]}" ] || return 1
    _T_ROOT="${_T_PHYS[$T_TMP]}"
}

# Say why the sandbox root is not acceptable, in plain words.
_t_root_refuse() {
    if [ -z "${T_TMP:-}" ] || [ ! -d "${T_TMP:-}" ]; then _t_stub_refuse 'T_TMP is not set to an existing folder'
    else _t_stub_refuse "T_TMP is not the sandbox folder this test made (swapped, linked or moved) [$T_TMP]"; fi
}

# _t_dir_ok DIR: DIR is a real folder (not a link) that is physically inside
# the recorded sandbox root. Sets _T_DIR to its physical path. This is the one
# check every helper that removes or rewrites anything goes through, for the
# folder that holds the name it is about to touch.
_t_dir_ok() {
    local p
    _T_DIR=''
    _t_root_ok || return 1
    [ -n "${1:-}" ] && [ ! -L "$1" ] && [ -d "$1" ] || return 1
    p="$(cd -P -- "$1" 2>/dev/null && pwd -P)" || return 1
    case "$p/" in "$_T_ROOT"/*) ;; *) return 1 ;; esac
    _T_DIR="$p"
}

# _t_inside_tmp DIR: kept for callers; same as _t_dir_ok.
_t_inside_tmp() { _t_dir_ok "$1"; }

# _t_in_dir DIR COMMAND...: run COMMAND with DIR (checked by _t_dir_ok) as the
# current folder, after confirming that going there lands on the checked
# physical path. COMMAND works on plain names ("./NAME"), nothing absolute.
_t_in_dir() {
    local dir="$1" phys
    shift
    _t_dir_ok "$dir" || return 1
    phys="$_T_DIR"
    ( cd -P -- "$phys" 2>/dev/null && [ "$(pwd -P)" = "$phys" ] && "$@" )
}

# _t_write_new FILE: write standard input to FILE, which must not exist (a
# link, even a dangling one, counts as existing): the shell refuses to
# overwrite under noclobber, so an entry that appeared a moment ago is never
# written through.
_t_write_new() { ( set -o noclobber; umask 022; cat >"$1" ); }

_t_rm_here() { rm -f -- "./$1" 2>/dev/null && [ ! -e "./$1" ] && [ ! -L "./$1" ]; }
_t_new_here() { _t_write_new "./$1"; }
_t_mode_here() { [ -f "./$1" ] && [ ! -L "./$1" ] && chmod 755 -- "./$1"; }

# _t_remove_name DIR NAME: remove the entry NAME (a plain name) from DIR, a
# checked folder; it must be gone afterwards.
_t_remove_name() {
    case "${2:-}" in '' | . | .. | */*) return 1 ;; esac
    _t_in_dir "$1" _t_rm_here "$2"
}

# t_stub_in DIR NAME: write the program NAME into DIR from standard input.
# DIR must be an existing real folder (not a link) inside the sandbox. An
# existing entry (a file or a link) is removed first; the removal must succeed
# and leave nothing, and the new file is made exclusively. Any failure is a
# test failure and writes nothing.
t_stub_in() {
    local dir="${1:-}" name="${2:-}"
    case "$name" in '' | . | .. | */*) cat >/dev/null; _t_stub_refuse "bad name [$name]"; return 1 ;; esac
    _t_root_ok || { cat >/dev/null; _t_root_refuse; return 1; }
    if ! _t_dir_ok "$dir"; then cat >/dev/null; _t_stub_refuse "[$dir] is not an existing folder inside the sandbox"; return 1; fi
    if ! _t_remove_name "$dir" "$name"; then cat >/dev/null; _t_stub_refuse "could not remove what is at [$dir/$name]"; return 1; fi
    if ! _t_in_dir "$dir" _t_new_here "$name" 2>/dev/null; then cat >/dev/null; _t_stub_refuse "could not create [$dir/$name] as a new file"; return 1; fi
    if ! _t_in_dir "$dir" _t_mode_here "$name"; then _t_stub_refuse "could not set the mode of [$dir/$name]"; return 1; fi
}

# t_stub NAME: write the program NAME into the sandbox bin folder
# ($T_TMP/bin, the first folder on PATH) from standard input. Refuses unless
# the resolved folder holding the target is exactly the recorded sandbox root
# plus /bin.
t_stub() {
    local name="${1:-}" rbin
    _t_root_ok || { cat >/dev/null; _t_root_refuse; return 1; }
    rbin="$(cd -P -- "$T_TMP/bin" 2>/dev/null && pwd -P)" || { cat >/dev/null; _t_stub_refuse 'sandbox bin folder is missing'; return 1; }
    [ "$rbin" = "$_T_ROOT/bin" ] || { cat >/dev/null; _t_stub_refuse "bin folder resolves outside the sandbox [$rbin]"; return 1; }
    t_stub_in "$T_TMP/bin" "$name"
}

# t_wrap_tool REAL DIR NAME: make DIR/NAME a tiny script that runs REAL. Used
# instead of a symbolic link, so nothing written at DIR/NAME can reach REAL.
t_wrap_tool() {
    local real="${1:-}" dir="${2:-}" name="${3:-}"
    case "$real" in '' | *"'"* | *$'\n'*) _t_stub_refuse "bad program path [$real]"; return 1 ;; esac
    printf '#!/bin/sh\nexec '"'"'%s'"'"' "$@"\n' "$real" | t_stub_in "$dir" "$name"
}

# Makes the wrappers for t_mirror_tools; runs inside the checked folder.
_t_mirror_here() {
    local src f n skip s
    set -o noclobber; umask 022
    for src in /usr/local/bin /usr/bin /bin; do
        for f in "$src"/*; do
            n="${f##*/}"
            [ -e "$f" ] || continue
            [ -e "./$n" ] || [ -L "./$n" ] && continue
            skip=0
            for s in "$@"; do [ "$s" = "$n" ] && skip=1; done
            [ "$skip" -eq 1 ] && continue
            case "$f" in *"'"* | *$'\n'*) continue ;; esac
            printf '#!/bin/sh\nexec '"'"'%s'"'"' "$@"\n' "$f" >"./$n" 2>/dev/null && printf '%s\n' "$n"
        done
    done
}
# Sets the mode on the plain names given (all made by this call), never a link.
_t_mode_many() {
    local n
    for n; do [ -f "./$n" ] && [ ! -L "./$n" ] || return 1; done
    [ "$#" -eq 0 ] || chmod 755 -- "${@/#/./}"
}

# t_mirror_tools DIR [SKIP...]: put a small wrapper for every program in the
# system folders into DIR (an existing real folder inside the sandbox), except
# the names in SKIP. An entry already in DIR (a file or a link) is left alone,
# and the mode is set only on the files this call made, never with a glob.
t_mirror_tools() {
    local dir="${1:-}"
    local -a created=()
    shift
    _t_root_ok || { _t_root_refuse; return 1; }
    if ! _t_dir_ok "$dir"; then _t_stub_refuse "[$dir] is not an existing folder inside the sandbox"; return 1; fi
    mapfile -t created < <(_t_in_dir "$dir" _t_mirror_here "$@")
    if ! _t_in_dir "$dir" _t_mode_many "${created[@]}"; then _t_stub_refuse "could not set the mode of the wrappers in [$dir]"; return 1; fi
    return 0
}

# Keep only the named stub AIs on PATH (jq stays unless "nojq" is given).
t_only_stubs() {
    local keep
    _t_root_ok || { _t_root_refuse; return 1; }
    for keep in claude codex; do
        _t_remove_name "$T_TMP/bin" "$keep" || { _t_stub_refuse "could not clear [$T_TMP/bin/$keep] (bin is not a real folder inside the sandbox?)"; return 1; }
    done
    export PATH="$T_TMP/bin:/usr/local/bin:/usr/bin:/bin"
    for keep in "$@"; do
        if [ "$keep" = nojq ]; then _t_hide_jq; else t_wrap_tool "$TESTS_DIR/stubs/$keep" "$T_TMP/bin" "$keep"; fi
    done
}

# Replace the system folders on PATH with wrappers for every tool except jq.
_t_hide_jq() {
    _t_root_ok || { _t_root_refuse; return 1; }
    _t_remove_name "$T_TMP/bin" jq || { _t_stub_refuse "could not clear [$T_TMP/bin/jq] (bin is not a real folder inside the sandbox?)"; return 1; }
    mkdir -p "$T_TMP/sys"
    t_mirror_tools "$T_TMP/sys" jq
    export PATH="$T_TMP/bin:$T_TMP/sys"
}

# t_sigint_default COMMAND...: run COMMAND in a fresh process whose Ctrl-C
# (SIGINT) is not ignored. A program started in the background of a script
# inherits "ignore SIGINT", and nothing inside it can trap it again; tests that
# send themselves SIGINT need this to behave the same in the foreground and
# in the background (the runner is often started in the background).
t_sigint_default() {
    if command -v perl >/dev/null 2>&1; then
        perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV or exit 127' -- "$@"
    elif command -v python3 >/dev/null 2>&1; then
        python3 -c 'import os, signal, sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.execvp(sys.argv[1], sys.argv[1:])' "$@"
    else
        "$@"
    fi
}

# t_wait_for COMMAND...: poll (up to 30 s) until the command succeeds. Tests
# use this instead of a fixed sleep, so a slow machine only makes them slower.
t_wait_for() {
    local i
    for ((i = 0; i < 300; i++)); do
        "$@" 2>/dev/null && return 0
        sleep 0.1
    done
    return 1
}

t_case() { T_NAME="$1"; }

t_ok() { T_PASS=$((T_PASS + 1)); printf 'ok   %s\n' "$T_NAME"; }

t_bad() {
    T_FAIL=$((T_FAIL + 1))
    printf 'FAIL %s: %s\n' "$T_NAME" "$1"
}

assert_eq() {
    if [ "$1" = "$2" ]; then t_ok; else t_bad "expected [$2] got [$1]"; fi
}

assert_contains() {
    case "$1" in *"$2"*) t_ok ;; *) t_bad "missing [$2] in [$(printf '%s' "$1" | head -c 600)]" ;; esac
}

assert_not_contains() {
    case "$1" in *"$2"*) t_bad "unexpected [$2] in output" ;; *) t_ok ;; esac
}

assert_rc() {
    if [ "$1" -eq "$2" ]; then t_ok; else t_bad "exit status $1, wanted $2"; fi
}

assert_file() {
    if [ -e "$1" ]; then t_ok; else t_bad "missing file $1"; fi
}

# Load the launcher libraries into this shell (no menu is started).
t_load() {
    # shellcheck source=/dev/null
    source "$SOA_ROOT/lib/load.sh"
    soa_load_libs
}

# Run the launcher with keys fed on stdin; output captured to T_OUT.
t_run_keys() {
    local keys="$1"; shift
    T_OUT="$(printf '%b' "$keys" | timeout 20 "$SOA_ROOT/bin/soa" --no-update "$@" 2>&1)"
    T_RC=$?
}

# Lines the stub AI logged (argv one per line, plus cwd).
t_stub_log() { cat "$STUB_LOG"; }

t_finish() {
    # The token sweep is left to the exit clean-up (_t_cleanup_all), which runs right after.
    _t_reap_jobs
    _t_rm_sandbox "${T_TMP:-}"
    printf '%s: %d passed, %d failed\n' "${0##*/}" "$T_PASS" "$T_FAIL"
    [ "$T_FAIL" -eq 0 ]
}

# t_stub_wizard_steps: every first-time setup step in SOA_WIZARD_STEPS becomes a
# function that does nothing and returns 0, so a new step cannot be forgotten.
# Names given as arguments are left as they are (the step under test).
# Define a step by hand AFTER this call to change one.
t_stub_wizard_steps() {
    local entry fn
    for entry in "${SOA_WIZARD_STEPS[@]}"; do
        fn="${entry%%|*}"
        case " $* " in *" $fn "*) continue ;; esac
        # shellcheck disable=SC1090
        source <(printf '%s() { return 0; }\n' "$fn")
    done
}
