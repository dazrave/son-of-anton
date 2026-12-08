#!/usr/bin/env bash
# Space on the computer and the launcher's own test folders: the free-space
# check, background measuring with a cache, the plan for what may be cleared
# and the once-a-day question at launch. Needs lib/scratch.sh.

SPACE_LOW_KB=5242880
SPACE_LOW_PCT=5
SPACE_OLD_DAYS=7
SPACE_OLD_BIG_KB=1048576
SPACE_FREE_KB=''
SPACE_TOTAL_KB=''
declare -gA SPACE_SIZE=()
SPACE_PLAN=()
SPACE_PLAN_KB=0

# TIDY: ask (default), auto or off. Anything else counts as ask.
tidy_mode() {
    local v
    v="$(config_get TIDY)"
    case "$v" in auto|off) printf '%s\n' "$v" ;; *) printf 'ask\n' ;; esac
}

# The cap in KB. SCRATCH_CAP_GB must be a whole number above zero.
space_cap_kb() {
    local v
    v="$(config_get SCRATCH_CAP_GB)"
    [[ "$v" =~ ^[0-9]+$ ]] && [ "$v" -gt 0 ] || v=5
    printf '%s\n' $((v * 1048576))
}

# ---- free space ------------------------------------------------------------

# space_df: SPACE_FREE_KB and SPACE_TOTAL_KB for the home folder. Status 1
# when it cannot be read in a few seconds.
space_df() {
    local out
    SPACE_FREE_KB='' SPACE_TOTAL_KB=''
    out="$(timeout 5 df -Pk -- "$HOME" 2>/dev/null | awk 'NR == 2 { print $2, $4 }')" || return 1
    read -r SPACE_TOTAL_KB SPACE_FREE_KB <<<"$out"
    [[ "$SPACE_TOTAL_KB" =~ ^[0-9]+$ ]] && [[ "$SPACE_FREE_KB" =~ ^[0-9]+$ ]] && [ "$SPACE_TOTAL_KB" -gt 0 ]
}

# Status 0 when free space is under 5 GB or under 5 percent.
space_is_low() {
    space_df || return 1
    [ "$SPACE_FREE_KB" -lt "$SPACE_LOW_KB" ] && return 0
    [ $((SPACE_FREE_KB * 100 / SPACE_TOTAL_KB)) -lt "$SPACE_LOW_PCT" ]
}

# ---- sizes: measured in the background, read from a cache -------------------

space_cache_file() { printf '%s/scratch-sizes.tsv\n' "$(state_dir)"; }

# Measure every test folder now (slow) and rewrite the cache.
space_measure_now() {
    local ws kb tmp file now
    file="$(space_cache_file)"
    [ -d "$(state_dir)" ] || return 1
    now="$(_scratch_now)"
    tmp="$(mktemp "$file.XXXXXX")" || return 1
    scratch_list
    for ws in "${SCRATCH_PATHS[@]}"; do
        kb="$(scratch_du_kb "$ws")" || continue
        printf '%s\t%s\t%s\n' "${ws##*/}" "$kb" "$now"
    done >"$tmp"
    mv -f "$tmp" "$file"
}

# SPACE_SIZE[name]=KB from the cache, for folders that still exist.
space_cache_load() {
    local file name kb _t
    SPACE_SIZE=()
    file="$(space_cache_file)"
    [ -f "$file" ] || return 0
    while IFS=$'\t' read -r name kb _t || [ -n "$name" ]; do
        [[ "$name" =~ $SCRATCH_NAME_RE ]] && [[ "$kb" =~ ^[0-9]+$ ]] && SPACE_SIZE[$name]="$kb"
    done <"$file"
}

# space_size_kb PATH: the cached size, or nothing when not measured yet.
space_size_kb() { [ -z "${SPACE_SIZE[${1##*/}]+x}" ] || printf '%s\n' "${SPACE_SIZE[${1##*/}]}"; }

# A named once-a-day stamp in the state folder.
_space_due() {
    local file last now
    file="$(state_dir)/$1.stamp"
    now="$(_scratch_now)"
    last="$(cat -- "$file" 2>/dev/null)"
    [[ "$last" =~ ^[0-9]+$ ]] || return 0
    [ $((now - last)) -ge 86400 ]
}

_space_stamp() {
    mkdir -p "$(state_dir)" 2>/dev/null || return 1
    printf '%s\n' "$(_scratch_now)" >"$(state_dir)/$1.stamp"
}

# Start measuring in the background, at most once a day. Returns at once and
# cannot hold the terminal: it has no input or output of its own.
space_measure_bg() {
    scratch_list
    [ "${#SCRATCH_PATHS[@]}" -gt 0 ] || return 0
    _space_due scratch-measured || return 0
    _space_stamp scratch-measured || return 0
    ( trap '' HUP; exec </dev/null >/dev/null 2>&1; space_measure_now ) &
    disown 2>/dev/null
    return 0
}

# ---- what may be cleared ---------------------------------------------------

