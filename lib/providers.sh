#!/usr/bin/env bash
# Loads providers/*.sh. One file per AI; each defines prov_<id>_<function>.
# See docs/CONTRACTS.md for the full list of functions a provider supplies.

PROVIDER_IDS=()
SOA_AI_PROCESS_NAMES=()
SOA_ARGS=()
SOA_CMD=()
SOA_CMD_CWD=''

SOA_PROVIDER_FUNCS=(label about caps process_names installed install signed_in sign_in
    update models builder_model careful_args command new_chat_id list_chats chat_since)

providers_load() {
    local file id name
    PROVIDER_IDS=()
    SOA_AI_PROCESS_NAMES=()
    for file in "$SOA_ROOT"/providers/*.sh; do
        [ -f "$file" ] || continue
        id="$(basename "$file" .sh)"
        slug_ok "$id" || continue
        # shellcheck source=/dev/null
        source "$file" || continue
        PROVIDER_IDS+=("$id")
        for name in $(provider_call "$id" process_names); do SOA_AI_PROCESS_NAMES+=("$name"); done
    done
}

provider_known() {
    local id
    for id in "${PROVIDER_IDS[@]}"; do [ "$id" = "$1" ] && return 0; done
    return 1
}

provider_has() { declare -F "prov_${1}_${2}" >/dev/null; }

# provider_call ID FUNCTION [ARGS...]
provider_call() {
    local id="$1" fn="$2"
    shift 2
    provider_known "$id" || { printf 'Unknown AI: %s\n' "$id" >&2; return 2; }
    provider_has "$id" "$fn" || return 2
    "prov_${id}_${fn}" "$@"
}

# provider_can ID CAPABILITY: new carry_on older_chats one_shot careful remote
provider_can() {
    local caps
    caps=" $(provider_call "$1" caps) "
    [[ "$caps" == *" $2 "* ]]
}

providers_installed() {
    local id
    for id in "${PROVIDER_IDS[@]}"; do
        provider_call "$id" installed && printf '%s\n' "$id"
    done
    return 0
}

# Installed and signed in: the only AIs the menu offers.
providers_ready() {
    local id
    for id in "${PROVIDER_IDS[@]}"; do
        provider_call "$id" installed && provider_call "$id" signed_in >/dev/null 2>&1 && printf '%s\n' "$id"
    done
    return 0
}

# The first ready AI, or nothing.
first_ready_ai() {
    local id
    for id in "${PROVIDER_IDS[@]}"; do
        if provider_call "$id" installed && provider_call "$id" signed_in >/dev/null 2>&1; then
            printf '%s\n' "$id"
            return 0
        fi
    done
    return 0
}

# Shared helpers for provider files ----------------------------------------

# Modification time of a file in epoch seconds (GNU or BSD stat).
file_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || printf '0\n'; }

# A random version-4 style id.
new_uuid() {
    if [ -r /proc/sys/kernel/random/uuid ]; then cat /proc/sys/kernel/random/uuid
    elif command -v uuidgen >/dev/null 2>&1; then uuidgen | tr '[:upper:]' '[:lower:]'
    else printf '%04x%04x-%04x-4%03x-a%03x-%04x%04x%04x\n' $RANDOM $RANDOM $RANDOM $((RANDOM % 4096)) \
        $((RANDOM % 4096)) $RANDOM $RANDOM $RANDOM; fi
}

# First JSON string value of KEY on a line (no unescaping). Empty if absent.
json_str() {
    local line="$1" key="$2" rest
    [[ "$line" == *"\"$key\":\""* ]] || return 0
    rest="${line#*\""$key"\":\"}"
    printf '%s' "${rest%%\"*}"
}

# Trim a chat title to one short line.
short_title() {
    local t="$1"
    t="${t//\\n/ }"
    t="${t//[|$'\t']/ }"
    [ "${#t}" -gt 60 ] && t="${t:0:57}..."
    printf '%s' "${t:-(no title)}"
}

# Common validation for prov_*_command. Sets nothing; returns 1 on bad input.
provider_check_command() {
    local action="$1" careful="$2" chat_id="$3" prompt="$4"
    case "$careful" in ask|go) ;; *) printf 'Careful mode must be ask or go\n' >&2; return 1 ;; esac
    case "$action" in
        new|carry_on) ;;
        resume) [ -n "$chat_id" ] || { printf 'Which chat? No chat id given.\n' >&2; return 1; } ;;
        one_shot) [ -n "$prompt" ] || { printf 'A one-shot run needs instructions.\n' >&2; return 1; } ;;
        *) printf 'Unknown action: %s\n' "$action" >&2; return 1 ;;
    esac
}
