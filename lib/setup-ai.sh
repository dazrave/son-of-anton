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

# ready | unchecked | signed_out | needs_node | missing | later  (later = not available yet;
# unchecked = usable, but its sign-in could not be looked at). The words come
# from core's provider_state.
_setup_ai_state() {
    case "$(provider_state "$1")" in
        set_up) printf 'ready\n' ;;
        not_checked) printf 'unchecked\n' ;;
        needs_signin) printf 'signed_out\n' ;;
        needs_node) printf 'needs_node\n' ;;
        not_installed) printf 'missing\n' ;;
        *) printf 'later\n' ;;
    esac
}

_setup_ai_state_text() {
    case "$1" in
        ready) printf 'set up\n' ;;
        unchecked) printf 'installed - not checked yet\n' ;;
        signed_out) printf 'installed - needs sign-in\n' ;;
        needs_node) printf 'installed - needs a newer Node\n' ;;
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
# credentials. A route that is not chosen is never used. Status 1 = it could
# not be saved (nothing was changed).
_setup_ai_remember_route() {
    [ -n "$SETUP_AI_ROUTE" ] || return 0
    routes_set "$1" "$SETUP_AI_ROUTE" && return 0
    ui_warn 'I could not save that choice just now, so nothing was changed.'
    return 1
}

# Put the earlier route back after a failed change, so the AI is exactly as it
# was. $2 empty = no route had been chosen.
_setup_ai_rollback() {
    [ -n "$SETUP_AI_ROUTE" ] || return 0
    if [ -n "$2" ]; then routes_set "$1" "$2"; else routes_clear "$1"; fi && return 0
    ui_warn 'I could not put your earlier choice back. Please choose how you sign in again from this list.'
    return 0
}

# The checkable AIs refresh their (cached) account check; the others have none.
# This asks the network, so it only runs when a person picks that AI.
_setup_ai_refresh() {
    provider_has "$1" refresh_signin || return 0
    provider_call "$1" installed || return 0
    ui_note 'Checking...'
    provider_call "$1" refresh_signin >/dev/null 2>&1
    return 0
}

# What was finished, without claiming more than was checked. Nothing here can
# prove a key or an account works: only a chat can.
_setup_ai_finished() {
    local id="$1" label="$2"
    [ "$SETUP_AI_ROUTE" = existing ] || ui_tick "Sign-in to $label finished."
    case "$SETUP_AI_ROUTE" in
        key) ui_tick 'Your key is saved.'; ui_note 'I cannot check a key until you start a chat.' ;;
        existing) ui_note "I cannot check this from here. If $label asks you to sign in, it is not set up yet." ;;
        *) provider_has "$id" refresh_signin || ui_note 'I cannot check it until you start a chat.' ;;
    esac
}

# Is the AI really signed in, whatever the recorded route? The "existing" route
# counts as signed in without looking, so while it is the earlier route the
# AI's plain credential check (`signed_in_plain`, when it has one) is used.
_setup_ai_really_in() {
    if [ "$2" = existing ] && provider_has "$1" signed_in_plain; then
        provider_call "$1" signed_in_plain >/dev/null 2>&1
    else
        provider_call "$1" signed_in >/dev/null 2>&1
    fi
}

# Does a sign-in attempt for this AI need its real state checked afterwards?
# (`sign_in_replaces`: status 0 = it can leave the person signed out.)
_setup_ai_replaces() { provider_has "$1" sign_in_replaces && provider_call "$1" sign_in_replaces; }

# After a failed attempt, an AI whose sign-in can sign the person out first has
# its REAL state checked: restoring the earlier route is only honest while the
# credentials it points at are still there. If they are gone, the route is
# cleared and the person is told plainly. $3 = 1 when the AI was signed in
# before the attempt, $4 = the earlier route.
_setup_ai_after_failure() {
    [ "$3" = 1 ] || return 0
    _setup_ai_really_in "$1" "$4" && return 0
    routes_clear "$1" >/dev/null 2>&1
    ui_warn "$2 is now signed out. Open Add an AI to sign in again."
}

