#!/usr/bin/env bash
# Sign-in sets (A20): the dispatcher. The default set changes nothing; a
# non-default set gives each stub AI exactly its declared variable, in every
# place an AI is started or checked; nothing leaks into the launcher's shell.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2034
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/signin_world.sh"
signin_world
root="$HOME/.config/son-of-anton/sign-ins"
export STUB_AWARE=1
ID1='11111111-1111-4111-8111-111111111111'
printf 'Question for the second AI\n' >"$T_TMP/ask.txt"

run_chat() { : >"$STUB_LOG"; _chat_go new "$1" '' "$ID1" 'hello' >/dev/null 2>&1; }

# ---- the default set: nothing at all ----------------------------------------
for ai in claude codex gemini grok; do
    run_chat "$ai"
    t_case "default: $ai starts and sees no sign-in variable"
    case "$(t_stub_log)" in *"BIN=$ai"*) assert_eq "$(signin_seen_lines)" '' ;; *) t_bad 'did not start' ;; esac
done
t_case 'default: a variable already in the person shell is left alone'
ANTHROPIC_API_KEY=x run_chat claude
assert_eq "$(signin_seen_lines)" 'ENV_ANTHROPIC_API_KEY=set'
t_case 'default: no sign-ins folder is made by using it'
assert_eq "$(find "$root" -mindepth 1 2>/dev/null | wc -l)" '0'

signin_set_create work 'Work' 2>/dev/null
signin_set_select work
# Every AI has a sign-in in the set unless a test takes it away.
for ai in claude codex gemini grok; do : >"$(signin_ai_dir work "$ai")/signed-in"; done

# ---- a non-default set: exactly the declared variable -----------------------
exp_claude="ENV_CLAUDE_CONFIG_DIR=$root/work/claude"
exp_codex="ENV_CODEX_HOME=$root/work/codex"
exp_gemini="ENV_GEMINI_CLI_HOME=$root/work/gemini"
exp_grok="ENV_GROK_HOME=$root/work/grok"
for ai in claude codex gemini grok; do
    run_chat "$ai"
    want="exp_$ai"
    t_case "set: $ai chat gets exactly its own folder variable"
    assert_eq "$(signin_seen_lines)" "${!want}"
done
t_case 'set: the folders were made inside the set, mode 700'
assert_eq "$(stat -c %a "$root/work/claude" "$root/work/codex")" "$(printf '700\n700')"
t_case 'set: a key in the person shell is removed for the AI (never another account)'
ANTHROPIC_API_KEY=x run_chat claude
assert_eq "$(signin_seen_lines)" "$exp_claude"

: >"$STUB_LOG"
session_build resume claude '' "$ID1" '' >/dev/null 2>&1 && session_run >/dev/null 2>&1
t_case 'set: resuming a chat gets the set folder'
assert_eq "$(signin_seen_lines)" "$exp_claude"
t_case 'set: and it really was a resume'
assert_contains "$(t_stub_log)" 'ARG=--resume'

: >"$STUB_LOG"
STUB_ANSWER='an opinion' soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" >"$T_TMP/op.out" 2>&1
t_case 'set: a second opinion gets the set folder'
assert_eq "$(signin_seen_lines)" "$exp_codex"
t_case 'set: the add-ons check before it was made with the set folder too'
assert_eq "$(awk '/^CHECK=mcp/ { getline; print; exit }' "$STUB_LOG")" "$exp_codex"
t_case 'set: and the second opinion ran'
assert_contains "$(cat "$T_TMP/op.out")" 'an opinion'

: >"$STUB_LOG"
printf '\n\n\n\n' | _helper_launch Scout claude 'Look around' >/dev/null 2>&1
t_case 'set: a helper chat gets the set folder'
assert_eq "$(signin_seen_lines)" "$exp_claude"

# ---- what the launcher reads of an AI's own folder is the set's -------------
t_case 'reads: Gemini folder is the set folder, not the default one'
assert_eq "$(_gemini_home)" "$root/work/gemini/.gemini"
t_case 'reads: Grok folder is the set folder'
assert_eq "$(_grok_home)" "$root/work/grok"
t_case 'reads: Codex chats are looked for in the set folder'
assert_eq "$(_codex_sessions_dir)" "$root/work/codex/sessions"
t_case 'reads: Claude chats are looked for in the set folder'
assert_eq "$(_claude_chat_dir /x/y)" "$root/work/claude/projects/-x-y"
t_case 'reads: signin_value says nothing in the default set'
signin_set_select default
assert_eq "$(signin_value claude CLAUDE_CONFIG_DIR; echo "rc$?")" 'rc1'
t_case 'reads: and the folders are the ordinary ones'
assert_eq "$(_gemini_home)" "$HOME/.gemini"
signin_set_select work

