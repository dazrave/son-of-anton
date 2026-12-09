#!/usr/bin/env bash
# Test folders ("scratch workspaces"): one folder per chat, made under the
# user's cache folder, and the ONE function that is allowed to remove one.
#
#   <cache>/son-of-anton/scratch/YYYYMMDD-HHMMSS-PID/   holds .soa-scratch
#   <cache>/son-of-anton/scratch/.locks/<name>.lock     held by the chat
#
# Nothing here ever deletes anything except through scratch_remove.

SOA_CONFIG_KEYS+=(TIDY SCRATCH_CAP_GB)
SCRATCH_NAME_RE='^[0-9]{8}-[0-9]{6}-[0-9]+$'
SCRATCH_LAUNCHED_AT="${SCRATCH_LAUNCHED_AT:-$(printf '%(%s)T' -1)}"
SCRATCH_WHY=''
SCRATCH_REAL=''
SCRATCH_LOCK_FD=''
SCRATCH_PATHS=()

scratch_root() {
    local cache="${XDG_CACHE_HOME:-}"
    case "$cache" in /*) ;; *) cache="$HOME/.cache" ;; esac
    printf '%s/son-of-anton/scratch\n' "$cache"
}

_scratch_now() { printf '%s\n' "${SOA_NOW:-$(printf '%(%s)T' -1)}"; }

# size_human KB -> "3.4 GB", "120 MB" or "under 1 MB".
size_human() {
    local kb="${1:-0}"
    [[ "$kb" =~ ^[0-9]+$ ]] || { printf 'unknown\n'; return 0; }
    if [ "$kb" -lt 1024 ]; then printf 'under 1 MB\n'
    elif [ "$kb" -lt 1048576 ]; then printf '%s MB\n' $((kb / 1024))
    else
        local tenths=$((kb * 10 / 1048576))
        printf '%s.%s GB\n' $((tenths / 10)) $((tenths % 10))
    fi
}

# The checks below need these; without them nothing is made or cleared.
scratch_supported() {
    command -v flock >/dev/null 2>&1 || return 1
    [ -d /proc/self ] || return 1
    [ -r "${SOA_MOUNTINFO:-/proc/self/mountinfo}" ]
}

# scratch_mountpoints: one mount point per line, read from the mount list
# (SOA_MOUNTINFO lets a test feed a fixture). Status 1 when it cannot be read.
scratch_mountpoints() {
    local file="${SOA_MOUNTINFO:-/proc/self/mountinfo}" line mp n=0
    local -a f
    [ -r "$file" ] || return 1
    while IFS= read -r line || [ -n "$line" ]; do
        read -r -a f <<<"$line"
        mp="${f[4]:-}"
        [ -n "$mp" ] || continue
        mp="${mp//\\040/ }"
        mp="${mp//\\011/$'\t'}"
        mp="${mp//\\134/\\}"
        printf '%s\n' "$mp"
        n=$((n + 1))
    done <"$file"
    [ "$n" -gt 0 ]
}

_scratch_marker_get() {
    local file="$1" key="$2" line
    # Only a plain file is ever opened: never a link, FIFO, device or folder.
    [ -f "$file" ] && [ ! -L "$file" ] || return 1
    while IFS= read -r line || [ -n "$line" ]; do
        if [ "${line%%=*}" = "$key" ]; then printf '%s\n' "${line#*=}"; return 0; fi
    done <"$file"
    return 1
}

# scratch_ended_epoch PATH: when the chat ended, from its stamp. Status 1 when
# there is no stamp: eligibility to clear is only ever measured from this.
scratch_ended_epoch() {
    local v
    v="$(_scratch_marker_get "$1/.soa-ended" ended 2>/dev/null)"
    [[ "$v" =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$v"
}

# scratch_stamp_ended PATH: write the ended stamp (now), but only when nothing
# at all exists at that name. Anything already there is never written to.
scratch_stamp_ended() {
    local stamp="$1/.soa-ended"
    [ ! -e "$stamp" ] && [ ! -L "$stamp" ] || return 1
    ( set -C; printf 'ended=%s\n' "$(_scratch_now)" >"$stamp" ) 2>/dev/null
}

# Status 0 when the ended stamp name is free or holds a plain file.
_scratch_stamp_trustworthy() {
    local stamp="$1/.soa-ended"
    { [ ! -e "$stamp" ] && [ ! -L "$stamp" ]; } || { [ -f "$stamp" ] && [ ! -L "$stamp" ]; }
}

# scratch_basis_epoch PATH: for showing an age only: ended, else began, else now.
scratch_basis_epoch() {
    local ws="$1" v
    v="$(_scratch_marker_get "$ws/.soa-ended" ended 2>/dev/null)"
    [[ "$v" =~ ^[0-9]+$ ]] || v="$(_scratch_marker_get "$ws/.soa-scratch" created 2>/dev/null)"
    [[ "$v" =~ ^[0-9]+$ ]] || v="$(_scratch_now)"
    printf '%s\n' "$v"
}

_scratch_why() { SCRATCH_WHY="$1"; return 1; }

# ---- the checks (deletion rules 1 to 5) ------------------------------------

# Rules 1 to 3. Sets SCRATCH_REAL to the resolved path when all hold.
_scratch_structure() {
    local path="${1%/}" root rroot name parent marker
    SCRATCH_REAL=''
    [ -n "$path" ] || { _scratch_why 'no folder was named'; return 1; }
    case "$path" in /*) ;; *) _scratch_why 'not a full folder path'; return 1 ;; esac
    root="$(scratch_root)"
    if [ -L "$root" ] || [ ! -d "$root" ]; then _scratch_why 'the test folder area is missing or is a link'; return 1; fi
    rroot="$(resolve_path "$root")" || { _scratch_why 'could not resolve the test folder area'; return 1; }
    name="${path##*/}"
    [[ "$name" =~ $SCRATCH_NAME_RE ]] || { _scratch_why 'not named like a test folder'; return 1; }
    parent="$(resolve_path "${path%/*}")" || { _scratch_why 'could not resolve the folder'; return 1; }
    [ "$parent" = "$rroot" ] || { _scratch_why 'not inside the test folder area'; return 1; }
    if [ -L "$path" ] || [ ! -d "$path" ]; then _scratch_why 'is a link or not a folder'; return 1; fi
    marker="$path/.soa-scratch"
    if [ -L "$marker" ] || [ ! -f "$marker" ] || [ ! -O "$marker" ]; then
        _scratch_why 'was not made by this launcher (no marker)'; return 1
    fi
    _scratch_stamp_trustworthy "$path" || { _scratch_why 'its end stamp is not a plain file'; return 1; }
    SCRATCH_REAL="$rroot/$name"
    return 0
}

# Try to take a test folder's lock without waiting. MODE x (default) is the
# exclusive lock tidy needs; s is the shared lock every chat keeps, so the
# folder is in use while any one of them lives. Status 1 = could not take it.
_scratch_lock_take() {
    local name="$1" mode="${2:-x}" root lockdir
    root="$(resolve_path "$(scratch_root)")" || return 1
    lockdir="$root/.locks"
    if [ -L "$lockdir" ]; then return 1; fi
    (umask 077; mkdir -p -- "$lockdir") 2>/dev/null || return 1
    exec {SCRATCH_LOCK_FD}>>"$lockdir/$name.lock" 2>/dev/null || return 1
    if ! flock "-${mode}n" "$SCRATCH_LOCK_FD"; then
        exec {SCRATCH_LOCK_FD}>&-
        SCRATCH_LOCK_FD=''
        return 1
    fi
    return 0
}

_scratch_lock_drop() {
    [ -z "$SCRATCH_LOCK_FD" ] || exec {SCRATCH_LOCK_FD}>&-
    SCRATCH_LOCK_FD=''
}

# _scratch_cwd_scan: SCRATCH_CWD_LIST = the current folder of every one of this
# user's processes, one per line. Time-limited. The scan may exit 0 or 1 (a
# process can vanish mid-scan, or one of ours may have an unreadable link);
# any other status, a timeout, an empty result, or a result that lacks a line
# for the process doing the checking (which is certainly alive and readable)
# means the scan cannot be trusted: status 1.
_scratch_cwd_scan() {
    local out rc uid self="$BASHPID" path target seen=0
    SCRATCH_CWD_LIST=''
    [ -d /proc/self ] || return 1
    uid="$(id -u)"
    [[ "$uid" =~ ^[0-9]+$ ]] || return 1
    out="$(timeout "$(soa_num "${SCRATCH_SCAN_WAIT:-}" 1 600 5)" find /proc -maxdepth 2 -path "/proc/[0-9]*/cwd" -user "$uid" -printf '%p\t%l\n' 2>/dev/null)"
    rc=$?
    [ "$rc" -le 1 ] || return 1
    [ -n "$out" ] || return 1
    while IFS=$'\t' read -r path target; do
        [ "$path" = "/proc/$self/cwd" ] && seen=1
        SCRATCH_CWD_LIST+="$target"$'\n'
    done <<<"$out"
    [ "$seen" = 1 ]
}

