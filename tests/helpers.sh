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

# Remove one sandbox folder, only if it is a real folder named soa-test.*.
_t_rm_sandbox() {
    local d="${1:-}" real
    [ "${SOA_TEST_KEEP:-}" = 1 ] && return 0
    [ -n "$d" ] && [ -d "$d" ] && [ ! -L "$d" ] || return 0
    real="$(cd -P "$d" 2>/dev/null && pwd)" || return 0
    case "${real##*/}" in soa-test.*) ;; *) return 0 ;; esac
    [ "$real" != / ] && [ "$real" != "${HOME:-/nonexistent}" ] || return 0
    chmod -R u+rwX -- "$real" 2>/dev/null
    rm -rf -- "$real"
}

t_cleanup() { _t_rm_sandbox "${T_TMP:-}"; }

# Every sandbox this test file made goes when the file ends, however it ends.
_t_cleanup_all() {
    local d
    for d in "${T_SANDBOXES[@]}"; do _t_rm_sandbox "$d"; done
}
trap _t_cleanup_all EXIT

# --- stubs: the only sanctioned way to make a program inside a sandbox ------

# Why a stub write was refused is printed as a test failure; returns 1.
_t_stub_refuse() { t_bad "stub refused: $1"; return 1; }

# _t_inside_tmp DIR: succeed when DIR (links resolved) is T_TMP or below it.
_t_inside_tmp() {
    local dir="$1" rdir rtmp
    [ -n "${T_TMP:-}" ] && [ -d "$T_TMP" ] || return 1
    rtmp="$(cd -P "$T_TMP" 2>/dev/null && pwd)" || return 1
    rdir="$(cd -P "$dir" 2>/dev/null && pwd)" || return 1
    case "$rdir/" in "$rtmp"/*) return 0 ;; *) return 1 ;; esac
}

# t_stub_in DIR NAME: write the program NAME into DIR from standard input.
# DIR must be an existing folder inside T_TMP. Any existing entry (a file or a
# link) is removed first, so the write can never go through a link.
t_stub_in() {
    local dir="${1:-}" name="${2:-}" target
    case "$name" in '' | . | .. | */*) cat >/dev/null; _t_stub_refuse "bad name [$name]"; return 1 ;; esac
    if [ -z "${T_TMP:-}" ] || [ ! -d "${T_TMP:-}" ]; then cat >/dev/null; _t_stub_refuse 'T_TMP is not set to an existing folder'; return 1; fi
    if [ -z "$dir" ] || [ ! -d "$dir" ] || ! _t_inside_tmp "$dir"; then cat >/dev/null; _t_stub_refuse "[$dir] is not an existing folder inside the sandbox"; return 1; fi
    target="$dir/$name"
    rm -f -- "$target"
    cat >"$target" && chmod 755 -- "$target"
}

# t_stub NAME: write the program NAME into the sandbox bin folder
# ($T_TMP/bin, the first folder on PATH) from standard input. Refuses unless
# the resolved folder holding the target is exactly the resolved $T_TMP/bin.
t_stub() {
    local name="${1:-}" rtmp rbin
    if [ -z "${T_TMP:-}" ] || [ ! -d "${T_TMP:-}" ]; then cat >/dev/null; _t_stub_refuse 'T_TMP is not set to an existing folder'; return 1; fi
    rtmp="$(cd -P "$T_TMP" 2>/dev/null && pwd)" || { cat >/dev/null; _t_stub_refuse 'T_TMP does not resolve'; return 1; }
    rbin="$(cd -P "$T_TMP/bin" 2>/dev/null && pwd)" || { cat >/dev/null; _t_stub_refuse 'sandbox bin folder is missing'; return 1; }
    [ "$rbin" = "$rtmp/bin" ] || { cat >/dev/null; _t_stub_refuse "bin folder resolves outside the sandbox [$rbin]"; return 1; }
    t_stub_in "$T_TMP/bin" "$name"
}

# t_wrap_tool REAL DIR NAME: make DIR/NAME a tiny script that runs REAL. Used
# instead of a symbolic link, so nothing written at DIR/NAME can reach REAL.
t_wrap_tool() {
    local real="${1:-}" dir="${2:-}" name="${3:-}"
    case "$real" in '' | *"'"* | *$'\n'*) _t_stub_refuse "bad program path [$real]"; return 1 ;; esac
    printf '#!/bin/sh\nexec '"'"'%s'"'"' "$@"\n' "$real" | t_stub_in "$dir" "$name"
}

# t_mirror_tools DIR [SKIP...]: put a small wrapper for every program in the
# system folders into DIR (inside the sandbox), except the names in SKIP.
t_mirror_tools() {
    local dir="${1:-}" src f n skip s
    shift
    if [ -z "$dir" ] || [ ! -d "$dir" ] || ! _t_inside_tmp "$dir"; then _t_stub_refuse "[$dir] is not an existing folder inside the sandbox"; return 1; fi
    for src in /usr/local/bin /usr/bin /bin; do
        for f in "$src"/*; do
            n="${f##*/}"
            [ -e "$f" ] || continue
            [ -e "$dir/$n" ] || [ -L "$dir/$n" ] && continue
            skip=0
            for s in "$@"; do [ "$s" = "$n" ] && skip=1; done
            [ "$skip" -eq 1 ] && continue
            case "$f" in *"'"*) continue ;; esac
            printf '#!/bin/sh\nexec '"'"'%s'"'"' "$@"\n' "$f" >"$dir/$n"
        done
    done
    chmod 755 -- "$dir"/* 2>/dev/null
    return 0
}

# Keep only the named stub AIs on PATH (jq stays unless "nojq" is given).
t_only_stubs() {
    local keep
    export PATH="$T_TMP/bin:/usr/local/bin:/usr/bin:/bin"
    rm -f "$T_TMP/bin/claude" "$T_TMP/bin/codex"
    for keep in "$@"; do
        if [ "$keep" = nojq ]; then _t_hide_jq; else t_wrap_tool "$TESTS_DIR/stubs/$keep" "$T_TMP/bin" "$keep"; fi
    done
}

# Replace the system folders on PATH with wrappers for every tool except jq.
_t_hide_jq() {
    rm -f "$T_TMP/bin/jq"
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
    t_cleanup
    printf '%s: %d passed, %d failed\n' "${0##*/}" "$T_PASS" "$T_FAIL"
    [ "$T_FAIL" -eq 0 ]
}
