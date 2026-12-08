#!/usr/bin/env bash
# New chat -> history -> Carry on, through the real menu, for Gemini and
# Grok: reopening must use the tool's own "latest chat here", never an id
# the provider could not resume.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
rm -f "$T_TMP"/providers/*.sh
cp "$SOA_ROOT/providers/gemini.sh" "$SOA_ROOT/providers/grok.sh" "$T_TMP/providers/"
unset SOA_EXTRA_LIB GEMINI_API_KEY XAI_API_KEY GOOGLE_API_KEY
cfg="$HOME/.config/son-of-anton/config"
mkdir -p "$(dirname "$cfg")"
printf 'SETUP_DONE=yes\nBRAIN_NAME=Test Brain\n' >"$cfg"
brain="$HOME/Work/brain"
hist="$HOME/.local/state/son-of-anton/history.tsv"

carry_case() {
    local ai="$1" label="$2" first_keys="$3" want_arg="$4"
    : >"$STUB_LOG"; rm -f "$hist"
    t_run_keys "$first_keys"
    t_case "$ai: a new chat starts the tool in the brain"
    assert_contains "$(t_stub_log)" "CWD=$brain"
    t_case "$ai: the chat is remembered with no id (the tool picks its own)"
    awk -F '\t' '{ print $7 }' "$hist" | grep -q . && t_bad "an id was saved" || t_ok
    : >"$STUB_LOG"
    t_run_keys '2yx0'
    t_case "$ai: carry on names the chat it reopens"
    assert_contains "$T_OUT" "the most recent $label chat in your brain"
    t_case "$ai: carry on uses the tool's own latest-chat option"
    assert_contains "$(t_stub_log)" "$want_arg"
    t_case "$ai: carry on is not refused"
    assert_not_contains "$T_OUT" 'Could not start that chat.'
}

export GEMINI_API_KEY=AIzaSyDUMMYDUMMYDUMMYDUMMYDUMMY12345
carry_case gemini Gemini '1\n\nx0' 'ARG=--resume=latest'
unset GEMINI_API_KEY
export XAI_API_KEY=xai-dummydummydummydummydummy
carry_case grok Grok '1x0' 'ARG=--continue'

t_finish
