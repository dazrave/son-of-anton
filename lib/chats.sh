#!/usr/bin/env bash
# Menu items 1-3: New chat, Carry on, Older chats. Plus the shared
# "Which AI?" and "Which model?" questions that lanes may call.

# choose_ai CAPABILITY -> SOA_AI. Only AIs that are ready and can do it.
# Skips the question when only one fits. Status 1 = back or none.
choose_ai() {
    local cap="$1" id def=1 i=0 preferred
    local -a ids=() items=()
    while IFS= read -r id; do
        [ -n "$id" ] && provider_can "$id" "$cap" && ids+=("$id")
    done < <(providers_ready)
    if [ "${#ids[@]}" -eq 0 ]; then
        ui_warn 'No AI is set up yet.'
        ui_note 'Choose Settings, then Add an AI.'
        return 1
    fi
    SOA_AI="${ids[0]}"
    [ "${#ids[@]}" -eq 1 ] && return 0
    preferred="$(config_get DEFAULT_AI)"
    for id in "${ids[@]}"; do
        i=$((i + 1))
        [ "$id" = "$preferred" ] && def="$i"
        items+=("$(provider_call "$id" label)|$(provider_call "$id" about)")
    done
    ui_pick 'Which AI?' "$def" "${items[@]}" || return 1
    [ "$UI_CHOICE" -ge 1 ] || return 1
    SOA_AI="${ids[UI_CHOICE - 1]}"
}

# choose_model AI -> SOA_MODEL (empty = the AI's usual model). Enter = first.
choose_model() {
    local line label note
    local -a lines=() items=()
    mapfile -t lines < <(provider_call "$1" models)
    SOA_MODEL="${lines[0]%%|*}"
    [ "${#lines[@]}" -le 1 ] && return 0
    for line in "${lines[@]}"; do
        IFS='|' read -r _ label note <<<"$line"
        items+=("$label|$note")
    done
    ui_pick 'Which model?' 1 "${items[@]}" || return 1
    [ "$UI_CHOICE" -ge 1 ] || return 1
    SOA_MODEL="${lines[UI_CHOICE - 1]%%|*}"
}

# careful_ok AI: in ask mode, warn before starting an AI that cannot ask.
careful_ok() {
    [ "$(config_get CAREFUL)" = ask ] || return 0
    provider_can "$1" careful && return 0
    ui_warn "$(provider_call "$1" label) cannot ask before it acts. It will make changes on its own."
    ui_confirm 'Start it anyway?' n
}

_solo_brief() {
    local TALK_BLOCK='' NAME_BLOCK=''
    declare -F talk_block_load >/dev/null && talk_block_load
    declare -F name_block_load >/dev/null && name_block_load
    brief_render "$SOA_ROOT/briefs/solo.md" "BRAIN_NAME=$(config_get BRAIN_NAME)" "TALK=$TALK_BLOCK" "NAME_LINE=$NAME_BLOCK" \
        "BRAIN_DIR=$(brain_dir)" "AI_NAME=$(provider_call "$1" label)" "TODAY=$(date +%Y-%m-%d)"
}

_chat_unrecord_locked() {
    local file tmp
    file="$(history_file)"
    [ -f "$file" ] || return 0
    tmp="$(mktemp "$file.XXXXXX")" || return 1
    if SOA_H_ENTRY="$1" awk -F '\t' '$1 != ENVIRON["SOA_H_ENTRY"]' "$file" >"$tmp"; then mv -f "$tmp" "$file"
    else rm -f "$tmp"; return 1; fi
}

# _chat_unrecord ENTRY_ID: take back a history line for a chat that never
# started, so Carry on cannot offer a chat that never existed. Does nothing for
# an empty id.
_chat_unrecord() {
    [ -n "$1" ] || return 0
    soa_with_lock history 10 _chat_unrecord_locked "$1"
}

# ---- an AI update in flight -------------------------------------------------
# The background update replaces an AI's files, and a chat started with that
# very AI in those seconds could fail half way. So the updater writes a small
# marker (state folder, file "updating": AI id, the updater's pid and its start
# time) just before each AI's update and removes it straight after, and a chat
# start waits only while ITS OWN AI is the one named there by a live updater. A
# marker whose pid is gone, or whose pid now belongs to another process, is
# ignored. The `tools` lock is never consulted.

_update_marker() { printf '%s/updating\n' "$(state_dir)"; }