# scratch_scan_begin / scratch_scan_end: a planning pass scans once and every
# check in it reuses the list. Removal never uses it: it scans afresh.
scratch_scan_begin() {
    SCRATCH_PASS_BAD=0
    _scratch_cwd_scan || SCRATCH_PASS_BAD=1
    SCRATCH_PASS_CWDS="$SCRATCH_CWD_LIST"
    SCRATCH_PASS=1
}

scratch_scan_end() { SCRATCH_PASS=0; SCRATCH_PASS_CWDS=''; SCRATCH_PASS_BAD=0; }

# Does any process of this user have its current folder inside DIR? A scan
# that failed or timed out counts as yes.
_scratch_cwd_inside() {
    local dir="$1" cwd list
    if [ "${SCRATCH_PASS:-0}" = 1 ]; then
        [ "${SCRATCH_PASS_BAD:-0}" = 0 ] || return 0
        list="$SCRATCH_PASS_CWDS"
    else
        _scratch_cwd_scan || return 0
        list="$SCRATCH_CWD_LIST"
    fi
    while IFS= read -r cwd; do
        path_inside "$cwd" "$dir" && return 0
    done <<<"$list"
    return 1
}

# Is a mount point at or inside DIR? An unreadable mount list counts as yes.
_scratch_mount_inside() {
    local dir="$1" mp list
    list="$(scratch_mountpoints)" || return 0
    while IFS= read -r mp; do
        path_inside "$mp" "$dir" && return 0
    done <<<"$list"
    return 1
}

