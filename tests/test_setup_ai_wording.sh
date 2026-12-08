#!/usr/bin/env bash
# Plain English on the screens people really see: reads the REAL provider
# files (not made-up ones) and checks every line they show for jargon.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
rm -f "$T_TMP"/providers/*.sh
cp "$SOA_ROOT"/providers/*.sh "$T_TMP/providers/"
unset SOA_EXTRA_LIB GEMINI_API_KEY XAI_API_KEY
t_load

no_jargon() {
    local text="$1" word
    for word in 'CLI' 'npm' 'API' 'SDK' 'token' 'OAuth' 'auth ' 'repo ' 'daemon' 'beta' 'stdin'; do
        case "$text" in *"$word"*) t_bad "found [$word] in: $(printf '%s' "$text" | head -c 300)"; return ;; esac
    done
    t_ok
}

t_case 'the first-run screen uses no jargon'
out="$(printf '0' | setup_ai_first_run 2>&1)"
no_jargon "$out"
t_case 'the Add an AI screen uses no jargon'
out="$(printf '0' | setup_ai_add 2>&1)"
no_jargon "$out"
t_case 'every real AI description fits one screen line and is plain'
for id in "${PROVIDER_IDS[@]}"; do
    about="$(provider_call "$id" about)"
    [ "${#about}" -le 56 ] && t_ok || t_bad "$id description is ${#about} characters"
    no_jargon "$about"
done
t_case 'every real sign-in message is plain, for every route'
for id in "${PROVIDER_IDS[@]}"; do
    out="$(provider_call "$id" sign_in 2>&1 </dev/null)"
    no_jargon "$out"
    provider_has "$id" sign_in_methods || continue
    no_jargon "$(provider_call "$id" sign_in_methods)"
    while IFS='|' read -r route _; do
        out="$(printf 'abcdefghijklmnopqrstuvwxyz0123\n' | provider_call "$id" sign_in "$route" 2>&1)"
        no_jargon "$out"
    done < <(provider_call "$id" sign_in_methods)
done
keys_remove GEMINI_API_KEY; keys_remove XAI_API_KEY
t_case 'every real careful note is plain'
for id in "${PROVIDER_IDS[@]}"; do
    for mode in ask go; do no_jargon "$(provider_call "$id" careful_note "$mode" new)"; done
done
t_case 'a missing Node is explained without a command line'
out="$(PATH=/nonexistent provider_call gemini install 2>&1)"
no_jargon "$out"

t_finish
