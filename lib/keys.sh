#!/usr/bin/env bash
# Saved keys and the chosen sign-in route per AI (amendment A14).
#
# Where a key lives, and why it is not in the tool's own store:
#  - Gemini keeps a key typed into its own screen in the system keychain (or an
#    encrypted file) and has no command, argument or standard-input way to be
#    given one (read from the tool's own source and `gemini --help`).
#  - Grok can keep a per-model key in its own settings file, but only by
#    editing that file; `grok login --help` offers no way to hand it a key.
#  - Antigravity reads a Gemini key only from GEMINI_API_KEY.
# So the launcher keeps the key itself and gives it to the AI's process as an
# environment variable, nowhere else. A key already stored by the tool itself is
# not visible from here; the "use what is already set up" route covers it.
#
# Files in <config folder> (folder mode 700, files mode 600, parsed and never
# sourced, every change written to a new file under the `config` lock, checked
# at each step and moved into place only when complete):
#   keys    NAME=value        (NAME is an environment variable name)
#   routes  ai=route          (route: account | key | existing)
#
# A key is typed with hidden input as ONE line. It never appears in command
# arguments, history, briefs, logs or the brain. Tracing (set -x) is switched
# off inside every function that touches a key or a credentials file, and put
# back afterwards; keys_quiet is the one helper for that (providers carry a
# one-line copy because they must not depend on this file being loaded).

KEYS_ENV=()

keys_file() { printf '%s/keys\n' "$(signin_files_dir)"; }
routes_file() { printf '%s/routes\n' "$(signin_files_dir)"; }

# NAME is an environment variable name: upper-case letters, digits, "_".
keys_name_ok() { [[ "$1" =~ ^[A-Z][A-Z0-9_]{0,63}$ ]]; }
_routes_ai_ok() { [[ "$1" =~ ^[a-z][a-z0-9_-]{0,31}$ ]]; }
_routes_route_ok() { case "$1" in account|key|existing) return 0 ;; *) return 1 ;; esac; }

# A value is one non-empty line.
keys_value_ok() {
    [ -n "$1" ] || return 1
    case "$1" in *$'\n'*|*$'\r'*) return 1 ;; esac
    return 0
}

# Runs FUNCTION ARGS with tracing off, then puts the caller's setting back.
# Nested calls are safe: the inner one sees tracing already off and leaves it.
keys_quiet() { _keys_quiet "$@"; }
_keys_quiet() {
    local _kq_x=0 _kq_rc
    case "$-" in *x*) _kq_x=1 ;; esac
    set +x
    "$@"
    _kq_rc=$?
    [ "$_kq_x" = 1 ] && set -x
    return "$_kq_rc"
}

# ---- generic NAME=value file (used for keys and routes)

# _kv_get FILE NAME -> the value; 1 when absent; 2 when the file cannot be read.
_kv_get() {
    local file="$1" name="$2" text line
    [ -e "$file" ] || return 1
    text="$(cat -- "$file" 2>/dev/null && printf x)" || return 2
    text="${text%x}"
    while IFS= read -r line || [ -n "$line" ]; do
        [[ "$line" == *=* ]] || continue
        if [ "${line%%=*}" = "$name" ]; then
            printf '%s\n' "${line#*=}"
            return 0
        fi
    done <<<"$text"
    return 1
}

# _kv_names FILE -> the names, one per line.
_kv_names() {
    local text line
    [ -e "$1" ] || return 0
    text="$(cat -- "$1" 2>/dev/null && printf x)" || return 2
    text="${text%x}"
    while IFS= read -r line || [ -n "$line" ]; do
        [[ "$line" == *=* ]] && printf '%s\n' "${line%%=*}"
    done <<<"$text"
}

# The new file text: every line but NAME's, then NAME=VALUE when VALUE is given.
_kv_render() {
    local text="$1" name="$2" value="$3" line out=''
    while IFS= read -r line || [ -n "$line" ]; do
        [[ "$line" == *=* ]] || continue
        [ "${line%%=*}" = "$name" ] && continue
        out+="$line"$'\n'
    done <<<"$text"
    [ -z "$value" ] || out+="$name=$value"$'\n'
    printf '%s' "$out"
}

# _kv_write FILE NAME VALUE (call under the `config` lock). Every stage is
# checked; the old file stays untouched unless the whole new one was written.
# The rewrite runs in a subshell whose own traps delete the temporary file if
# the run is interrupted, so the caller's traps and status are never touched.
_kv_write() {
    local file="$1" name="$2" value="$3" dir
    dir="$(dirname "$file")"
    (umask 077; mkdir -p "$dir") || return 1
    chmod 700 "$dir" || return 1
    (
        tmp=''
        trap '[ -z "$tmp" ] || rm -f "$tmp"' EXIT
        trap 'exit 130' INT
        trap 'exit 129' HUP
        trap 'exit 143' TERM
        text=''
        if [ -e "$file" ]; then
            text="$(cat -- "$file" && printf x)" || exit 1
            text="${text%x}"
        fi
        new="$(_kv_render "$text" "$name" "$value" && printf x)" || exit 1
        new="${new%x}"
        tmp="$(umask 077; mktemp "$file.XXXXXX")" || exit 1
        printf '%s' "$new" >"$tmp" || exit 1
        chmod 600 "$tmp" || exit 1
        mv -f "$tmp" "$file" || exit 1
        tmp=''
    )
}

