#!/usr/bin/env bash
# Integration: saved keys and sign-in routes reach the AI through the REAL
# menu and session path (lib/sessions.sh -> keys_run_with), never by calling a
# helper directly. Stub AIs only; nothing real is started.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
cp "$SOA_ROOT"/providers/*.sh "$T_TMP/providers/"
mkdir -p "$HOME/.config/son-of-anton" "$HOME/Work/brain"
printf 'SETUP_DONE=yes\n' >"$HOME/.config/son-of-anton/config"

KEY='AIzaSyTESTKEYONLYFORTHISTEST0123456'
XKEY='xai-TESTKEYONLYFORTHISTEST0123456789'

# Stub AIs that report which key variables they can see (the names, never a
# value). They live in this test's own folder, ahead of the shared stubs.
mkstub() {
    local name="$1" path="$T_TMP/bin/$1"
    cat >"$path" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version|-v) echo 9.9.9; exit 0 ;; esac
{
    echo "BIN=$name"
    for a in "\$@"; do printf 'ARG=%s\n' "\$a"; done
    [ -n "\${GEMINI_API_KEY:-}" ] && echo "ENVSET=GEMINI_API_KEY"
    [ -n "\${XAI_API_KEY:-}" ] && echo "ENVSET=XAI_API_KEY"
    [ -n "\${GOOGLE_API_KEY:-}" ] && echo "ENVSET=GOOGLE_API_KEY"
    echo "END"
} >>"\$STUB_LOG"
exit 0
EOS
    chmod +x "$path"
}

# Only the named stub AIs are on PATH.
only() {
    t_only_stubs
    rm -f "$T_TMP/bin/gemini" "$T_TMP/bin/agy" "$T_TMP/bin/grok"
    local n
    for n in "$@"; do mkstub "$n"; done
}

reset() {
    rm -rf "$HOME/.config/son-of-anton/keys" "$HOME/.config/son-of-anton/routes" \
        "$HOME/.local/state" "$HOME/.gemini"
    : >"$STUB_LOG"
    unset GEMINI_API_KEY XAI_API_KEY GOOGLE_API_KEY
}
save_key() { printf '%s\n' "$2" | keys_set "$1" >/dev/null 2>&1; }

# Nothing the person typed or saved may leak anywhere readable.
no_leak() {
    local secret="$1" hits
    hits="$(grep -rl --binary-files=text -F "$secret" "$HOME/Work" "$HOME/.local/state" "$STUB_LOG" 2>/dev/null)"
    assert_eq "$hits" ''
}

t_load
ui_init

# ---- Gemini on the key route -------------------------------------------
only gemini
reset
routes_set gemini key
save_key GEMINI_API_KEY "$KEY"
t_run_keys '1\n\nx0'
t_case 'new chat: a saved Gemini key on the key route is delivered'
assert_contains "$(t_stub_log)" 'ENVSET=GEMINI_API_KEY'
t_case 'new chat: the key value is not on screen'
assert_not_contains "$T_OUT" "$KEY"
t_case 'new chat: the key is not in argv, history or the brain'
no_leak "$KEY"
t_case 'new chat: the key is not in the history file'
assert_eq "$(grep -cF "$KEY" "$HOME/.local/state/son-of-anton/history.tsv" 2>/dev/null)" '0'

# ---- account route -------------------------------------------------------
reset
mkdir -p "$HOME/.gemini"
printf '{"refresh_token":"not-a-real-token-for-tests"}\n' >"$HOME/.gemini/oauth_creds.json"
routes_set gemini account
save_key GEMINI_API_KEY "$KEY"
GEMINI_API_KEY="$KEY" GOOGLE_API_KEY="$KEY" t_run_keys '1\n\nx0'
t_case 'account route: the chat did start'
assert_contains "$(t_stub_log)" 'BIN=gemini'
t_case 'account route: no key is delivered, saved or from the shell'
assert_not_contains "$(t_stub_log)" 'ENVSET='
t_case 'account route: the key is not on screen'
assert_not_contains "$T_OUT" "$KEY"

# ---- another AI's key is never delivered ---------------------------------
only grok
reset
routes_set gemini key
save_key GEMINI_API_KEY "$KEY"
routes_set grok key
save_key XAI_API_KEY "$XKEY"
t_run_keys '1\n\nx0'
t_case 'another AI: Grok gets its own key'
assert_contains "$(t_stub_log)" 'ENVSET=XAI_API_KEY'
t_case 'another AI: Grok never gets the Gemini key'
assert_not_contains "$(t_stub_log)" 'ENVSET=GEMINI_API_KEY'
t_case 'another AI: neither value is on screen'
case "$T_OUT" in *"$KEY"*|*"$XKEY"*) t_bad 'a key was printed' ;; *) t_ok ;; esac

# ---- no key --------------------------------------------------------------
only gemini
reset
routes_set gemini existing
t_run_keys '1\n\nx0'
t_case 'no key: the chat starts with nothing delivered'
assert_contains "$(t_stub_log)" 'BIN=gemini'
t_case 'no key: no key variable is set'
assert_not_contains "$(t_stub_log)" 'ENVSET='
t_case 'no key: no key is mentioned on screen'
assert_not_contains "$T_OUT" 'API_KEY'

# ---- Antigravity: the id is antigravity, never the program name agy -------
only agy
reset
routes_set antigravity key
save_key GEMINI_API_KEY "$KEY"
config_set CAREFUL go
t_run_keys '1\n\nx0'
t_case 'Antigravity: its saved key is delivered (id antigravity, not agy)'
assert_contains "$(t_stub_log)" 'ENVSET=GEMINI_API_KEY'
t_case 'Antigravity: the program that ran is agy'
assert_contains "$(t_stub_log)" 'BIN=agy'
t_case 'Antigravity: the key is not leaked'
no_leak "$KEY"
config_set CAREFUL ask

# Project chat and Pair up build their command in lib/projects.sh and
# lib/pair.sh; the id must still be antigravity when keys_run_with is called.
mkdir -p "$HOME/Work/brain/projects/site" "$HOME/Work/siteproj"
printf 'name: Site\nrepo: x\nsummary: The site\nstatus: active\n\n# Site\n' >"$HOME/Work/brain/projects/site/README.md"
git -C "$HOME/Work/siteproj" init -q -b main
_project_record site "$HOME/Work/siteproj"
only agy
reset
config_set CAREFUL go
routes_set antigravity key
save_key GEMINI_API_KEY "$KEY"
t_run_keys '41\n\n\n0'
t_case 'Antigravity project chat: its saved key is delivered to agy'
assert_contains "$(t_stub_log)" 'BIN=agy'
assert_contains "$(t_stub_log)" 'ENVSET=GEMINI_API_KEY'
t_case 'Antigravity project chat: the key is not leaked'
no_leak "$KEY"
only agy codex
: >"$STUB_LOG"
t_run_keys '5111y\n0'
t_case 'Antigravity pair up: its saved key is delivered to agy'
assert_contains "$(t_stub_log)" 'BIN=agy'
assert_contains "$(t_stub_log)" 'ENVSET=GEMINI_API_KEY'
t_case 'Antigravity pair up: the key is not leaked'
no_leak "$KEY"
config_set CAREFUL ask

# ---- second opinion ------------------------------------------------------
only gemini
# A realistic Codex: answers login status and the add-on list, and only an
# `exec` run is logged (with the key variables it can see) and prints an answer.
cat >"$T_TMP/bin/codex" <<'EOS'
#!/usr/bin/env bash
case "${1:-}" in
    --version) echo 'codex-cli 9.9.9'; exit 0 ;;
    login) echo 'Logged in using ChatGPT'; exit 0 ;;
    mcp) [ "${2:-}" = list ] && [ "${3:-}" = --json ] && { echo '[]'; exit 0; }; exit 2 ;;
esac
{
    echo "BIN=codex"
    for a in "$@"; do printf 'ARG=%s\n' "$a"; done
    [ -n "${GEMINI_API_KEY:-}" ] && echo "ENVSET=GEMINI_API_KEY"
    [ -n "${XAI_API_KEY:-}" ] && echo "ENVSET=XAI_API_KEY"
    echo "END"
} >>"$STUB_LOG"
cat >/dev/null
echo 'SECOND AI ANSWER'
exit 0
EOS
chmod +x "$T_TMP/bin/codex"
reset
routes_set gemini key
save_key GEMINI_API_KEY "$KEY"
printf 'a question\n' >"$T_TMP/q.md"
out="$(soa_opinion_main --ai codex --ask "$T_TMP/q.md" 2>&1 </dev/null)"; rc=$?
t_case 'second opinion: the command finished well'
assert_rc "$rc" 0
t_case 'second opinion: Codex was really run with exec'
assert_contains "$(t_stub_log)" 'ARG=exec'
t_case 'second opinion: the answer was shown'
assert_contains "$out" 'SECOND AI ANSWER'
t_case 'second opinion: the answer was saved in the brain'
assert_contains "$(cat "$HOME/Work/brain/handoff/OPINION-brain.md" 2>/dev/null)" 'SECOND AI ANSWER'
t_case 'second opinion: another AI key is never delivered'
assert_not_contains "$(t_stub_log)" 'ENVSET='
t_case 'second opinion: the key is not on screen or in argv'
case "$out" in *"$KEY"*) t_bad 'key printed' ;; *) no_leak "$KEY" ;; esac
: >"$STUB_LOG"
out="$(soa_opinion_main --ai gemini --ask "$T_TMP/q.md" 2>&1 </dev/null)"; rc=$?
t_case 'second opinion: an AI that cannot give one is refused and never started'
[ "$rc" -ne 0 ] && assert_eq "$(t_stub_log)" '' || t_bad "rc $rc"

# ---- second opinion from BOTH core AIs on ALL routes ------------------------
# Real `soa_opinion_main`: the opinion really runs (-p / exec logged, exit 0, the
# answer shown and saved) and the child sees the right environment for the route.
# Claude keeps its key in the launcher (ANTHROPIC_API_KEY); Codex keeps its own
# (nothing is handed over, the shell variables are removed). The stubs report
# variable NAMES, and whether the key is the saved one, never a value.
CKEY='sk-ant-TESTKEYONLYFORTHISTEST0123456789'
SHELLKEY='sk-ant-SHELLKEYONLYFORTHISTEST0123456789'
printf '%s' "$CKEY" >"$T_TMP/expected.key"
cat >"$T_TMP/bin/claude" <<'EOS'
#!/usr/bin/env bash
case "${1:-}" in
    --version) echo '9.9.9 (Claude Code)'; exit 0 ;;
    auth) [ "${2:-}" = status ] && exit 0 ;;
esac
{
    echo "BIN=claude"
    for a in "$@"; do printf 'ARG=%s\n' "$a"; done
    for v in ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CODE_USE_BEDROCK \
             CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY ANTHROPIC_PROFILE ANTHROPIC_FEDERATION_RULE_ID \
             ANTHROPIC_ORGANIZATION_ID ANTHROPIC_IDENTITY_TOKEN_FILE CLAUDE_CODE_OAUTH_REFRESH_TOKEN \
             CLAUDE_CODE_OAUTH_SCOPES CLAUDE_CODE_USE_ANTHROPIC_AWS CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD \
             CLAUDE_CODE_USE_MANTLE ANTHROPIC_AWS_API_KEY AWS_BEARER_TOKEN_BEDROCK ANTHROPIC_FOUNDRY_API_KEY \
             ANTHROPIC_FOUNDRY_AUTH_TOKEN CLAUDE_CODE_USE_POWERSHELL_TOOL; do
        [ -n "${!v:-}" ] && echo "ENVSET=$v"
    done
    [ "${ANTHROPIC_API_KEY:-}" = "$(cat "$T_TMP_KEYFILE")" ] && echo "KEYIS=saved"
    echo "END"
} >>"$STUB_LOG"
cat >/dev/null
echo 'CLAUDE SECOND ANSWER'
exit 0
EOS
cat >"$T_TMP/bin/codex" <<'EOS'
#!/usr/bin/env bash
case "${1:-}" in
    --version) echo 'codex-cli 9.9.9'; exit 0 ;;
    login) exit 0 ;;
    mcp) [ "${2:-}" = list ] && [ "${3:-}" = --json ] && { echo '[]'; exit 0; }; exit 2 ;;
esac
{
    echo "BIN=codex"
    for a in "$@"; do printf 'ARG=%s\n' "$a"; done
    for v in OPENAI_API_KEY CODEX_API_KEY CODEX_ACCESS_TOKEN OPENAI_FEDERATION_RULE_ID \
             OPENAI_IDENTITY_TOKEN_FILE OPENAI_WORKLOAD_IDENTITY_CONTEXT CODEX_UNRELATED_NOTE; do
        [ -n "${!v:-}" ] && echo "ENVSET=$v"
    done
    echo "END"
} >>"$STUB_LOG"
cat >/dev/null
echo 'CODEX SECOND ANSWER'
exit 0
EOS
chmod +x "$T_TMP/bin/claude" "$T_TMP/bin/codex"; hash -r
export T_TMP_KEYFILE="$T_TMP/expected.key"
printf 'a question\n' >"$T_TMP/q.md"
CLAUDE_VARS=(ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CODE_OAUTH_REFRESH_TOKEN CLAUDE_CODE_OAUTH_SCOPES CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY CLAUDE_CODE_USE_ANTHROPIC_AWS CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD CLAUDE_CODE_USE_MANTLE ANTHROPIC_PROFILE ANTHROPIC_FEDERATION_RULE_ID ANTHROPIC_ORGANIZATION_ID ANTHROPIC_IDENTITY_TOKEN_FILE ANTHROPIC_AWS_API_KEY AWS_BEARER_TOKEN_BEDROCK ANTHROPIC_FOUNDRY_API_KEY ANTHROPIC_FOUNDRY_AUTH_TOKEN)
CODEX_VARS=(OPENAI_API_KEY CODEX_API_KEY CODEX_ACCESS_TOKEN OPENAI_FEDERATION_RULE_ID OPENAI_IDENTITY_TOKEN_FILE)

run_opinion() { # AI -> sets out, rc; every sign-in variable and an unrelated one are set in the shell
    local ai="$1"
    rm -f "$HOME/Work/brain/handoff/OPINION-brain.md"; : >"$STUB_LOG"
    out="$(
        if [ "$ai" = claude ]; then
            export ANTHROPIC_API_KEY="$SHELLKEY" ANTHROPIC_AUTH_TOKEN=x CLAUDE_CODE_OAUTH_TOKEN=x CLAUDE_CODE_USE_BEDROCK=1 \
                CLAUDE_CODE_USE_VERTEX=1 CLAUDE_CODE_USE_FOUNDRY=1 ANTHROPIC_PROFILE=x ANTHROPIC_FEDERATION_RULE_ID=x \
                ANTHROPIC_ORGANIZATION_ID=x ANTHROPIC_IDENTITY_TOKEN_FILE=/x CLAUDE_CODE_USE_POWERSHELL_TOOL=1 \
                CLAUDE_CODE_OAUTH_REFRESH_TOKEN=x CLAUDE_CODE_OAUTH_SCOPES=x CLAUDE_CODE_USE_ANTHROPIC_AWS=1 \
                CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD=1 CLAUDE_CODE_USE_MANTLE=1 ANTHROPIC_AWS_API_KEY=x \
                AWS_BEARER_TOKEN_BEDROCK=x ANTHROPIC_FOUNDRY_API_KEY=x ANTHROPIC_FOUNDRY_AUTH_TOKEN=x
        else
            export OPENAI_API_KEY="$SHELLKEY" CODEX_API_KEY=x CODEX_ACCESS_TOKEN=x OPENAI_FEDERATION_RULE_ID=x \
                OPENAI_IDENTITY_TOKEN_FILE=/x OPENAI_WORKLOAD_IDENTITY_CONTEXT=x CODEX_UNRELATED_NOTE=1
        fi
        soa_opinion_main --ai "$ai" --ask "$T_TMP/q.md" 2>&1 </dev/null
    )"; rc=$?
}
for ai in claude codex; do
    for route in none account key existing; do
        reset
        if [ "$route" = none ]; then rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"; else routes_set "$ai" "$route"; fi
        [ "$ai/$route" = claude/key ] && save_key ANTHROPIC_API_KEY "$CKEY"
        run_opinion "$ai"
        log="$(t_stub_log)"
        up="$(printf '%s' "$ai" | tr '[:lower:]' '[:upper:]')"
        flag=ARG=exec; [ "$ai" = claude ] && flag=ARG=-p
        t_case "second opinion, $ai, $route route: it really ran ($flag logged) and exited 0"
        [ "$rc" = 0 ] && assert_contains "$log" "$flag" || t_bad "rc $rc: $out"
        t_case "second opinion, $ai, $route route: the answer was shown and saved in the brain"
        assert_contains "$out" "$up SECOND ANSWER"
        assert_contains "$(cat "$HOME/Work/brain/handoff/OPINION-brain.md" 2>/dev/null)" "$up SECOND ANSWER"
        # which sign-in variables the child must see
        if [ "$ai" = claude ]; then vars=("${CLAUDE_VARS[@]}"); else vars=("${CODEX_VARS[@]}"); fi
        for v in "${vars[@]}"; do
            [ -n "$v" ] || continue
            case "$route" in
                none|existing) want=yes ;;
                key) want=no; [ "$ai/$v" = claude/ANTHROPIC_API_KEY ] && want=yes ;;
                account) want=no ;;
            esac
            t_case "second opinion, $ai, $route route: $v is $([ "$want" = yes ] && echo passed through || echo removed)"
            case "$log" in *"ENVSET=$v"*) got=yes ;; *) got=no ;; esac
            assert_eq "$got" "$want"
        done
        t_case "second opinion, $ai, $route route: an unrelated variable always survives"
        if [ "$ai" = claude ]; then assert_contains "$log" 'ENVSET=CLAUDE_CODE_USE_POWERSHELL_TOOL'; else assert_contains "$log" 'ENVSET=CODEX_UNRELATED_NOTE'; assert_contains "$log" 'ENVSET=OPENAI_WORKLOAD_IDENTITY_CONTEXT'; fi
        if [ "$ai/$route" = claude/key ]; then
            t_case 'second opinion, claude, key route: the key it sees is the SAVED one, not the shell one'
            assert_contains "$log" 'KEYIS=saved'
        fi
        t_case "second opinion, $ai, $route route: no key is on screen, in argv, logs, history or the brain"
        case "$out" in *"$CKEY"*|*"$SHELLKEY"*) t_bad 'key printed' ;; *) no_leak "$CKEY"; ;; esac
    done
done
rm -f "$T_TMP/bin/claude" "$T_TMP/bin/codex"; hash -r

# ---- Remove a saved key, from Settings ------------------------------------
only gemini
reset
routes_set gemini key
save_key GEMINI_API_KEY "$KEY"
t_run_keys 's91y00'
t_case 'settings: Remove a saved key is shown'
assert_contains "$T_OUT" 'Remove a saved key'
t_case 'settings: the saved key is named by AI, not by value'
assert_contains "$T_OUT" 'Key for Antigravity, Gemini'
t_case 'settings: removing asks and reports'
assert_contains "$T_OUT" 'The key was removed.'
t_case 'settings: the key is really gone'
assert_eq "$(keys_list)" ''
t_case 'settings: the value is never shown'
assert_not_contains "$T_OUT" "$KEY"
reset
routes_set gemini existing
t_run_keys 's900'
t_case 'settings: with no saved key it says so plainly'
assert_contains "$T_OUT" 'no saved key'

t_case 'settings: an empty store prints exactly one line about it'
assert_eq "$(printf '%s\n' "$T_OUT" | grep -ci 'no saved key')" '1'
only gemini
reset
routes_set gemini key
save_key GEMINI_API_KEY "$KEY"
t_run_keys 's9000'
t_case 'settings: backing out leaves the key saved'
assert_eq "$(keys_list)" 'GEMINI_API_KEY'
t_case 'settings: backing out prints no "no saved key" line'
assert_not_contains "$T_OUT" 'no saved key'
t_run_keys 's91n000'
t_case 'settings: saying no to removing leaves the key and prints no "no saved key" line'
[ "$(keys_list)" = GEMINI_API_KEY ] && assert_not_contains "$T_OUT" 'no saved key' || t_bad 'key gone'

t_finish
