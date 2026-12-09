#!/usr/bin/env bash
# Loads the provider files (one per AI; each defines prov_<id>_<function>)
# and offers the checks every provider shares. Contract: docs/CONTRACTS.md.

PROVIDER_IDS=()
SOA_AI_PROCESS_NAMES=()
# One entry per rule, "PROCESS-NAME<TAB>TEXT": a process of that name counts as
# an AI only when its command line holds TEXT (from prov_<id>_process_rules).
SOA_AI_PROCESS_RULES=()
SOA_ARGS=()
SOA_CMD=()
SOA_CMD_CWD=''
SOA_CMD_AI=''
SOA_EXTRA_OPTS=()

SOA_PROVIDER_FUNCS=(label about caps process_names installed install signed_in sign_in
    update models opinion_model careful_args careful_note command new_chat_id list_chats chat_since)

# Functions refused (with a plain message) for an AI that is not available yet.
SOA_GATED_FUNCS=' install sign_in update command careful_args careful_note new_chat_id list_chats chat_since remote_args '
# Functions that just answer "no" for an AI that is not available yet.
SOA_QUIET_GATED_FUNCS=' installed signed_in '

providers_dir() { printf '%s\n' "${SOA_PROVIDERS_DIR:-$SOA_ROOT/providers}"; }