# scratch_check PATH [hold]: status 0 when PATH may be removed (all of rules
# 1 to 5). On failure SCRATCH_WHY says why in plain words. With "hold" the
# chat lock stays held on success; the caller must call _scratch_lock_drop.
scratch_check() {
    local path="$1" hold="${2:-}"
    SCRATCH_WHY=''
    scratch_supported || { _scratch_why 'this computer cannot tell if it is in use'; return 1; }
    _scratch_structure "$path" || return 1
    if ! _scratch_lock_take "${SCRATCH_REAL##*/}"; then _scratch_why 'still in use by a chat'; return 1; fi
    if _scratch_cwd_inside "$SCRATCH_REAL"; then _scratch_drop_why 'still in use by a program'; return 1; fi
    if _scratch_mount_inside "$SCRATCH_REAL"; then _scratch_drop_why 'has another drive attached inside it'; return 1; fi
    [ "$hold" = hold ] || _scratch_lock_drop
    return 0
}

_scratch_drop_why() { _scratch_lock_drop; SCRATCH_WHY="$1"; }

# ---- the one function that removes (rules 6 and 7) -------------------------

# Remove NAME from ROOT without looking either up a second time: step into
# the checked root, confirm it is still that folder, then remove "./NAME".
_scratch_rm_anchored() {
    local root="$1" name="$2"
    (
        cd -P -- "$root" 2>/dev/null || exit 1
        [ "$(pwd -P)" = "$root" ] || exit 1
        [ -d "./$name" ] && [ ! -L "./$name" ] || exit 1
        rm -rf --one-file-system -- "./$name" || exit 1
        rm -f -- "./.locks/$name.lock"
    )
}

