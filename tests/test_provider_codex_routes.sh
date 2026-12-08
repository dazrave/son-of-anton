#!/usr/bin/env bash
# Codex: the three ways to sign in (amendment A14). With NO route recorded,
# everything must behave exactly as before routes existed. A key is stored by
# Codex itself (`codex login --with-api-key`, key on standard input).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2119,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset OPENAI_API_KEY CODEX_API_KEY CODEX_HOME
t_load
ui_init

joined() { local IFS='|'; printf '%s' "$*"; }
KEY='sk-TESTKEYONLYFORTHISTEST0123456789'
CODEX_DIR="$HOME/.codex"
mkdir -p "$CODEX_DIR" "$T_TMP/proj"
MAIN_CMD="codex|--sandbox|read-only|--ask-for-approval|on-request|-c|approvals_reviewer=\"user\"|--cd|$T_TMP/proj|--|hi"
reset() {
    rm -f "$XDG_CONFIG_HOME/son-of-anton/routes" "$XDG_CONFIG_HOME/son-of-anton/keys" "$CODEX_DIR/config.toml"
    unset OPENAI_API_KEY CODEX_API_KEY
    export STUB_CODEX_SIGNED_IN=1
    : >"$STUB_LOG"; rm -f "$T_TMP/stdin.seen"
}
build() { provider_call codex command new ask '' "$T_TMP/proj" '' 'hi' 2>&1; }

# A Codex that records what login --with-api-key was given on standard input
# (in a file only this test reads), and the key variables it can see on a run.
mkcodex() {
    cat >"$T_TMP/bin/codex" <<'EOS'
#!/usr/bin/env bash
case "${1:-}" in
    --version) echo 'codex-cli 9.9.9'; exit 0 ;;
    login)
        case "${2:-}" in
            status) [ "${STUB_CODEX_SIGNED_IN:-1}" = 1 ] && { echo 'Logged in'; exit 0; }; exit 1 ;;
            --with-api-key) cat >"$STUB_STDIN"; echo "LOGIN $*" >>"$STUB_LOG"; exit "${STUB_STORE_RC:-0}" ;;
        esac ;;
    mcp) echo '[]'; exit 0 ;;
esac
{
    echo "BIN=codex"
    for a in "$@"; do printf 'ARG=%s\n' "$a"; done
    for v in OPENAI_API_KEY CODEX_API_KEY; do [ -n "${!v:-}" ] && echo "ENVSET=$v"; done
    echo "END"
} >>"$STUB_LOG"
exit "${STUB_CHAT_RC:-0}"
EOS
    chmod +x "$T_TMP/bin/codex"; hash -r
    export STUB_STDIN="$T_TMP/stdin.seen"
}

# ---- the three routes, in plain words
lines="$(provider_call codex sign_in_methods)"
t_case 'three routes are offered: account, key, existing'
assert_eq "$(printf '%s\n' "$lines" | cut -d'|' -f1 | tr '\n' ' ')" 'account key existing '
t_case 'every route is one line with a label and a note'
assert_eq "$(printf '%s\n' "$lines" | awk -F'|' 'NF == 3 && $2 != "" && $3 != ""' | wc -l)" '3'
t_case 'the key route says it costs money, by use'
assert_contains "$(printf '%s\n' "$lines" | grep '^key|')" 'billed'
t_case 'account line: no plan list and no claim about a free plan being unknown'
acc="$(printf '%s\n' "$lines" | grep '^account|')"
assert_eq "${acc#*|*|}" 'uses your ChatGPT plan; how much you can use depends on the plan'
t_case 'the existing route has the standard wording'
assert_contains "$(printf '%s\n' "$lines" | grep '^existing|')" 'Use what is already set up on this computer'
t_case 'no jargon on the route lines'
case "$lines" in *CLI*|*env\ *|*token*|*API\ key*) t_bad "[$lines]" ;; *) t_ok ;; esac
t_case 'Codex keeps its own key, so no key variable is handed over'
provider_has codex key_env; assert_rc $? 1
amb="$(provider_call codex ambient_key_env | tr '\n' ' ')"
STRIP=(OPENAI_API_KEY CODEX_API_KEY CODEX_ACCESS_TOKEN OPENAI_FEDERATION_RULE_ID OPENAI_IDENTITY_TOKEN_FILE)
t_case 'the ambient list is exactly the documented sign-in variables, nothing more'
assert_eq "$(provider_call codex ambient_key_env | sort | tr '\n' ' ')" "$(printf '%s\n' "${STRIP[@]}" | sort | tr '\n' ' ')"