# ---- keys

# keys_get NAME -> prints the value (for hand-over only; never echo it).
keys_get() { _keys_quiet _keys_get "$@"; }
_keys_get() {
    keys_name_ok "$1" || return 1
    _kv_get "$(keys_file)" "$1"
}

# keys_check NAME ERE -> 0 when a key is saved and its text matches ERE. The
# value is never returned, so provider code never holds it.
keys_check() { _keys_quiet _keys_check "$@"; }
_keys_check() {
    local value
    value="$(_keys_get "$1")" || return 1
    [[ "$value" =~ $2 ]]
}

# keys_list -> the saved names (never values), one per line, sorted.
keys_list() { _keys_quiet _keys_list; }
_keys_list() {
    local name
    _kv_names "$(keys_file)" | while IFS= read -r name; do
        keys_name_ok "$name" && printf '%s\n' "$name"
    done | sort -u
}

keys_set() { _keys_quiet _keys_set "$@"; }
# keys_set NAME [ERE]: with ERE, a key that does not match is refused before
# anything is saved, so a bad paste can never replace a good key.
_keys_set() {
    local name="$1" shape="${2:-}" value='' extra='' more=0
    signin_set_require || return 1
    keys_name_ok "$name" || { printf 'That is not a valid name for a saved key.\n' >&2; return 1; }
    printf '  Paste or type your key on one line. It will not be shown.\n  > ' >&2
    IFS= read -rs value || [ -n "$value" ] || { printf '\n' >&2; return 1; }
    printf '\n' >&2
    # More pasted lines already waiting means this was not one key. Drain them
    # so they cannot answer the next question.
    if IFS= read -rs -t 0.2 extra || [ -n "$extra" ]; then
        more=1
        while IFS= read -rs -t 0.1 extra || [ -n "$extra" ]; do :; done
    fi
    extra=''
    if [ "$more" = 1 ]; then
        value=''
        printf '  That was more than one line, so nothing was saved. A key is a single line. Please try again.\n' >&2
        return 1
    fi
    keys_value_ok "$value" || { printf '  No key was entered.\n' >&2; return 1; }
    if [ -n "$shape" ] && ! [[ "$value" =~ $shape ]]; then
        value=''
        printf '  That does not look like a key, so nothing was saved. Please check it and try again.\n' >&2
        return 1
    fi
    if ! soa_with_lock config 10 _kv_write "$(keys_file)" "$name" "$value"; then
        value=''
        printf '  The key could not be saved just now. Your earlier keys are untouched.\n' >&2
        return 1
    fi
}

# keys_remove NAME: status 1 when there was no such key.
keys_remove() { _keys_quiet _keys_remove "$@"; }
_keys_remove() {
    signin_set_require || return 1
    keys_name_ok "$1" || return 1
    _keys_get "$1" >/dev/null || return 1
    soa_with_lock config 10 _kv_write "$(keys_file)" "$1" ''
}

# keys_env_for AI: sets KEYS_ENV to NAME=value for each variable the AI's
# `key_env` names and a key is saved for, but ONLY when the person chose the
# key route for that AI (routes_get AI = key). Anything else gets nothing, so a
# key saved for one AI never switches another from its account to key billing.
keys_env_for() { _keys_quiet _keys_env_for "$@"; }
_keys_env_for() {
    local name value
    KEYS_ENV=()
    [ "$(routes_get "$1")" = key ] || return 0
    provider_has "$1" key_env || return 0
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        value="$(_keys_get "$name")" || continue
        KEYS_ENV+=("$name=$value")
    done < <(provider_call "$1" key_env 2>/dev/null)
    value=''
    return 0
}

# The variables that could make the AI use a different login than the chosen
# route: the AI's `ambient_key_env` if it names any, else its `key_env`.
_keys_ambient_vars() {
    if provider_has "$1" ambient_key_env; then provider_call "$1" ambient_key_env 2>/dev/null
    elif provider_has "$1" key_env; then provider_call "$1" key_env 2>/dev/null
    fi
}

# Every variable name AI declares as one of its own: its key, the variables
# that could change its login, and its sign-in folder variables. NOT the names
# a sign-in set clears inside the set (signin_clear): those are not "its own"
# and must never be taken from another AI.
_keys_own_vars() {
    local fn
    for fn in key_env ambient_key_env signin_vars; do
        provider_has "$1" "$fn" && provider_call "$1" "$fn" 2>/dev/null
    done
    return 0
}

