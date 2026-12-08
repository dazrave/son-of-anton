#!/usr/bin/env bash
# Add an AI / "Change how you sign in" with the REAL Claude and Codex providers
# (stub programs only): the route question, honest wording, rollback.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2119
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB ANTHROPIC_API_KEY OPENAI_API_KEY CODEX_API_KEY
t_load
ui_init

KEY='sk-ant-TESTKEYONLYFORTHISTEST0123456789'
OKEY='sk-TESTKEYONLYFORTHISTEST0123456789'
CFG="$XDG_CONFIG_HOME/son-of-anton"
reset() {
    rm -rf "$CFG" "$HOME/.claude" "$HOME/.codex"
    export STUB_CLAUDE_SIGNED_IN=0 STUB_CODEX_SIGNED_IN=0
    : >"$STUB_LOG"; rm -f "$T_TMP/stdin.seen" "$T_TMP/stdin.seen.in"
}
run_add() { out="$(printf '%b' "$1" | setup_ai_add 2>&1)"; rc=$?; }
mkcodex() {
    cat >"$T_TMP/bin/codex" <<'EOS'
#!/usr/bin/env bash
case "${1:-}" in
    --version) echo 'codex-cli 9.9.9'; exit 0 ;;
    login)
        case "${2:-}" in
            status) { [ "${STUB_CODEX_SIGNED_IN:-1}" = 1 ] || [ -e "$T_TMP_STDIN.in" ]; } && exit 0; exit 1 ;;
            --with-api-key) cat >"$T_TMP_STDIN"; echo "STORED" >>"$STUB_LOG"; touch "$T_TMP_STDIN.in"; exit 0 ;;
        esac ;;
esac
echo "BIN=codex $*" >>"$STUB_LOG"
exit 0
EOS
    chmod +x "$T_TMP/bin/codex"; hash -r
    export T_TMP_STDIN="$T_TMP/stdin.seen"
}

# ---- Claude (first in the list), signed out
reset; run_add '12'"$KEY"'\n'
t_case 'Claude: the person is asked how to sign in, with the three routes'
assert_contains "$out" 'How do you want to sign in?'
assert_contains "$out" 'Sign in with my Claude account'
assert_contains "$out" 'Use what is already set up on this computer'
t_case 'Claude: choosing the key route remembers key and saves the key'
assert_eq "$(routes_get claude):$(keys_get ANTHROPIC_API_KEY)" "key:$KEY"
t_case 'Claude: it says the key is saved and cannot be checked'
assert_contains "$out" 'Your key is saved.'
assert_contains "$out" 'I cannot check a key until you start a chat.'
t_case 'Claude: nothing says verified or working, and the key is not on screen'
case "$out" in *erified*|*'is working'*|*"$KEY"*) t_bad 'overclaim or leak' ;; *) t_ok ;; esac
t_case 'Claude: the key is nowhere in the stub log'
assert_not_contains "$(t_stub_log)" "$KEY"

reset; run_add '11'
t_case 'Claude: an account sign-in that does not end signed in is not claimed, and the route is put back (none)'
assert_contains "$out" 'I could not find a sign-in'
assert_eq "$(routes_get claude)" ''
t_case 'Claude: the account sign-in really ran the plain vendor login'
assert_contains "$(t_stub_log)" 'ARG=login'

reset; STUB_CLAUDE_SIGNED_IN=1 run_add '1y3'
t_case 'Claude: a signed-in Claude offers to change how you sign in; existing is remembered'
assert_eq "$(routes_get claude)" 'existing'
t_case 'Claude: the existing route says it cannot check from here'
assert_contains "$out" 'I cannot check this from here.'

t_case 'Claude: a signed-in Claude with no route recorded is just set up (no new question at all)'
reset; STUB_CLAUDE_SIGNED_IN=1; out="$(printf '1\n0' | setup_ai_add 2>&1)"
assert_not_contains "$out" 'How do you want to sign in?'

t_case 'Claude: an earlier key route is put back when an account change fails'
reset
routes_set claude key; printf '%s\n' "$KEY" | keys_set ANTHROPIC_API_KEY >/dev/null 2>&1
run_add '1y1'
assert_eq "$(routes_get claude):$(keys_get ANTHROPIC_API_KEY)" "key:$KEY"
t_case 'Claude: switching from the account to a key asks first (billing warning)'
reset
STUB_CLAUDE_SIGNED_IN=1 routes_set claude account
STUB_CLAUDE_SIGNED_IN=1 run_add '1y2n'
assert_contains "$out" 'billed to you by use'
t_case 'Claude: and saying no changes nothing'
assert_eq "$(routes_get claude)" 'account'

