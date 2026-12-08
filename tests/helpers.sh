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

t_sandbox() {
    # A second sandbox in the same test file must not be made inside the first
    # one (which t_cleanup has removed), so the outside folder is remembered.
    : "${T_BASE_TMP:=${TMPDIR:-/tmp}}"
    T_TMP="$(mktemp -d "$T_BASE_TMP/soa-test.XXXXXX")" || { echo 'cannot make a temporary folder' >&2; exit 1; }
    [ -d "$T_TMP" ] || { echo 'cannot make a temporary folder' >&2; exit 1; }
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
    [ -n "$T_JQ" ] && ln -sf "$T_JQ" "$T_TMP/bin/jq"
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

t_cleanup() { [ -n "${T_TMP:-}" ] && rm -rf "$T_TMP"; }

# Keep only the named stub AIs on PATH (jq stays unless "nojq" is given).
t_only_stubs() {
    local keep
    export PATH="$T_TMP/bin:/usr/local/bin:/usr/bin:/bin"
    rm -f "$T_TMP/bin/claude" "$T_TMP/bin/codex"
    for keep in "$@"; do
        if [ "$keep" = nojq ]; then _t_hide_jq; else ln -sf "$TESTS_DIR/stubs/$keep" "$T_TMP/bin/$keep"; fi
    done
}

# Replace the system folders on PATH with links to every tool except jq.
_t_hide_jq() {
    local dir f
    rm -f "$T_TMP/bin/jq"
    mkdir -p "$T_TMP/sys"
    for dir in /usr/local/bin /usr/bin /bin; do
        for f in "$dir"/*; do
            [ "${f##*/}" = jq ] || [ -e "$T_TMP/sys/${f##*/}" ] || [ -L "$T_TMP/sys/${f##*/}" ] || ln -s "$f" "$T_TMP/sys/${f##*/}"
        done
    done
    export PATH="$T_TMP/bin:$T_TMP/sys"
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