_scratch_remove_locked() {
    local SCRATCH_PASS=0 real rc
    scratch_check "$1" hold || return 1
    real="$SCRATCH_REAL"
    if [ -n "${SCRATCH_HOOK_AFTER_CHECK:-}" ] && declare -F "$SCRATCH_HOOK_AFTER_CHECK" >/dev/null; then "$SCRATCH_HOOK_AFTER_CHECK"; fi
    _scratch_rm_anchored "${real%/*}" "${real##*/}"
    rc=$?
    _scratch_lock_drop
    [ "$rc" -eq 0 ] || SCRATCH_WHY='some files could not be removed'
    return "$rc"
}

# scratch_remove PATH: removes one test folder, or refuses with a reason in
# SCRATCH_WHY. Every caller goes through here; nothing else deletes.
scratch_remove() {
    local rc
    soa_with_lock tidy "${SOA_TIDY_WAIT:-10}" _scratch_remove_locked "$1"
    rc=$?
    [ "$rc" -ne 75 ] || SCRATCH_WHY='another cleanup is running'
    return "$rc"
}

# ---- making one for a chat -------------------------------------------------

_scratch_marker_write() {
    local ws="$1" ai="$2" dir="$3" pid="$4"
    ai="${ai//[$'\n\r\t']/ }"
    dir="${dir//[$'\n\r\t']/ }"
    printf 'created=%s\nai=%s\nproject=%s\npid=%s\nlauncher=%s\n' \
        "$(_scratch_now)" "$ai" "$dir" "$pid" "$$" >"$ws/.soa-scratch"
}

# Can a workspace handed down by the chat that started us be shared? It must
# pass the structure checks and its chat must still hold its lock.
_scratch_reusable() {
    _scratch_structure "$1" || return 1
    if _scratch_lock_take "${SCRATCH_REAL##*/}"; then _scratch_lock_drop; return 1; fi
    [ -d "$SCRATCH_REAL/tmp" ] || return 1
    # Held by a chat: join it with a shared lock of our own, kept for as long
    # as this process lives, so the folder stays in use after the first chat.
    _scratch_lock_take "${SCRATCH_REAL##*/}" s
}

# scratch_brief_text: the lines of a brief about the chat's test folder. A
# folder is only promised where one can be made; even then the AI is told to
# check SOA_SCRATCH first, because making it can still fail as the chat
# starts. No path is ever built from an empty SOA_SCRATCH.
scratch_brief_text() {
    if scratch_supported; then
        printf '%s\n' '- A test folder is normally made for this chat, and its full path is in SOA_SCRATCH. Check it first (run: printenv SOA_SCRATCH). If it shows a folder, put throwaway test folders, trial clones and downloads there, not in /tmp or the project. If it shows nothing, there is no test folder: ask the person before making test copies anywhere, and never build a path from an empty SOA_SCRATCH.' \
            '- Never keep work you need in the test folder: the launcher clears it when it is no longer needed. Never delete it yourself. Anything you want to keep goes in the project or the brain.'
    else
        printf '%s\n' '- There is no test folder for this chat on this computer, and SOA_SCRATCH is not set. Ask the person before making test copies, trial clones or downloads anywhere, and never build a path from SOA_SCRATCH.'
    fi
}

# scratch_enter AI DIR: ONLY inside the chat's own subshell. Makes the test
# folder (or shares an inherited one), keeps its lock for as long as this
# process and everything it starts lives, and exports SOA_SCRATCH and TMPDIR.
scratch_enter() {
    local ai="$1" dir="${2:-$PWD}" root name ws
    if ! scratch_supported; then unset SOA_SCRATCH; return 0; fi
    if [ -n "${SOA_SCRATCH:-}" ] && _scratch_reusable "$SOA_SCRATCH"; then
        export SOA_SCRATCH="$SCRATCH_REAL" TMPDIR="$SCRATCH_REAL/tmp"
        return 0
    fi
    unset SOA_SCRATCH
    root="$(scratch_root)"
    (umask 077; mkdir -p -- "$root") 2>/dev/null && [ ! -L "$root" ] || { _scratch_say_failed; return 0; }
    root="$(resolve_path "$root")" || { _scratch_say_failed; return 0; }
    name="$(printf '%(%Y%m%d-%H%M%S)T' -1)-$BASHPID"
    ws="$root/$name"
    # The lock comes first, so a cleanup can never see a folder with no owner.
    _scratch_lock_take "$name" s || { _scratch_say_failed; return 0; }
    if ! (umask 077; mkdir -- "$ws" && mkdir -- "$ws/tmp") 2>/dev/null \
        || ! (umask 077; _scratch_marker_write "$ws" "$ai" "$dir" "$BASHPID") 2>/dev/null; then
        _scratch_say_failed
        return 0
    fi
    export SOA_SCRATCH="$ws" TMPDIR="$ws/tmp"
}

