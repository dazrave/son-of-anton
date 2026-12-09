#!/usr/bin/env bash
# First-run wizard order and the Settings screens. The steps themselves
# belong to their own library files (see load.sh); the simple settings live here.

# Step functions return 0 = done, SOA_BACK = go back a step, other = skipped.
SOA_BACK=10

SOA_WIZARD_STEPS=(
    'setup_git_name_step|Your name'
    'setup_github_step|GitHub'
    'brain_setup_step|Your brain'
    'name_setup_step|What to call it'
    'talk_setup_step|How your AI talks'
    'setup_wizard_ai_step|Your first AI'
    'careful_setup_step|How careful'
    'setup_shortcut_step|A shortcut'
)

setup_wizard_ai_step() {
    local ready
    ready="$(first_ready_ai)"
    if [ -n "$ready" ]; then
        if [ "$(provider_state "$ready")" = not_checked ]; then
            ui_tick "$(provider_call "$ready" label) is installed. Its sign-in is not checked yet."
        else
            ui_tick "$(provider_call "$ready" label) is set up."
        fi
        return 0
    fi
    setup_ai_first_run
}

# 0 = every step was shown; 1 = stopped because input ended on any step.
setup_wizard() {
    local i=0 total="${#SOA_WIZARD_STEPS[@]}" fn label rc
    ui_say 'Welcome. A few quick steps and you are ready.'
    while [ "$i" -lt "$total" ]; do
        IFS='|' read -r fn label <<<"${SOA_WIZARD_STEPS[i]}"
        printf '\n'
        ui_progress $((i + 1)) "$total" "$label"
        UI_EOF=0
        "$fn"
        rc=$?
        # Input that has ended stops setup at any step: never "All set.", never marked done.
        if [ "$UI_EOF" = 1 ]; then
            ui_note 'Setup was stopped before it finished.'
            return 1
        fi
        if [ "$rc" -eq "$SOA_BACK" ]; then
            [ "$i" -gt 0 ] && i=$((i - 1))
            continue
        fi
        [ "$rc" -ne 0 ] && ui_note 'Skipped for now. You can do this later in Settings.'
        i=$((i + 1))
    done
    if ! config_set SETUP_DONE yes; then
        ui_warn 'Setup could not be saved, so it will ask again next time. Please check that your settings folder can be written to.'
        return 1
    fi
    printf '\n'
    ui_tick 'All set.'
}

# ---- Settings ------------------------------------------------------------

settings_menu() {
    local -a rows
    while :; do
        brains_window_guard || return 0
        printf '\n'
        rows=()
        # Only shown when keys.sh is installed.
        declare -F setup_ai_remove_key >/dev/null && rows=('9|Remove a saved key|forget a key you pasted')
        declare -F talk_settings >/dev/null && rows+=("V|How your AI talks|$(talk_summary)")
        # The name itself is never drawn in a row (see CONTRACTS 21); it is shown on the Name screen.
        declare -F name_settings >/dev/null && rows+=('N|Name|what you call it')
        declare -F tidy_menu >/dev/null && rows+=('T|Tidy up|free some space')
        ui_menu 'Settings' \
            '1|Add an AI|install and sign in' \
            '2|GitHub sign-in|for saving notes online' \
            '3|Brain|link, make or check it' \
            '4|Projects folder|where projects are kept' \
            "5|Careful mode|$(settings_careful_summary)" \
            "6|Phone remote|$(config_get PHONE_REMOTE)" \
            '7|Save my notes now|send notes to GitHub' \
            '8|Update now|launcher and AIs' \
            "${rows[@]}" \
            '' '0|Back|' || return 0
        [ "$UI_CHOICE" = 0 ] || brains_window_guard || return 0
        case "$UI_CHOICE" in
            1) setup_ai_add ;;
            2) setup_github_settings ;;
            3) brain_settings ;;
            4) settings_projects_home ;;
            5) settings_careful ;;
            6) settings_phone_remote ;;
            7) brain_save_notes ;;
            8) settings_update_now ;;
            9) setup_ai_remove_key ;;
            V) talk_settings ;;
            N) name_settings ;;
            T) tidy_menu ;;
            0) return 0 ;;
        esac
    done
}

settings_careful_summary() {
    if [ "$(config_get CAREFUL)" = go ]; then printf 'AI acts without asking\n'
    else printf 'AI asks first\n'; fi
}