# Sign-in step. Needs a good ending (its own status, never a leftover login)
# AND the AI's credentials for the chosen route being there. If any step of
# changing the route fails, the earlier route is put back (a key is only ever
# replaced by one that passed its shape check).
_setup_ai_sign_in() {
    local id="$1" label="$2" prev was_in=0
    prev="$(routes_get "$id")"
    if _setup_ai_replaces "$id" && _setup_ai_really_in "$id" "$prev"; then was_in=1; fi
    _setup_ai_route "$id" || { ui_note 'No problem. You can sign in later from this list.'; return 1; }
    _setup_ai_switch_ok "$id" "$SETUP_AI_ROUTE" "$label" || return 1
    _setup_ai_remember_route "$id" || return 1
    ui_say "Next, sign in to $label."
    ui_note 'Follow the steps on screen. Come back here when you are done.'
    if ! _setup_ai_run_sign_in "$id"; then
        hash -r 2>/dev/null
        _setup_ai_rollback "$id" "$prev"
        ui_warn "Sign-in to $label did not finish."
        ui_note 'You can try again from this list whenever you like.'
        _setup_ai_after_failure "$id" "$label" "$was_in" "$prev"
        return 1
    fi
    hash -r 2>/dev/null
    _setup_ai_refresh "$id"
    if ! provider_call "$id" signed_in >/dev/null 2>&1; then
        _setup_ai_rollback "$id" "$prev"
        ui_warn "I could not find a sign-in for $label."
        ui_note 'If you did finish signing in, try again from this list, or pick another AI.'
        _setup_ai_after_failure "$id" "$label" "$was_in" "$prev"
        return 1
    fi
    _setup_ai_finished "$id" "$label"
}

# An AI the launcher installed whose Node is too old or missing. Says what is
# true, then goes the one way soa_node_route knows (which asks the package
# manager first and says so plainly when it cannot help). 0 = fixed.
_setup_ai_needs_node() {
    local id="$1" label="$2" min
    min="$(provider_call "$id" node_min)"
    soa_node_route "$min" "$label" || {
        ui_note "Once you have a newer Node, open Add an AI again and pick $label."
        return 1
    }
    hash -r 2>/dev/null
    soa_node_forget
    provider_call "$id" installed || { ui_warn "$label still cannot use this Node."; return 1; }
    ui_tick "$label can use Node now."
}

# Make one AI ready: install if missing, sign in if needed. 0 = ready.
_setup_ai_connect() {
    local id="$1" label
    label="$(provider_call "$id" label)"
    if provider_has "$id" node_problem && provider_call "$id" node_problem; then
        _setup_ai_needs_node "$id" "$label" || return 1
    elif ! provider_call "$id" installed; then
        # An AI that runs on Node: look at Node FIRST, so nobody is asked to
        # install something that cannot work (and told to "try again").
        if provider_has "$id" node_min; then
            soa_node_forget
            if ! soa_node_ready "$(provider_call "$id" node_min)"; then
                soa_node_route "$(provider_call "$id" node_min)" || {
                    ui_note "Once you have a newer Node, open Add an AI again and pick $label."
                    return 1
                }
            fi
        fi
        _setup_ai_install "$id" "$label" || return 1
    fi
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
    while :; do
        items=(); ids=(); def=1
        for id in "${PROVIDER_IDS[@]}"; do
            state="$(_setup_ai_state "$id")"
            ids+=("$id")
            items+=("$(provider_call "$id" label)|$(_setup_ai_state_text "$state")")
            [ "$def" = 1 ] && [ "$state" != ready ] && [ "$state" != unchecked ] && [ "$state" != later ] && def="${#ids[@]}"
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
    provider_available "$id" && _setup_ai_refresh "$id"
    case "$(_setup_ai_state "$id")" in
        later) ui_note "$label is not available yet."; return 1 ;;
        ready) ui_tick "$label is already set up."; _setup_ai_offer_change "$id" "$label"; return ;;
        unchecked)
            ui_tick "$label is installed."
            ui_note "I could not check its sign-in just now. It will ask you to sign in itself if it needs to."
            _setup_ai_offer_change "$id" "$label"
            return ;;
    esac
    _setup_ai_connect "$id"
}

# A set-up AI with more than one way to sign in may change it, through the
# same flow (billing warning, rollback). 0 = it was changed.
_setup_ai_offer_change() {
    local id="$1" label="$2" n
    provider_has "$id" sign_in_methods || return 1
    n="$(provider_call "$id" sign_in_methods | grep -c .)"
    [ "$n" -gt 1 ] || return 1
    ui_confirm 'Change how you sign in?' n || return 1
    _setup_ai_sign_in "$id" "$label" || return 1
    ui_tick "$label will use that from now on."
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
        _setup_ai_refresh "${ids[i - 1]}"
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
