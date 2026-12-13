#!/usr/bin/env bash
# Keeps the launcher and the AI tools current.
# Launcher: under a lock, 20 s network limit, offline is silent. A new
# version is checked BEFORE switching (exported to a temporary folder, its
# `bin/soa --selftest` run there), then fast-forwarded without overwriting
# any untracked or ignored file. If the switched copy still fails its check
# it is rolled back, and if even that fails, updates pause and we say so.
# Which line it follows: people follow the "stable" line; "main" is work in
# progress. A copy found on "main" is moved to "stable" once that exists on
# its origin, only when that is safe (see _selfupdate_move_to_stable).
# AI tools: at most once a day, in the background, never blocking the menu.

SOA_NET_TIMEOUT="${SOA_NET_TIMEOUT:-20}"
SOA_UPDATE_RESTART=10

_git_root() { git -C "$SOA_ROOT" "$@"; }

_selfupdate_bad_file() { printf '%s/bad-update\n' "$(state_dir)"; }
_selfupdate_paused_file() { printf '%s/updates-paused\n' "$(state_dir)"; }

# SECONDS COMMAND...: limit a command's time. Uses `timeout` where the system
# has it; a Mac does not, so there the launcher's own run_limited does it.
_su_limited() {
    if command -v timeout >/dev/null 2>&1; then timeout "$@"; else run_limited "$@"; fi
}

# Run a copy's self-check without any test-only settings leaking in.
_selftest_at() { _su_limited 60 env -u SOA_PROVIDERS_DIR -u SOA_EXTRA_LIB "$1/bin/soa" --selftest >/dev/null 2>&1; }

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

# The "ahead of the steady version" line is shown at most once a day.
_selfupdate_ahead_notice() {
    local stamp age
    stamp="$(state_dir)/ahead-notice"
    if [ -f "$stamp" ]; then
        age=$(( $(date +%s) - $(file_mtime "$stamp") ))
        [ "$age" -ge 72000 ] || return 0
    fi
    mkdir -p "$(state_dir)" && : >"$stamp"
    ui_warn 'This copy is ahead of the steady version, so it keeps following the newest changes instead.'
}

# Which line to follow. Only the two known words are accepted; anything
# else (a typo, text with odd characters) means the normal one, "stable".
soa_channel() {
    case "${SOA_CHANNEL:-stable}" in
        main) printf 'main\n' ;;
        *) printf 'stable\n' ;;
    esac
}

# A copy that follows "main" moves to "stable" when that exists on its
# origin. Returns 0 = carry on with the normal update, 1 = stop here (a
# plain line was shown), SOA_UPDATE_RESTART = moved, restart. Only a
# fast-forward, never over local edits, with the same pre-check and
# roll-back as an update. If "stable" is not ahead of or level with this copy
# it does not switch and keeps following "main" as before.
_selfupdate_move_to_stable() {
    local upstream="$1" stable old oldbranch
    [ "$(soa_channel)" = stable ] && [ "$upstream" = origin/main ] || return 0
    _su_limited "$(soa_num "${SOA_NET_TIMEOUT:-}" 1 3600 20)" git -C "$SOA_ROOT" fetch --quiet origin '+refs/heads/stable:refs/remotes/origin/stable' >/dev/null 2>&1 || return 0
    stable="$(_git_root rev-parse --verify --quiet 'refs/remotes/origin/stable^{commit}')" || return 0
    [ "$stable" = "$(cat "$(_selfupdate_bad_file)" 2>/dev/null)" ] && return 0
    if [ -n "$(_git_root status --porcelain --untracked-files=no)" ]; then
        ui_warn 'Not moved to the steady version: the installed copy has been edited by hand.'
        return 1
    fi
    if ! _git_root merge-base --is-ancestor HEAD "$stable" 2>/dev/null; then
        _selfupdate_ahead_notice
        return 0
    fi
    old="$(_git_root rev-parse HEAD)"
    oldbranch="$(_git_root symbolic-ref --short -q HEAD)" || oldbranch=''
    if [ "$old" != "$stable" ] && ! _selfupdate_candidate_ok "$stable"; then
        _selfupdate_mark_bad "$stable"
        ui_warn 'Update skipped: the new version did not pass its self-check.'
        return 1
    fi
    # The branch changes together with the files, in one step that will not
    # overwrite any file of the person's: the copy is never left on "main"
    # holding the steady version's files (which would look like a copy that
    # cannot be updated in place).
    if ! _git_root checkout --quiet --no-overwrite-ignore -B stable --track origin/stable >/dev/null 2>&1; then
        ui_warn 'Update skipped: some files in the installed copy are in the way.'
        return 1
    fi
    [ "$old" = "$stable" ] && return 0
    if ! _selftest_at "$SOA_ROOT"; then
        [ -z "$oldbranch" ] || _git_root checkout --quiet "$oldbranch" >/dev/null 2>&1
        _selfupdate_rollback "$old" "$stable"
        return 1
    fi
    return "$SOA_UPDATE_RESTART"
}

