#!/usr/bin/env bash
# Menu item 5: Pair up (amendment A13). The main AI does the work as in a
# normal chat; a second AI only gives opinions. The main AI asks it through
# `soa second-opinion ...`, never with a raw AI command.

# Status 0 if at least one ready AI can give a second opinion.
_pair_second_available() {
    local id
    while IFS= read -r id; do
        [ -n "$id" ] && provider_can "$id" second_opinion && return 0
    done < <(providers_ready)
    return 1
}

# pair_brief MAIN SECOND [SLUG]: the opening brief for the main AI.
pair_brief() {
    local main="$1" second="$2" slug="${3:-}" name=brain part common flag='' TALK_BLOCK='' NAME_BLOCK=''
    common="$(brief_render "$SOA_ROOT/briefs/common.md" "SCRATCH=$(_brief_scratch)")" || return 1
    part='No project was chosen. You work in the brain only.'
    if [ -n "$slug" ]; then
        _projects_root && _project_part "$slug" || return 1
        part="$PB_PART"
        name="$slug"
        flag=" --project $slug"
    fi
    declare -F talk_block_load >/dev/null && talk_block_load
    declare -F name_block_load >/dev/null && name_block_load
    brief_render "$SOA_ROOT/briefs/pair.md" "TALK=$TALK_BLOCK" "NAME_LINE=$NAME_BLOCK" \
        "AI_NAME=$(provider_call "$main" label)" "SECOND_NAME=$(provider_call "$second" label)" \
        "BRAIN_NAME=$(brain_name)" "BRAIN_DIR=$(brain_dir)" "TODAY=$(date +%Y-%m-%d)" \
        "COMMON=$common" "PROJECT_PART=$part" "ASK_FILE=handoff/ASK-$name.md" \
        "OPINION_FILE=handoff/OPINION-$name.md" "OPINION_LIMIT=$(_opinion_limit)" \
        "ASK_COMMAND=soa second-opinion --ai $second$flag --ask handoff/ASK-$name.md"
}

# Ask which AI does the work and which double-checks it. Sets PAIR_MAIN and
# PAIR_SECOND. Status 1 = back.
_pair_choose_ais() {
    ui_note 'One AI does the work. A second AI double-checks it and never changes your files.'
    _pair_second_available || {
        ui_warn 'None of your AIs can give a second opinion yet.'
        ui_note 'Choose Settings, then Add an AI.'
        return 1
    }
    ui_say 'First, the AI that does the work.'
    choose_ai new || return 1
    PAIR_MAIN="$SOA_AI"
    ui_tick "Main AI: $(provider_call "$PAIR_MAIN" label)"
    ui_say 'Now, the AI that double-checks it.'
    choose_ai second_opinion || return 1
    PAIR_SECOND="$SOA_AI"
    ui_tick "Second AI: $(provider_call "$PAIR_SECOND" label)"
}

# Optionally choose a project. Sets PAIR_SLUG and PAIR_DIR (both empty = none).
# Status 1 = back.
_pair_choose_project() {
    PAIR_SLUG='' PAIR_DIR=''
    _projects_root || return 0
    _projects_list
    # shellcheck disable=SC2153
    [ "${#PROJ_SLUGS[@]}" -gt 0 ] || return 0
    _project_pick 'Which project?' 'No project|just the brain' || return 1
    [ -n "$PROJ_SLUG" ] || { ui_tick 'No project.'; return 0; }
    _project_locate "$PROJ_SLUG" || return 1
    PAIR_SLUG="$PROJ_SLUG" PAIR_DIR="$PROJ_DIR"
    ui_tick "Project: $PAIR_SLUG"
}

# 5  Pair up. 0 = a chat ran, 1 = backed out or nothing done.
pair_menu() {
    local brief
    _pair_choose_ais || return 1
    _pair_choose_project || return 1
    choose_model "$PAIR_MAIN" || return 1
    careful_ok "$PAIR_MAIN" || return 1
    pair_notes "$PAIR_MAIN" "$PAIR_SECOND"
    ui_confirm 'Start the pair-up?' y || return 1
    brief="$(pair_brief "$PAIR_MAIN" "$PAIR_SECOND" "$PAIR_SLUG")" || { ui_warn 'Could not prepare the opening brief.'; return 1; }
    _project_chat_go pair "$PAIR_MAIN" "$SOA_MODEL" "$PAIR_SLUG" "$PAIR_DIR" "$brief"
}
