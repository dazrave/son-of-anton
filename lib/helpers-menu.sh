#!/usr/bin/env bash
# Main menu item "Helpers": start an AI that waits for messages, see the
# messages, add a helper, and print the text another app needs to join in.
# Messages live in the online copy of the brain (see msg-store.sh); nothing
# here changes the person's files.

# ---- the brief a helper starts with ----------------------------------------------

# _helper_brief NAME AI JOB: briefs/helper.md filled in by the one renderer
# every brief uses. The job text goes in exactly as saved (one cleaned
# paragraph); brief_render never reads it again for more {{ }} words.
_helper_brief() {
    local TALK_BLOCK='' NAME_BLOCK=''
    declare -F talk_block_load >/dev/null && talk_block_load
    declare -F name_block_load >/dev/null && name_block_load
    brief_render "$SOA_ROOT/briefs/helper.md" "HELPER_NAME=$1" "HELPER_JOB=$3" "TALK=$TALK_BLOCK" "NAME_LINE=$NAME_BLOCK" \
        "BRAIN_NAME=$(config_get BRAIN_NAME)" "BRAIN_DIR=$(brain_dir)" \
        "AI_NAME=$(provider_call "$2" label)" "TODAY=$(date +%Y-%m-%d)" "SCRATCH=$(_brief_scratch)"
}

# Which AI to use: the helper's preferred one when it is ready here, else ask.
# Sets SOA_AI. Status 1 = back or none.
_helper_choose_ai() {
    local pref="$1"
    if [ -n "$pref" ] && provider_known "$pref" && provider_ready "$pref" && provider_can "$pref" new; then
        SOA_AI="$pref"
        return 0
    fi
    [ -z "$pref" ] || ui_note "This helper likes $pref, but it is not set up on this computer. Please pick another AI."
    choose_ai new
}

# Start the helper's chat the same way "New chat" does (saved keys, sign-in
# routes and Careful mode all apply), with SOA_DESK set for that chat only.
_helper_launch() {
    local name="$1" pref="$2" job="$3" prompt
    _helper_choose_ai "$pref" || return 0
    choose_model "$SOA_AI" || return 0
    careful_ok "$SOA_AI" || return 0
    prompt="$(_helper_brief "$name" "$SOA_AI" "$job")"
    (
        export SOA_DESK="$name"
        _chat_go new "$SOA_AI" "$SOA_MODEL" "$(provider_call "$SOA_AI" new_chat_id)" "$prompt"
    )
}

# ---- 1  Start a helper ------------------------------------------------------------

helpers_start() {
    local i
    local -a items=()
    msg_ready 2>&1 || return 0
    msg_helpers_read || return 0
    if [ "${#HELPER_NAME[@]}" -eq 0 ]; then
        ui_note 'There are no helpers yet.'
        ui_confirm 'Add one now?' y && helpers_add
        return 0
    fi
    for i in "${!HELPER_NAME[@]}"; do
        items+=("${HELPER_NAME[i]}|${HELPER_JOB[i]:0:50}")
    done
    ui_pick 'Which helper?' 1 "${items[@]}" || return 0
    [ "$UI_CHOICE" -ge 1 ] || return 0
    i=$((UI_CHOICE - 1))
    _helper_launch "${HELPER_NAME[i]}" "${HELPER_AI[i]}" "${HELPER_JOB[i]}"
}

# ---- 3  Add a helper --------------------------------------------------------------

# A name made of small letters, digits and dashes from whatever was typed.
_helpers_slug() {
    local s
    s="$(printf '%s' "${1,,}" | LC_ALL=C tr -c 'a-z0-9' '-' | LC_ALL=C tr -s '-')"
    s="${s#-}"
    s="${s:0:40}"
    printf '%s' "${s%-}"
}

helpers_add() {
    local name job
    msg_ready 2>&1 || return 0
    ui_ask 'What is the job title? (for example: network engineer)' '' || return 0
    name="$(_helpers_slug "$UI_ANSWER")"
    if ! msg_name_chosen "$name"; then ui_warn 'I need a few letters or numbers for the name. Nothing was added.'; return 0; fi
    ui_note "Its name will be: $name"
    ui_ask 'In a sentence or two, what does this helper do?' '' || return 0
    job="$(msg_one_paragraph "$UI_ANSWER")"
    if [ -z "$job" ]; then ui_warn 'A helper needs a few words about its job. Nothing was added.'; return 0; fi
    choose_ai new || return 0
    ui_confirm "Save the helper $name (using $(provider_call "$SOA_AI" label))?" y || { ui_note 'Nothing was added.'; return 0; }
    if msg_helper_save "$name" "$SOA_AI" "$job" 2>&1; then
        ui_tick "Added the helper $name. Choose Start a helper to open it."
    else
        ui_warn 'The helper was not added.'
    fi
}