# ---- sign-in checks ----------------------------------------------------------
: >"$STUB_LOG"
rm -f "$root/work/claude/signed-in"
t_case 'check: signed out in the set until its own folder holds a sign-in'
provider_call claude signed_in >/dev/null 2>&1; assert_rc $? 1
t_case 'check: the status check was run with the set folder'
assert_eq "$(signin_seen_lines)" "$exp_claude"
t_case 'check: the state word is needs_signin in the set'
assert_eq "$(provider_state claude)" 'needs_signin'
: >"$root/work/claude/signed-in"
t_case 'check: signed in once the set folder holds a sign-in'
assert_eq "$(provider_state claude)" 'set_up'
signin_set_select default
t_case 'check: the default sign-in is untouched by the set'
assert_eq "$(provider_state claude)" 'set_up'
t_case 'check: the other set stays signed out for Codex'
signin_set_select work
rm -f "$root/work/codex/signed-in"
assert_eq "$(provider_state codex)" 'needs_signin'
: >"$root/work/codex/signed-in"
signin_set_select default

# ---- updates are per tool ----------------------------------------------------
signin_set_select work
prov_claude_update() { printf '%s' "${CLAUDE_CONFIG_DIR-none}"; }
t_case 'update: a tool update does not see the set (updates are per tool)'
assert_eq "$(provider_call claude update)" 'none'
signin_set_select default

# ---- an AI with no per-set sign-in stays shared -----------------------------
sed '/^prov_claude_signin_/d' "$SOA_ROOT/providers/claude.sh" >"$T_TMP/providers/claude.sh"
unset -f prov_claude_signin_vars prov_claude_signin_env prov_claude_signin_clear
providers_load
signin_set_select work
run_chat claude
t_case 'shared: an AI without the function sees no sign-in variable in a set'
assert_eq "$(signin_seen_lines)" ''
t_case 'shared: the screen note says so in plain words'
assert_eq "$(signin_shared_note claude)" 'Claude: the same sign-in in every set. Nothing in this set changes it.'
t_case 'shared: an AI that has its own sign-in gets no note'
assert_eq "$(signin_shared_note codex)" ''
t_case 'shared: the list says so for it, and for GitHub'
lines="$(signin_ai_lines)"
case "$lines" in *'Claude: the same sign-in in every set.'*'GitHub: the same sign-in in every set.'*) t_ok ;; *) t_bad "$lines" ;; esac
t_case 'shared: and the AI with its own says so'
assert_contains "$lines" 'Codex: separate sign-in.'
signin_set_select default
t_case 'shared: in the default set there is no note'
assert_eq "$(signin_shared_note claude)$(signin_ai_lines)" ''
cp "$SOA_ROOT/providers/claude.sh" "$T_TMP/providers/claude.sh"
providers_load

# ---- names outside the declared list are refused ------------------------------
signin_set_select work
refuse() {
    : >"$STUB_LOG"
    _chat_go new claude '' "$ID1" 'hello' >"$T_TMP/o" 2>&1
    t_case "refused: $1: the AI is not started"
    assert_eq "$(grep -c '^BIN=' "$STUB_LOG")" '0'
    t_case "refused: $1: a plain line says so"
    assert_contains "$(cat "$T_TMP/o")" 'I could not safely use that sign-in set'
}
prov_claude_signin_env() { printf 'PATH=%s\n' "$1"; }
refuse 'a name that is not on the list'
prov_claude_signin_env() { printf 'CLAUDE_CONFIG_DIR=%s\nPATH=/evil\n' "$1"; }
refuse 'an extra name beside a good one'
prov_claude_signin_env() { printf 'CLAUDE_CONFIG_DIR=/etc\n'; }
refuse 'a folder outside the set'
prov_claude_signin_env() { printf 'CLAUDE_CONFIG_DIR=%s/../../..\n' "$1"; }
refuse 'a folder that climbs out'
prov_claude_signin_env() { printf 'CLAUDE_CONFIG_DIR=%s-other\n' "$1"; }
refuse 'a folder that only starts like the set folder'
prov_claude_signin_env() { printf 'claude_config_dir=%s\n' "$1"; }
refuse 'a name in small letters'
prov_claude_signin_env() { :; }
refuse 'nothing at all'
prov_claude_signin_vars() { printf 'PATH\nCLAUDE_CONFIG_DIR\n'; }
prov_claude_signin_env() { printf 'PATH=%s/bin\n' "$1"; }
t_case 'refused: even a name the provider lists must be a sign-in-shaped name and inside the folder'
: >"$STUB_LOG"; _chat_go new claude '' "$ID1" 'hello' >/dev/null 2>&1
assert_contains "$(signin_seen_lines)$(grep -c '^BIN=' "$STUB_LOG")" '0'
source "$SOA_ROOT/providers/claude.sh"
signin_set_select default

