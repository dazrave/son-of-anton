#!/usr/bin/env bash
# "Add an AI" and the first-AI question, run against made-up AIs so the whole
# flow is checked without any real installer or sign-in.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
rm -f "$T_TMP"/providers/*.sh
unset SOA_EXTRA_LIB
S="$T_TMP/state"; mkdir -p "$S"
export S

# mk_prov ID AVAILABLE(yes|no): a made-up AI whose state lives in $S.
mk_prov() {
    local id="$1" avail="${2:-yes}" cap
    cap="${id^}"
    cat >"$T_TMP/providers/$id.sh" <<PROV
prov_${id}_label() { printf '%s\n' '$cap'; }
prov_${id}_about() { printf '%s\n' '$cap made up for tests'; }
prov_${id}_caps() { printf 'new\n'; }
prov_${id}_process_names() { printf '%s\n' '$id'; }
prov_${id}_installed() { [ -e "\$S/$id.inst" ]; }
prov_${id}_install() { echo "RAN install $id" >>"\$S/calls"; [ -e "\$S/$id.failinstall" ] && return 1; touch "\$S/$id.inst"; [ -e "\$S/$id.partinstall" ] && return 42; return 0; }
prov_${id}_signed_in() { [ -e "\$S/$id.in" ]; }
prov_${id}_sign_in() { echo "RAN sign_in $id" >>"\$S/calls"; [ -e "\$S/$id.failsignin" ] && return 1; [ -e "\$S/$id.leftsignin" ] && { touch "\$S/$id.in"; return 1; }; [ -e "\$S/$id.unconfirmed" ] && return 0; touch "\$S/$id.in"; }
prov_${id}_update() { :; }
prov_${id}_models() { printf '|Usual|\n'; }
prov_${id}_opinion_model() { printf '\n'; }
prov_${id}_careful_args() { SOA_ARGS=(); }
prov_${id}_careful_note() { echo note; }
prov_${id}_command() { SOA_CMD=($id); }
prov_${id}_new_chat_id() { echo; }
prov_${id}_list_chats() { :; }
prov_${id}_chat_since() { :; }
PROV
    [ "$avail" = no ] && echo "prov_${id}_available() { return 1; }" >>"$T_TMP/providers/$id.sh"
    return 0
}
reset_state() { rm -rf "$S"; mkdir -p "$S"; : >"$S/calls"; rm -f "$XDG_CONFIG_HOME/son-of-anton/config"; }
calls() { cat "$S/calls"; }

mk_prov alpha; mk_prov bravo; mk_prov charlie; mk_prov delta no
t_load

# alpha: ready. bravo: installed, signed out. charlie: not installed. delta: not available yet.
setup_state() { reset_state; touch "$S/alpha.inst" "$S/alpha.in" "$S/bravo.inst"; }
run_add() { out="$(printf '%b' "$1" | setup_ai_add 2>&1)"; rc=$?; }

setup_state
t_case 'the list shows every AI with its state'
run_add '0'
assert_contains "$out" 'Alpha'
t_case 'ready'; assert_contains "$out" 'ready'
t_case 'installed but not signed in'; assert_contains "$out" 'installed - needs sign-in'
t_case 'not installed'; assert_contains "$out" 'not installed yet'
t_case 'not available yet'; assert_contains "$out" 'not available yet'
t_case 'Back leaves with status 1 and does nothing'
assert_rc "$rc" 1
t_case 'nothing was run'
assert_eq "$(calls)" ''
t_case 'end of input leaves too (no loop)'
run_add ''; assert_rc "$rc" 1

setup_state
t_case 'choosing an AI that is not available yet says so and stays in the list'
run_add '40'
assert_contains "$out" 'Delta is not available yet.'
t_case 'and installs nothing'
assert_eq "$(calls)" ''
t_case 'choosing a ready AI says it is already set up'
run_add '10'
assert_contains "$out" 'Alpha is already set up.'

setup_state
t_case 'not installed: says what will be installed, asks, installs, signs in, confirms'
run_add '3y'
assert_rc "$rc" 0
t_case 'it said what will be installed'
assert_contains "$out" 'I will install Charlie'
t_case 'it asked first'
assert_contains "$out" 'Go ahead?'
t_case 'install ran, then sign in, in that order'
assert_eq "$(calls | tr '\n' ' ')" 'RAN install charlie RAN sign_in charlie '
t_case 'a tick after the install'
assert_contains "$out" 'Charlie is installed.'
t_case 'a tick after the sign-in'
assert_contains "$out" 'You are signed in to Charlie.'
t_case 'the link-established flourish names the AI'
assert_contains "$out" 'link established Charlie'
t_case 'the AI is now ready'
provider_ready charlie; assert_rc $? 0
t_case 'the usual AI is set when it was empty'
assert_eq "$(config_get DEFAULT_AI)" 'charlie'
t_case 'and says so'
assert_contains "$out" 'Charlie is now your usual AI.'

setup_state
config_set DEFAULT_AI alpha
run_add '3y'
t_case 'an existing usual AI is not replaced'
assert_eq "$(config_get DEFAULT_AI)" 'alpha'

setup_state
t_case 'saying no to the install installs nothing and returns to the list'
run_add '3n0'
assert_eq "$(calls)" ''
t_case 'no is a quiet, friendly answer'
assert_contains "$out" 'Nothing was installed.'
t_case 'and the list came back'
assert_rc "$rc" 1

setup_state
touch "$S/charlie.failinstall"
t_case 'install failure: plain message, back to the list, no exit'
run_add '3y0'
assert_contains "$out" 'Charlie could not be installed this time.'
t_case 'the failure tells the person what to do'
assert_contains "$out" 'try again'
t_case 'the failure does not claim nothing changed'
assert_not_contains "$out" 'Nothing else was changed'
t_case 'it came back to the list (status 1 from Back, not a crash)'
assert_rc "$rc" 1
t_case 'sign-in was not attempted after a failed install'
assert_not_contains "$(calls)" 'sign_in charlie'
t_case 'the list was shown a second time'
n="$(printf '%s\n' "$out" | grep -c 'Charlie')"; [ "$n" -ge 4 ] && t_ok || t_bad "only $n"

setup_state
touch "$S/charlie.failsignin"
t_case 'sign-in failure: plain message, back to the list'
run_add '3y0'
assert_contains "$out" 'Sign-in to Charlie did not finish.'
t_case 'it stays installed so a retry skips the install'
run_add '3y0'
assert_eq "$(calls | grep -c 'install charlie')" '1'
t_case 'no usual AI is set after a failure'
assert_eq "$(config_get DEFAULT_AI)" ''
t_case 'no flourish after a failure'
assert_not_contains "$out" 'link established'

setup_state
touch "$S/charlie.partinstall"
t_case 'an installer that leaves a tool but ends badly is a failure'
run_add '3y0'
assert_contains "$out" 'Charlie could not be installed this time.'
t_case 'the failure mentions leftovers honestly'
assert_contains "$out" 'left a few files behind'
t_case 'no sign-in after an installer that failed'
assert_not_contains "$(calls)" 'sign_in charlie'
t_case 'no success tick and no flourish for it'
case "$out" in *'Charlie is installed.'*|*'link established'*) t_bad 'success shown' ;; *) t_ok ;; esac
t_case 'no usual AI was set for it'
assert_eq "$(config_get DEFAULT_AI)" ''

setup_state
touch "$S/bravo.leftsignin"
t_case 'a sign-in that ends badly but leaves a sign-in behind is a failure'
run_add '20'
assert_contains "$out" 'Sign-in to Bravo did not finish.'
t_case 'no flourish and no usual AI for it'
assert_eq "$(config_get DEFAULT_AI)$(printf '%s' "$out" | grep -c 'link established')" '0'

setup_state
touch "$S/bravo.unconfirmed"
t_case 'a sign-in that ends well but cannot be confirmed says so plainly'
run_add '20'
assert_contains "$out" 'I could not confirm you are signed in to Bravo.'
t_case 'and shows no ready tick, flourish or usual AI'
assert_eq "$(config_get DEFAULT_AI)$(printf '%s' "$out" | grep -c -e 'link established' -e 'Bravo is ready')" '0'
t_case 'and goes back to the list'
assert_rc "$rc" 1

setup_state
t_case 'installed but signed out: no install, straight to sign in'
run_add '2'
assert_eq "$(calls | tr '\n' ' ')" 'RAN sign_in bravo '
t_case 'and it is ready afterwards'
provider_ready bravo; assert_rc $? 0
t_case 'status 0: an AI became ready'
assert_rc "$rc" 0
t_case 'no install question for an installed AI'
assert_not_contains "$out" 'Go ahead?'

setup_state
t_case 'no jargon on screen'
run_add '3y'
for word in 'npm' 'API' 'CLI' 'repo' 'auth' 'token' 'OAuth'; do
    case "$out" in *"$word"*) t_bad "found [$word]" ;; *) t_ok ;; esac
done

# ---- first run
setup_state; rm -f "$S/alpha.inst" "$S/alpha.in" "$S/bravo.inst"
run_first() { out="$(printf '%b' "$1" | setup_ai_first_run 2>&1)"; rc=$?; }
t_case 'first run asks the question in plain words'
run_first '0'
assert_contains "$out" 'You have no AI set up yet. Which would you like?'
t_case '0 = not now: status 1'
assert_rc "$rc" 1
t_case 'not now is friendly and says where to find it later'
assert_contains "$out" 'Settings'
t_case 'the suggestions skip AIs that are not available yet'
assert_not_contains "$out" 'Delta'
t_case 'nothing ran for not now'
assert_eq "$(calls)" ''
t_case 'Enter picks the first suggestion and sets it up'
run_first '\ny'
assert_rc "$rc" 0
t_case 'the first suggestion was Alpha'
assert_eq "$(calls | tr '\n' ' ')" 'RAN install alpha RAN sign_in alpha '
t_case 'first run also sets the usual AI'
assert_eq "$(config_get DEFAULT_AI)" 'alpha'
t_case 'first run ends with the flourish'
assert_contains "$out" 'link established Alpha'

setup_state; rm -f "$S/alpha.inst" "$S/alpha.in" "$S/bravo.inst"
touch "$S/alpha.failinstall"
t_case 'first run: a failure asks again instead of stopping'
run_first '\ny0'
assert_contains "$out" 'Alpha could not be installed this time.'
t_case 'and then not now ends cleanly'
assert_rc "$rc" 1
t_case 'end of input in first run does not loop'
run_first ''; assert_rc "$rc" 1

# ---- selftest with the real provider files present
t_case 'soa --selftest passes with gemini and grok present'
(
    unset SOA_PROVIDERS_DIR SOA_EXTRA_LIB
    "$SOA_ROOT/bin/soa" --selftest 2>&1
) >"$T_TMP/selftest.out"; rc=$?
assert_rc "$rc" 0
t_case 'selftest says so'
assert_contains "$(cat "$T_TMP/selftest.out")" 'Self-check passed.'
t_case 'the real providers folder holds gemini and grok'
ids="$(unset SOA_PROVIDERS_DIR; providers_load; printf '%s ' "${PROVIDER_IDS[@]}")"
assert_contains "$ids" 'gemini grok'

t_finish
