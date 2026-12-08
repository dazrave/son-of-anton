#!/usr/bin/env bash
# Keeps the launcher and the AI tools current.
# Launcher: under a lock, 20 s network limit, offline is silent. A new
# version is checked BEFORE switching (exported to a temporary folder, its
# `bin/soa --selftest` run there), then fast-forwarded without overwriting
# any untracked or ignored file. If the switched copy still fails its check
# it is rolled back, and if even that fails, updates pause and we say so.
# AI tools: at most once a day, in the background, never blocking the menu.

SOA_NET_TIMEOUT="${SOA_NET_TIMEOUT:-20}"
SOA_UPDATE_RESTART=10

_git_root() { git -C "$SOA_ROOT" "$@"; }

_selfupdate_bad_file() { printf '%s/bad-update\n' "$(state_dir)"; }
_selfupdate_paused_file() { printf '%s/updates-paused\n' "$(state_dir)"; }

# Run a copy's self-check without any test-only settings leaking in.
_selftest_at() { timeout 60 env -u SOA_PROVIDERS_DIR -u SOA_EXTRA_LIB "$1/bin/soa" --selftest >/dev/null 2>&1; }

_selfupdate_mark_bad() { mkdir -p "$(state_dir)" && printf '%s\n' "$1" >"$(_selfupdate_bad_file)"; }

# Check commit NEW in a temporary folder before touching the installed copy.
_selfupdate_candidate_ok() {
    local new="$1" tmp rc=1
    tmp="$(mktemp -d)" || return 1
    if _git_root archive "$new" | tar -x -C "$tmp" 2>/dev/null && _selftest_at "$tmp"; then rc=0; fi
    rm -rf "$tmp"
    return "$rc"
}

_selfupdate_rollback() {
    local old="$1" new="$2"
    if _git_root reset --quiet --keep "$old" >/dev/null 2>&1 && [ "$(_git_root rev-parse HEAD 2>/dev/null)" = "$old" ]; then
        _selfupdate_mark_bad "$new"
        ui_warn 'Update skipped: the new version did not pass its self-check.'
        return 0
    fi
    mkdir -p "$(state_dir)" && : >"$(_selfupdate_paused_file)"
    ui_warn 'The launcher could not go back to the version that worked. Updates are paused. Please run the Son of Anton installer again.'
}

# Status SOA_UPDATE_RESTART means "updated, restart into the new version".
_selfupdate_locked() {
    local old new
    if [ -f "$(_selfupdate_paused_file)" ]; then
        ui_warn 'Updates are paused after a problem. Please run the Son of Anton installer again.'
        return 0
    fi
    _git_root rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1 || return 0
    timeout "$SOA_NET_TIMEOUT" git -C "$SOA_ROOT" fetch --quiet >/dev/null 2>&1 || return 0
    [ "$(_git_root rev-list --count 'HEAD..@{u}' 2>/dev/null)" -gt 0 ] 2>/dev/null || return 0
    new="$(_git_root rev-parse '@{u}')"
    [ "$new" = "$(cat "$(_selfupdate_bad_file)" 2>/dev/null)" ] && return 0
    if [ -n "$(_git_root status --porcelain --untracked-files=no)" ]; then
        ui_warn 'Update skipped: the installed copy has been edited by hand.'
        return 0
    fi
    if ! _selfupdate_candidate_ok "$new"; then
        _selfupdate_mark_bad "$new"
        ui_warn 'Update skipped: the new version did not pass its self-check.'
        return 0
    fi
    old="$(_git_root rev-parse HEAD)"
    if ! _git_root merge --ff-only --no-overwrite-ignore --quiet '@{u}' >/dev/null 2>&1; then
        ui_warn 'Update skipped: some files in the installed copy are in the way.'
        return 0
    fi
    _selftest_at "$SOA_ROOT" || { _selfupdate_rollback "$old" "$new"; return 0; }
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

# Kept for callers that want an update without the chat marker; the launcher
# itself now uses _tools_update_each_marked (lib/chats.sh).
# shellcheck disable=SC2329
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
    soa_with_lock tools 5 _tools_update_each_marked
    [ $? -eq 75 ] && ui_note 'An update is already running.'
    return 0
}

# Startup: if due, update quietly in the background. Never blocks.
tools_update_background() {
    tools_update_due || return 0
    # Each AI is marked while its files are being replaced (update_mark_set in
    # lib/chats.sh), so a chat with that AI waits and any other AI starts at once.
    # The marker goes on every way out of this process.
    ( trap 'update_mark_clear' EXIT; trap 'exit 143' HUP INT TERM
      soa_with_lock tools 0 _tools_update_each_marked ) </dev/null >>"$(state_dir)/tools-update.log" 2>&1 &
    disown 2>/dev/null || true
    return 0
}