# ---- NO route recorded: exactly as before
reset
t_case 'no route: signed in follows codex login status (in)'
provider_call codex signed_in; assert_rc $? 0
t_case 'no route: signed in follows codex login status (out)'
STUB_CODEX_SIGNED_IN=0 provider_call codex signed_in; assert_rc $? 1
t_case 'no route: a key variable in the environment does not make a signed-out Codex signed in'
OPENAI_API_KEY="$KEY" STUB_CODEX_SIGNED_IN=0 provider_call codex signed_in; assert_rc $? 1
t_case 'no route: a key variable does not change a signed-in answer'
OPENAI_API_KEY="$KEY" provider_call codex signed_in; assert_rc $? 0
t_case 'no route: the command is exactly the one from before'
build >/dev/null; assert_eq "$(joined "${SOA_CMD[@]}")" "$MAIN_CMD"
t_case 'no route: a config that forces a login type is not looked at, nothing is refused'
printf 'forced_login_method = "api"\n' >"$CODEX_DIR/config.toml"
out="$(build)"; rc=$?; build >/dev/null
assert_eq "$rc:$out:$(joined "${SOA_CMD[@]}")" "0::$MAIN_CMD"
t_case 'no route: even an unreadable config is not looked at'
printf 'forced_login_method = \n' >"$CODEX_DIR/config.toml"
build >/dev/null; assert_eq "$(joined "${SOA_CMD[@]}")" "$MAIN_CMD"
rm -f "$CODEX_DIR/config.toml"
t_case 'no route: the environment is passed through untouched'
out="$(OPENAI_API_KEY=A CODEX_API_KEY=B keys_run_with codex bash -c 'printf "%s|%s" "${OPENAI_API_KEY:-}" "${CODEX_API_KEY:-}"')"
assert_eq "$out" 'A|B'
t_case 'no route: sign_in without a method is the plain sign-in as before'
: >"$STUB_LOG"; provider_call codex sign_in >/dev/null 2>&1
assert_eq "$(grep '^ARG=' "$STUB_LOG" | tr '\n' ' ')" 'ARG=login '

# ---- account route
reset
routes_set codex account
t_case 'account route: signed in follows codex login status (in)'
provider_call codex signed_in; assert_rc $? 0
t_case 'account route: signed in follows codex login status (out)'
STUB_CODEX_SIGNED_IN=0 provider_call codex signed_in; assert_rc $? 1
t_case 'account route: sign_in account runs codex login'
: >"$STUB_LOG"; STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in account >/dev/null 2>&1
assert_eq "$(grep '^ARG=' "$STUB_LOG" | tr '\n' ' ')" 'ARG=login '
t_case 'account route: a failed sign-in keeps its own status'
STUB_CODEX_SIGNED_IN=0 STUB_CHAT_RC=42 provider_call codex sign_in account >/dev/null 2>&1; assert_rc $? 42
t_case 'account route: when Codex is signed in it says plainly that the old sign-in goes first, and asks (default no)'
: >"$STUB_LOG"
out="$(printf 'n' | provider_call codex sign_in account 2>&1)"; rc=$?
assert_rc "$rc" 1
assert_contains "$out" 'first signs Codex out of its current sign-in'
assert_contains "$out" 'If you stop half-way, Codex will be signed out and you will need to sign in again.'
t_case 'and nothing was started when the answer was no'
assert_eq "$(grep -c '^ARG=' "$STUB_LOG")" '0'
t_case 'Enter also means no'
printf '\n' | provider_call codex sign_in account >/dev/null 2>&1; assert_rc $? 1
t_case 'saying yes runs the sign-in'
printf 'y' | provider_call codex sign_in account >/dev/null 2>&1; assert_rc $? 0
t_case 'account route: key variables are stripped from the child'
mkcodex; : >"$STUB_LOG"
build >/dev/null && OPENAI_API_KEY="$KEY" CODEX_API_KEY="$KEY" keys_run_with codex "${SOA_CMD[@]}"
assert_not_contains "$(t_stub_log)" 'ENVSET'
# ---- key route (Codex's own store, key on standard input)
reset; mkcodex
routes_set codex key
t_case 'key route: signed in follows codex login status (in)'
provider_call codex signed_in; assert_rc $? 0
t_case 'key route: signed in follows codex login status (out)'
STUB_CODEX_SIGNED_IN=0 provider_call codex signed_in; assert_rc $? 1
t_case 'key route: a key variable in the shell does not count'
OPENAI_API_KEY="$KEY" STUB_CODEX_SIGNED_IN=0 provider_call codex signed_in; assert_rc $? 1
t_case 'key route: when signed out the key is typed hidden and handed to codex on standard input'
out="$(STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in key 2>&1 <<<"$KEY")"; rc=$?
assert_rc "$rc" 0
t_case 'key route: codex received exactly the key'
assert_eq "$(cat "$T_TMP/stdin.seen")" "$KEY"
t_case 'key route: it ran codex login --with-api-key and nothing else on the command line'
assert_eq "$(grep '^LOGIN' "$STUB_LOG")" 'LOGIN login --with-api-key'
t_case 'key route: the key is not on screen, in the log, or in the launcher keys file'
if ! grep -rqF --binary-files=text "$KEY" "$STUB_LOG" "$XDG_CONFIG_HOME" 2>/dev/null; then
    case "$out" in *"$KEY"*) t_bad 'on screen' ;; *) t_ok ;; esac
