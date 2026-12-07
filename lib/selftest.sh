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

_selftest_providers() {
    local id fn
    [ "${#PROVIDER_IDS[@]}" -gt 0 ] || { _selftest_fail 'no AI files found'; return 1; }
    for id in "${PROVIDER_IDS[@]}"; do
        for fn in "${SOA_PROVIDER_FUNCS[@]}"; do
            provider_has "$id" "$fn" || { _selftest_fail "$id is missing $fn"; return 1; }
        done
        provider_call "$id" command new ask '' /tmp '' '' || { _selftest_fail "$id cannot build a chat"; return 1; }
    done
}

_selftest_config() {
    local dir rc=0
    dir="$(mktemp -d)" || return 1
    (
        export SOA_CONFIG_DIR="$dir/config" SOA_STATE_DIR="$dir/state"
        config_set BRAIN_NAME 'self check' && [ "$(config_get BRAIN_NAME)" = 'self check' ] &&
            history_add 1 claude '' solo '' '' && [ -n "$(history_last)" ] &&
            ui_menu 'check' '1|One|' </dev/null >/dev/null 2>&1
        [ "$UI_CHOICE" = 0 ]
    ) || rc=1
    rm -rf "$dir"
    [ "$rc" -eq 0 ] || _selftest_fail 'settings or menus do not work'
}

soa_selftest() {
    _selftest_syntax && _selftest_providers && _selftest_config || return 1
    printf 'Self-check passed.\n'
}
