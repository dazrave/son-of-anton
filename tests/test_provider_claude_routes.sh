#!/usr/bin/env bash
# Claude: the three ways to sign in (amendment A14). With NO route recorded,
# everything must behave exactly as before routes existed.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2119,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CODE_USE_BEDROCK \
    CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY ANTHROPIC_PROFILE ANTHROPIC_FEDERATION_RULE_ID
t_load

joined() { local IFS='|'; printf '%s' "$*"; }
KEY='sk-ant-TESTKEYONLYFORTHISTEST0123456789'
MAIN_CMD='claude|--permission-mode|default|--|hi'
CLAUDE_USER="$HOME/.claude"
mkdir -p "$CLAUDE_USER" "$T_TMP/proj/.claude"
reset() {
    rm -f "$XDG_CONFIG_HOME/son-of-anton/routes" "$XDG_CONFIG_HOME/son-of-anton/keys"
    rm -f "$CLAUDE_USER/settings.json" "$T_TMP/proj/.claude/"settings*.json
    unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN
    export STUB_CLAUDE_SIGNED_IN=1
}
build() { provider_call claude command new ask '' "$T_TMP/proj" '' 'hi' 2>&1; }

# ---- the three routes, in plain words
lines="$(provider_call claude sign_in_methods)"
t_case 'three routes are offered: account, key, existing'
assert_eq "$(printf '%s\n' "$lines" | cut -d'|' -f1 | tr '\n' ' ')" 'account key existing '
t_case 'every route is one line with a label and a note'
assert_eq "$(printf '%s\n' "$lines" | awk -F'|' 'NF == 3 && $2 != "" && $3 != ""' | wc -l)" '3'
t_case 'the key route says it costs money, by use'
assert_contains "$(printf '%s\n' "$lines" | grep '^key|')" 'billed'
t_case 'the account route names plans and does not promise a free account'
acc="$(printf '%s\n' "$lines" | grep '^account|')"
case "$acc" in *Pro*Max*) case "$acc" in *'does not'*free*|*'not list'*) t_ok ;; *) t_bad "[$acc]" ;; esac ;; *) t_bad "[$acc]" ;; esac
t_case 'the existing route has the standard wording'
assert_contains "$(printf '%s\n' "$lines" | grep '^existing|')" 'Use what is already set up on this computer'
t_case 'no jargon on the route lines'
case "$lines" in *CLI*|*env\ *|*token*|*API\ key*) t_bad "[$lines]" ;; *) t_ok ;; esac
t_case 'the key variable is ANTHROPIC_API_KEY (code.claude.com/docs/en/authentication)'
assert_eq "$(provider_call claude key_env)" 'ANTHROPIC_API_KEY'
amb="$(provider_call claude ambient_key_env | tr '\n' ' ')"
for v in ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY; do
    t_case "ambient variables include $v"
    assert_contains "$amb" "$v "
done

# ---- NO route recorded: exactly as before
reset
t_case 'no route: signed in follows claude auth status (in)'
provider_call claude signed_in; assert_rc $? 0
t_case 'no route: signed in follows claude auth status (out)'
STUB_CLAUDE_SIGNED_IN=0 provider_call claude signed_in; assert_rc $? 1
t_case 'no route: a key in the environment does not make a signed-out Claude signed in'
ANTHROPIC_API_KEY="$KEY" STUB_CLAUDE_SIGNED_IN=0 provider_call claude signed_in; assert_rc $? 1
t_case 'no route: a key in the environment does not change a signed-in answer'
ANTHROPIC_API_KEY="$KEY" provider_call claude signed_in; assert_rc $? 0
t_case 'no route: a saved key does not count either'
printf '%s\n' "$KEY" | keys_set ANTHROPIC_API_KEY >/dev/null 2>&1
STUB_CLAUDE_SIGNED_IN=0 provider_call claude signed_in; assert_rc $? 1
keys_remove ANTHROPIC_API_KEY
t_case 'no route: the command is exactly the one from before'
build >/dev/null; assert_eq "$(joined "${SOA_CMD[@]}")" "$MAIN_CMD"
t_case 'no route: still the same with settings that would compete (no refusal, no question)'
printf '{"apiKeyHelper":"x","env":{"ANTHROPIC_AUTH_TOKEN":"t"}}\n' >"$CLAUDE_USER/settings.json"
out="$(build)"; rc=$?; build >/dev/null
assert_eq "$rc:$out:$(joined "${SOA_CMD[@]}")" "0::$MAIN_CMD"
t_case 'no route: even an unreadable settings file is not looked at'
printf 'not json {' >"$CLAUDE_USER/settings.json"
build >/dev/null; assert_eq "$(joined "${SOA_CMD[@]}")" "$MAIN_CMD"
rm -f "$CLAUDE_USER/settings.json"
t_case 'no route: the environment is passed through untouched (key variables survive)'
out="$(ANTHROPIC_API_KEY=A ANTHROPIC_AUTH_TOKEN=B keys_run_with claude bash -c 'printf "%s|%s" "${ANTHROPIC_API_KEY:-}" "${ANTHROPIC_AUTH_TOKEN:-}"')"
assert_eq "$out" 'A|B'
t_case 'no route: sign_in without a method is the plain sign-in as before'
: >"$STUB_LOG"; provider_call claude sign_in >/dev/null 2>&1
assert_eq "$(grep -c '^ARG=' "$STUB_LOG"):$(grep '^ARG=' "$STUB_LOG" | tr '\n' ' ')" '2:ARG=auth ARG=login '