providers_load() {
    local file id name rule
    PROVIDER_IDS=()
    SOA_AI_PROCESS_NAMES=()
    SOA_AI_PROCESS_RULES=()
    for file in "$(providers_dir)"/*.sh; do
        [ -f "$file" ] || continue
        id="$(basename "$file" .sh)"
        slug_ok "$id" || continue
        # shellcheck source=/dev/null
        source "$file" || continue
        PROVIDER_IDS+=("$id")
        for name in $("prov_${id}_process_names" 2>/dev/null); do SOA_AI_PROCESS_NAMES+=("$name"); done
        provider_has "$id" process_rules || continue
        while IFS= read -r rule; do
            [[ "$rule" == *$'\t'?* && "${rule%%$'\t'*}" =~ ^[A-Za-z0-9._-]+$ ]] || continue
            SOA_AI_PROCESS_RULES+=("$rule")
        done < <("prov_${id}_process_rules" 2>/dev/null)
    done
}

# provider_rule_matches COMM CMDLINE_FILE: 0 when a process named COMM has, in
# its command line (a /proc/<pid>/cmdline style file, words split by NUL), a
# word that ENDS with the text of one of the AIs' rules for that name. Only the
# end of a word counts, so a folder name that merely holds the AI's name
# (/home/gemini-fan/app.js) never matches. A file that cannot be read, or that
# vanished with its process, does not match and says nothing.
provider_rule_matches() {
    local comm="$1" rule text word
    local -a words=()
    for rule in "${SOA_AI_PROCESS_RULES[@]}"; do
        [ "${rule%%$'\t'*}" = "$comm" ] && break
        rule=''
    done
    [ -n "$rule" ] || return 1
    mapfile -d '' -t words < <({ cat -- "$2"; } 2>/dev/null) || return 1
    [ "${#words[@]}" -gt 0 ] || return 1
    for rule in "${SOA_AI_PROCESS_RULES[@]}"; do
        [ "${rule%%$'\t'*}" = "$comm" ] || continue
        text="${rule#*$'\t'}"
        for word in "${words[@]:1}"; do
            case "$word" in *"$text") return 0 ;; esac
        done
    done
    return 1
}

provider_known() {
    local id
    for id in "${PROVIDER_IDS[@]}"; do [ "$id" = "$1" ] && return 0; done
    return 1
}

provider_has() { declare -F "prov_${1}_${2}" >/dev/null; }

# Status 0 unless the provider says it is not available yet.
provider_available() {
    provider_has "$1" available || return 0
    "prov_${1}_available"
}

# provider_call ID FUNCTION [ARGS...]. Status 2 = unknown AI or function.
provider_call() {
    local id="$1" fn="$2" rc
    shift 2
    # SOA_CMD_AI always names the AI whose command is in SOA_CMD: set here,
    # together with a successful build, and cleared on every failure.
    [ "$fn" = command ] && SOA_CMD_AI=''
    provider_known "$id" || { printf 'Unknown AI: %s\n' "$id" >&2; return 2; }
    provider_has "$id" "$fn" || return 2
    if ! provider_available "$id"; then
        [[ "$SOA_QUIET_GATED_FUNCS" == *" $fn "* ]] && return 1
        if [[ "$SOA_GATED_FUNCS" == *" $fn "* ]]; then
            printf '%s is not available yet.\n' "$("prov_${id}_label")" >&2
            return 1
        fi
    fi
    # A non-default sign-in set is applied (in a subshell) to every function
    # that reads or changes a sign-in; with no set this is the plain call.
    if [ -n "${SOA_SIGNIN_SET:-}" ] && [[ "$SOA_SIGNIN_FUNCS" == *" $fn "* ]]; then
        signin_call "$id" "prov_${id}_${fn}" "$@"
    else
        "prov_${id}_${fn}" "$@"
    fi
    rc=$?
    [ "$fn" = command ] && [ "$rc" -eq 0 ] && SOA_CMD_AI="$id"
    return "$rc"
}

# provider_can ID CAPABILITY: new carry_on older_chats second_opinion careful remote
provider_can() {
    local caps
    provider_available "$1" || return 1
    caps=" $(provider_call "$1" caps) "
    [[ "$caps" == *" $2 "* ]]
}

# provider_state ID: one answer for how far an AI is, so every screen uses the
# same words. set_up | needs_signin | not_checked | needs_node | not_installed |
# not_available. needs_node = installed by the launcher, but the Node on this
# computer is too old or missing for it (the AI may offer `node_problem`).
# not_checked = installed and counted as usable, but its sign-in could not be
# looked at (an AI may offer `signin_unchecked`, status 0 for that case). It is
# never treated as signed out.
provider_state() {
    provider_available "$1" || { printf 'not_available\n'; return 0; }
    if provider_has "$1" node_problem && provider_call "$1" node_problem; then
        printf 'needs_node\n'
        return 0
    fi
    provider_call "$1" installed || { printf 'not_installed\n'; return 0; }
    provider_call "$1" signed_in >/dev/null 2>&1 || { printf 'needs_signin\n'; return 0; }
    if provider_has "$1" signin_unchecked && provider_call "$1" signin_unchecked 2>/dev/null; then
        printf 'not_checked\n'
        return 0
    fi
    printf 'set_up\n'
}

provider_ready() { provider_call "$1" installed && provider_call "$1" signed_in >/dev/null 2>&1; }

providers_installed() {
    local id
    for id in "${PROVIDER_IDS[@]}"; do provider_call "$id" installed && printf '%s\n' "$id"; done
    return 0
}

# Installed and signed in: the only AIs the menu offers.
providers_ready() {
    local id
    for id in "${PROVIDER_IDS[@]}"; do provider_ready "$id" && printf '%s\n' "$id"; done
    return 0
}

# The first ready AI, or nothing.
first_ready_ai() {
    local id
    for id in "${PROVIDER_IDS[@]}"; do
        provider_ready "$id" && { printf '%s\n' "$id"; return 0; }
    done
    return 0
}

# ---- Checks shared by provider files ------------------------------------

# Saved chats of both Claude and Codex are identified by UUIDs.
chat_id_ok() { [[ "$1" =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]]; }

# An absolute folder path on one line (so it can never look like an option).
abs_path_ok() {
    case "$1" in /*) ;; *) return 1 ;; esac
    case "$1" in *$'\n'*|*$'\r'*) return 1 ;; esac
    return 0
}

# Empty (the usual model) or one of the ids the provider lists.
provider_model_ok() {
    local id="$1" model="$2" line
    [ -z "$model" ] && return 0
    while IFS= read -r line; do
        [ "${line%%|*}" = "$model" ] && return 0
    done < <("prov_${id}_models")
    return 1
}

_bad() { printf '%s\n' "$1" >&2; return 1; }

# provider_check_command ID ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]
provider_check_command() {
    local id="$1" action="$2" careful="$3" model="$4" cwd="$5" chat_id="$6" prompt="$7" dir
    shift 7
    case "$careful" in ask|go) ;; *) _bad 'Careful mode must be ask or go.'; return 1 ;; esac
    provider_model_ok "$id" "$model" || { _bad "That model is not one this AI offers: $model"; return 1; }
    abs_path_ok "$cwd" || { _bad 'The working folder must be a full path.'; return 1; }
    for dir in "$@"; do
        [ -z "$dir" ] || abs_path_ok "$dir" || { _bad 'Extra folders must be full paths.'; return 1; }
    done
    [ -z "$chat_id" ] || chat_id_ok "$chat_id" || { _bad 'That saved chat name is not valid.'; return 1; }
    case "$action" in
        new|carry_on) ;;
        resume) [ -n "$chat_id" ] || { _bad 'No saved chat was chosen.'; return 1; } ;;
        second_opinion)
            [ -n "$prompt" ] || { _bad 'A second opinion needs a question.'; return 1; }
            for dir in "$@"; do [ -z "$dir" ] || { _bad 'A second opinion works in one folder only.'; return 1; }; done ;;
        *) _bad "Unknown action: $action"; return 1 ;;
    esac
    local cap="$action"
    [ "$cap" = resume ] && cap=older_chats
    provider_can "$id" "$cap" || { _bad 'This AI cannot do that.'; return 1; }
}

# ---- Small helpers for provider files -------------------------------------

# Modification time of a file in epoch seconds (GNU or BSD stat).
file_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || printf '0\n'; }

# A random version-4 style id.
new_uuid() {
    if [ -r /proc/sys/kernel/random/uuid ]; then cat /proc/sys/kernel/random/uuid
    elif command -v uuidgen >/dev/null 2>&1; then uuidgen | tr '[:upper:]' '[:lower:]'
    else printf '%04x%04x-%04x-4%03x-a%03x-%04x%04x%04x\n' $RANDOM $RANDOM $RANDOM $((RANDOM % 4096)) \
        $((RANDOM % 4096)) $RANDOM $RANDOM $RANDOM; fi
}

# jq reads the AIs' saved-chat files. The installer provides it.
need_jq() {
    command -v jq >/dev/null 2>&1 && return 0
    printf 'A helper called jq is missing. Please run the Son of Anton installer again.\n' >&2
    return 1
}

# Trim a chat title to one short line with no tabs or bars.
short_title() {
    local t="$1"
    t="${t//[|$'\t'$'\n'$'\r']/ }"
    [ "${#t}" -gt 60 ] && t="${t:0:57}..."
    printf '%s' "${t:-(no title)}"
}

# Newest chat id from "id<TAB>epoch<TAB>title" lines on stdin changed at or
# after EPOCH, but only when exactly one chat qualifies (never guess).
only_chat_since() {
    SOA_T="$1" awk -F '\t' 'BEGIN { t = ENVIRON["SOA_T"] + 0 } $2 + 0 >= t { n++; id = $1 } END { if (n == 1) print id }'
}