if [ "$(id -u)" != 0 ]; then
    reset; : >"$CFG"
    run_add '12'"$KEY"'\n'
    rm -f "$CFG"
    t_case 'a failed route save changes nothing and no sign-in runs'
    assert_contains "$out" 'I could not save that choice just now, so nothing was changed.'
    assert_eq "$(routes_get claude)" ''
    assert_eq "$(grep -c ARG "$STUB_LOG")" '0'
fi

# ---- Codex (second in the list)
reset; mkcodex
run_add '22'"$OKEY"'\n'
t_case 'Codex: asked how to sign in, with the three routes'
assert_contains "$out" 'Sign in with my ChatGPT account'
t_case 'Codex: the key went to Codex own store on standard input, and the route is key'
assert_eq "$(cat "$T_TMP/stdin.seen" 2>/dev/null):$(routes_get codex)" "$OKEY:key"
t_case 'Codex: it says the key is saved and cannot be checked'
assert_contains "$out" 'Your key is saved.'
assert_contains "$out" 'I cannot check a key until you start a chat.'
t_case 'Codex: the launcher keeps no copy of that key, and it is not on screen'
if ! grep -rqF --binary-files=text "$OKEY" "$CFG" "$STUB_LOG" 2>/dev/null; then
    case "$out" in *"$OKEY"*) t_bad 'on screen' ;; *) t_ok ;; esac
else t_bad 'copy kept'; fi

reset; mkcodex; STUB_CODEX_SIGNED_IN=1
run_add '2y2n'
t_case 'Codex: when already signed in, a key asks before replacing that sign-in; no changes nothing'
assert_contains "$out" 'replaces that sign-in'
assert_eq "$(routes_get codex)" ''
t_case 'Codex: and Codex was never asked to store anything'
assert_eq "$(grep -c STORED "$STUB_LOG")" '0'
t_case 'Codex: saying no says the sign-in did not finish, kindly'
assert_contains "$out" 'did not finish'

reset; mkcodex; STUB_CODEX_SIGNED_IN=1
run_add '2y3'
t_case 'Codex: the existing route is remembered with the cannot-check note'
assert_eq "$(routes_get codex)" 'existing'
assert_contains "$out" 'I cannot check this from here.'

# ---- after a failed attempt the REAL state is checked (item: sign-in replaces login)
# Stand-ins whose sign-in state is a file, so a cancelled sign-in can sign out.
mkstate() {
    cat >"$T_TMP/bin/codex" <<'EOS'
#!/usr/bin/env bash
ST="$T_TMP_STATE"
case "${1:-}" in
    --version) echo 'codex-cli 9.9.9'; exit 0 ;;
    login)
        case "${2:-}" in
            status) [ -e "$ST" ] && exit 0; exit 1 ;;
            --with-api-key) cat >/dev/null
                [ "${STUB_STORE:-ok}" = ok ] && { touch "$ST"; exit 0; }
                [ "${STUB_STORE:-}" = signout ] && rm -f "$ST"; exit 7 ;;
            *) case "${STUB_LOGIN:-ok}" in
                   ok) touch "$ST"; exit 0 ;;
                   cancel) rm -f "$ST"; exit 1 ;;
                   fail) exit 1 ;;
               esac ;;
        esac ;;
esac
exit 0
EOS
    cat >"$T_TMP/bin/claude" <<'EOS'
#!/usr/bin/env bash
ST="$T_TMP_STATE_CLAUDE"
case "${1:-}" in
    --version) echo '9.9.9 (Claude Code)'; exit 0 ;;
    auth)
        case "${2:-}" in
            status) [ -e "$ST" ] && exit 0; exit 1 ;;
            login) case "${STUB_LOGIN:-ok}" in
                       ok) touch "$ST"; exit 0 ;;
                       cancel) rm -f "$ST"; exit 1 ;;
                       fail) exit 1 ;;
                   esac ;;
        esac ;;
esac
exit 0
EOS
    chmod +x "$T_TMP/bin/codex" "$T_TMP/bin/claude"; hash -r
    export T_TMP_STATE="$T_TMP/codex.state" T_TMP_STATE_CLAUDE="$T_TMP/claude.state"
}
mkstate
signed_in_codex() { touch "$T_TMP_STATE"; }
SIGNEDOUT_MSG='Codex is now signed out. Open Add an AI to sign in again.'