# _proc_start PID: something that changes when a pid is reused (start time).
_proc_start() {
    local stat rest
    local -a f=()
    [[ "$1" =~ ^[0-9]+$ ]] || return 1
    if [ -r "/proc/$1/stat" ]; then
        stat="$(cat "/proc/$1/stat" 2>/dev/null)" || return 1
        rest="${stat##*) }"
        read -r -a f <<<"$rest"
        [ -n "${f[19]:-}" ] || return 1
        printf '%s\n' "${f[19]}"
        return 0
    fi
    stat="$(ps -o lstart= -p "$1" 2>/dev/null | head -n 1)" || return 1
    [ -n "$stat" ] || return 1
    printf '%s\n' "$stat"
}

# update_mark_set AI: called by the updater (in its own process) before AI's update.
update_mark_set() {
    local file tmp start me="$BASHPID"
    file="$(_update_marker)"
    start="$(_proc_start "$me")" || start=''
    tmp="$file.$me"
    mkdir -p "$(state_dir)" || return 1
    printf '%s\t%s\t%s\n' "$1" "$me" "$start" >"$tmp" && mv -f "$tmp" "$file"
}

# update_mark_clear: removes the marker when it is this process's own.
update_mark_clear() {
    local file ai pid me="$BASHPID"
    file="$(_update_marker)"
    [ -f "$file" ] || return 0
    IFS=$'\t' read -r ai pid _ <"$file"
    [ "$pid" = "$me" ] && rm -f "$file"
    return 0
}

# _update_marker_live AI: 0 when a live updater is replacing exactly AI right now.
_update_marker_live() {
    local file ai pid start
    file="$(_update_marker)"
    [ -f "$file" ] || return 1
    IFS=$'\t' read -r ai pid start <"$file"
    [ "$ai" = "$1" ] && slug_ok "$ai" && [[ "$pid" =~ ^[0-9]+$ ]] && [ -n "$start" ] || return 1
    kill -0 "$pid" 2>/dev/null || return 1
    [ "$(_proc_start "$pid")" = "$start" ]
}

# update_wait_secs: the longest a start waits for an update: SOA_UPDATE_WAIT when
# it is a plain whole number of 5 to 900 (checked by pattern before any
# arithmetic), else 180.
update_wait_secs() {
    local v="${SOA_UPDATE_WAIT:-}"
    if [[ "$v" =~ ^[0-9]{1,3}$ ]] && [ $((10#$v)) -ge 5 ] && [ $((10#$v)) -le 900 ]; then
        printf '%s\n' "$((10#$v))"
    else
        printf '180\n'
    fi
}

# update_wait_for AI: wait while AI itself is being updated (and only then).
# One line when it has to wait. Status 1, with a plain line, when the update is
# still running after update_wait_secs; the caller then starts nothing.
update_wait_for() {
    local ai="$1" label deadline
    _update_marker_live "$ai" || return 0
    label="$(provider_call "$ai" label 2>/dev/null)" || label="$ai"
    deadline=$((SECONDS + $(update_wait_secs)))
    ui_say "Updating $label, one moment..."
    while _update_marker_live "$ai"; do
        if [ "$SECONDS" -ge "$deadline" ]; then
            ui_warn "$label is still being updated. Try again in a minute, or pick another AI."
            return 1
        fi
        sleep 1
    done
    return 0
}

# The background update, one AI at a time, with the marker around each one.
# (tools_update_background in lib/self-update.sh runs this under the lock.)
_tools_update_each_marked() {
    local id label
    mkdir -p "$(state_dir)" && touch "$(_tools_stamp)"
    while IFS= read -r id; do
        [ -n "$id" ] || continue
        label="$(provider_call "$id" label)"
        update_mark_set "$id"
        if run_limited 300 provider_call "$id" update >/dev/null 2>&1; then
            ui_tick "$label is up to date."
        else
            ui_warn "$label could not update just now. It will try again tomorrow."
        fi
        update_mark_clear
    done < <(providers_installed)
    return 0
}

# ---- starting a chat --------------------------------------------------------

# _chat_can_start AI: the two things that would stop the start before the AI
# runs, looked at BEFORE anything is recorded: the working folder can be made,
# and the AI program is there.
_chat_can_start() {
    mkdir -p "$SOA_CMD_CWD" 2>/dev/null || { ui_warn "Could not open the folder $SOA_CMD_CWD"; return 1; }
    command -v "${SOA_CMD[0]}" >/dev/null 2>&1 || {
        ui_warn "$(provider_call "$1" label) is not on this computer any more. Open Add an AI to put it back."
        return 1
    }
}

# _chat_watch_start BASELINE FLAG: in the background, make FLAG once a chat
# record (state_dir/running) that is not in BASELINE appears, i.e. once the
# chat's own process got as far as registering itself. Prints its pid.
_chat_watch_start() {
    local f
    (
        while [ ! -e "$2" ]; do
            for f in "$(state_dir)"/running/*; do
                [ -f "$f" ] || continue
                case " $1 " in *" ${f##*/} "*) ;; *) : >"$2"; exit 0 ;; esac
            done
            sleep 0.2
        done
    ) </dev/null >/dev/null 2>&1 &
    printf '%s\n' "$!"
}

# _chat_run_recorded ENTRY: session_run, and take the history line back when the
# chat never started: the brain was busy (75), the AI program could not be run
# (126, 127), or Ctrl-C ended it before it had registered itself. Status 75 =
# not started (the caller says nothing more), 0 = it ran.
_chat_run_recorded() {
    local entry="$1" flag baseline='' f rc watcher me="$BASHPID"
    flag="$(state_dir)/start-flag.$me"
    for f in "$(state_dir)"/running/*; do [ -f "$f" ] && baseline+="${f##*/} "; done
    watcher="$(_chat_watch_start "$baseline" "$flag")"
    session_run
    rc=$?
    kill "$watcher" 2>/dev/null
    wait "$watcher" 2>/dev/null
    case "$rc" in
        75|126|127) _chat_unrecord "$entry"; rm -f "$flag"; return 75 ;;
        130|143) [ -e "$flag" ] || { _chat_unrecord "$entry"; rm -f "$flag"; return 75; } ;;
    esac
    rm -f "$flag"
    return 0
}

