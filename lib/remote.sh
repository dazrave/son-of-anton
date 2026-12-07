#!/usr/bin/env bash
# Optional phone remote. Only used when PHONE_REMOTE=on and the chosen AI
# supports it (capability "remote"). Herdr is used only if it is installed.

remote_enabled() { [ "$(config_get PHONE_REMOTE)" = on ]; }

# remote_args_for AI -> SOA_ARGS with the AI's remote flags. Status 1 = none.
remote_args_for() {
    local ai="$1" name
    SOA_ARGS=()
    remote_enabled || return 1
    provider_can "$ai" remote && provider_has "$ai" remote_args || return 1
    name="$(config_get BRAIN_NAME) $(date '+%d %b %H:%M')"
    provider_call "$ai" remote_args "$name"
}

# Herdr (a terminal multiplexer some people use for phone access).
remote_herdr_available() { command -v herdr >/dev/null 2>&1; }

# Plain-English status line for Settings.
remote_status_line() {
    if remote_enabled; then
        printf 'On: chats you start can be followed from your phone where the AI supports it.\n'
    else
        printf 'Off: chats stay on this computer only.\n'
    fi
}
