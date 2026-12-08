#!/usr/bin/env bash
# "Use what is already set up on this computer", through Add an AI, for each of
# the three real providers: the AI is let through as set up, nothing is
# verified, and the person is told so in one line.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
rm -f "$T_TMP"/providers/*.sh
cp "$SOA_ROOT/providers/"{gemini,grok,antigravity}.sh "$T_TMP/providers/"
unset SOA_EXTRA_LIB GEMINI_API_KEY XAI_API_KEY GOOGLE_API_KEY
t_load
export PATH="$TESTS_DIR/stubs:$T_TMP/bin:/usr/bin:/bin"; hash -r
export STUB_AGY_SIGNED_IN=0
ids=("${PROVIDER_IDS[@]}")

for n in "${!ids[@]}"; do
    id="${ids[n]}"; pos=$((n + 1))
    label="$(provider_call "$id" label)"
    rm -rf "$XDG_CONFIG_HOME/son-of-anton" "$XDG_STATE_HOME/son-of-anton"
    out="$(printf '%s3\n' "$pos" | setup_ai_add 2>&1)"; rc=$?
    t_case "$id: the existing route lets it through as set up"
    assert_contains "$out" "$label is set up."
    t_case "$id: it says in one line that it cannot be checked from here"
    assert_contains "$out" "I cannot check this from here. If $label asks you to sign in, it is not set up yet."
    t_case "$id: it never says verified or working"
    case "$out" in *erified*|*orking*) t_bad 'overclaims' ;; *) t_ok ;; esac
    t_case "$id: the route is remembered and the add reports success"
    assert_eq "$(routes_get "$id"):$rc" 'existing:0'
done

t_finish
