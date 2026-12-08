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
t_case 'account route: the sign-in is exactly the plain vendor sign-in, as on main'
: >"$STUB_LOG"; provider_call claude sign_in account >/dev/null 2>&1
assert_eq "$(grep '^ARG=' "$STUB_LOG" | tr '\n' ' ')" 'ARG=auth ARG=login '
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

# ---- Claude's own settings files are never read (scope decision, 8 Dec)
# Stand-ins that would break anything that opened them: files that name another
# sign-in method, one that cannot be read, one that is a folder, and shims
# for the tools a reader would use, which log what they are asked to open.
SHIMLOG="$T_TMP/shim.log"
# (resolved outside the sandbox bin folder, and the old entry is removed first,
# so a link there can never be written through)
REALPATH_="${PATH#"$T_TMP/bin:"}"
for tool in jq cat grep sed awk head python3; do
    real="$(PATH="$REALPATH_" command -v "$tool" 2>/dev/null)" || continue
    rm -f "$T_TMP/bin/$tool"
    printf '#!/usr/bin/env bash\nprintf "%%s %%s\\n" "%s" "$*" >>"$SHIMLOG"\nexec "%s" "$@"\n' "$tool" "$real" >"$T_TMP/bin/$tool"
    chmod +x "$T_TMP/bin/$tool"
done
hash -r; export SHIMLOG
settings_case() { # ROUTE
    reset; routes_set claude "$1"
    printf '{"apiKeyHelper":"/bin/h","env":{"ANTHROPIC_AUTH_TOKEN":"x","CLAUDE_CODE_USE_BEDROCK":"1"}}\n' >"$CLAUDE_USER/settings.json"
    printf '{"apiKeyHelper":"x"}\n' >"$T_TMP/proj/.claude/settings.json"
    printf 'not json {' >"$T_TMP/proj/.claude/settings.local.json"
    : >"$SHIMLOG"
}
for r in account key existing; do
    settings_case "$r"
    t_case "$r route: settings that name another sign-in method do not stop the command"
    out="$(build)"; rc=$?; build >/dev/null
    assert_eq "$rc:$out:$(joined "${SOA_CMD[@]}")" "0::$MAIN_CMD"
    t_case "$r route: no settings file was opened to build it"
    assert_not_contains "$(cat "$SHIMLOG")" 'settings'
    t_case "$r route: a second opinion command builds too"
    provider_call claude command second_opinion ask '' "$T_TMP/proj" '' - >/dev/null 2>&1; assert_rc $? 0
    t_case "$r route: an unreadable settings file does not stop it"
    chmod 000 "$CLAUDE_USER/settings.json" "$T_TMP/proj/.claude/settings.json"
    build >/dev/null; assert_rc $? 0
    chmod 600 "$CLAUDE_USER/settings.json" "$T_TMP/proj/.claude/settings.json"
    t_case "$r route: a settings path that is a folder does not stop it"
    rm -f "$CLAUDE_USER/settings.json"; mkdir "$CLAUDE_USER/settings.json"
    build >/dev/null; assert_rc $? 0
    rmdir "$CLAUDE_USER/settings.json"
done
for r in account key existing; do
    routes_set claude "$r"; : >"$SHIMLOG"; ANTHROPIC_API_KEY="$KEY" provider_call claude signed_in
    t_case "signed_in on the $r route opens no settings file"
    assert_not_contains "$(cat "$SHIMLOG")" 'settings'
done
printf '{"apiKeyHelper":"/bin/h"}\n' >"$CLAUDE_USER/settings.json"
for r in account key existing; do
    routes_set claude "$r"; : >"$SHIMLOG"
    printf '%s\n' "$KEY" | provider_call claude sign_in "$r" >/dev/null 2>&1; rc=$?
    t_case "sign_in on the $r route is not refused and opens no settings file"
    shimlog="$(<"$SHIMLOG")"
    case "$shimlog" in *settings*) opened=1 ;; *) opened=0 ;; esac
    assert_eq "$rc:$opened" '0:0'
done
for tool in jq cat grep sed awk head python3; do rm -f "$T_TMP/bin/$tool"; done
[ -n "$T_JQ" ] && ln -s "$T_JQ" "$T_TMP/bin/jq"; hash -r
rm -f "$CLAUDE_USER/settings.json" "$T_TMP/proj/.claude/"settings*.json