else t_bad 'saved or logged'; fi
t_case 'key route: it says the key is billed by use and where it is kept, and claims nothing verified'
case "$out" in *billed*) case "$out" in *erified*|*orking*|*'signed in'*) t_bad "[$out]" ;; *) t_ok ;; esac ;; *) t_bad "[$out]" ;; esac
t_case 'key route: a bad paste is refused and Codex is never called'
: >"$STUB_LOG"; STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in key <<<'short' >/dev/null 2>&1; assert_rc $? 1
assert_eq "$(grep -c '^LOGIN' "$STUB_LOG")" '0'
t_case 'key route: an empty paste is refused'
STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in key </dev/null >/dev/null 2>&1; assert_rc $? 1
t_case 'key route: several pasted lines are refused as one key'
printf '%s\nsecond line\n' "$KEY" >"$T_TMP/two"
STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in key <"$T_TMP/two" >/dev/null 2>&1; assert_rc $? 1
t_case 'key route: a failed store keeps its own status'
STUB_STORE_RC=7 STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in key <<<"$KEY" >/dev/null 2>&1; assert_rc $? 7
t_case 'key route: when Codex is already signed in it asks before replacing that sign-in'
: >"$STUB_LOG"
out="$(printf 'n' | provider_call codex sign_in key 2>&1)"; rc=$?
assert_rc "$rc" 1
t_case 'and says plainly that the key replaces the sign-in'
assert_contains "$out" 'replaces'
t_case 'and nothing was stored when the answer was no'
assert_eq "$(grep -c '^LOGIN' "$STUB_LOG")" '0'
t_case 'saying yes replaces it'
printf 'y%s\n' "$KEY" | provider_call codex sign_in key >/dev/null 2>&1; assert_rc $? 0
assert_eq "$(cat "$T_TMP/stdin.seen")" "$KEY"
t_case 'key route: shell key variables are stripped from the child, Codex uses its own store'
: >"$STUB_LOG"
build >/dev/null && OPENAI_API_KEY="$KEY" CODEX_API_KEY="$KEY" keys_run_with codex "${SOA_CMD[@]}"
assert_not_contains "$(t_stub_log)" 'ENVSET'
# ---- existing route
reset; mkcodex
routes_set codex existing
t_case 'existing route: counts without verification, even when Codex says signed out'
STUB_CODEX_SIGNED_IN=0 provider_call codex signed_in; assert_rc $? 0
t_case 'existing route: sign_in existing succeeds and uses what is set up'
out="$(provider_call codex sign_in existing 2>&1)"; rc=$?
assert_rc "$rc" 0
assert_contains "$out" 'already set up'
t_case 'existing route: the environment is passed through untouched'
: >"$STUB_LOG"
build >/dev/null && OPENAI_API_KEY="$KEY" keys_run_with codex "${SOA_CMD[@]}"
assert_contains "$(t_stub_log)" 'ENVSET=OPENAI_API_KEY'
t_case 'an unknown method is refused'
provider_call codex sign_in nonsense >/dev/null 2>&1; assert_rc $? 1

