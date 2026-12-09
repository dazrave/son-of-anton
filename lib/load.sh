#!/usr/bin/env bash
# Loads every launcher library in a fixed order.
# Every file named below is required: a missing one stops the launcher with
# one plain line (and a non-zero status), so a repair is never skipped.
# SOA_CORE_LIBS come first, then SOA_LANE_LIBS (keys before setup-ai).

: "${SOA_ROOT:?SOA_ROOT must be set before loading the launcher}"

SOA_CORE_LIBS=(config brains brains-rows brains-win state ui ui-input ui-intro node providers sessions opinion chats remote self-update setup menu)
# brain-send is sourced again by setup-github, and keys by setup-ai, so both
# are listed (and checked) here too. selftest.sh is loaded by bin/soa itself.
SOA_LANE_LIBS=(keys brain-git brain-send setup-ai setup-github brain brain-join brain-join-both brain-join-chat brain-guard brain-cmd brain-values name projects pair setup-shortcut talk talk-ui scratch space tidy msg-format msg-store msg-cmd helpers-menu brains-ui signin-sets)
# The AI files the launcher expects (providers_load reads whatever is in the
# providers folder, so a missing one would otherwise just vanish from the menu).
SOA_PROVIDER_FILES=(claude codex gemini grok antigravity)

# Every required file must exist before anything is sourced.
soa_libs_present() {
    local name
    for name in "${SOA_CORE_LIBS[@]}" "${SOA_LANE_LIBS[@]}"; do
        [ -f "$SOA_ROOT/lib/$name.sh" ] || return 1
    done
    for name in "${SOA_PROVIDER_FILES[@]}"; do
        [ -f "$SOA_ROOT/providers/$name.sh" ] || return 1
    done
}

soa_load_libs() {
    local name
    if ! soa_libs_present; then
        echo 'Part of Son of Anton is missing. Please run the Son of Anton installer again.' >&2
        return 1
    fi
    for name in "${SOA_CORE_LIBS[@]}" "${SOA_LANE_LIBS[@]}"; do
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
