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
    SOA_H_ENTRY="$1" awk -F '\t' '$1 != ENVIRON["SOA_H_ENTRY"]' "$file" >"$tmp" && mv -f "$tmp" "$file"
}

# _chat_unrecord ENTRY_ID: take back a history line for a chat that never
# started (the brain was busy), so Carry on cannot offer a chat that never
# existed. Does nothing for an empty id.
_chat_unrecord() {
    [ -n "$1" ] || return 0
    soa_with_lock history 10 _chat_unrecord_locked "$1"
}

# _chat_update_wait AI: an AI's files can be replaced while the background
# update runs, and a chat started in those seconds could fail half way. So a
# start waits (at most SOA_UPDATE_WAIT seconds, default 30) for the update to
# finish. Status 1, with a plain line, when it is still running after that.
_chat_update_wait() {
    local wait_s="${SOA_UPDATE_WAIT:-30}"
    soa_with_lock tools 0 true && return 0
    ui_say "Your AIs are being updated just now. I will start $(provider_call "$1" label) as soon as that is done."
    soa_with_lock tools "$wait_s" true && return 0
    ui_warn 'The update is taking a while. Please try again in a minute.'
    return 1
}

# _chat_go ACTION AI MODEL CHAT_ID PROMPT: record, run, summarise.
_chat_go() {
    local action="$1" ai="$2" model="$3" chat_id="$4" prompt="$5" started entry
    started="$(date +%s)"
    session_build "$action" "$ai" "$model" "$chat_id" "$prompt" || return 1
    _chat_update_wait "$ai" || return 0
    entry="$(history_add "$started" "$ai" '' solo "$chat_id" "$model")" || entry=''
    ui_say "Starting $(provider_call "$ai" label) in your brain..."
    session_run
    if [ $? -eq 75 ]; then _chat_unrecord "$entry"; return 0; fi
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