# ---- second opinion follows the route too
reset; mkcodex
t_case 'second opinion on the key route: command builds, shell key variables are stripped'
routes_set codex key; : >"$STUB_LOG"
provider_call codex command second_opinion ask '' "$T_TMP/proj" '' - >/dev/null 2>&1 \
    && OPENAI_API_KEY="$KEY" keys_run_with codex "${SOA_CMD[@]}" </dev/null
assert_contains "$(t_stub_log)" 'ARG=exec'
assert_not_contains "$(t_stub_log)" 'ENVSET'
# ---- Codex's own config.toml is never read (scope decision, 8 Dec)
SHIMLOG="$T_TMP/shim.log"; export SHIMLOG
REALPATH_="${PATH#"$T_TMP/bin:"}"
for tool in jq cat grep sed awk head python3; do
    real="$(PATH="$REALPATH_" command -v "$tool" 2>/dev/null)" || continue
    rm -f "$T_TMP/bin/$tool"
    printf '#!/usr/bin/env bash\nprintf "%%s %%s\\n" "%s" "$*" >>"$SHIMLOG"\nexec "%s" "$@"\n' "$tool" "$real" >"$T_TMP/bin/$tool"
    chmod +x "$T_TMP/bin/$tool"
done
hash -r
CFGSECRET='sk-CONFIGSECRETbbbbbbbbbbbbbbbbbbbb'
for r in account key existing; do
    reset; mkcodex; routes_set codex "$r"
    printf 'forced_login_method = "%s"\nmodel_provider = "x"\n[model_providers.x]\nexperimental_bearer_token = "%s"\n' "$([ "$r" = key ] && echo chatgpt || echo api)" "$CFGSECRET" >"$CODEX_DIR/config.toml"
    : >"$SHIMLOG"
    t_case "$r route: a config that names another sign-in method does not stop the command"
    out="$(build)"; rc=$?; build >/dev/null
    assert_eq "$rc:$out:$(joined "${SOA_CMD[@]}")" "0::$MAIN_CMD"
    t_case "$r route: no config file was opened to build it"
    assert_not_contains "$(cat "$SHIMLOG")" 'config.toml'
    t_case "$r route: a second opinion command builds too"
    provider_call codex command second_opinion ask '' "$T_TMP/proj" '' - >/dev/null 2>&1; assert_rc $? 0
    t_case "$r route: an unreadable config does not stop it"
    chmod 000 "$CODEX_DIR/config.toml"; build >/dev/null; assert_rc $? 0
    chmod 600 "$CODEX_DIR/config.toml"
    t_case "$r route: a config path that is a folder does not stop it"
    rm -f "$CODEX_DIR/config.toml"; mkdir "$CODEX_DIR/config.toml"; build >/dev/null; assert_rc $? 0
    rmdir "$CODEX_DIR/config.toml"
    t_case "$r route: tracing never shows what is in the config"
    printf 'bearer = "%s"\n' "$CFGSECRET" >"$CODEX_DIR/config.toml"
    tr_out="$T_TMP/ctrace"; : >"$tr_out"; exec 9>"$tr_out"; BASH_XTRACEFD=9; set -x
    provider_call codex signed_in >/dev/null 2>&1
    provider_call codex command new ask '' "$T_TMP/proj" '' 'hi' >/dev/null 2>&1
    provider_call codex sign_in existing >/dev/null 2>&1
    set +x; exec 9>&-; unset BASH_XTRACEFD
    assert_eq "$(grep -cF -- "$CFGSECRET" "$tr_out")" '0'
done
t_case 'sign_in account and key are not refused by a config that names the other method'
reset; mkcodex; printf 'forced_login_method = "api"\n' >"$CODEX_DIR/config.toml"
routes_set codex account; : >"$SHIMLOG"
STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in account >/dev/null 2>&1; rc1=$?
printf 'forced_login_method = "chatgpt"\n' >"$CODEX_DIR/config.toml"
routes_set codex key
STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in key <<<"$KEY" >/dev/null 2>&1; rc2=$?
assert_eq "$rc1$rc2" '00'
t_case 'and no config file was opened by either'
assert_not_contains "$(cat "$SHIMLOG")" 'config.toml'
for tool in jq cat grep sed awk head python3; do rm -f "$T_TMP/bin/$tool"; done
[ -n "$T_JQ" ] && ln -s "$T_JQ" "$T_TMP/bin/jq"; hash -r
rm -f "$CODEX_DIR/config.toml"

