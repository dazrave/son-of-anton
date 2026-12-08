#!/usr/bin/env bash
# Settings, "Tidy up": what the launcher holds, clearing it, and a report of
# what else is using space (report only: nothing there is ever deleted).

TIDY_PROBE_WAIT=10
TIDY_DOCKER="${TIDY_DOCKER:-docker}"

# One line per test folder: name, size, age; "left alone" ones say why.
_tidy_age() { ui_ago "$(scratch_basis_epoch "$1")"; }

_tidy_size_text() {
    local kb
    kb="$(space_size_kb "$1")"
    [ -n "$kb" ] && size_human "$kb" || printf 'not measured\n'
}

# Measure now (with time limits), then reload the cache.
_tidy_refresh() {
    ui_note 'Measuring...'
    mkdir -p "$(state_dir)" 2>/dev/null
    space_measure_now >/dev/null 2>&1
    space_cache_load
    scratch_list
}

_tidy_free_line() {
    if space_df; then ui_say "Free space on this computer: $(size_human "$SPACE_FREE_KB")."
    else ui_note 'Free space on this computer: could not measure.'; fi
}

tidy_summary() {
    local old_n=0
    _tidy_refresh
    _tidy_free_line
    if [ "${#SCRATCH_PATHS[@]}" -eq 0 ]; then
        ui_say 'The launcher is holding no test folders.'
        return 0
    fi
    space_plan
    old_n="${#SPACE_PLAN[@]}"
    ui_say "The launcher holds ${#SCRATCH_PATHS[@]} test folders: $(size_human "$SPACE_TOTAL_HELD_KB")."
    ui_note "$old_n can be cleared now ($(size_human "$SPACE_PLAN_KB"))."
}

# List test folders, then say which are left alone and why.
_tidy_list() {
    local ws shown=0
    for ws in "$@"; do
        ui_note "  ${ws##*/}   $(_tidy_size_text "$ws")   $(_tidy_age "$ws")"
        shown=1
    done
    [ "$shown" = 1 ]
}

_tidy_left_alone() {
    local ws
    scratch_scan_begin
    for ws in "${SCRATCH_PATHS[@]}"; do
        scratch_check "$ws" && continue
        ui_note "  Left alone: ${ws##*/} ($SCRATCH_WHY)"
    done
    scratch_scan_end
}

_tidy_finish() {
    space_clear "$@"
    if [ "$SPACE_CLEARED_N" -gt 0 ]; then
        ui_tick "Cleared $SPACE_CLEARED_N test folders ($(size_human "$SPACE_CLEARED_KB"))."
    else
        ui_note 'Nothing was cleared.'
    fi
    local line
    for line in "${SPACE_LEFT_ALONE[@]}"; do ui_note "  Left alone: $line"; done
}

tidy_clear_old() {
    local -a todo
    space_plan
    todo=("${SPACE_PLAN[@]}")
    if [ "${#todo[@]}" -eq 0 ]; then ui_note 'Nothing is old enough to clear.'; return 0; fi
    ui_say 'These test folders are old enough to clear:'
    _tidy_list "${todo[@]}"
    ui_confirm "Clear these ${#todo[@]}?" n || { ui_note 'Nothing was cleared.'; return 0; }
    _tidy_finish "${todo[@]}"
}

tidy_clear_all() {
    local ws
    local -a todo=()
    scratch_scan_begin
    for ws in "${SCRATCH_PATHS[@]}"; do scratch_check "$ws" && todo+=("$ws"); done
    scratch_scan_end
    if [ "${#todo[@]}" -eq 0 ]; then ui_note 'No test folders are free to clear.'; _tidy_left_alone; return 0; fi
    ui_say 'These test folders are not in use:'
    _tidy_list "${todo[@]}"
    _tidy_left_alone
    ui_confirm "Clear all ${#todo[@]}, even recent ones?" n || { ui_note 'Nothing was cleared.'; return 0; }
    _tidy_finish "${todo[@]}"
}