# ---- 2  Messages ------------------------------------------------------------------

# Newest first, with the state in plain words. Fills MSG_SHOW_ID and a pick
# list. Returns 1 when the messages could not be read.
_helpers_message_items() {
    local i n=0 id text
    MSG_SHOW_ID=() HELPERS_ITEMS=()
    msg_sync; i=$?
    [ "$i" -eq 0 ] || { msg_sync_say "$i" 2>&1; return 1; }
    msg_load || { ui_warn 'I could not read the messages just now.'; return 1; }
    for ((i = ${#MSG_IDS[@]} - 1; i >= 0 && n < 33; i--, n++)); do
        id="${MSG_IDS[i]}"
        text="$(msg_text "${MSG_FILE["$id.md"]}")" || text=''
        msg_parse "$text"
        msg_state_of "$id"
        MSG_SHOW_ID+=("$id")
        HELPERS_ITEMS+=("${MSG_P_FROM} to ${MSG_P_TO}|$(msg_state_word "$MSG_S_RANK")${MSG_P_SENT:+  ${MSG_P_SENT:0:10}}")
    done
}

helpers_messages() {
    local last
    msg_ready 2>&1 || return 0
    while :; do
        _helpers_message_items || return 0
        if [ "${#MSG_SHOW_ID[@]}" -eq 0 ]; then ui_note 'There are no messages yet.'; return 0; fi
        HELPERS_ITEMS+=('Tidy old messages|move finished ones into the archive')
        last="${#HELPERS_ITEMS[@]}"
        ui_pick 'Messages, newest first' 1 "${HELPERS_ITEMS[@]}" || return 0
        [ "$UI_CHOICE" -ge 1 ] || return 0
        if [ "$UI_CHOICE" -eq "$last" ]; then
            _msg_cmd_tidy 2>&1
        else
            printf '\n'
            _msg_show "${MSG_SHOW_ID[UI_CHOICE - 1]}" "${MSG_FILE["${MSG_SHOW_ID[UI_CHOICE - 1]}.md"]}"
        fi
        printf '\n'
        ui_pause
    done
}

# ---- 4  Connect another app -------------------------------------------------------

# Text only. Nothing private goes in it: no address, no account, no names.
# $1 = the messages folder name.
helpers_connect_text() {
    cat <<EOF
--- start of the text to paste ---
You can pass messages to my helper AIs by adding files to my brain's GitHub
repository, in the folder called $1.
Every message and every receipt is a NEW file. Never change or delete a file.

Who you are: use "from: voice" and "voice" in file names (any name of small
letters, digits and dashes works).
Who you can write to: the name of one of my helpers (for example
network-engineer), or "all".

To send a message, add one file with a name like this:
  YYYYMMDD-HHMMSS-voice-to-NAME-abcd.md
YYYYMMDD-HHMMSS is the time now in UTC, NAME is who it is for, and abcd is any
four random small letters. Put the file in $1/.

Inside, write a short header, a blank line, then your text:
  to: network-engineer
  from: voice
  sent: 2026-12-08T14:03:22Z

  Please find out why the wifi in the study keeps dropping.

That one would be called: 20261208-140322-voice-to-network-engineer-qkzp.md

Keep each file under 64 KB. Never put passwords or keys in a message.

To read replies: look in $1/ for new files whose header says "to: voice".
A reply has a "re:" line with the name of your message (without .md).

Receipts show how far a message got. For a message called ID there may be
small files beside it:
  ID.seen-by-NAME.md    it was read
  ID.taken-by-NAME.md   someone is working on it
  ID.done-by-NAME.md    it is done (look for the reply)
The furthest one tells you where it is. $1/README.md says it all again.
--- end of the text to paste ---

The other app must be allowed to add files to that GitHub repository.
$(soa_name) cannot give it that access: you set it up in the other app, for
example with a GitHub connection that may write to this one repository only.
EOF
}

helpers_connect() {
    msg_ready 2>&1 || return 0
    ui_say 'Paste the text below into the other app.'
    printf '\n'
    helpers_connect_text "$MSG_REL"
}

# ---- the menu ---------------------------------------------------------------------

helpers_menu() {
    msg_ready 2>&1 || { ui_pause; return 0; }
    while :; do
        UI_MENU_BACK=0 UI_MENU_DEFAULT=1 ui_menu 'Helpers' \
            '1|Start a helper|open a chat that waits for messages' \
            '2|Messages|see what was sent and answered' \
            '3|Add a helper|give a job a name' \
            '4|Connect another app|text to paste into your voice app' \
            '' \
            '0|Back|' || return 0
        case "$UI_CHOICE" in
            1) helpers_start ;;
            2) helpers_messages ;;
            3) helpers_add ;;
            4) helpers_connect ;;
            0) return 0 ;;
        esac
        printf '\n'
        ui_pause
    done
}
