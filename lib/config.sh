#!/usr/bin/env bash
# Machine-local settings in ~/.config/son-of-anton/config.
# The file is KEY=value lines. It is parsed, never sourced.

SOA_CONFIG_KEYS=(BRAIN_DIR BRAIN_NAME PROJECTS_HOME DEFAULT_AI CAREFUL PHONE_REMOTE SETUP_DONE)

config_dir() { printf '%s\n' "${SOA_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/son-of-anton}"; }
config_file() { printf '%s/config\n' "$(config_dir)"; }
projects_tsv() { printf '%s/projects.tsv\n' "$(config_dir)"; }

# Built-in default for a key (empty when none).
config_default() {
    case "$1" in
        BRAIN_NAME) printf 'my brain\n' ;;
        PROJECTS_HOME) printf '%s/Work\n' "$HOME" ;;
        CAREFUL) printf 'ask\n' ;;
        PHONE_REMOTE) printf 'off\n' ;;
        SETUP_DONE) printf 'no\n' ;;
        *) printf '\n' ;;
    esac
}

config_key_known() {
    local k
    for k in "${SOA_CONFIG_KEYS[@]}"; do [ "$k" = "$1" ] && return 0; done
    return 1
}

# Is VALUE acceptable for KEY? Rejects newlines everywhere and bad enums.
config_value_ok() {
    local key="$1" value="$2"
    case "$value" in *$'\n'*|*$'\r'*) return 1 ;; esac
    case "$key" in
        CAREFUL) [ "$value" = ask ] || [ "$value" = go ] ;;
        PHONE_REMOTE) [ "$value" = on ] || [ "$value" = off ] ;;
        SETUP_DONE) [ "$value" = yes ] || [ "$value" = no ] ;;
        DEFAULT_AI) [ -z "$value" ] || slug_ok "$value" ;;
        BRAIN_DIR|PROJECTS_HOME) [ -z "$value" ] || { [ "${value:0:1}" = / ] && tsv_field_ok "$value"; } ;;
        *) return 0 ;;
    esac
}

# Raw value from the file, or return 1 when the key is absent.
config_read_raw() {
    local key="$1" file line
    file="$(config_file)"
    [ -f "$file" ] || return 1
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in '#'*|'') continue ;; esac
        if [ "${line%%=*}" = "$key" ]; then
            printf '%s\n' "${line#*=}"
            return 0
        fi
    done <"$file"
    return 1
}

# config_get KEY -> value, falling back to the default when missing or invalid.
config_get() {
    local key="$1" value
    if value="$(config_read_raw "$key")" && [ -n "$value" ] && config_value_ok "$key" "$value"; then
        printf '%s\n' "$value"
    else
        config_default "$key"
    fi
}

# config_set KEY VALUE. The whole read-change-write happens under the
# "config" lock; a new file is written and moved into place.
config_set() {
    local key="$1" value="$2"
    config_key_known "$key" || { printf 'Unknown setting: %s\n' "$key" >&2; return 1; }
    config_value_ok "$key" "$value" || { printf 'That value is not allowed for %s\n' "$key" >&2; return 1; }
    soa_with_lock config 10 _config_write "$key" "$value"
}

_config_write() {
    local key="$1" value="$2" file tmp line
    file="$(config_file)"
    mkdir -p "$(dirname "$file")" || return 1
    tmp="$(mktemp "$file.XXXXXX")" || return 1
    if [ -f "$file" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            [ "${line%%=*}" = "$key" ] && continue
            printf '%s\n' "$line"
        done <"$file" >"$tmp"
    fi
    printf '%s=%s\n' "$key" "$value" >>"$tmp"
    mv -f "$tmp" "$file"
}

# Slugs are lower-case letters, digits and dashes only.
slug_ok() { [[ "$1" =~ ^[a-z0-9-]+$ ]]; }

# A TSV field may not hold a tab or a line break.
tsv_field_ok() {
    case "$1" in *$'\t'*|*$'\n'*|*$'\r'*) return 1 ;; esac
    return 0
}

# Where the brain lives. Lane 2b links a real one; until then a local folder.
brain_dir() {
    local dir
    dir="$(config_get BRAIN_DIR)"
    [ -n "$dir" ] || dir="$(config_get PROJECTS_HOME)/brain"
    printf '%s\n' "$dir"
}

# tsv_split LINE -> TSV_FIELDS array. Keeps empty fields (read would drop them).
tsv_split() {
    local rest="$1"
    TSV_FIELDS=()
    while [[ "$rest" == *$'\t'* ]]; do
        TSV_FIELDS+=("${rest%%$'\t'*}")
        rest="${rest#*$'\t'}"
    done
    TSV_FIELDS+=("$rest")
}