# ---- the limit is said once, in plain words, when account or key is chosen
LIMIT="If you have changed Codex's own settings to sign in a different way, those settings still apply. Choose 'Use what is already set up on this computer' if that is what you want."
reset; mkcodex
t_case 'account route: the limit is said once'
out="$(STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in account 2>&1)"
assert_eq "$(printf '%s\n' "$out" | grep -cF "$LIMIT")" '1'
t_case 'key route: the limit is said once'
out="$(STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in key 2>&1 <<<"$KEY")"
assert_eq "$(printf '%s\n' "$out" | grep -cF "$LIMIT")" '1'
t_case 'existing route: no limit sentence'
assert_not_contains "$(provider_call codex sign_in existing 2>&1)" 'those settings still apply'

# ---- stripping: exactly the documented sign-in variables
# https://learn.chatgpt.com/docs/config-file/environment-variables (CODEX_API_KEY,
# CODEX_ACCESS_TOKEN, OPENAI_FEDERATION_RULE_ID, OPENAI_IDENTITY_TOKEN_FILE,
# is NOT one: audit attribution only) and https://learn.chatgpt.com/docs/auth (OPENAI_API_KEY)
child_has() { keys_run_with codex bash -c "[ -n \"\${$1:-}\" ] && echo set || echo unset"; }
reset
for v in "${STRIP[@]}"; do
    routes_set codex account
    t_case "account route: $v is gone from the child"
    assert_eq "$(export "$v=x"; child_has "$v")" 'unset'
    routes_set codex key
    t_case "key route: $v is gone from the child"
    assert_eq "$(export "$v=x"; child_has "$v")" 'unset'
    routes_set codex existing
    t_case "existing route: $v is passed through"
    assert_eq "$(export "$v=x"; child_has "$v")" 'set'
    rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"
    t_case "no route: $v is passed through"
    assert_eq "$(export "$v=x"; child_has "$v")" 'set'
done
for u in CODEX_HOME_NOTE OPENAI_WORKLOAD_IDENTITY_CONTEXT; do
    for r in account key existing none; do
        if [ "$r" = none ]; then rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"; else routes_set codex "$r"; fi
        t_case "$r route: $u is not a sign-in variable and survives"
        assert_eq "$(export "$u=1"; child_has "$u")" 'set'
    done
done

# ---- the sign-in command and the status checks run with the SAME environment as a chat
cat >"$T_TMP/bin/codex" <<'EOS'
#!/usr/bin/env bash
case "${1:-}" in --version) echo 9.9.9; exit 0 ;; esac
seen=''
for v in $T_LISTED; do [ -n "${!v:-}" ] && seen+="$v "; done
echo "CMD=$* SEEN=$seen" >>"$STUB_LOG"
[ "${1:-} ${2:-}" = 'login --with-api-key' ] && cat >/dev/null
[ "${1:-} ${2:-}" = 'login status' ] && exit "${STUB_STATUS_RC:-0}"
exit 0
EOS
chmod +x "$T_TMP/bin/codex"; hash -r
export T_LISTED="${STRIP[*]} OPENAI_WORKLOAD_IDENTITY_CONTEXT"
all_set() { local v; for v in $T_LISTED; do export "$v=x"; done; }
run_all_set() ( all_set; "$@" )
seen_of() { grep "CMD=$1 " "$STUB_LOG" | sed 's/.*SEEN=//' | sort -u; }
for r in account key; do
    reset; routes_set codex "$r"; : >"$STUB_LOG"
    if [ "$r" = account ]; then printf 'y' | run_all_set provider_call codex sign_in account >/dev/null 2>&1
    else printf 'y%s\n' "$KEY" | run_all_set provider_call codex sign_in key >/dev/null 2>&1; fi
    run_all_set provider_call codex signed_in
    t_case "$r route: the status check children see none of the sign-in variables"
    assert_eq "$(seen_of 'login status')" 'OPENAI_WORKLOAD_IDENTITY_CONTEXT '
    t_case "$r route: the sign-in child sees none of the sign-in variables"
    if [ "$r" = account ]; then assert_eq "$(seen_of 'login')" 'OPENAI_WORKLOAD_IDENTITY_CONTEXT '
    else assert_eq "$(seen_of 'login --with-api-key')" 'OPENAI_WORKLOAD_IDENTITY_CONTEXT '; fi
