#!/usr/bin/env bash
# "Add an AI" (Settings) and the first-AI question. One question at a time;
# every finished step gets a tick; a failure is a plain message and back to
# the list, never a dead end. Contract: docs/CONTRACTS.md, lane 2a.

# Saved keys. Core's load order does not list keys.sh yet, so it is loaded
# from here, once.
if ! declare -F keys_set >/dev/null 2>&1; then
    # shellcheck source=lib/keys.sh
    source "${BASH_SOURCE[0]%/*}/keys.sh"
fi

# ready | signed_out | missing | later  (later = not available yet)
_setup_ai_state() {
    provider_available "$1" || { printf 'later\n'; return 0; }
    provider_call "$1" installed || { printf 'missing\n'; return 0; }
    provider_call "$1" signed_in >/dev/null 2>&1 || { printf 'signed_out\n'; return 0; }
    printf 'ready\n'
}

_setup_ai_state_text() {
    case "$1" in
        ready) printf 'set up\n' ;;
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

# How do you want to sign in? Only asked when the AI has more than one route.
# Sets SETUP_AI_ROUTE (empty = the AI has no routes, use plain sign-in).
# Status 1 = the person backed out.
_setup_ai_route() {
    local id="$1" line label note i
    local -a lines=() items=()
    SETUP_AI_ROUTE=''
    provider_has "$id" sign_in_methods || return 0
    mapfile -t lines < <(provider_call "$id" sign_in_methods)
    [ "${#lines[@]}" -gt 0 ] || return 0
    if [ "${#lines[@]}" -eq 1 ]; then SETUP_AI_ROUTE="${lines[0]%%|*}"; return 0; fi
    for line in "${lines[@]}"; do
        IFS='|' read -r _ label note <<<"$line"
        items+=("$label|$note")
    done
    printf '\n'
    ui_pick 'How do you want to sign in?' 1 "${items[@]}"
    i="$UI_CHOICE"
    [[ "$i" =~ ^[0-9]+$ ]] && [ "$i" -ge 1 ] && [ "$i" -le "${#lines[@]}" ] || return 1
    SETUP_AI_ROUTE="${lines[i - 1]%%|*}"
}

_setup_ai_run_sign_in() {
    if [ -n "$SETUP_AI_ROUTE" ]; then provider_call "$1" sign_in "$SETUP_AI_ROUTE"
    else provider_call "$1" sign_in; fi
}

# Moving an AI from its account to a key changes who pays: ask first, plainly.
# 0 = go ahead (or no change of that kind), 1 = the person said no.
_setup_ai_switch_ok() {
    local id="$1" route="$2" label="$3"
    [ "$route" = key ] && [ "$(routes_get "$id")" = account ] || return 0
    ui_warn "$label is set to use your account. A key is billed to you by use, on top of any plan you have."
    ui_confirm 'Switch to a key anyway?' n || { ui_note 'Okay, nothing was changed.'; return 1; }
}

# After the route is chosen, remember it, so checking and starting use the same
# credentials. A route that is not chosen is never used.
_setup_ai_remember_route() {
    [ -n "$SETUP_AI_ROUTE" ] || return 0
    routes_set "$1" "$SETUP_AI_ROUTE" || ui_warn 'I could not remember that choice just now.'
}

# The checkable AIs refresh their (cached) account check; the others have none.
_setup_ai_refresh() {
    provider_has "$1" refresh_signin || return 0
    provider_call "$1" refresh_signin >/dev/null 2>&1
    return 0
}

# What was finished, without claiming more than was checked. Nothing here can
# prove a key or an account works: only a chat can.
_setup_ai_finished() {
    local id="$1" label="$2"
    ui_tick "Sign-in to $label finished."
    case "$SETUP_AI_ROUTE" in
        key) ui_tick 'Your key is saved.'; ui_note 'I cannot check a key until you start a chat.' ;;
        existing) ui_note 'I cannot check this until you start a chat.' ;;
        *) provider_has "$id" refresh_signin || ui_note 'I cannot check it until you start a chat.' ;;
    esac
}