# ---- the account route follows Claude's own check
reset
routes_set claude account
t_case 'account route: signed in follows claude auth status (in)'
provider_call claude signed_in; assert_rc $? 0
t_case 'account route: signed in follows claude auth status (out)'
STUB_CLAUDE_SIGNED_IN=0 provider_call claude signed_in; assert_rc $? 1
t_case 'account route: a key in the environment does not count'
ANTHROPIC_API_KEY="$KEY" STUB_CLAUDE_SIGNED_IN=0 provider_call claude signed_in; assert_rc $? 1
t_case 'account route: the sign-in is the claude.ai one'
: >"$STUB_LOG"; provider_call claude sign_in account >/dev/null 2>&1
assert_eq "$(grep '^ARG=' "$STUB_LOG" | tr '\n' ' ')" 'ARG=auth ARG=login ARG=--claudeai '
t_case 'account route: a failed sign-in keeps its own status'
STUB_CHAT_RC=42 provider_call claude sign_in account >/dev/null 2>&1; assert_rc $? 42

# ---- the key route
reset
routes_set claude key
t_case 'key route: nothing set means not signed in (even if Claude itself is signed in)'
provider_call claude signed_in; assert_rc $? 1
t_case 'key route: a key in the environment counts, without asking Claude'
ANTHROPIC_API_KEY="$KEY" STUB_CLAUDE_SIGNED_IN=0 provider_call claude signed_in; assert_rc $? 0
t_case 'key route: a key that is too short does not count'
ANTHROPIC_API_KEY=short provider_call claude signed_in; assert_rc $? 1
t_case 'key route: a key with a space in it does not count'
ANTHROPIC_API_KEY="$KEY junk" provider_call claude signed_in; assert_rc $? 1
printf '%s\n' "$KEY" | keys_set ANTHROPIC_API_KEY >/dev/null 2>&1
t_case 'key route: a saved key counts'
STUB_CLAUDE_SIGNED_IN=0 provider_call claude signed_in; assert_rc $? 0
keys_remove ANTHROPIC_API_KEY
t_case 'key route: sign_in key saves under ANTHROPIC_API_KEY and never prints it'
out="$(printf '%s\n' "$KEY" | provider_call claude sign_in key 2>&1)"; rc=$?
assert_rc "$rc" 0
t_case 'key route: the saved value is right'
assert_eq "$(keys_get ANTHROPIC_API_KEY)" "$KEY"
t_case 'key route: the key is not on screen'
assert_not_contains "$out" "$KEY"
t_case 'key route: it says the key is billed by use and where to get one'
assert_contains "$out" 'Console'
t_case 'key route: it tells the person to approve the key when Claude asks'
assert_contains "$out" 'asks'
t_case 'key route: nothing claims it was verified'
case "$out" in *erified*|*orking*|*'signed in'*) t_bad "[$out]" ;; *) t_ok ;; esac
t_case 'key route: a key of the wrong shape is refused and the earlier key survives'
printf 'short\n' | provider_call claude sign_in key >/dev/null 2>&1; assert_rc $? 1
assert_eq "$(keys_get ANTHROPIC_API_KEY)" "$KEY"
t_case 'key route: the stub receives the key on start, in the environment only'
cat >"$T_TMP/bin/claude" <<'EOS'
#!/usr/bin/env bash
case "${1:-}" in --version) echo 9.9.9; exit 0 ;; esac
{
    echo "BIN=claude"
    for a in "$@"; do printf 'ARG=%s\n' "$a"; done
    for v in ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CODE_USE_BEDROCK; do
        [ -n "${!v:-}" ] && echo "ENVSET=$v"
    done
    echo "END"
} >>"$STUB_LOG"
exit 0
EOS
chmod +x "$T_TMP/bin/claude"; hash -r
: >"$STUB_LOG"
build >/dev/null && ANTHROPIC_AUTH_TOKEN=x CLAUDE_CODE_USE_BEDROCK=1 keys_run_with claude "${SOA_CMD[@]}"
log="$(t_stub_log)"
assert_contains "$log" 'ENVSET=ANTHROPIC_API_KEY'
t_case 'key route: the other key variables are stripped'
assert_not_contains "$log" 'ENVSET=ANTHROPIC_AUTH_TOKEN'
assert_not_contains "$log" 'ENVSET=CLAUDE_CODE_USE_BEDROCK'
t_case 'key route: the key is not in the logged arguments'
assert_not_contains "$log" "$KEY"
t_case 'account route: every key variable is stripped from the child'
routes_set claude account; : >"$STUB_LOG"
build >/dev/null && ANTHROPIC_API_KEY="$KEY" ANTHROPIC_AUTH_TOKEN=x CLAUDE_CODE_OAUTH_TOKEN=y CLAUDE_CODE_USE_BEDROCK=1 keys_run_with claude "${SOA_CMD[@]}"
assert_not_contains "$(t_stub_log)" 'ENVSET'
t_case 'existing route: the environment is passed through untouched'
routes_set claude existing; : >"$STUB_LOG"
build >/dev/null && ANTHROPIC_API_KEY="$KEY" ANTHROPIC_AUTH_TOKEN=x keys_run_with claude "${SOA_CMD[@]}"
assert_contains "$(t_stub_log)" 'ENVSET=ANTHROPIC_API_KEY'
rm -f "$T_TMP/bin/claude"; hash -r
keys_remove ANTHROPIC_API_KEY