done
for r in existing none; do
    reset; [ "$r" = none ] || routes_set codex "$r"; : >"$STUB_LOG"
    printf 'y' | run_all_set provider_call codex sign_in account >/dev/null 2>&1
    run_all_set provider_call codex signed_in
    t_case "$r: the sign-in child gets the environment untouched"
    assert_eq "$(seen_of 'login')" "$T_LISTED "
    t_case "$r: a status check, where one runs, gets it untouched too"
    if [ "$r" = existing ]; then assert_eq "$(seen_of 'login status')" "$T_LISTED "; else assert_eq "$(seen_of 'login status')" "$T_LISTED "; fi
done
rm -f "$T_TMP/bin/codex"; hash -r
reset

# ---- a shell function named codex (a wrapper) is honoured when no route or "existing" is recorded
# (exactly as before routes existed: no `exec`, which would bypass the function)
# shellcheck disable=SC2329
codex() { echo "FUNC codex $*" >>"$STUB_LOG"; return "${FUNC_RC:-0}"; }
export -f codex
for r in none existing; do
    reset; [ "$r" = none ] || routes_set codex "$r"
    for rc in 0 1; do
        : >"$STUB_LOG"
        FUNC_RC=$rc provider_call codex signed_in_plain; got=$?
        t_case "$r route, wrapper function: the plain status check uses the function (result $rc)"
        assert_eq "$got:$(grep -c 'FUNC codex login status' "$STUB_LOG")" "$rc:1"
    done
done
reset
for rc in 0 1; do
    : >"$STUB_LOG"
    FUNC_RC=$rc provider_call codex signed_in; got=$?
    t_case "no route, wrapper function: signed_in makes the same call and gives the same result as before (result $rc)"
    assert_eq "$got:$(grep -c 'FUNC codex login status' "$STUB_LOG")" "$rc:1"
done
routes_set codex existing; : >"$STUB_LOG"
provider_call codex sign_in account >/dev/null 2>&1 </dev/null
t_case "existing route, wrapper function: the sign-in command is the function too"
assert_contains "$(cat "$STUB_LOG")" 'FUNC codex login'
for r in none existing; do
    reset; [ "$r" = none ] || routes_set codex "$r"; : >"$STUB_LOG"
    provider_call codex sign_in >/dev/null 2>&1 </dev/null
    t_case "$r route, wrapper function: the plain sign-in is the function"
    assert_contains "$(cat "$STUB_LOG")" 'FUNC codex login'
done
unset -f codex
hash -r
reset

# ---- tracing never shows a key
reset; mkcodex
TSEC='sk-TRACESECRETaaaaaaaaaaaaaaaaaaaa'
tr_out="$T_TMP/ktrace"
printf '%s\n' "$TSEC" >"$T_TMP/keyfile"
routes_set codex key
t_case 'sign_in key leaves the typed key out of the trace'
: >"$tr_out"; exec 9>"$tr_out"; BASH_XTRACEFD=9; set -x
STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in key <"$T_TMP/keyfile" >/dev/null 2>&1
set +x; exec 9>&-; unset BASH_XTRACEFD
assert_eq "$(grep -cF -- "$TSEC" "$tr_out")" '0'
t_case 'and the key still reached Codex'
assert_eq "$(cat "$T_TMP/stdin.seen")" "$TSEC"
traced() { : >"$tr_out"; exec 9>"$tr_out"; BASH_XTRACEFD=9; set -x; "$@" >/dev/null 2>&1; set +x; exec 9>&-; unset BASH_XTRACEFD; }
for r in key account existing; do
    routes_set codex "$r"
    t_case "signed_in on the $r route leaves a shell key out of the trace"
    OPENAI_API_KEY="$TSEC" traced provider_call codex signed_in
    assert_eq "$(grep -cF -- "$TSEC" "$tr_out")" '0'
    t_case "the start check on the $r route leaves a shell key out of the trace"
    OPENAI_API_KEY="$TSEC" traced provider_call codex command new ask '' "$T_TMP/proj" '' 'hi'
    assert_eq "$(grep -cF -- "$TSEC" "$tr_out")" '0'
done

t_finish