reset; signed_in_codex; routes_set codex key
STUB_LOGIN=cancel run_add '2y1y'
t_case 'Codex key -> account, cancelled half-way: it said the old sign-in goes first and asked'
assert_contains "$out" 'first signs Codex out of its current sign-in'
t_case 'Codex key -> account, cancelled half-way: the route is cleared, not pointed at nothing'
assert_eq "$(routes_get codex)" ''
t_case 'Codex key -> account, cancelled half-way: it says plainly that Codex is signed out'
assert_contains "$out" "$SIGNEDOUT_MSG"
t_case 'Codex key -> account, cancelled half-way: it never says the earlier choice was restored'
assert_not_contains "$out" 'restored'
reset; signed_in_codex; routes_set codex key
STUB_LOGIN=fail run_add '2y1y'
t_case 'Codex key -> account, failed but still signed in: the earlier route is put back'
assert_eq "$(routes_get codex)" 'key'
t_case 'and it does not say Codex is signed out'
assert_not_contains "$out" 'is now signed out'
reset; signed_in_codex; routes_set codex key
run_add '2y1n'
t_case 'Codex key -> account, answering no to the warning changes nothing'
assert_eq "$(routes_get codex):$([ -e "$T_TMP_STATE" ] && echo in || echo out)" 'key:in'
assert_not_contains "$out" 'is now signed out'
reset; signed_in_codex; routes_set codex key
STUB_STORE=signout run_add '2y2y'"$OKEY"'\n'
t_case 'Codex key replacement that fails and leaves Codex signed out: route cleared and said plainly'
assert_eq "$(routes_get codex)" ''
assert_contains "$out" "$SIGNEDOUT_MSG"
reset; signed_in_codex; routes_set codex account
STUB_STORE=fail run_add '2y2y'"$OKEY"'\n'
t_case 'Codex key replacement that fails but leaves the sign-in: the earlier route is put back'
assert_eq "$(routes_get codex)" 'account'
assert_not_contains "$out" 'is now signed out'
reset; touch "$T_TMP_STATE_CLAUDE"
STUB_LOGIN=cancel run_add '1y1'
t_case 'Claude account sign-in that ends signed out: said plainly, route cleared'
assert_contains "$out" 'Claude is now signed out. Open Add an AI to sign in again.'
assert_eq "$(routes_get claude)" ''
reset; touch "$T_TMP_STATE_CLAUDE"; routes_set claude existing
STUB_LOGIN=fail run_add '1y1'
t_case 'Claude account sign-in that fails but the earlier choice still stands: put back, nothing said about signing out'
assert_eq "$(routes_get claude)" 'existing'
assert_not_contains "$out" 'is now signed out'
reset
STUB_LOGIN=fail run_add '11'
t_case 'a person who was signed out is not told they are now signed out'
assert_not_contains "$out" 'is now signed out'

# ---- a failed attempt from the EXISTING route: the real state is checked, not the
# route (which always counts as signed in)
reset; signed_in_codex; routes_set codex existing
STUB_LOGIN=cancel run_add '2y1y'
t_case 'Codex from existing, cancelled after signing out: the route is cleared, not left on existing'
assert_eq "$(routes_get codex)" ''
t_case 'Codex from existing, cancelled after signing out: it says plainly that Codex is signed out'
assert_contains "$out" "$SIGNEDOUT_MSG"
reset; signed_in_codex; routes_set codex existing
STUB_LOGIN=fail run_add '2y1y'
t_case 'Codex from existing, failed with the sign-in still there: existing is put back'
assert_eq "$(routes_get codex)" 'existing'
assert_not_contains "$out" 'is now signed out'
reset; routes_set codex existing
STUB_LOGIN=fail run_add '2y1'
t_case 'Codex from existing but never really signed in: no false "now signed out"'
assert_not_contains "$out" 'is now signed out'
reset; touch "$T_TMP_STATE_CLAUDE"; routes_set claude existing
STUB_LOGIN=cancel run_add '1y1'
t_case 'Claude from existing, cancelled after signing out: the route is cleared and it says so'
assert_eq "$(routes_get claude)" ''
assert_contains "$out" 'Claude is now signed out. Open Add an AI to sign in again.'
reset; touch "$T_TMP_STATE_CLAUDE"; routes_set claude existing
STUB_LOGIN=fail run_add '1y1'
t_case 'Claude from existing, failed with the sign-in still there: existing is put back'
assert_eq "$(routes_get claude)" 'existing'
assert_not_contains "$out" 'is now signed out'

# ---- the hook is CALLED and its status honoured (status 1 = nothing to check)
t_case 'a provider whose sign_in_replaces answers "no" is not checked after a failure'
# shellcheck disable=SC2329
prov_codex_sign_in_replaces() { return 1; }
reset; signed_in_codex; routes_set codex key
STUB_LOGIN=cancel run_add '2y1y'
assert_not_contains "$out" 'is now signed out'
assert_eq "$(routes_get codex)" 'key'
unset -f prov_codex_sign_in_replaces; source "$SOA_ROOT/providers/codex.sh"

rm -f "$T_TMP/bin/codex"; hash -r
t_finish
