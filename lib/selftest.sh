#!/usr/bin/env bash
# `soa --selftest`: a quick check that this copy of the launcher works.
# Used before switching to a freshly downloaded version. Touches nothing of
# the user's: it works in a throwaway settings folder and starts no AI.

_selftest_fail() { printf 'Self-check failed: %s\n' "$1" >&2; return 1; }

_selftest_syntax() {
    local f
    for f in "$SOA_ROOT/bin/soa" "$SOA_ROOT"/lib/*.sh "$SOA_ROOT"/providers/*.sh; do
        [ -f "$f" ] || continue
        bash -n "$f" 2>/dev/null || { _selftest_fail "$(basename "$f") has a mistake in it"; return 1; }
    done
}

# Every provider has every required function; commands are only built for
# AIs that are available, and only for what they say they can do. Commands
# are built from the launcher's own tables for EVERY AI, installed or not, and
# no AI tool or other program of the person's is ever run: the one probe that
# does (Codex's add-on list for a second opinion) is replaced by an empty
# answer here. That probe is tested on its own, with a stub, in the test files.
_selftest_providers() {
    local id fn action cap chat
    [ "${#PROVIDER_IDS[@]}" -gt 0 ] || { _selftest_fail 'no AI files found'; return 1; }
    for id in "${PROVIDER_IDS[@]}"; do
        for fn in "${SOA_PROVIDER_FUNCS[@]}"; do
            provider_has "$id" "$fn" || { _selftest_fail "$id is missing $fn"; return 1; }
        done
        provider_available "$id" || continue
        for action in new carry_on resume second_opinion; do
            cap="$action"; [ "$cap" = resume ] && cap=older_chats
            provider_can "$id" "$cap" || continue
            chat=''; [ "$action" = resume ] && chat='00000000-0000-4000-8000-000000000000'
            provider_call "$id" command "$action" ask '' /tmp "$chat" 'check' >/dev/null 2>&1 ||
                { _selftest_fail "$id cannot build a $action command"; return 1; }
        done
    done
}

_selftest_config() {
    local dir rc=0
    dir="$(mktemp -d)" || return 1
    (
        export SOA_CONFIG_DIR="$dir/config" SOA_STATE_DIR="$dir/state"
        config_set BRAIN_NAME 'self check' && [ "$(config_get BRAIN_NAME)" = 'self check' ] &&
            history_add 1 claude '' solo '' '' >/dev/null && [ -n "$(history_last)" ] &&
            ui_menu 'check' '1|One|' </dev/null >/dev/null 2>&1
        [ "$UI_CHOICE" = 0 ]
    ) || rc=1
    rm -rf "$dir"
    [ "$rc" -eq 0 ] || _selftest_fail 'settings or menus do not work'
}

# The self-check tests the launcher, never the person's own files: it runs
# in a throwaway home, so their AI settings cannot turn it red.
_selftest_all() {
    _selftest_syntax && _selftest_providers && _selftest_config
}

# The add-on probe asks the person's own Codex a question, so it never runs
# in the self-check. Only this throwaway subshell has the empty answer.
_selftest_no_probes() {
    if declare -F _codex_mcp_off_args >/dev/null 2>&1; then
        # shellcheck disable=SC2329
        _codex_mcp_off_args() { SOA_MCP_ARGS=(); return 0; }
    fi
}

soa_selftest() {
    local rc
    # A subshell with its own traps: the caller's environment and traps are
    # untouched, and the throwaway home goes away however this ends.
    (
        home="$(mktemp -d)" || { _selftest_fail 'no temporary folder'; exit 1; }
        trap 'rm -rf "$home"' EXIT
        trap 'exit 143' INT TERM
        export HOME="$home" TMPDIR="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state"
        unset CODEX_HOME CLAUDE_CONFIG_DIR SOA_CONFIG_DIR SOA_STATE_DIR
        _selftest_no_probes
        _selftest_all
    )
    rc=$?
    [ "$rc" -eq 0 ] || return 1
    printf 'Self-check passed.\n'
}