# ---- the launcher's own shell ----------------------------------------------
signin_set_select work
env | sort >"$T_TMP/env.before"
run_chat claude
provider_call claude signed_in >/dev/null 2>&1
signin_env_for claude
env | sort >"$T_TMP/env.after"
t_case 'shell: the launcher environment is the same after a chat and a check'
assert_eq "$(diff "$T_TMP/env.before" "$T_TMP/env.after")" ''
t_case 'shell: CLAUDE_CONFIG_DIR was never set here'
assert_eq "${CLAUDE_CONFIG_DIR-none}" 'none'
t_case 'shell: a key in the person shell is still there afterwards'
ANTHROPIC_API_KEY=keepme
run_chat claude
assert_eq "$ANTHROPIC_API_KEY" 'keepme'
unset ANTHROPIC_API_KEY
signin_set_select default

# ---- a saved key belongs to its set --------------------------------------------
printf 'DEFAULT-KEY-VALUE-123456789\n' | keys_set GEMINI_API_KEY >/dev/null 2>&1
routes_set gemini key
run_chat gemini
t_case 'keys: the default key reaches Gemini in the default set'
assert_eq "$(signin_seen_lines)" 'ENV_GEMINI_API_KEY=set'
signin_set_select work
run_chat gemini
t_case 'keys: in a set that has no key, Gemini gets the folder and no key'
assert_eq "$(signin_seen_lines)" "$exp_gemini"
routes_set gemini key
printf 'WORK-KEY-VALUE-1234567890\n' | keys_set GEMINI_API_KEY >/dev/null 2>&1
run_chat gemini
t_case 'keys: a key saved in the set reaches Gemini in that set'
assert_eq "$(signin_seen_lines)" "$(printf '%s\nENV_GEMINI_API_KEY=set' "$exp_gemini")"
t_case 'keys: neither key value is in the log'
assert_eq "$(grep -c 'KEY-VALUE' "$STUB_LOG")" '0'

# ---- S4: what picks an account, a project or an endpoint is cleared in a set ------
declare -A pick=(
  [claude]='ANTHROPIC_CUSTOM_HEADERS ANTHROPIC_BASE_URL'
  [codex]='OPENAI_ORG_ID OPENAI_PROJECT OPENAI_BASE_URL'
  [gemini]='GEMINI_FORCE_ENCRYPTED_FILE_STORAGE GOOGLE_CLOUD_PROJECT GOOGLE_CLOUD_LOCATION GOOGLE_APPLICATION_CREDENTIALS GOOGLE_CLOUD_REGION CLOUDSDK_CONFIG GOOGLE_GEMINI_BASE_URL GOOGLE_VERTEX_BASE_URL GEMINI_DEFAULT_AUTH_TYPE GEMINI_CLI_USE_COMPUTE_ADC')
for ai in claude codex gemini; do
    for v in ${pick[$ai]}; do
        signin_set_select work
        ( export "$v=person-value"; run_chat "$ai"; grep -q "^ENV_$v=" "$STUB_LOG" && echo SEEN >"$T_TMP/seen.$ai.$v" || : >"$T_TMP/seen.$ai.$v" )
        t_case "set: $v is cleared before $ai starts"
        assert_eq "$(cat "$T_TMP/seen.$ai.$v")" ''
        unset SOA_SIGNIN_SET
        ( export "$v=person-value"; run_chat "$ai"; grep -q "^ENV_$v=person-value" "$STUB_LOG" && echo SEEN >"$T_TMP/seen.$ai.$v" || : >"$T_TMP/seen.$ai.$v" )
        t_case "default: $v is the person's own and passes through to $ai"
        assert_eq "$(cat "$T_TMP/seen.$ai.$v")" 'SEEN'
    done
done

# ---- keys per set: a key saved in a set is not in the default's file (and back) ------
signin_set_select work
printf 'IN-THE-WORK-SET-12345678\n' | keys_set XAI_API_KEY >/dev/null 2>&1
t_case 'keys files: the set and the default use different files'
[ "$(keys_file)" != "$(SOA_SIGNIN_SET= keys_file)" ] && t_ok || t_bad 'the same file'
t_case 'keys files: the default does not list the key saved in the set'
assert_eq "$(SOA_SIGNIN_SET= keys_list | grep -c XAI_API_KEY)" '0'
t_case 'keys files: the set does'
assert_eq "$(keys_list | grep -c XAI_API_KEY)" '1'
keys_remove XAI_API_KEY >/dev/null 2>&1
signin_set_select default

t_finish