# ---- existing route
reset
routes_set claude existing
t_case 'existing route: counts without verification, even when Claude says signed out'
STUB_CLAUDE_SIGNED_IN=0 provider_call claude signed_in; assert_rc $? 0
t_case 'existing route: sign_in existing succeeds and says it cannot check'
out="$(provider_call claude sign_in existing 2>&1)"; rc=$?
assert_rc "$rc" 0
t_case 'existing route: it uses what is already set up'
assert_contains "$out" 'already set up'
t_case 'an unknown method is refused'
provider_call claude sign_in nonsense >/dev/null 2>&1; assert_rc $? 1

# ---- refusing at start when Claude settings would override the chosen route
refused() { # ROUTE FILE-CONTENT [FILE]
    reset; routes_set claude "$1"; printf '%s\n' "$2" >"${3:-$CLAUDE_USER/settings.json}"
    out="$(build)"; rc=$?
}
t_case 'account route: an apiKeyHelper in user settings is refused'
refused account '{"apiKeyHelper":"/bin/helper"}'
assert_rc "$rc" 1
t_case 'and the message says what to do, plainly'
assert_contains "$out" 'settings'
t_case 'account route: an API key set in a settings env block is refused'
refused account '{"env":{"ANTHROPIC_API_KEY":"x"}}'; assert_rc "$rc" 1
t_case 'account route: an auth token in a settings env block is refused'
refused account '{"env":{"ANTHROPIC_AUTH_TOKEN":"x"}}'; assert_rc "$rc" 1
t_case 'account route: a cloud-provider switch in settings is refused'
refused account '{"env":{"CLAUDE_CODE_USE_BEDROCK":"1"}}'; assert_rc "$rc" 1
t_case 'account route: a long-lived token in settings is refused'
refused account '{"env":{"CLAUDE_CODE_OAUTH_TOKEN":"x"}}'; assert_rc "$rc" 1
t_case 'account route: the project settings file is looked at'
refused account '{"apiKeyHelper":"x"}' "$T_TMP/proj/.claude/settings.json"; assert_rc "$rc" 1
t_case 'account route: the project local settings file is looked at'
refused account '{"apiKeyHelper":"x"}' "$T_TMP/proj/.claude/settings.local.json"; assert_rc "$rc" 1
t_case 'account route: settings that cannot be read as JSON are refused, never guessed'
refused account 'not json {'; assert_rc "$rc" 1
t_case 'account route: settings with a comment are refused'
refused account '// c
{}'; assert_rc "$rc" 1
t_case 'account route: harmless settings pass'
refused account '{"model":"sonnet","env":{"FOO":"1"}}'; assert_rc "$rc" 0
t_case 'account route: an empty settings file passes'
reset; routes_set claude account; : >"$CLAUDE_USER/settings.json"; build >/dev/null; assert_rc $? 0
t_case 'account route: CLAUDE_CONFIG_DIR moves the user settings that are read'
reset; routes_set claude account; mkdir -p "$T_TMP/cfg"; printf '{"apiKeyHelper":"x"}\n' >"$T_TMP/cfg/settings.json"
CLAUDE_CONFIG_DIR="$T_TMP/cfg" build >/dev/null; assert_rc $? 1
t_case 'key route: an apiKeyHelper ranks below the key and is allowed'
refused key '{"apiKeyHelper":"x"}'; assert_rc "$rc" 0
t_case 'key route: an auth token in a settings env block ranks above the key and is refused'
refused key '{"env":{"ANTHROPIC_AUTH_TOKEN":"x"}}'; assert_rc "$rc" 1
t_case 'key route: a different API key in a settings env block is refused'
refused key '{"env":{"ANTHROPIC_API_KEY":"x"}}'; assert_rc "$rc" 1
t_case 'key route: a cloud-provider switch is refused'
refused key '{"env":{"CLAUDE_CODE_USE_VERTEX":"1"}}'; assert_rc "$rc" 1
t_case 'key route: broken settings are refused'
refused key '{'; assert_rc "$rc" 1
t_case 'existing route: nothing is looked at, a helper is fine'
refused existing '{"apiKeyHelper":"x"}'; assert_rc "$rc" 0
t_case 'a refusal leaves no command behind'
refused account '{"apiKeyHelper":"x"}'; assert_eq "${SOA_CMD_AI:-}" ''
t_case 'without jq a route that needs settings checked is refused, not guessed'
reset; routes_set claude account; printf '{}\n' >"$CLAUDE_USER/settings.json"
(t_only_stubs claude nojq; build >/dev/null); assert_rc $? 1
t_case 'sign_in key is refused while settings would override it, and saves nothing'
refused key '{"env":{"ANTHROPIC_AUTH_TOKEN":"x"}}'
out="$(printf '%s\n' "$KEY" | provider_call claude sign_in key 2>&1)"; rc=$?
assert_rc "$rc" 1
keys_get ANTHROPIC_API_KEY >/dev/null; assert_rc $? 1
t_case 'sign_in account is refused while a helper would override it'
refused account '{"apiKeyHelper":"x"}'
: >"$STUB_LOG"; provider_call claude sign_in account >/dev/null 2>&1; assert_rc $? 1
t_case 'and the sign-in was not started'
assert_eq "$(t_stub_log)" ''