# _chat_go ACTION AI MODEL CHAT_ID PROMPT: record, run, summarise.
_chat_go() {
    local action="$1" ai="$2" model="$3" chat_id="$4" prompt="$5" started entry
    started="$(date +%s)"
    session_build "$action" "$ai" "$model" "$chat_id" "$prompt" || return 1
    update_wait_for "$ai" || return 0
    _chat_can_start "$ai" || return 0
    entry="$(history_add "$started" "$ai" '' solo "$chat_id" "$model")" || entry=''
    ui_say "Starting $(provider_call "$ai" label) in your brain..."
    _chat_run_recorded "$entry" || return 0
    session_after "$ai" "$entry" "$started" "$chat_id"
}

# 1  New chat
chat_new() {
    choose_ai new || return 0
    choose_model "$SOA_AI" || return 0
    careful_ok "$SOA_AI" || return 0
    _chat_go new "$SOA_AI" "$SOA_MODEL" "$(provider_call "$SOA_AI" new_chat_id)" "$(_solo_brief "$SOA_AI")"
}

_ai_ready() { provider_known "$1" && provider_ready "$1"; }

# _carry_guard AI SINCE -> CARRY_ID. A second opinion must never be reopened
# by Carry on. When one for this AI was recorded in the brain since SINCE,
# the AI's own "most recent chat" could be it. Then: take the newest chat
# that is not a known second opinion (CARRY_ID), or, if one of them has no
# known id yet (or nothing else is left), say it cannot be told (status 1).
_carry_guard() {
    local line row id
    local -a skip=()
    CARRY_ID=''
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        tsv_split "$line"
        [ -n "${TSV_FIELDS[6]}" ] || return 1
        skip+=("${TSV_FIELDS[6]}")
    done < <(history_second_since "$1" "$2")
    [ "${#skip[@]}" -gt 0 ] || return 0
    while IFS= read -r row; do
        id="${row%%$'\t'*}"
        case " ${skip[*]} " in *" $id "*) continue ;; esac
        CARRY_ID="$id"
        return 0
    done < <(provider_call "$1" list_chats "$(brain_dir)" 2>/dev/null)
    return 1
}

_carry_unsure() {
    ui_warn "I cannot tell which $(provider_call "$1" label) chat is yours, because a second opinion was asked in your brain too."
    ui_note 'Choose Older chats to pick it yourself.'
}

