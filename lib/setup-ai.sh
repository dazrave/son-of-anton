#!/usr/bin/env bash
# "Add an AI" (Settings) and the first-AI question. One question at a time;
# every finished step gets a tick; a failure is a plain message and back to
# the list, never a dead end. Contract: docs/CONTRACTS.md, lane 2a.

# ready | signed_out | missing | later  (later = not available yet)
_setup_ai_state() {
    provider_available "$1" || { printf 'later\n'; return 0; }
    provider_call "$1" installed || { printf 'missing\n'; return 0; }
    provider_call "$1" signed_in >/dev/null 2>&1 || { printf 'signed_out\n'; return 0; }
    printf 'ready\n'
}

_setup_ai_state_text() {
    case "$1" in
        ready) printf 'ready\n' ;;
        signed_out) printf 'installed - needs sign-in\n' ;;
        missing) printf 'not installed yet\n' ;;
        later) printf 'not available yet\n' ;;
    esac
}

# Install step. Says what is coming and asks first.
_setup_ai_install() {
    local id="$1" label="$2"
    ui_say "$label is not on this computer yet."
    ui_note "$(provider_call "$id" about)"
    ui_say "I will install $label for you, using its maker's own official installer."
    ui_confirm 'Go ahead?' y || { ui_note 'No problem. Nothing was installed.'; return 1; }
    ui_say "Installing $label. This can take a minute..."
    # Both must hold: the installer ended well AND the AI is really there.
    if ! provider_call "$id" install; then
        hash -r 2>/dev/null
        _setup_ai_install_failed "$label"
        return 1
    fi
    hash -r 2>/dev/null
    if ! provider_call "$id" installed; then
        _setup_ai_install_failed "$label"
        return 1
    fi
    ui_tick "$label is installed."
}

_setup_ai_install_failed() {
    ui_warn "$1 could not be installed this time."
    ui_note 'It may have left a few files behind. You can try again from this list, or pick another AI.'
}

# Sign-in step. Needs a good ending AND the AI confirming it is signed in.
_setup_ai_sign_in() {
    local id="$1" label="$2"
    ui_say "Next, sign in to $label."
    ui_note 'A web page may open. Come back here when you are done.'
    if ! provider_call "$id" sign_in; then
        hash -r 2>/dev/null
        ui_warn "Sign-in to $label did not finish."
        ui_note 'You can try again from this list whenever you like.'
        return 1
    fi
    hash -r 2>/dev/null
    if ! provider_call "$id" signed_in >/dev/null 2>&1; then
        ui_warn "I could not confirm you are signed in to $label."
        ui_note 'If you did finish signing in, try again from this list, or pick another AI.'
        return 1
    fi
    ui_tick "You are signed in to $label."
}

# Make one AI ready: install if missing, sign in if needed. 0 = ready.
_setup_ai_connect() {
    local id="$1" label
    label="$(provider_call "$id" label)"
    if ! provider_call "$id" installed; then
        _setup_ai_install "$id" "$label" || return 1
    fi
    if ! provider_call "$id" signed_in >/dev/null 2>&1; then
        _setup_ai_sign_in "$id" "$label" || return 1
    fi
    ui_flourish "$label"
    ui_tick "$label is ready."
    if [ -z "$(config_get DEFAULT_AI)" ] && config_set DEFAULT_AI "$id"; then
        ui_tick "$label is now your usual AI."
    fi
    return 0
}

# Settings -> Add an AI. 0 = an AI became ready, 1 = nothing new.
setup_ai_add() {
    local id items ids i def state
    while :; do
        items=(); ids=(); def=1
        for id in "${PROVIDER_IDS[@]}"; do
            state="$(_setup_ai_state "$id")"
            ids+=("$id")
            items+=("$(provider_call "$id" label)|$(_setup_ai_state_text "$state")")
            [ "$def" = 1 ] && [ "$state" != ready ] && [ "$state" != later ] && def="${#ids[@]}"
        done
        [ "${#ids[@]}" -gt 0 ] || { ui_warn 'There are no AIs to add.'; return 1; }
        printf '\n'
        ui_pick 'Which AI would you like to add?' "$def" "${items[@]}"
        i="$UI_CHOICE"
        [ "$i" = 0 ] && return 1
        [[ "$i" =~ ^[0-9]+$ ]] && [ "$i" -le "${#ids[@]}" ] || continue
        id="${ids[i - 1]}"
        _setup_ai_pick "$id" && return 0
    done
}

# One chosen AI from the list. 0 = it is ready now.
_setup_ai_pick() {
    local id="$1" label
    label="$(provider_call "$id" label)"
    case "$(_setup_ai_state "$id")" in
        later) ui_note "$label is not available yet."; return 1 ;;
        ready) ui_tick "$label is already set up."; return 1 ;;
    esac
    _setup_ai_connect "$id"
}

# First launch with no AI. 0 = an AI is ready, 1 = not now.
setup_ai_first_run() {
    local id ids items i
    while :; do
        ids=(); items=()
        for id in "${PROVIDER_IDS[@]}"; do
            provider_available "$id" || continue
            ids+=("$id")
            items+=("$(provider_call "$id" label)|$(provider_call "$id" about)")
        done
        [ "${#ids[@]}" -gt 0 ] || { ui_warn 'No AI can be added just now.'; return 1; }
        printf '\n'
        ui_pick 'You have no AI set up yet. Which would you like?' 1 "${items[@]}"
        i="$UI_CHOICE"
        if [ "$i" = 0 ]; then
            ui_note 'Okay, not now. You can add one any time in Settings.'
            return 1
        fi
        [[ "$i" =~ ^[0-9]+$ ]] && [ "$i" -le "${#ids[@]}" ] || continue
        _setup_ai_connect "${ids[i - 1]}" && return 0
    done
}
