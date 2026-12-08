#!/usr/bin/env bash
# Integration: when an AI refuses to start (its own settings disagree with the
# chosen sign-in route) its plain message is shown once, as it is, and nothing
# starts and nothing is recorded: new chat, Carry on, project chat, Pair up.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
cp "$SOA_ROOT"/providers/*.sh "$T_TMP/providers/"
mkdir -p "$HOME/.config/son-of-anton" "$HOME/Work/brain/projects/site" "$HOME/Work/siteproj" "$HOME/.gemini"
printf 'SETUP_DONE=yes\n' >"$HOME/.config/son-of-anton/config"
t_wrap_tool "$TESTS_DIR/stubs/gh" "$T_TMP/bin" gh
t_load
ui_init
printf 'name: Site\nrepo: x\nsummary: The site\nstatus: active\n\n# Site\n' >"$HOME/Work/brain/projects/site/README.md"
git -C "$HOME/Work/siteproj" init -q -b main
_project_record site "$HOME/Work/siteproj"
routes_set gemini key
printf '%s\n' 'AIzaSyTESTKEYONLYFORTHISTEST0123456' | keys_set GEMINI_API_KEY >/dev/null 2>&1
# Gemini's own settings choose the account sign-in, but the route is the key.
printf '{"security":{"auth":{"selectedType":"oauth-personal"}}}\n' >"$HOME/.gemini/settings.json"

MSG='Gemini is set to sign in a different way. Open Gemini on its own and type /auth to change it, or open Add an AI and choose how you want to sign in.'

check() {
    local what="$1" n
    n="$(printf '%s\n' "$T_OUT" | grep -c -F "$MSG")"
    t_case "$what: the AI's own message is shown"
    assert_eq "$n" '1'
    t_case "$what: no generic line is stacked on top"
    assert_not_contains "$T_OUT" 'Could not start that chat'
    t_case "$what: nothing was started"
    assert_eq "$(t_stub_log)" ''
    t_case "$what: nothing was recorded in the history"
    assert_eq "$(cat "$HOME/.local/state/son-of-anton/history.tsv" 2>/dev/null)" ''
    : >"$STUB_LOG"
}

t_only_stubs gemini
t_run_keys '1\n\n0'
check 'new chat'
t_run_keys '2y0'
check 'carry on'
t_run_keys '41\n\n\n0'
check 'project chat'

t_only_stubs gemini codex
t_run_keys '5211y\n0'
check 'pair up'

t_case 'a refusal with no message of its own gets one short generic line'
out="$(_session_build_say 1 /dev/null 2>&1)"
assert_contains "$out" 'Could not start that chat.'
t_case 'a success prints nothing'
assert_eq "$(_session_build_say 0 /dev/null 2>&1)" ''

t_finish