# ---- the limit is said once, in plain words, when account or key is chosen
LIMIT="If you have changed Claude's own settings to sign in a different way, those settings still apply. Choose 'Use what is already set up on this computer' if that is what you want."
reset
t_case 'account route: the limit is said once'
out="$(provider_call claude sign_in account 2>&1)"
assert_eq "$(printf '%s\n' "$out" | grep -cF "$LIMIT")" '1'
t_case 'key route: the limit is said once'
out="$(printf '%s\n' "$KEY" | provider_call claude sign_in key 2>&1)"
assert_eq "$(printf '%s\n' "$out" | grep -cF "$LIMIT")" '1'
keys_remove ANTHROPIC_API_KEY
t_case 'existing route: no limit sentence (nothing is changed on that route)'
assert_not_contains "$(provider_call claude sign_in existing 2>&1)" 'those settings still apply'

# ---- stripping: exactly the documented sign-in variables (code.claude.com/docs/en/authentication)
STRIP=(ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CODE_OAUTH_REFRESH_TOKEN CLAUDE_CODE_OAUTH_SCOPES CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY CLAUDE_CODE_USE_ANTHROPIC_AWS CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD CLAUDE_CODE_USE_MANTLE ANTHROPIC_PROFILE ANTHROPIC_FEDERATION_RULE_ID ANTHROPIC_ORGANIZATION_ID ANTHROPIC_IDENTITY_TOKEN_FILE ANTHROPIC_AWS_API_KEY AWS_BEARER_TOKEN_BEDROCK ANTHROPIC_FOUNDRY_API_KEY ANTHROPIC_FOUNDRY_AUTH_TOKEN)
t_case 'the ambient list is exactly the documented sign-in variables, nothing more'
assert_eq "$(provider_call claude ambient_key_env | sort | tr '\n' ' ')" "$(printf '%s\n' "${STRIP[@]}" | sort | tr '\n' ' ')"
probe() { env "$@" bash -c 'true'; }
child_has() { # VAR -> "set" or "unset" as the child sees it (route already chosen)
    keys_run_with claude bash -c "[ -n \"\${$1:-}\" ] && echo set || echo unset"
}
reset
for v in "${STRIP[@]}"; do
    routes_set claude account
    t_case "account route: $v is gone from the child"
    assert_eq "$(env "$v=x" bash -c 'source() { :; }; true' ; export "$v=x"; child_has "$v")" 'unset'
    routes_set claude key
    t_case "key route: $v is gone from the child (the saved key is the only one handed over)"
    got="$(export "$v=x"; child_has "$v")"
    [ "$v" = ANTHROPIC_API_KEY ] && assert_eq "$got" 'set' || assert_eq "$got" 'unset'
    routes_set claude existing
    t_case "existing route: $v is passed through"
    assert_eq "$(export "$v=x"; child_has "$v")" 'set'
    rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"
    t_case "no route: $v is passed through"
    assert_eq "$(export "$v=x"; child_has "$v")" 'set'
done
for r in account key existing none; do
    if [ "$r" = none ]; then rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"; else routes_set claude "$r"; fi
    t_case "$r route: an unrelated CLAUDE_CODE_USE_POWERSHELL_TOOL survives"
    assert_eq "$(export CLAUDE_CODE_USE_POWERSHELL_TOOL=1; child_has CLAUDE_CODE_USE_POWERSHELL_TOOL)" 'set'
done
rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"

