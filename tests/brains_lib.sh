#!/usr/bin/env bash
# Shared set-up for tests/test_brains*.sh (not a test itself). Sourced after
# helpers.sh and after t_sandbox / t_load. Everything stays in the sandbox.

b_dir() { printf '%s/Work/%s-brain\n' "$HOME" "$1"; }

# b_rows ID=Name ...: the list (folders made), the first one is the default.
b_rows() {
    local a id first=1
    mkdir -p "$(config_dir)"
    : >"$(brains_file)"
    for a in "$@"; do
        id="${a%%=*}"
        mkdir -p "$(b_dir "$id")"
        printf '%s\t%s\t%s\n' "$id" "$(b_dir "$id")" "${a#*=}" >>"$(brains_file)"
        if [ "$first" = 1 ]; then
            config_set_many BRAIN_DIR "$(b_dir "$id")" BRAIN_NAME "${a#*=}"
            first=0
        fi
    done
}

# The window is in brain ID (shell variable and exported, like a real start).
b_window() { SOA_WIN_ID="$1"; export SOA_BRAIN="$1"; }
b_no_window() { SOA_WIN_ID=''; unset SOA_BRAIN; }

# A stand-in chat: a sleeping process of ours registered in brain folder DIR.
# B_CHAT is its pid; b_chat_end stops it (only that pid).
b_chat_start() {
    sleep 300 &
    B_CHAT=$!
    chat_register "$B_CHAT" "$1" claude
}
b_chat_end() {
    [ -n "${B_CHAT:-}" ] || return 0
    kill "$B_CHAT" 2>/dev/null
    wait "$B_CHAT" 2>/dev/null
    chat_unregister "$B_CHAT"
    B_CHAT=''
}

b_default_dir() { config_get BRAIN_DIR; }
b_list() { brains_read; local i; for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do printf '%s=%s\n' "${BRAINS_ID[i]}" "${BRAINS_NAME[i]}"; done; }
