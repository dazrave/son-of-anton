#!/usr/bin/env bash
# Saved keys, for AIs whose tool reads a key only from an environment
# variable (amendment A14). A tool's own official key store is always
# preferred; none of the AIs here has one that takes a key safely.
#
# File: <config folder>/keys, lines NAME=value, parsed and never sourced.
# The folder is mode 700 and the file mode 600. Every change is written to a
# new file under the `config` lock and moved into place. A key is typed with
# hidden input, and is never put in a command's arguments, history, briefs,
# logs or the brain: it only reaches the AI's own process as an environment
# variable (see keys_env_for).

KEYS_ENV=()

keys_file() { printf '%s/keys\n' "$(config_dir)"; }

# NAME is an environment variable name: upper-case letters, digits, "_".
keys_name_ok() { [[ "$1" =~ ^[A-Z][A-Z0-9_]{0,63}$ ]]; }

# A value is one non-empty line.
keys_value_ok() {
    [ -n "$1" ] || return 1
    case "$1" in *$'\n'*|*$'\r'*) return 1 ;; esac
    return 0
}

# keys_get NAME -> prints the value; status 1 if there is none.
keys_get() {
    local file line
    keys_name_ok "$1" || return 1
    file="$(keys_file)"
    [ -f "$file" ] || return 1
    while IFS= read -r line || [ -n "$line" ]; do
        [[ "$line" == *=* ]] || continue
        if [ "${line%%=*}" = "$1" ]; then
            printf '%s\n' "${line#*=}"
            return 0
        fi
    done <"$file"
    return 1
}

# keys_list -> the saved names (never values), one per line, sorted.
keys_list() {
    local file line name
    file="$(keys_file)"
    [ -f "$file" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        [[ "$line" == *=* ]] || continue
        name="${line%%=*}"
        keys_name_ok "$name" && printf '%s\n' "$name"
    done <"$file" | sort -u
}

# Rewrites the file without NAME, then adds NAME=VALUE when VALUE is given.
# Runs under the `config` lock.
_keys_write() {
    local name="$1" value="$2" file dir tmp line
    file="$(keys_file)"
    dir="$(dirname "$file")"
    (umask 077; mkdir -p "$dir") || return 1
    chmod 700 "$dir" || return 1
    tmp="$(umask 077; mktemp "$file.XXXXXX")" || return 1
    if [ -f "$file" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            [[ "$line" == *=* ]] || continue
            [ "${line%%=*}" = "$name" ] && continue
            printf '%s\n' "$line"
        done <"$file" >"$tmp"
    fi
    [ -z "$value" ] || printf '%s=%s\n' "$name" "$value" >>"$tmp"
    if ! chmod 600 "$tmp" || ! mv -f "$tmp" "$file"; then
        rm -f "$tmp"
        return 1
    fi
}

# keys_set NAME: asks for the key with hidden input (from the keyboard, or
# standard input when that is not a keyboard) and saves it.
keys_set() {
    local name="$1" value=''
    keys_name_ok "$name" || { printf 'That is not a valid name for a saved key.\n' >&2; return 1; }
    printf '  Paste or type your key. It will not be shown.\n  > ' >&2
    IFS= read -rs value || [ -n "$value" ] || { printf '\n' >&2; return 1; }
    printf '\n' >&2
    keys_value_ok "$value" || { printf '  No key was entered.\n' >&2; return 1; }
    soa_with_lock config 10 _keys_write "$name" "$value" || { printf '  The key could not be saved just now.\n' >&2; return 1; }
}

# keys_remove NAME: status 1 when there was no such key.
keys_remove() {
    keys_name_ok "$1" || return 1
    keys_get "$1" >/dev/null || return 1
    soa_with_lock config 10 _keys_write "$1" ''
}

# keys_env_for AI: sets KEYS_ENV to NAME=value for each variable the AI's
# `key_env` names and a key is saved for. Hand them to the AI's process only,
# inside a subshell, with the export builtin:
#     ( export "${KEYS_ENV[@]}"; exec "${SOA_CMD[@]}" )
# Never as `env NAME=value cmd`: that puts the key in a process listing.
keys_env_for() {
    local name value
    KEYS_ENV=()
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        value="$(keys_get "$name")" || continue
        KEYS_ENV+=("$name=$value")
    done < <(provider_call "$1" key_env 2>/dev/null)
    return 0
}