_scratch_say_failed() {
    _scratch_lock_drop
    ui_note 'Could not make a test folder for this chat. Carrying on without one.' >&2
}

# ---- listing and the end of a chat -----------------------------------------

# scratch_list: SCRATCH_PATHS = every test folder (by name), oldest first.
scratch_list() {
    local root dir
    SCRATCH_PATHS=()
    root="$(scratch_root)"
    [ -d "$root" ] || return 0
    for dir in "$root"/[0-9]*; do
        [ -e "$dir" ] || [ -L "$dir" ] || continue
        [[ "${dir##*/}" =~ $SCRATCH_NAME_RE ]] || continue
        SCRATCH_PATHS+=("$dir")
    done
}

# scratch_du_kb PATH: size in KB with a time limit. Status 1 = could not tell.
scratch_du_kb() {
    local out
    out="$(timeout 20 du -sk --one-file-system -- "$1" 2>/dev/null)" || return 1
    out="${out%%[[:space:]]*}"
    [[ "$out" =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$out"
}

# Empty means: the top level holds only the marker (and the ended stamp) and
# a tmp folder with no entries at all. Decided by globs, never by walking in.
_scratch_is_empty() {
    (
        shopt -s dotglob nullglob
        cd -P -- "$1" 2>/dev/null || exit 1
        local e
        for e in *; do
            case "$e" in
                .soa-scratch|.soa-ended) [ -f "$e" ] && [ ! -L "$e" ] || exit 1 ;;
                tmp) [ -d tmp ] && [ ! -L tmp ] || exit 1 ;;
                *) exit 1 ;;
            esac
        done
        local -a inner=(tmp/*)
        [ "${#inner[@]}" -eq 0 ]
    )
}

# This launcher's folders that have not been marked as ended.
_scratch_mine_open() {
    local ws launcher created
    for ws in "${SCRATCH_PATHS[@]}"; do
        [ -f "$ws/.soa-ended" ] && continue
        launcher="$(_scratch_marker_get "$ws/.soa-scratch" launcher 2>/dev/null)"
        created="$(_scratch_marker_get "$ws/.soa-scratch" created 2>/dev/null)"
        [ "$launcher" = "$$" ] || continue
        [[ "$created" =~ ^[0-9]+$ ]] && [ "$created" -ge "$SCRATCH_LAUNCHED_AT" ] && printf '%s\n' "$ws"
    done
}

# scratch_chat_ended: after a chat from this launcher. An empty test folder
# goes at once; otherwise it is stamped as ended, and a big one is offered.
scratch_chat_ended() {
    local ws kb big="${SOA_SCRATCH_BIG_KB:-1048576}"
    local -a mine
    scratch_supported || return 0
    scratch_list
    mapfile -t mine < <(_scratch_mine_open)
    for ws in "${mine[@]}"; do
        [ -n "$ws" ] || continue
        if _scratch_lock_take "${ws##*/}"; then _scratch_lock_drop; else continue; fi
        if _scratch_is_empty "$ws"; then scratch_remove "$ws"; continue; fi
        scratch_stamp_ended "$ws"
        # With TIDY=off nothing is asked and nothing that holds files is cleared.
        if declare -F tidy_mode >/dev/null && [ "$(tidy_mode)" = off ]; then continue; fi
        kb="$(scratch_du_kb "$ws")" || continue
        [ "$kb" -gt "$big" ] || continue
        ui_confirm "This chat left $(size_human "$kb") of test files. Clear them now?" n || continue
        if scratch_remove "$ws"; then ui_tick 'Cleared.'; else ui_note "Left alone: $SCRATCH_WHY."; fi
    done
    return 0
}