# After a check: current (nothing newer), updated, or unknown (offline,
# skipped, paused). Read by Settings, Update now.
SOA_UPDATE_STATE=unknown

# Status SOA_UPDATE_RESTART means "updated, restart into the new version".
_selfupdate_locked() {
    local old new upstream rc
    SOA_UPDATE_STATE=unknown
    if [ -f "$(_selfupdate_paused_file)" ]; then
        ui_warn 'Updates are paused after a problem. Please run the Son of Anton installer again.'
        return 0
    fi
    upstream="$(_git_root rev-parse --abbrev-ref '@{u}' 2>/dev/null)" || return 0
    _su_limited "$(soa_num "${SOA_NET_TIMEOUT:-}" 1 3600 20)" git -C "$SOA_ROOT" fetch --quiet >/dev/null 2>&1 || return 0
    _selfupdate_move_to_stable "$upstream"
    rc=$?
    if [ "$rc" -eq "$SOA_UPDATE_RESTART" ]; then SOA_UPDATE_STATE=updated; return "$rc"; fi
    [ "$rc" -eq 0 ] || return 0
    # The online copy no longer contains this version (its history was
    # rewritten), or this copy has saves of its own the online one lacks.
    # Not a matter of files in the way: it cannot be fixed in place.
    if ! _git_root merge-base --is-ancestor HEAD '@{u}' 2>/dev/null; then
        ui_warn 'The installed copy cannot be updated in place. Please run the Son of Anton installer again. It will fix this.'
        return 0
    fi
    if ! [ "$(_git_root rev-list --count 'HEAD..@{u}' 2>/dev/null)" -gt 0 ] 2>/dev/null; then
        SOA_UPDATE_STATE=current
        return 0
    fi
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
    SOA_UPDATE_STATE=updated
    return "$SOA_UPDATE_RESTART"
}