tidy_toggle_auto() {
    if [ "$(tidy_mode)" = auto ]; then
        config_set TIDY ask && ui_tick 'The launcher will ask before clearing.'
    else
        ui_note 'Automatic means test folders from chats that ended over a week ago are cleared for you.'
        ui_confirm 'Turn automatic clearing on?' n || return 0
        config_set TIDY auto && ui_tick 'Automatic clearing is on.'
    fi
}

_tidy_auto_label() {
    case "$(tidy_mode)" in auto) printf 'on\n' ;; off) printf 'off (nothing is cleared)\n' ;; *) printf 'off (it asks first)\n' ;; esac
}

tidy_menu() {
    while :; do
        printf '\n'
        if scratch_supported; then tidy_summary; else _tidy_free_line; fi
        UI_MENU_DEFAULT=0 ui_menu 'Tidy up' \
            '1|Clear old test folders|over a week old' \
            '2|Clear everything not in use|default is No' \
            "3|Clear automatically|$(_tidy_auto_label)" \
            '4|What else is using space|only shows, never clears' \
            '' '0|Back|' || return 0
        case "$UI_CHOICE" in
            1) tidy_clear_old ;;
            2) tidy_clear_all ;;
            3) tidy_toggle_auto ;;
            4) tidy_report ;;
            0) return 0 ;;
        esac
    done
}

# ---- what else is using space (report only) --------------------------------

# Extra git worktrees of the listed projects, with sizes.
_tidy_worktrees() {
    local slug dir line path first n=0 kb
    [ -f "$(projects_tsv)" ] || return 0
    while IFS=$'\t' read -r slug dir || [ -n "$slug" ]; do
        [ -d "$dir" ] || continue
        first=1
        while IFS= read -r line; do
            case "$line" in worktree\ *) ;; *) continue ;; esac
            path="${line#worktree }"
            if [ "$first" = 1 ]; then first=0; continue; fi
            kb="$(timeout "$TIDY_PROBE_WAIT" du -sk --one-file-system -- "$path" 2>/dev/null | cut -f1)"
            ui_note "  $slug: $path ($(size_human "$kb"))"
            n=$((n + 1))
        done < <(timeout "$TIDY_PROBE_WAIT" git -C "$dir" worktree list --porcelain 2>/dev/null)
    done <"$(projects_tsv)"
    [ "$n" -gt 0 ] || ui_note '  None found.'
}

# Your own items in /tmp that are over 7 days old.
_tidy_old_tmp() {
    local dir="${SOA_TMP_SCAN:-/tmp}" items kb n
    items="$(timeout "$TIDY_PROBE_WAIT" find "$dir" -mindepth 1 -maxdepth 1 -user "$(id -u)" -mtime +7 2>/dev/null)" || items=''
    n=0
    [ -z "$items" ] || n="$(printf '%s\n' "$items" | wc -l)"
    if [ "$n" -eq 0 ]; then ui_note '  None found.'; return 0; fi
    kb="$(printf '%s\n' "$items" | tr '\n' '\0' | timeout 20 xargs -0 du -sk --one-file-system -- 2>/dev/null | awk '{ s += $1 } END { print s + 0 }')"
    if [ -n "$kb" ] && [ "$kb" -gt 0 ]; then ui_note "  $n items, about $(size_human "$kb")."
    else ui_note "  $n items (could not measure the size)."; fi
}

_tidy_docker() {
    command -v "$TIDY_DOCKER" >/dev/null 2>&1 || return 0
    local out line
    ui_say "Docker's own summary:"
    if out="$(timeout "$TIDY_PROBE_WAIT" "$TIDY_DOCKER" system df 2>/dev/null)" && [ -n "$out" ]; then
        while IFS= read -r line; do ui_note "  $line"; done <<<"$out"
    else
        ui_note '  Could not measure.'
    fi
}

tidy_report() {
    ui_say 'Extra git work folders of your projects:'
    _tidy_worktrees
    ui_say 'Your own old items in /tmp (over 7 days):'
    _tidy_old_tmp
    _tidy_docker
    ui_note 'Son of Anton never deletes any of these.'
    ui_pause
    return 0
}
