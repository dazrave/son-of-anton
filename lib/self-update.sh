#!/usr/bin/env bash
# Keeps the launcher and the AI tools current.
# Launcher: fast-forward only, under a lock, 20 s network limit, offline is
# silent. The new version must pass `bin/soa --selftest` or it is rolled back.
# AI tools: at most once a day, in the background, never blocking the menu.

SOA_NET_TIMEOUT="${SOA_NET_TIMEOUT:-20}"
SOA_UPDATE_RESTART=10

_git_root() { git -C "$SOA_ROOT" "$@"; }

_selfupdate_bad_file() { printf '%s/bad-update\n' "$(state_dir)"; }

# Status SOA_UPDATE_RESTART means "updated, restart into the new version".
_selfupdate_locked() {
    local old new
    _git_root rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1 || return 0
    timeout "$SOA_NET_TIMEOUT" git -C "$SOA_ROOT" fetch --quiet >/dev/null 2>&1 || return 0
    [ "$(_git_root rev-list --count 'HEAD..@{u}' 2>/dev/null)" -gt 0 ] 2>/dev/null || return 0
    new="$(_git_root rev-parse '@{u}')"
    [ "$new" = "$(cat "$(_selfupdate_bad_file)" 2>/dev/null)" ] && return 0
    if [ -n "$(_git_root status --porcelain --untracked-files=no)" ]; then
        ui_warn 'Update skipped: the installed copy has been edited by hand.'
        return 0
    fi
    old="$(_git_root rev-parse HEAD)"
    _git_root merge --ff-only --quiet '@{u}' >/dev/null 2>&1 || { ui_warn 'Update skipped: could not apply it safely.'; return 0; }
    if ! timeout 60 "$SOA_ROOT/bin/soa" --selftest >/dev/null 2>&1; then
        _git_root reset --quiet --keep "$old"
        mkdir -p "$(state_dir)" && printf '%s\n' "$new" >"$(_selfupdate_bad_file)"
        ui_warn 'Update skipped: the new version did not pass its self-check.'
        return 0
    fi
    return "$SOA_UPDATE_RESTART"
}

# selfupdate_launcher: 0 = carry on, SOA_UPDATE_RESTART = restart now.
selfupdate_launcher() {
    [ -d "$SOA_ROOT/.git" ] || [ -f "$SOA_ROOT/.git" ] || return 0
    soa_with_lock install 0 _selfupdate_locked
    local rc=$?
    [ "$rc" -eq 75 ] && return 0
    return "$rc"
}

# Short id of the running version.
soa_version() {
    _git_root rev-parse --short HEAD 2>/dev/null || printf 'unknown\n'
}

_tools_stamp() { printf '%s/tools-updated\n' "$(state_dir)"; }

# Due when never run or last run more than 20 hours ago.
tools_update_due() {
    local stamp age
    stamp="$(_tools_stamp)"
    [ -f "$stamp" ] || return 0
    age=$(( $(date +%s) - $(file_mtime "$stamp") ))
    [ "$age" -ge 72000 ]
}

_tools_update_each() {
    local id label
    mkdir -p "$(state_dir)" && touch "$(_tools_stamp)"
    while IFS= read -r id; do
        [ -n "$id" ] || continue
        label="$(provider_call "$id" label)"
        if run_limited 300 provider_call "$id" update >/dev/null 2>&1; then
            ui_tick "$label is up to date."
        else
            ui_warn "$label could not update just now. It will try again tomorrow."
        fi
    done < <(providers_installed)
    return 0
}

# Settings, Update now: update every installed AI, saying how each went.
tools_update_now() {
    soa_with_lock tools 5 _tools_update_each
    [ $? -eq 75 ] && ui_note 'An update is already running.'
    return 0
}

# Startup: if due, update quietly in the background. Never blocks.
tools_update_background() {
    tools_update_due || return 0
    ( soa_with_lock tools 0 _tools_update_each ) </dev/null >>"$(state_dir)/tools-update.log" 2>&1 &
    disown 2>/dev/null || true
    return 0
}