# selfupdate_launcher: 0 = carry on, SOA_UPDATE_RESTART = restart now.
selfupdate_launcher() {
    SOA_UPDATE_STATE=unknown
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

# ---- version number and what's new ------------------------------------------

# Prints the version when TEXT is exactly one line of three plain numbers
# (no leading zeros), else "unknown".
_version_clean() {
    local -a lines
    # pipe-ok: process substitution, its status is never read
    mapfile -t lines < <(printf '%s\n' "$1" | head -c 64)
    if [ "${#lines[@]}" -eq 1 ] && [[ "${lines[0]}" =~ ^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$ ]]; then
        printf '%s\n' "${lines[0]}"
    else
        printf 'unknown\n'
    fi
}

# The version number of this copy, from the VERSION file.
soa_version_number() {
    local mf=()
    [ -f "$SOA_ROOT/VERSION" ] || { printf 'unknown\n'; return 0; }
    mapfile -t mf < <(head -c 64 "$SOA_ROOT/VERSION" 2>/dev/null)
    [ "${#mf[@]}" -eq 1 ] || { printf 'unknown\n'; return 0; }
    _version_clean "${mf[0]}"
}

# The version number at a commit (a short or full id), or "unknown".
_version_number_at() {
    local mf=()
    [[ "$1" =~ ^[0-9a-f]{4,40}$ ]] || { printf 'unknown\n'; return 0; }
    # pipe-ok: process substitution, its status is never read
    mapfile -t mf < <(_git_root show "$1:VERSION" 2>/dev/null | head -c 64)
    [ "${#mf[@]}" -eq 1 ] || { printf 'unknown\n'; return 0; }
    _version_clean "${mf[0]}"
}

# soa --version: "son of anton 0.1.0 (abc1234)"; just the number without git.
soa_version_line() {
    local num id
    num="$(soa_version_number)"
    id="$(soa_version)"
    if [ "$id" = unknown ]; then printf 'son of anton %s\n' "$num"
    else printf 'son of anton %s (%s)\n' "$num" "$id"; fi
}

# True when version A is newer than version B (both already checked).
_version_gt() {
    local -a a b
    local i
    IFS=. read -r -a a <<<"$1"
    IFS=. read -r -a b <<<"$2"
    for i in 0 1 2; do
        [ "$((10#${a[i]}))" -gt "$((10#${b[i]}))" ] && return 0
        [ "$((10#${a[i]}))" -lt "$((10#${b[i]}))" ] && return 1
    done
    return 1
}

# The bullet lines of every changelog section newer than OLD and not newer
# than NEW, newest first, as plain text: only printable ASCII, cut to 70
# characters. At most 12 lines; if there are more, 11 and "and more".
# The changelog is outside text: it is only ever read, never run.
_changelog_bullets() {
    local old="$1" new="$2" line v keep=0 text
    local -a out=()
    while IFS= read -r line || [ -n "$line" ]; do
        if [[ "$line" == '## '* ]]; then
            keep=0
            if [[ "$line" =~ ^##\ ([0-9]+\.[0-9]+\.[0-9]+)[[:space:]]*$ ]]; then
                v="$(_version_clean "${BASH_REMATCH[1]}")"
                if [ "$v" != unknown ] && _version_gt "$v" "$old" && ! _version_gt "$v" "$new"; then keep=1; fi
            fi
            continue
        fi
        [ "$keep" = 1 ] || continue
        [[ "$line" == '- '* ]] || continue
        text="$(LC_ALL=C; t="${line#- }"; t="${t//[^ -~]/}"; printf '%s' "${t:0:70}")"
        [ -n "${text//[[:space:]]/}" ] || continue
        out+=("$text")
    done < <(head -c 200000 "$SOA_ROOT/CHANGELOG.md" 2>/dev/null)
    if [ "${#out[@]}" -gt 12 ]; then
        for text in "${out[@]:0:11}"; do printf '%s\n' "$text"; done
        printf 'and more\n'
    else
        for text in "${out[@]}"; do printf '%s\n' "$text"; done
    fi
}

# After an update, if the version number changed: say so and list what is
# new. Returns 1 (printing nothing) when the number did not change.
soa_update_whats_new() {
    local old_id="${1:-}" old new line
    local -a bullets
    old="$(_version_number_at "$old_id")"
    new="$(soa_version_number)"
    [ "$old" != unknown ] && [ "$new" != unknown ] && [ "$old" != "$new" ] || return 1
    ui_tick "Updated to $new."
    _version_gt "$new" "$old" || return 0
    mapfile -t bullets < <(_changelog_bullets "$old" "$new")
    [ "${#bullets[@]}" -gt 0 ] || return 0
    ui_say "What's new:"
    for line in "${bullets[@]}"; do ui_note "- $line"; done
    return 0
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

# Carry the provider's update result across the process boundary.
_update_tool() {
    local SOA_AI_UPDATED=0
    if ! provider_call "$1" update; then
        [ "$SOA_AI_UPDATED" != pinned ] || return 5
        return 1
    fi
    case "$SOA_AI_UPDATED" in
        1) return 3 ;;
        unknown) return 4 ;;
        *) return 0 ;;
    esac
}

_update_report() {
    case "$2" in
        0) ui_tick "$1 is up to date." ;;
        3) ui_tick "$1 was updated." ;;
        4) ui_note "$1's version has not changed." ;;
        5) ui_warn "$1 was updated, but the copy that runs is still the old one." ;;
        *) ui_warn "$1 could not update just now. It will try again tomorrow." ;;
    esac
}

# Kept for callers that want an update without the chat marker; the launcher
# itself now uses _tools_update_each_marked (lib/chats.sh).
# shellcheck disable=SC2329
_tools_update_each() {
    local id label rc
    mkdir -p "$(state_dir)" && touch "$(_tools_stamp)"
    while IFS= read -r id; do
        [ -n "$id" ] || continue
        label="$(provider_call "$id" label)"
        rc=0
        run_limited 300 _update_tool "$id" >/dev/null 2>&1 || rc=$?
        _update_report "$label" "$rc"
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
    # The update process marks itself before it replaces anything; stopping this
    # process never removes a marker (a dead updater's marker is ignored).
    ( trap 'exit 143' HUP INT TERM
      soa_with_lock tools 0 _tools_update_each_marked ) </dev/null >>"$(state_dir)/tools-update.log" 2>&1 &
    disown 2>/dev/null || true
    return 0
}
