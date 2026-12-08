#!/usr/bin/env bash
# Loads every launcher library in a fixed order.
# Lane files (keys.sh, setup-ai.sh, setup-github.sh, brain.sh, projects.sh,
# pair.sh, setup-shortcut.sh) are sourced when present, in the order below.

: "${SOA_ROOT:?SOA_ROOT must be set before loading the launcher}"

SOA_CORE_LIBS=(config state ui ui-input ui-intro node providers sessions opinion chats remote self-update setup menu)
SOA_LANE_LIBS=(keys setup-ai setup-github brain projects pair setup-shortcut)

soa_load_libs() {
    local name
    for name in "${SOA_CORE_LIBS[@]}"; do
        # shellcheck source=/dev/null
        source "$SOA_ROOT/lib/$name.sh" || return 1
    done
    for name in "${SOA_LANE_LIBS[@]}"; do
        if [ -f "$SOA_ROOT/lib/$name.sh" ]; then
            # shellcheck source=/dev/null
            source "$SOA_ROOT/lib/$name.sh" || return 1
        fi
    done
    # For tests only: a file of stand-in lane functions, loaded last.
    if [ -n "${SOA_EXTRA_LIB:-}" ] && [ -f "$SOA_EXTRA_LIB" ]; then
        # shellcheck source=/dev/null
        source "$SOA_EXTRA_LIB" || return 1
    fi
    providers_load
}
