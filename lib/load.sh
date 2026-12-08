#!/usr/bin/env bash
# Loads every launcher library in a fixed order.
# Every file named below is required: a missing one stops the launcher with
# one plain line (and a non-zero status), so a repair is never skipped.
# SOA_CORE_LIBS come first, then SOA_LANE_LIBS (keys before setup-ai).

: "${SOA_ROOT:?SOA_ROOT must be set before loading the launcher}"

SOA_CORE_LIBS=(config state ui ui-input ui-intro node providers sessions opinion chats remote self-update setup menu)
SOA_LANE_LIBS=(keys setup-ai setup-github brain projects pair setup-shortcut talk talk-ui)

soa_load_libs() {
    local name
    for name in "${SOA_CORE_LIBS[@]}" "${SOA_LANE_LIBS[@]}"; do
        if [ ! -f "$SOA_ROOT/lib/$name.sh" ]; then
            echo 'Part of Son of Anton is missing. Please run the Son of Anton installer again.' >&2
            return 1
        fi
        # shellcheck source=/dev/null
        source "$SOA_ROOT/lib/$name.sh" || return 1
    done
    # For tests only: a file of stand-in lane functions, loaded last.
    if [ -n "${SOA_EXTRA_LIB:-}" ] && [ -f "$SOA_EXTRA_LIB" ]; then
        # shellcheck source=/dev/null
        source "$SOA_EXTRA_LIB" || return 1
    fi
    providers_load
}
