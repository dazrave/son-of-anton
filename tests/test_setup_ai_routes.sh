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

t_finish
