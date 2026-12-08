#!/usr/bin/env bash
# "How do you want to sign in?" and "Remove a saved key", against made-up AIs.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
rm -f "$T_TMP"/providers/*.sh
unset SOA_EXTRA_LIB
S="$T_TMP/state"; mkdir -p "$S"; export S
SECRET='sk-secret "x" $y \z'

# echo: two routes, saved key variable ECHO_KEY. solo: one route. plain: none.
cat >"$T_TMP/providers/echo.sh" <<'PROV'
prov_echo_label() { echo Echo; }
prov_echo_about() { echo 'Echo made up'; }
prov_echo_caps() { echo new; }
prov_echo_process_names() { echo echo; }
prov_echo_installed() { [ -e "$S/echo.inst" ]; }
prov_echo_install() { touch "$S/echo.inst"; }
prov_echo_signed_in() { [ -e "$S/echo.in" ]; }
prov_echo_sign_in_methods() { printf '%s\n' 'account|Sign in with my account|free or paid plan' 'key|Use a key|pay as you go'; }
prov_echo_key_env() { echo ECHO_KEY; }
prov_echo_sign_in() {
    echo "RAN sign_in echo ${1:-none}" >>"$S/calls"
    case "${1:-}" in
        account) touch "$S/echo.in" ;;
        key) read -rs k; printf '%s\n' "$k" >"$S/echo.keyfile"; touch "$S/echo.in" ;;
        *) return 1 ;;
    esac
}
prov_echo_update() { :; }
prov_echo_models() { printf '|Usual|\n'; }
prov_echo_opinion_model() { echo; }
prov_echo_careful_args() { SOA_ARGS=(); }
prov_echo_careful_note() { echo note; }
prov_echo_command() { SOA_CMD=(echo); }
prov_echo_new_chat_id() { echo; }
prov_echo_list_chats() { :; }
prov_echo_chat_since() { :; }
PROV
cat >"$T_TMP/providers/solo.sh" <<'PROV'
prov_solo_label() { echo Solo; }
prov_solo_about() { echo 'Solo made up'; }
prov_solo_caps() { echo new; }
prov_solo_process_names() { echo solo; }
prov_solo_installed() { return 0; }
prov_solo_install() { :; }
prov_solo_signed_in() { [ -e "$S/solo.in" ]; }
prov_solo_sign_in_methods() { echo 'account|Sign in|free'; }
prov_solo_sign_in() { echo "RAN sign_in solo ${1:-none}" >>"$S/calls"; touch "$S/solo.in"; }
prov_solo_update() { :; }
prov_solo_models() { printf '|Usual|\n'; }
prov_solo_opinion_model() { echo; }
prov_solo_careful_args() { SOA_ARGS=(); }
prov_solo_careful_note() { echo note; }
prov_solo_command() { SOA_CMD=(solo); }
prov_solo_new_chat_id() { echo; }
prov_solo_list_chats() { :; }
prov_solo_chat_since() { :; }
PROV
t_load

reset() { rm -rf "$S"; mkdir -p "$S"; : >"$S/calls"; rm -rf "$XDG_CONFIG_HOME/son-of-anton"; }
run_add() { out="$(printf '%b' "$1" | setup_ai_add 2>&1)"; rc=$?; }

reset
t_case 'an AI with two routes asks how to sign in, after the install'
run_add '1yx'
assert_contains "$out" 'How do you want to sign in?'
t_case 'one plain line per route says who it suits and the cost'
assert_contains "$out" 'free or paid plan'
t_case 'the other route says pay as you go'
assert_contains "$out" 'pay as you go'
t_case 'Enter picks the suggested (first) route'
reset; run_add '1y\n'
assert_eq "$(grep sign_in "$S/calls")" 'RAN sign_in echo account'
t_case 'then it is ready with the flourish and a tick'
assert_contains "$out" 'link established Echo'
t_case 'picking the second route runs that route'
reset; run_add '1y2'
assert_eq "$(grep sign_in "$S/calls")" 'RAN sign_in echo key'
t_case 'backing out of the question signs nothing in and says so kindly'
reset; run_add '1y00'
assert_contains "$out" 'You can sign in later from this list.'
t_case 'and no sign-in ran'
assert_eq "$(grep -c sign_in "$S/calls")" '0'
t_case 'the AI stays installed after backing out'
[ -e "$S/echo.inst" ] && t_ok || t_bad 'not installed'
t_case 'an AI that is installed but signed out is also asked'
run_add '1\n'
assert_contains "$out" 'How do you want to sign in?'
t_case 'an AI with a single route is not asked'
reset; run_add '2'
assert_not_contains "$out" 'How do you want to sign in?'
t_case 'and its single route was used'
assert_eq "$(grep sign_in "$S/calls")" 'RAN sign_in solo account'

t_case 'the typed key reaches the AI through standard input, never the screen'
reset; run_add '1y2'"$SECRET"'\n'
assert_not_contains "$out" "$SECRET"

# ---- Remove a saved key
reset
run_rm() { out="$(printf '%b' "$1" | setup_ai_remove_key 2>&1)"; rc=$?; }
t_case 'with no saved keys it says so'
run_rm '0'
assert_contains "$out" 'You have no saved keys.'
t_case 'and returns 1'
assert_rc "$rc" 1
printf '%s\n' "$SECRET" | keys_set ECHO_KEY >/dev/null 2>&1
t_case 'a saved key is listed by the AI it belongs to, not by a variable name'
run_rm '0'
assert_contains "$out" 'Key for Echo'
t_case 'the variable name is not shown'
assert_not_contains "$out" 'ECHO_KEY'
t_case 'the key itself is never shown'
assert_not_contains "$out" 'sk-secret'
t_case 'Back removes nothing'
assert_rc "$rc" 1
t_case 'saying no keeps the key'
run_rm '1n0'
assert_eq "$(keys_get ECHO_KEY)" "$SECRET"
t_case 'saying no is friendly'
assert_contains "$out" 'the key is still saved'
t_case 'saying yes removes it'
run_rm '1y'
assert_rc "$rc" 0
t_case 'it is gone'
keys_get ECHO_KEY >/dev/null; assert_rc $? 1
t_case 'and the person is told'
assert_contains "$out" 'The key was removed.'
t_case 'a key for an AI that is no longer known is still listed and removable'
printf 'zz\n' | keys_set OLD_KEY >/dev/null 2>&1
run_rm '1y'
assert_contains "$out" 'Key for another AI'

# ---- the chosen route is remembered and used
reset; run_add '1y\n'
t_case 'the route chosen is remembered for that AI'
assert_eq "$(routes_get echo)" 'account'
reset; run_add '1y2'
t_case 'choosing the key route remembers key'
assert_eq "$(routes_get echo)" 'key'
t_case 'a single-route AI remembers its route too'
reset; run_add '2'
assert_eq "$(routes_get solo)" 'account'

# ---- honest wording
reset; run_add '1y2'"$SECRET"'\n'
t_case 'after a key route it says the key is saved'
assert_contains "$out" 'Your key is saved.'
t_case 'and that it cannot be checked until a chat starts'
assert_contains "$out" 'I cannot check a key until you start a chat.'
t_case 'and never says verified or working'
case "$out" in *erified*|*orking*|*"is ready"*) t_bad 'overclaims' ;; *) t_ok ;; esac
t_case 'an account route without a status check also says it cannot check'
reset; run_add '1y\n'
assert_contains "$out" 'I cannot check it until you start a chat.'

# ---- switching from the account to a key is an explicit choice
reset; routes_set echo account; touch "$S/echo.inst"
run_add '12n0'
t_case 'switching an account AI to a key says it is billed and asks first'
assert_contains "$out" 'billed to you by use'
t_case 'saying no changes nothing'
assert_eq "$(routes_get echo)" 'account'
t_case 'and no sign-in ran'
assert_eq "$(grep -c sign_in "$S/calls")" '0'
reset; routes_set echo account; touch "$S/echo.inst"
run_add '12y'"$SECRET"'\n'
t_case 'saying yes switches to the key route'
assert_eq "$(routes_get echo)" 'key'
t_case 'with no earlier account route there is no switch question'
reset; touch "$S/echo.inst"; run_add '1\n2'"$SECRET"'\n'
assert_not_contains "$out" 'Switch to a key anyway?'

# ---- a checkable AI is refreshed when Add an AI opens and after sign-in
cat >"$T_TMP/providers/chk.sh" <<'PROV'
prov_chk_label() { echo Chk; }
prov_chk_about() { echo 'Chk made up'; }
prov_chk_caps() { echo new; }
prov_chk_process_names() { echo chk; }
prov_chk_installed() { return 0; }
prov_chk_install() { :; }
prov_chk_signed_in() { [ -e "$S/chk.in" ]; }
prov_chk_refresh_signin() { echo "REFRESH" >>"$S/calls"; }
prov_chk_sign_in_methods() { echo 'account|Sign in|free'; }
prov_chk_sign_in() { echo "RAN sign_in chk" >>"$S/calls"; touch "$S/chk.in"; }
prov_chk_update() { :; }
prov_chk_models() { printf '|Usual|\n'; }
prov_chk_opinion_model() { echo; }
prov_chk_careful_args() { SOA_ARGS=(); }
prov_chk_careful_note() { echo note; }
prov_chk_command() { SOA_CMD=(chk); }
prov_chk_new_chat_id() { echo; }
prov_chk_list_chats() { :; }
prov_chk_chat_since() { :; }
PROV
rm -f "$T_TMP/providers/echo.sh" "$T_TMP/providers/solo.sh"
t_load
reset; run_add '0'
t_case 'opening Add an AI refreshes the account check once'
assert_eq "$(grep -c REFRESH "$S/calls")" '1'
reset; run_add '1'
t_case 'signing in refreshes again, so a fresh answer is used'
[ "$(grep -c REFRESH "$S/calls")" -ge 3 ] && t_ok || t_bad "$(cat "$S/calls")"
t_case 'a checkable account AI needs no "cannot check" note'
assert_not_contains "$out" 'I cannot check it'

t_finish