# _carry_latest_ok AI SINCE: "continue the latest chat" cannot tell a second
# opinion from a real chat. Status 1 (and a plain line) when one was asked
# for this AI since SINCE. Used by every route that does not pick a chat id.
_carry_latest_ok() {
    [ -n "$(history_second_since "$1" "$2")" ] || return 0
    ui_warn 'The last thing this AI did here was a second opinion, and it cannot reopen an earlier chat. Start a new chat instead.'
    return 1
}

# _carry_latest AI MODEL SINCE LABEL AGO: reopen "the latest chat" (guarded).
_carry_latest() {
    local ai="$1" model="$2" since="$3" label="$4" ago="$5"
    provider_can "$ai" carry_on || { ui_warn "Carry on is not available for $label."; return 0; }
    _carry_latest_ok "$ai" "$since" || return 0
    ui_say "This reopens the most recent $label chat in your brain${ago:+ ($ago)}."
    ui_confirm 'Open it?' y || return 0
    careful_ok "$ai" || return 0
    _chat_go carry_on "$ai" "$model" '' ''
}

# 2  Carry on: reopen the chat the launcher last started in the brain,
# naming it first. Never opens a different chat without saying so.
chat_carry_on() {
    local last started ai chat_id model label
    last="$(history_last '' -)"
    if [ -z "$last" ]; then
        ui_note 'No chat has been started from here yet.'
        choose_ai carry_on || return 0
        label="$(provider_call "$SOA_AI" label)"
        if ! provider_can "$SOA_AI" older_chats; then
            _carry_latest "$SOA_AI" '' 0 "$label" ''
            return 0
        fi
        _carry_guard "$SOA_AI" 0 || { _carry_unsure "$SOA_AI"; return 0; }
        ui_confirm "Open the most recent $label chat in your brain?" y || return 0
        careful_ok "$SOA_AI" || return 0
        if [ -n "$CARRY_ID" ]; then _chat_go resume "$SOA_AI" '' "$CARRY_ID" ''; else _chat_go carry_on "$SOA_AI" '' '' ''; fi
        return 0
    fi
    tsv_split "$last"
    started="${TSV_FIELDS[1]}" ai="${TSV_FIELDS[3]}" chat_id="${TSV_FIELDS[6]}" model="${TSV_FIELDS[7]}"
    _ai_ready "$ai" || { ui_warn 'The AI from your last chat is not set up on this computer.'; return 0; }
    label="$(provider_call "$ai" label)"
    # Reopen a named chat only with a saved id AND an AI that can resume one.
    # Every other route is "the latest chat", which is guarded (see above).
    if ! provider_can "$ai" older_chats; then
        _carry_latest "$ai" "$model" "$started" "$label" "$(ui_ago "$started")"
        return 0
    fi
    if [ -z "$chat_id" ]; then
        _carry_guard "$ai" "$started" || { _carry_unsure "$ai"; return 0; }
        chat_id="$CARRY_ID"
    fi
    if [ -n "$chat_id" ]; then
        ui_say "Carry on your $label chat from $(ui_ago "$started")."
        ui_confirm 'Open it?' y || return 0
        careful_ok "$ai" || return 0
        _chat_go resume "$ai" "$model" "$chat_id" ''
    else
        _carry_latest "$ai" "$model" "$started" "$label" "$(ui_ago "$started")"
    fi
}

# 3  Older chats: pick any earlier chat the AI kept for the brain folder.
chat_older() {
    local id epoch title label row
    local -a rows=() items=()
    choose_ai older_chats || return 0
    label="$(provider_call "$SOA_AI" label)"
    mapfile -t rows < <(provider_call "$SOA_AI" list_chats "$(brain_dir)" | head -n 35)
    if [ "${#rows[@]}" -eq 0 ]; then
        ui_note "No earlier $label chats in your brain yet."
        return 0
    fi
    for row in "${rows[@]}"; do
        tsv_split "$row"
        epoch="${TSV_FIELDS[1]}" title="${TSV_FIELDS[2]}"
        items+=("$title|$(ui_ago "$epoch")")
    done
    ui_pick 'Which chat?' 1 "${items[@]}" || return 0
    [ "$UI_CHOICE" -ge 1 ] || return 0
    id="${rows[UI_CHOICE - 1]%%$'\t'*}"
    careful_ok "$SOA_AI" || return 0
    _chat_go resume "$SOA_AI" '' "$id" ''
}
