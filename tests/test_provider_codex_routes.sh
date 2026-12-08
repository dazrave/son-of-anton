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
t_case 'the account route does not promise a free plan (OpenAI page does not say)'
acc="$(printf '%s\n' "$lines" | grep '^account|')"
case "$acc" in *'does not say'*free*|*'not say'*) t_ok ;; *) t_bad "[$acc]" ;; esac
t_case 'the existing route has the standard wording'
assert_contains "$(printf '%s\n' "$lines" | grep '^existing|')" 'Use what is already set up on this computer'
t_case 'no jargon on the route lines'
case "$lines" in *CLI*|*env\ *|*token*|*API\ key*) t_bad "[$lines]" ;; *) t_ok ;; esac
t_case 'Codex keeps its own key, so no key variable is handed over'
provider_has codex key_env; assert_rc $? 1
amb="$(provider_call codex ambient_key_env | tr '\n' ' ')"
t_case 'ambient variables include OPENAI_API_KEY and CODEX_API_KEY'
assert_eq "$amb" 'OPENAI_API_KEY CODEX_API_KEY '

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
: >"$STUB_LOG"; provider_call codex sign_in account >/dev/null 2>&1
assert_eq "$(grep '^ARG=' "$STUB_LOG" | tr '\n' ' ')" 'ARG=login '
t_case 'account route: a failed sign-in keeps its own status'
STUB_CHAT_RC=42 provider_call codex sign_in account >/dev/null 2>&1; assert_rc $? 42
t_case 'account route: key variables are stripped from the child'
mkcodex; : >"$STUB_LOG"
build >/dev/null && OPENAI_API_KEY="$KEY" CODEX_API_KEY="$KEY" keys_run_with codex "${SOA_CMD[@]}"
assert_not_contains "$(t_stub_log)" 'ENVSET'
t_case 'account route: a config that forces key sign-in is refused at start'
printf 'forced_login_method = "api"\n' >"$CODEX_DIR/config.toml"
out="$(build)"; rc=$?; assert_rc "$rc" 1
t_case 'and the message says what to do'
assert_contains "$out" 'forced_login_method'
t_case 'account route: sign_in account is refused too, and not started'
: >"$STUB_LOG"; provider_call codex sign_in account >/dev/null 2>&1; assert_rc $? 1
assert_eq "$(t_stub_log)" ''
t_case 'account route: a config that forces the account login is fine'
printf 'forced_login_method = "chatgpt"\n' >"$CODEX_DIR/config.toml"; build >/dev/null; assert_rc $? 0
t_case 'account route: a commented-out line and other settings are fine'
printf 'model = "x"\n# forced_login_method = "api"\n' >"$CODEX_DIR/config.toml"; build >/dev/null; assert_rc $? 0
t_case 'account route: a forced value under another table is not the top-level one'
printf '[profiles.x]\nforced_login_method = "api"\n' >"$CODEX_DIR/config.toml"; build >/dev/null; assert_rc $? 0
t_case 'account route: a forced value that cannot be understood is refused, never guessed'
printf 'forced_login_method = something\n' >"$CODEX_DIR/config.toml"; build >/dev/null; assert_rc $? 1
t_case 'account route: a config that cannot be read is refused'
rm -f "$CODEX_DIR/config.toml"; mkdir "$CODEX_DIR/config.toml"; build >/dev/null; assert_rc $? 1
rmdir "$CODEX_DIR/config.toml"
t_case 'account route: CODEX_HOME moves the config that is read'
mkdir -p "$T_TMP/ch"; printf 'forced_login_method = "api"\n' >"$T_TMP/ch/config.toml"
CODEX_HOME="$T_TMP/ch" build >/dev/null; assert_rc $? 1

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
t_case 'key route: a config that forces the account login is refused at start'
printf 'forced_login_method = "chatgpt"\n' >"$CODEX_DIR/config.toml"
out="$(build)"; rc=$?; assert_rc "$rc" 1
t_case 'key route: sign_in key is refused then, and Codex is not called'
: >"$STUB_LOG"; STUB_CODEX_SIGNED_IN=0 provider_call codex sign_in key <<<"$KEY" >/dev/null 2>&1; assert_rc $? 1
assert_eq "$(grep -c '^LOGIN' "$STUB_LOG")" '0'
t_case 'key route: a config that forces the key login is fine'
printf 'forced_login_method = "api"\n' >"$CODEX_DIR/config.toml"; build >/dev/null; assert_rc $? 0
rm -f "$CODEX_DIR/config.toml"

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
t_case 'existing route: a forcing config is not looked at'
printf 'forced_login_method = "api"\n' >"$CODEX_DIR/config.toml"; build >/dev/null; assert_rc $? 0
rm -f "$CODEX_DIR/config.toml"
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
t_case 'second opinion: a forcing config refuses it as well'
printf 'forced_login_method = "chatgpt"\n' >"$CODEX_DIR/config.toml"
provider_call codex command second_opinion ask '' "$T_TMP/proj" '' - >/dev/null 2>&1; assert_rc $? 1
rm -f "$CODEX_DIR/config.toml"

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