# Names that belong to the person and to several tools at once (cloud accounts,
# proxies, GitHub): never another AI's, whatever a provider lists.
_keys_shared_name() {
    case "$1" in
        GOOGLE_APPLICATION_CREDENTIALS|GOOGLE_CLOUD_*|CLOUDSDK_*|AWS_*|AZURE_*|GH_TOKEN|GITHUB_TOKEN) return 0 ;;
        *PROXY*|*proxy*) return 0 ;;
    esac
    return 1
}

# _keys_foreign_vars AI: the names that belong to OTHER AIs only (a name AI
# also declares itself, such as a key two AIs of one company share, is kept).
# An AI process must never receive another AI's key or sign-in folder: a second
# opinion is started by the main AI, so it begins with the main AI's variables.
_keys_foreign_vars() {
    local id name
    local -A own=()
    while IFS= read -r name; do [ -z "$name" ] || own[$name]=1; done < <(_keys_own_vars "$1")
    for id in "${PROVIDER_IDS[@]}"; do
        [ "$id" = "$1" ] && continue
        while IFS= read -r name; do
            [ -n "$name" ] && keys_name_ok "$name" && [ -z "${own[$name]+x}" ] && ! _keys_shared_name "$name" && printf '%s\n' "$name"
        done < <(_keys_own_vars "$id")
    done | sort -u
}

# keys_scrub_foreign AI: remove the other AIs' variables from THIS process.
# For a process that exists only to start AI (`soa second-opinion`), so its
# sign-in checks and the AI it starts never see them. Only inside a sign-in set.
keys_scrub_foreign() {
    local name
    [ -n "$(signin_set_current)" ] || return 0
    provider_known "$1" || return 0
    while IFS= read -r name; do unset -v "$name"; done < <(_keys_foreign_vars "$1")
    return 0
}

# keys_run_with AI CMD [ARG...]: runs CMD and returns its status. The route
# chosen for the AI decides what its process sees:
#  - key: its saved key (or the key variable it already has), and none of the
#    AI's other key variables;
#  - account: none of the AI's key variables (a stray one in the person's shell
#    cannot switch billing);
#  - existing, or no route chosen: the environment untouched (inside a sign-in
#    set the other AIs' key and sign-in folder variables are removed).
# Nothing is exported in the caller's shell and nothing is printed. The export
# is a builtin, so a key is never in a process listing.
keys_run_with() { _keys_quiet _keys_run_with "$@"; }
_keys_run_with() {
    local ai="$1" rc route var keep='' drop=()
    shift
    [ "$#" -gt 0 ] || return 2
    route="$(routes_get "$ai")"
    _keys_env_for "$ai"
    if [ "$route" = key ] || [ "$route" = account ]; then
        [ "$route" = key ] && keep=" $(provider_call "$ai" key_env 2>/dev/null | tr '\n' ' ')"
        while IFS= read -r var; do
            [ -n "$var" ] || continue
            case "$keep" in *" $var "*) continue ;; esac
            drop+=("$var")
        done < <(_keys_ambient_vars "$ai")
    fi
    # Only inside a sign-in set (the person asked for separation): another AI's
    # key and sign-in folder never go on. With no set nothing is removed from the
    # person's own environment.
    if [ -n "$(signin_set_current)" ]; then
        while IFS= read -r var; do
            [ -n "$var" ] && drop+=("$var")
        done < <(_keys_foreign_vars "$ai")
    fi
    (
        if [ "${#drop[@]}" -gt 0 ]; then
            unset "${drop[@]}" || exit 126
        fi
        if [ "${#KEYS_ENV[@]}" -gt 0 ]; then
            export "${KEYS_ENV[@]}" || exit 126
        fi
        exec "$@"
    )
    rc=$?
    KEYS_ENV=()
    return "$rc"
}

# ---- routes (not secret, but written with the same care)

# routes_get AI -> account | key | existing, or nothing when none was chosen.
routes_get() { _keys_quiet _routes_get "$@"; }
_routes_get() {
    local route
    _routes_ai_ok "$1" || return 0
    route="$(_kv_get "$(routes_file)" "$1")" || return 0
    _routes_route_ok "$route" && printf '%s\n' "$route"
    return 0
}

routes_set() { _keys_quiet _routes_set "$@"; }
_routes_set() {
    signin_set_require || return 1
    _routes_ai_ok "$1" && _routes_route_ok "$2" || return 1
    soa_with_lock config 10 _kv_write "$(routes_file)" "$1" "$2"
}

# routes_clear AI: forget the choice (back to "none chosen").
routes_clear() { _keys_quiet _routes_clear "$@"; }
_routes_clear() {
    signin_set_require || return 1
    _routes_ai_ok "$1" || return 1
    soa_with_lock config 10 _kv_write "$(routes_file)" "$1" ''
}