# space_plan: SPACE_PLAN = what a tidy-up would clear, and SPACE_PLAN_KB its
# size. Only chats that ended over 7 days ago (measured from the ended stamp),
# then, while the total is still over the cap, the others that ended earliest.
# A folder that is idle but has no stamp is stamped now and left for a later
# pass. Never anything in use. Scans running programs once for the whole pass.
space_plan() {
    local ws kb total=0 cutoff cap left ended line
    local -a entries=() sorted=() old=() rest=()
    SPACE_PLAN=() SPACE_PLAN_KB=0 SPACE_OLD_KB=0 SPACE_TOTAL_HELD_KB=0
    cutoff=$(( $(_scratch_now) - SPACE_OLD_DAYS * 86400 ))
    cap="$(space_cap_kb)"
    scratch_list
    scratch_scan_begin
    for ws in "${SCRATCH_PATHS[@]}"; do
        kb="$(space_size_kb "$ws")"
        total=$((total + ${kb:-0}))
        scratch_check "$ws" || continue
        if ! ended="$(scratch_ended_epoch "$ws")"; then scratch_stamp_ended "$ws"; continue; fi
        entries+=("$ended"$'\t'"$ws")
    done
    scratch_scan_end
    if [ "${#entries[@]}" -gt 0 ]; then
        mapfile -t sorted < <(printf '%s\n' "${entries[@]}" | sort -t $'\t' -k1,1n -s)
    fi
    for line in "${sorted[@]}"; do
        ws="${line#*$'\t'}"
        if [ "${line%%$'\t'*}" -lt "$cutoff" ]; then old+=("$ws"); else rest+=("$ws"); fi
    done
    SPACE_TOTAL_HELD_KB="$total"
    left="$total"
    for ws in "${old[@]}"; do
        kb="$(space_size_kb "$ws")"
        SPACE_PLAN+=("$ws")
        left=$((left - ${kb:-0}))
        SPACE_OLD_KB=$((SPACE_OLD_KB + ${kb:-0}))
    done
    for ws in "${rest[@]}"; do
        [ "$left" -gt "$cap" ] || break
        kb="$(space_size_kb "$ws")"
        SPACE_PLAN+=("$ws")
        left=$((left - ${kb:-0}))
    done
    SPACE_PLAN_KB=$((total - left))
}

# Cheap test on the cache alone: over the cap, or more than 1 GB old enough
# to clear (before any in-use check; space_plan applies those).
space_worth_a_look() {
    local ws kb total=0 oldkb=0 cutoff ended
    cutoff=$(( $(_scratch_now) - SPACE_OLD_DAYS * 86400 ))
    scratch_list
    for ws in "${SCRATCH_PATHS[@]}"; do
        kb="$(space_size_kb "$ws")"
        total=$((total + ${kb:-0}))
        # No stamp yet counts as "maybe old", so a pass runs and stamps it.
        ended="$(scratch_ended_epoch "$ws")" || ended=0
        [ "$ended" -lt "$cutoff" ] && oldkb=$((oldkb + ${kb:-0}))
    done
    [ "$total" -gt "$(space_cap_kb)" ] || [ "$oldkb" -gt "$SPACE_OLD_BIG_KB" ]
}

# space_clear PATH...: clear each through scratch_remove. SPACE_CLEARED_N and
# SPACE_CLEARED_KB are what went; SPACE_LEFT_ALONE lines are "name: reason".
space_clear() {
    local ws kb
    SPACE_CLEARED_N=0 SPACE_CLEARED_KB=0 SPACE_LEFT_ALONE=()
    for ws in "$@"; do
        kb="$(space_size_kb "$ws")"
        if scratch_remove "$ws"; then
            SPACE_CLEARED_N=$((SPACE_CLEARED_N + 1))
            SPACE_CLEARED_KB=$((SPACE_CLEARED_KB + ${kb:-0}))
        else
            SPACE_LEFT_ALONE+=("${ws##*/}: $SCRATCH_WHY")
        fi
    done
}

# ---- at launch -------------------------------------------------------------

_space_low_line() {
    space_is_low || return 0
    ui_warn "Your computer is running low on space ($(size_human "$SPACE_FREE_KB") free). Settings, then Tidy up, can help."
}

_space_report_cleared() {
    [ "$SPACE_CLEARED_N" -gt 0 ] || return 0
    ui_tick "Cleared $SPACE_CLEARED_N old test folders ($(size_human "$SPACE_CLEARED_KB"))."
}

_space_ask() {
    local held="$1"
    ui_say "Test folders from earlier chats are using $(size_human "$held")."
    UI_MENU_DEFAULT=3 UI_MENU_BACK=3 ui_menu 'Clear the old ones?' \
        '1|Clear them now|keeps anything still in use' \
        '2|Always do this for me|and stop asking' \
        '3|Not now|ask again tomorrow' || return 1
    case "$UI_CHOICE" in
        2) config_set TIDY auto || ui_warn 'That setting could not be saved.' ;;
        1) ;;
        *) return 1 ;;
    esac
    space_clear "${SPACE_PLAN[@]}"
    _space_report_cleared
}

# space_launch_check: reads only the cache. Never slows the menu.
space_launch_check() {
    local mode
    _space_low_line
    mode="$(tidy_mode)"
    scratch_supported || return 0
    space_measure_bg
    [ "$mode" != off ] || return 0
    space_cache_load
    space_worth_a_look || return 0
    space_plan
    [ "${#SPACE_PLAN[@]}" -gt 0 ] || return 0
    if [ "$mode" = auto ]; then
        space_clear "${SPACE_PLAN[@]}"
        _space_report_cleared
        return 0
    fi
    _space_due scratch-asked || return 0
    _space_stamp scratch-asked
    _space_ask "$SPACE_TOTAL_HELD_KB"
    return 0
}