# Sign-in step. Needs a good ending (its own status, never a leftover login)
# AND the AI's credentials for the chosen route being there.
_setup_ai_sign_in() {
    local id="$1" label="$2"
    _setup_ai_route "$id" || { ui_note 'No problem. You can sign in later from this list.'; return 1; }
    _setup_ai_switch_ok "$id" "$SETUP_AI_ROUTE" "$label" || return 1
    _setup_ai_remember_route "$id"
    ui_say "Next, sign in to $label."
    ui_note 'Follow the steps on screen. Come back here when you are done.'
    if ! _setup_ai_run_sign_in "$id"; then
        hash -r 2>/dev/null
        ui_warn "Sign-in to $label did not finish."
        ui_note 'You can try again from this list whenever you like.'
        return 1
    fi
    hash -r 2>/dev/null
    _setup_ai_refresh "$id"
    if ! provider_call "$id" signed_in >/dev/null 2>&1; then
        ui_warn "I could not find a sign-in for $label."
        ui_note 'If you did finish signing in, try again from this list, or pick another AI.'
        return 1
    fi
    _setup_ai_finished "$id" "$label"
}

# Make one AI ready: install if missing, sign in if needed. 0 = ready.
_setup_ai_connect() {
    local id="$1" label
    label="$(provider_call "$id" label)"
    if ! provider_call "$id" installed; then
        _setup_ai_install "$id" "$label" || return 1
    fi
    _setup_ai_refresh "$id"
    if ! provider_call "$id" signed_in >/dev/null 2>&1; then
        _setup_ai_sign_in "$id" "$label" || return 1
    fi
    ui_flourish "$label"
    ui_tick "$label is set up."
    if [ -z "$(config_get DEFAULT_AI)" ] && config_set DEFAULT_AI "$id"; then
        ui_tick "$label is now your usual AI."
    fi
    return 0
}

# Settings -> Add an AI. 0 = an AI became ready, 1 = nothing new.
setup_ai_add() {
    local id items ids i def state
    for id in "${PROVIDER_IDS[@]}"; do _setup_ai_refresh "$id"; done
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

# Which AIs read the saved key NAME, as "Gemini, Antigravity".
_setup_ai_key_owners() {
    local id var out=''
    for id in "${PROVIDER_IDS[@]}"; do
        provider_has "$id" key_env || continue
        while IFS= read -r var; do
            [ "$var" = "$1" ] && { out+="${out:+, }$(provider_call "$id" label)"; break; }
        done < <(provider_call "$id" key_env)
    done
    printf '%s\n' "${out:-another AI}"
}

# Settings -> Remove a saved key. 0 = a key was removed, 1 = nothing removed.
setup_ai_remove_key() {
    local name i
    local -a names=() items=()
    while :; do
        names=(); items=()
        while IFS= read -r name; do
            [ -n "$name" ] || continue
            names+=("$name")
            items+=("Key for $(_setup_ai_key_owners "$name")|saved on this computer")
        done < <(keys_list)
        if [ "${#names[@]}" -eq 0 ]; then ui_note 'You have no saved keys.'; return 1; fi
        printf '\n'
        ui_pick 'Which saved key do you want to remove?' 1 "${items[@]}"
        i="$UI_CHOICE"
        [ "$i" = 0 ] && return 1
        [[ "$i" =~ ^[0-9]+$ ]] && [ "$i" -le "${#names[@]}" ] || continue
        ui_say 'That AI will no longer be able to use this key until you add it again.'
        ui_confirm 'Remove it?' n || { ui_note 'Okay, the key is still saved.'; continue; }
        if keys_remove "${names[i - 1]}"; then
            ui_tick 'The key was removed.'
            return 0
        fi
        ui_warn 'The key could not be removed just now. Please try again.'
    done
}