# ---- tracing never shows a key, on every route
reset
TSEC='sk-ant-TRACESECRETaaaaaaaaaaaaaaaa'
tr_out="$T_TMP/ktrace"
traced() { : >"$tr_out"; exec 9>"$tr_out"; BASH_XTRACEFD=9; set -x; "$@" >/dev/null 2>&1; set +x; exec 9>&-; unset BASH_XTRACEFD; }
printf '%s\n' "$TSEC" | keys_set ANTHROPIC_API_KEY >/dev/null 2>&1
for r in key account existing; do
    routes_set claude "$r"
    t_case "signed_in on the $r route leaves the secret out of the trace"
    ANTHROPIC_API_KEY="$TSEC" traced provider_call claude signed_in
    assert_eq "$(grep -cF -- "$TSEC" "$tr_out")" '0'
done
routes_set claude key
t_case 'the start check leaves the secret out of the trace too'
ANTHROPIC_API_KEY="$TSEC" traced provider_call claude command new ask '' "$T_TMP/proj" '' 'hi'
assert_eq "$(grep -cF -- "$TSEC" "$tr_out")" '0'
t_case 'sign_in key leaves the typed key out of the trace'
printf '%s\n' "$TSEC" >"$T_TMP/keyfile"
: >"$tr_out"; exec 9>"$tr_out"; BASH_XTRACEFD=9; set -x
provider_call claude sign_in key <"$T_TMP/keyfile" >/dev/null 2>&1
set +x; exec 9>&-; unset BASH_XTRACEFD
assert_eq "$(grep -cF -- "$TSEC" "$tr_out")" '0'
t_case 'tracing is back on afterwards when it was on before'
case "$-" in *x*) t_bad 'still tracing' ;; *) t_ok ;; esac

t_finish
