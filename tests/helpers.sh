#!/usr/bin/env bash
# Shared test helpers. Sourced by every tests/test_*.sh file.
# Each test file runs in its own throwaway HOME with stub AIs first on PATH.

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOA_ROOT="$(cd "$TESTS_DIR/.." && pwd)"
export SOA_ROOT

T_PASS=0
T_FAIL=0
T_NAME=''

t_sandbox() {
    T_TMP="$(mktemp -d "${TMPDIR:-/tmp}/soa-test.XXXXXX")"
    export HOME="$T_TMP/home"
    mkdir -p "$HOME/Work" "$T_TMP/bin"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state"
    unset SOA_CONFIG_DIR SOA_STATE_DIR CLAUDE_CONFIG_DIR CODEX_HOME
    export SOA_FAST=1 NO_COLOR=1 SOA_INPUT=pipe LC_ALL=C.UTF-8
    export STUB_LOG="$T_TMP/stub.log"
    export PATH="$T_TMP/bin:$TESTS_DIR/stubs:/usr/local/bin:/usr/bin:/bin"
    export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid
    export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
    : >"$STUB_LOG"
}

t_cleanup() { [ -n "${T_TMP:-}" ] && rm -rf "$T_TMP"; }

# Remove a stub from PATH by shadowing it with nothing: copy the stubs we keep.
t_only_stubs() {
    local keep
    export PATH="$T_TMP/bin:/usr/local/bin:/usr/bin:/bin"
    for keep in "$@"; do ln -sf "$TESTS_DIR/stubs/$keep" "$T_TMP/bin/$keep"; done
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
    printf '%s: %d passed, %d failed\n' "$(basename "$0")" "$T_PASS" "$T_FAIL"
    [ "$T_FAIL" -eq 0 ]
}