settings_projects_home() {
    local dir
    ui_ask 'Where should projects be kept?' "$(config_get PROJECTS_HOME)" || return 0
    dir="${UI_ANSWER/#\~/$HOME}"
    case "$dir" in /*) ;; *) ui_warn 'Please give a full folder path, starting with /'; return 0 ;; esac
    config_set PROJECTS_HOME "$dir" || return 0
    ui_tick "Projects will be kept in $dir"
    _projects_home_brain_note "$dir"
}

# "Your brain stays where it is" only when it is news: more than one brain, or
# the brain's folder is not inside the new Projects folder. A person with one
# brain inside it sees nothing new.
_projects_home_brain_note() {
    local home="$1" bdir
    bdir="$(brain_root)" || return 0
    [ -n "$bdir" ] || return 0
    if [ "$(brains_count)" -lt 2 ] && path_inside "$bdir" "$home"; then return 0; fi
    ui_note "Your brain stays where it is: $bdir"
}

# What each ready AI may do without asking in MODE, in chats and as a second opinion.
_careful_notes() {
    local mode="$1" id label
    while IFS= read -r id; do
        [ -n "$id" ] || continue
        label="$(provider_call "$id" label)"
        ui_note "$label chats: $(provider_call "$id" careful_note "$mode" new)"
        provider_can "$id" second_opinion && ui_note "$label second opinions: $(provider_call "$id" careful_note "$mode" second_opinion)"
    done < <(providers_ready)
    return 0
}

# The Careful mode screen, shared by Settings and the setup step. WHERE is
# "settings" or "setup". Sets CAREFUL_RESULT: saved (a choice was saved),
# kept (left as it was), back (Esc or 0) or eof (input ended).
_careful_screen() {
    local where="$1"
    CAREFUL_RESULT=back
    ui_say 'Careful mode decides whether the AI asks before it changes files or runs commands.'
    _careful_notes "$(config_get CAREFUL)"
    if ! ui_menu 'Careful mode' \
        '1|Ask first|the safe choice: it asks first' \
        '2|Just go|no questions (some say YOLO)' \
        '' '0|Back|'; then
        CAREFUL_RESULT=eof
        return 0
    fi
    case "$UI_CHOICE" in
        1)
            if _careful_write ask; then
                ui_tick 'The AI will ask before acting.'
                _careful_notes ask
            fi ;;
        2)
            ui_warn 'In this mode the AI can change or delete files and run commands without checking with you.'
            _careful_notes go
            if ui_confirm 'Turn off the questions?' n; then
                _careful_write go && ui_tick 'The AI will act without asking.'
            elif [ "$UI_EOF" = 1 ]; then
                # Input that has ended is not an answer: nothing is written.
                CAREFUL_RESULT=eof
            elif [ "$where" = setup ]; then
                # In setup, saying no is a choice: it stays on Ask first.
                _careful_write ask && ui_tick 'It stays on Ask first.'
            else
                CAREFUL_RESULT=kept
            fi ;;
    esac
    return 0
}

# Save CAREFUL. Sets CAREFUL_RESULT to saved or failed; on failure says so once.
_careful_write() {
    if config_set CAREFUL "$1"; then CAREFUL_RESULT=saved; return 0; fi
    CAREFUL_RESULT=failed
    ui_warn 'Could not save that. Please check that your settings folder can be written to.'
    return 1
}

settings_careful() {
    _careful_screen settings
    [ "$CAREFUL_RESULT" != failed ]
}

# Say, in plain words, which set up AIs cannot ask before they act.
_careful_cannot_ask_notes() {
    local id
    while IFS= read -r id; do
        [ -n "$id" ] || continue
        provider_can "$id" careful || ui_note "$(provider_call "$id" label) cannot ask before it acts. It will make changes on its own."
    done < <(providers_ready)
    return 0
}

# Wizard step: the same question as Settings, Careful mode.
careful_setup_step() {
    _careful_cannot_ask_notes
    _careful_screen setup
    case "$CAREFUL_RESULT" in
        saved|kept) return 0 ;;
        back) return "$SOA_BACK" ;;
        *) return 1 ;;
    esac
}

settings_phone_remote() {
    ui_note "$(remote_status_line)"
    if remote_enabled; then
        ui_confirm 'Turn the phone remote off?' n && config_set PHONE_REMOTE off && ui_tick 'Phone remote is off.'
    else
        ui_note 'When on, you can follow and reply to a chat from the AI app on your phone (Claude only for now).'
        ui_confirm 'Turn the phone remote on?' n && config_set PHONE_REMOTE on && ui_tick 'Phone remote is on.'
    fi
    return 0
}

settings_update_now() {
    local rc old_id num
    old_id="$(soa_version)"
    ui_say 'Checking for a newer launcher...'
    selfupdate_launcher
    rc=$?
    if [ "$rc" -eq "$SOA_UPDATE_RESTART" ]; then
        soa_update_whats_new "$old_id" || ui_tick 'The launcher was updated.'
    else
        num="$(soa_version_number)"
        [ "$num" = unknown ] || ui_tick "You have version $num."
        if [ "$SOA_UPDATE_STATE" = current ]; then ui_tick 'That is the newest version.'
        else ui_tick 'Launcher check finished.'; fi
    fi
    ui_say 'Updating your AIs...'
    tools_update_now
    [ "$rc" -eq "$SOA_UPDATE_RESTART" ] || return 0
    # The menu is still running the old code, so it must not carry on beside
    # the new files. It restarts into the new version, the same way start-up
    # does. Without a way to restart it says so and ends, offering nothing more.
    if declare -p SOA_ORIGINAL_ARGS >/dev/null 2>&1 && [ -x "$SOA_ROOT/bin/soa" ]; then
        ui_note 'Restarting into the new version...'
        exec "$SOA_ROOT/bin/soa" "${SOA_ORIGINAL_ARGS[@]}"
    fi
    ui_warn "Close and open $(soa_name) to finish the update."
    exit 0
}