# ---- the sign-in command and the status check run with the SAME environment as a chat
# A stand-in that logs which listed variables each of its runs can see.
cat >"$T_TMP/bin/claude" <<'EOS'
#!/usr/bin/env bash
case "${1:-}" in --version) echo 9.9.9; exit 0 ;; esac
seen=''
for v in $T_LISTED; do [ -n "${!v:-}" ] && seen+="$v "; done
echo "CMD=$* SEEN=$seen" >>"$STUB_LOG"
[ "${1:-} ${2:-}" = 'auth status' ] && exit "${STUB_STATUS_RC:-0}"
exit 0
EOS
chmod +x "$T_TMP/bin/claude"; hash -r
export T_LISTED="${STRIP[*]} CLAUDE_CODE_USE_POWERSHELL_TOOL"
all_set() { local v; for v in $T_LISTED; do export "$v=x"; done; }
run_all_set() ( all_set; "$@" )
seen_of() { grep "CMD=$1 " "$STUB_LOG" | sed 's/.*SEEN=//'; }
for r in account existing none; do
    reset; [ "$r" = none ] || routes_set claude "$r"; : >"$STUB_LOG"
    run_all_set provider_call claude sign_in account >/dev/null 2>&1
    run_all_set provider_call claude signed_in
    sin="$(seen_of 'auth login')"; sst="$(seen_of 'auth status')"
    if [ "$r" = account ]; then
        t_case "account route: the sign-in child sees none of the sign-in variables, only the unrelated one"
        assert_eq "$sin" 'CLAUDE_CODE_USE_POWERSHELL_TOOL '
        t_case "account route: the status check child sees none of them either"
        assert_eq "$sst" 'CLAUDE_CODE_USE_POWERSHELL_TOOL '
    else
        t_case "$r route: the sign-in child gets the environment untouched"
        assert_eq "$sin" "$T_LISTED "
        t_case "$r route: the status check child gets the environment untouched"
        [ "$r" = existing ] && assert_eq "$sst" '' || assert_eq "$sst" "$T_LISTED "
    fi
done
reset; routes_set claude key; : >"$STUB_LOG"
run_all_set provider_call claude signed_in
printf '%s\n' "$KEY" | provider_call claude sign_in key >/dev/null 2>&1
t_case 'key route: no tool child runs for the sign-in or the check (the key is kept by the launcher)'
assert_eq "$(grep -c CMD= "$STUB_LOG")" '0'
rm -f "$T_TMP/bin/claude"; hash -r
reset

# ---- wording that matches the vendor
t_case 'account line: no plan list, says it is a paid subscription'
acc="$(provider_call claude sign_in_methods | grep '^account|')"
assert_eq "${acc#*|*|}" 'uses your Claude subscription; Anthropic lists paid plans for this'

# ---- a shell function named claude (a wrapper) is honoured when no route or "existing" is recorded
# (exactly as before routes existed: no `exec`, which would bypass the function)
# shellcheck disable=SC2329
claude() { echo "FUNC claude $*" >>"$STUB_LOG"; return "${FUNC_RC:-0}"; }
export -f claude
for r in none existing; do
    reset; [ "$r" = none ] || routes_set claude "$r"
    for rc in 0 1; do
        : >"$STUB_LOG"
        FUNC_RC=$rc provider_call claude signed_in_plain; got=$?
        t_case "$r route, wrapper function: the plain status check uses the function (result $rc)"
        assert_eq "$got:$(grep -c 'FUNC claude auth status' "$STUB_LOG")" "$rc:1"
    done
done
reset
for rc in 0 1; do
    : >"$STUB_LOG"
    FUNC_RC=$rc provider_call claude signed_in; got=$?
    t_case "no route, wrapper function: signed_in makes the same call and gives the same result as before (result $rc)"
    assert_eq "$got:$(grep -c 'FUNC claude auth status' "$STUB_LOG")" "$rc:1"
done
routes_set claude existing; : >"$STUB_LOG"
provider_call claude sign_in account >/dev/null 2>&1 </dev/null
t_case "existing route, wrapper function: the sign-in command is the function too"
assert_contains "$(cat "$STUB_LOG")" 'FUNC claude auth login'
for r in none existing; do
    reset; [ "$r" = none ] || routes_set claude "$r"; : >"$STUB_LOG"
    provider_call claude sign_in >/dev/null 2>&1 </dev/null
    t_case "$r route, wrapper function: the plain sign-in is the function"
    assert_contains "$(cat "$STUB_LOG")" 'FUNC claude auth login'
done
unset -f claude
hash -r
reset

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
t_case 'nothing from the settings files reaches the trace either (they are never read)'
printf '{"env":{"ANTHROPIC_AUTH_TOKEN":"%s"}}\n' "$TSEC" >"$CLAUDE_USER/settings.json"
for r in key account existing; do
    routes_set claude "$r"
    traced provider_call claude command new ask '' "$T_TMP/proj" '' 'hi'
    [ "$(grep -cF -- "$TSEC" "$tr_out")" = 0 ] || t_bad "$r"
done
t_ok
rm -f "$CLAUDE_USER/settings.json"
t_case 'tracing is back on afterwards when it was on before'
case "$-" in *x*) t_bad 'still tracing' ;; *) t_ok ;; esac

t_finish
