#!/usr/bin/env bash
# Antigravity provider (Google, for free and personal accounts): exact
# verified argument sets, nothing a person supplies becomes a flag, honest
# notes, and only verified capabilities.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2119
source "$(dirname "$0")/helpers.sh"
t_sandbox
cp "$SOA_ROOT/providers/antigravity.sh" "$T_TMP/providers/"
unset GEMINI_API_KEY
t_load

joined() { local IFS='|'; printf '%s' "$*"; }
U1=11111111-2222-4333-8444-555555555555
weird="$T_TMP/it's a \"dir\" \$(x) & ; * \\ back"
mkdir -p "$weird"
KEY=AIzaSyDUMMYDUMMYDUMMYDUMMYDUMMY12345

for fn in "${SOA_PROVIDER_FUNCS[@]}" sign_in_methods key_env; do
    t_case "antigravity provides $fn"
    provider_has antigravity "$fn"; assert_rc $? 0
done
t_case 'available (confirmed on Google own pages)'
provider_available antigravity; assert_rc $? 0
t_case 'label'
assert_eq "$(provider_call antigravity label)" 'Antigravity'
t_case 'about is plain English'
assert_not_contains "$(provider_call antigravity about)" 'CLI'
t_case 'about says it is free with a Google account'
assert_contains "$(provider_call antigravity about)" 'free'
t_case 'only verified capabilities are declared'
assert_eq "$(provider_call antigravity caps)" 'new carry_on'
t_case 'no second opinion'
provider_can antigravity second_opinion; assert_rc $? 1
t_case 'models: only the usual one'
assert_eq "$(provider_call antigravity models)" '|Usual|your Antigravity default'
t_case 'process name'
assert_eq "$(provider_call antigravity process_names)" 'agy'

# ---- sign-in routes
t_case 'two routes, account suggested first'
assert_eq "$(provider_call antigravity sign_in_methods | cut -d'|' -f1 | tr '\n' ' ')" 'account key existing '
t_case 'every route line has id, label and a note'
bad=0; while IFS='|' read -r a b c d; do [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ -z "$d" ] || bad=1; done < <(provider_call antigravity sign_in_methods)
assert_eq "$bad" '0'
t_case 'the account route says free'
assert_contains "$(provider_call antigravity sign_in_methods | head -n1)" 'free'
t_case 'the key route says pay as you go'
assert_contains "$(provider_call antigravity sign_in_methods | grep '^key|')" 'pay as you go'
t_case 'the key variable'
assert_eq "$(provider_call antigravity key_env)" 'GEMINI_API_KEY'
t_case 'an unknown route is refused'
provider_call antigravity sign_in bogus >/dev/null 2>&1; assert_rc $? 1
t_case 'the account route starts agy and explains how to leave'
out="$(provider_call antigravity sign_in account 2>&1 </dev/null)"
assert_contains "$out" '/quit'
t_case 'the key route saves the key with hidden input'
out="$(printf '%s\n' "$KEY" | provider_call antigravity sign_in key 2>&1)"
assert_not_contains "$out" "$KEY"
t_case 'and it is saved'
assert_eq "$(keys_get GEMINI_API_KEY)" "$KEY"
routes_set antigravity key
t_case 'a saved key counts as signed in on the key route'
provider_call antigravity signed_in; assert_rc $? 0
routes_set antigravity account
t_case 'but not on the account route'
STUB_AGY_SIGNED_IN=0 provider_call antigravity refresh_signin
provider_call antigravity signed_in; assert_rc $? 1
keys_remove GEMINI_API_KEY
rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"

# One refresh, then signed_in only reads the cached answer.
refresh() { STUB_AGY_SIGNED_IN="$1" provider_call antigravity refresh_signin; }
t_case 'signed in when agy usage works'
refresh 1; provider_call antigravity signed_in; assert_rc $? 0
t_case 'signed out when agy usage says to sign in'
refresh 0; provider_call antigravity signed_in; assert_rc $? 1
t_case 'a key in the environment alone is not enough'
GEMINI_API_KEY="$KEY" provider_call antigravity signed_in; assert_rc $? 1
t_case 'a key in the environment plus the gemini provider setting is enough'
mkdir -p "$HOME/.gemini/antigravity-cli"
printf '{"modelProvider":"gemini"}\n' >"$HOME/.gemini/antigravity-cli/settings.json"
GEMINI_API_KEY="$KEY" provider_call antigravity signed_in; assert_rc $? 0
t_case 'the setting alone is not enough'
provider_call antigravity signed_in; assert_rc $? 1
t_case 'a short key is not enough'
GEMINI_API_KEY=abc provider_call antigravity signed_in; assert_rc $? 1
t_case 'malformed settings are not enough'
printf '{"modelProvider":' >"$HOME/.gemini/antigravity-cli/settings.json"
GEMINI_API_KEY="$KEY" provider_call antigravity signed_in; assert_rc $? 1
rm -f "$HOME/.gemini/antigravity-cli/settings.json"

# ---- the cached account check
cache="$XDG_STATE_HOME/son-of-anton/antigravity-signin"
t_case 'signed_in never runs agy usage itself (a stub that would say in does not rescue a cached out)'
refresh 0; : >"$STUB_LOG"
STUB_AGY_SIGNED_IN=1 provider_call antigravity signed_in; assert_rc $? 1
t_case 'the cache holds a time and in/out'
refresh 1; [[ "$(cat "$cache")" =~ ^[0-9]+\ in$ ]] && t_ok || t_bad "$(cat "$cache")"
t_case 'a stale answer is unknown, not signed out'
printf '%s out\n' "$(( $(date +%s) - 700 ))" >"$cache"
provider_call antigravity signed_in; assert_rc $? 0
t_case 'no cache yet is unknown, not signed out'
rm -f "$cache"; provider_call antigravity signed_in; assert_rc $? 0
cat >"$T_TMP/bin/agy" <<'AGY'
#!/usr/bin/env bash
[ "${1:-}" = usage ] && { echo 'could not reach the service'; exit 1; }
exit 0
AGY
chmod +x "$T_TMP/bin/agy"
t_case 'a failure that is not "please sign in" (no network) is unknown, not signed out'
PATH="$T_TMP/bin:$PATH" provider_call antigravity refresh_signin
assert_eq "$(cut -d' ' -f2 "$cache")" 'unknown'
t_case 'and so it does not read as signed out'
PATH="$T_TMP/bin:$PATH" provider_call antigravity signed_in; assert_rc $? 0
rm -f "$T_TMP/bin/agy"
t_case 'the cache file does not hold a key'
assert_not_contains "$(cat "$cache")" "$KEY"

# ---- a failed account sign-in keeps its status
cat >"$T_TMP/bin/agy" <<'AGY'
#!/usr/bin/env bash
exit "${STUB_ACCOUNT_RC:-0}"
AGY
chmod +x "$T_TMP/bin/agy"
t_case 'a failed account sign-in keeps its own status'
STUB_ACCOUNT_RC=42 PATH="$T_TMP/bin:$PATH" provider_call antigravity sign_in account >/dev/null 2>&1; assert_rc $? 42
t_case 'a clean exit is success'
STUB_ACCOUNT_RC=0 PATH="$T_TMP/bin:$PATH" provider_call antigravity sign_in account >/dev/null 2>&1; assert_rc $? 0
rm -f "$T_TMP/bin/agy"

# ---- careful mode
check_args() { provider_call antigravity careful_args "$1" "$2"; assert_eq "$(joined "${SOA_ARGS[@]}")" "$3"; }
for use in new resume carry_on; do
    t_case "ask $use has no flag of its own (ask is forced through --settings)"
    check_args ask "$use" ''
    t_case "go $use"; check_args go "$use" '--dangerously-skip-permissions'
done
for mode in ask go; do
    t_case "second opinion is refused in $mode mode"
    provider_call antigravity careful_args "$mode" second_opinion; assert_rc $? 1
    t_case "second opinion note is refused in $mode mode"
    provider_call antigravity careful_note "$mode" second_opinion >/dev/null; assert_rc $? 1
    for use in new resume carry_on; do
        t_case "careful note for $mode $use is one sentence"
        note="$(provider_call antigravity careful_note "$mode" "$use")"
        [ -n "$note" ] && [ "$(printf '%s\n' "$note" | wc -l)" -eq 1 ] && t_ok || t_bad "[$note]"
    done
done
t_case 'unknown careful values are refused'
provider_call antigravity careful_args wild new; assert_rc $? 1
t_case 'ask note says plainly it cannot force asking'
assert_contains "$(provider_call antigravity careful_note ask new)" 'cannot force it to ask'
t_case 'and promises no ask-first'
assert_not_contains "$(provider_call antigravity careful_note ask new)" 'shows you each change'
t_case 'careful is not declared'
provider_can antigravity careful; assert_rc $? 1
t_case 'go note says it acts without asking'
assert_contains "$(provider_call antigravity careful_note go new)" 'without asking'

# ---- commands
t_case 'new chat'
provider_call antigravity command new ask '' "$weird" '' 'hello there' "$T_TMP/extra"
assert_eq "$(joined "${SOA_CMD[@]}")" "agy|--settings={\"agentMode\":\"\"}|--add-dir=$T_TMP/extra|--prompt-interactive=hello there"
t_case 'command records the folder to run in'
assert_eq "$SOA_CMD_CWD" "$weird"
t_case 'new chat in go mode, no prompt'
provider_call antigravity command new go '' "$T_TMP" '' ''
assert_eq "$(joined "${SOA_CMD[@]}")" 'agy|--dangerously-skip-permissions'
t_case 'carry on continues the latest chat'
provider_call antigravity command carry_on ask '' "$T_TMP" '' 'again'
assert_eq "$(joined "${SOA_CMD[@]}")" 'agy|--continue|--settings={"agentMode":""}|--prompt-interactive=again'
t_case 'carry on with an extra folder is refused, not dropped'
out="$(provider_call antigravity command carry_on ask '' "$T_TMP" '' '' "$T_TMP/extra" 2>&1)"; rc=$?
assert_rc "$rc" 1
t_case 'and says why in plain words'
assert_contains "$out" 'Antigravity cannot add a folder when it picks up an earlier chat.'
t_case 'prompt keeps spaces, quotes, dollar, ampersand, semicolon and star'
p='say "hi" $(x) & y; * '"'"'z'"'"
provider_call antigravity command new ask '' "$T_TMP" '' "$p"
assert_eq "${SOA_CMD[${#SOA_CMD[@]}-1]}" "--prompt-interactive=$p"
t_case 'a folder with odd characters stays one element'
provider_call antigravity command new ask '' "$T_TMP" '' '' "$weird"
assert_eq "${SOA_CMD[${#SOA_CMD[@]}-1]}" "--add-dir=$weird"
t_case 'a folder with a comma is fine (the flag is repeated, not split)'
provider_call antigravity command new ask '' "$T_TMP" '' '' "$T_TMP/a,b"
assert_eq "${SOA_CMD[${#SOA_CMD[@]}-1]}" "--add-dir=$T_TMP/a,b"
t_case 'extra options sit before the prompt'
SOA_EXTRA_OPTS=(--sandbox)
provider_call antigravity command new ask '' "$T_TMP" '' 'hi'
SOA_EXTRA_OPTS=()
assert_eq "$(joined "${SOA_CMD[@]}")" 'agy|--settings={"agentMode":""}|--sandbox|--prompt-interactive=hi'
printf '%s\n' "$KEY" | keys_set GEMINI_API_KEY >/dev/null 2>&1
t_case 'a key saved for Gemini does not switch Antigravity to key billing (no route chosen)'
provider_call antigravity command new ask '' "$T_TMP" '' 'hi'
assert_not_contains "$(joined "${SOA_CMD[@]}")" 'modelProvider'
routes_set antigravity account
t_case 'nor on the account route'
provider_call antigravity command new ask '' "$T_TMP" '' 'hi'
assert_not_contains "$(joined "${SOA_CMD[@]}")" 'modelProvider'
routes_set antigravity key
t_case 'on the key route, key mode and ask mode are asked for this run only'
provider_call antigravity command new ask '' "$T_TMP" '' 'hi'
assert_eq "$(joined "${SOA_CMD[@]}")" 'agy|--settings={"agentMode":"","modelProvider":"gemini"}|--prompt-interactive=hi'
t_case 'go mode on the key route sets only the provider'
provider_call antigravity command new go '' "$T_TMP" '' 'hi'
assert_eq "$(joined "${SOA_CMD[@]}")" 'agy|--dangerously-skip-permissions|--settings={"modelProvider":"gemini"}|--prompt-interactive=hi'
t_case 'and the key itself is not in the command'
case "$(joined "${SOA_CMD[@]}")" in *"$KEY"*) t_bad 'key in command' ;; *) t_ok ;; esac
t_case 'keys_run_with hands the key over (ENVSET marker required) on the key route'
: >"$STUB_LOG"
provider_call antigravity command new ask '' "$T_TMP" '' 'hi' && keys_run_with antigravity "${SOA_CMD[@]}"
assert_contains "$(t_stub_log)" 'ENVSET=GEMINI_API_KEY'
keys_remove GEMINI_API_KEY
rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"

danger=(--dangerously-skip-permissions --mode=auto -p --add-dir=/ -- --settings=x)
for action in new carry_on; do
    for bad in "${danger[@]}"; do
        t_case "$action: prompt $bad stays inside its flag"
        provider_call antigravity command "$action" ask '' "$T_TMP" '' "$bad" || { t_bad refused; continue; }
        hit=0
        for el in "${SOA_CMD[@]}"; do [ "$el" = "$bad" ] && hit=1; done
        [ "$hit" -eq 0 ] && [ "${SOA_CMD[${#SOA_CMD[@]}-1]}" = "--prompt-interactive=$bad" ] && t_ok || t_bad "$(joined "${SOA_CMD[@]}")"
    done
    t_case "$action: a saved chat name that is a flag is refused"
    provider_call antigravity command "$action" ask '' "$T_TMP" '--dangerously-skip-permissions' 'x' 2>/dev/null; assert_rc $? 1
    t_case "$action: a folder that is a flag is refused"
    provider_call antigravity command "$action" ask '' '-C/' '' 'x' 2>/dev/null; assert_rc $? 1
    t_case "$action: a relative folder is refused"
    provider_call antigravity command "$action" ask '' 'brain' '' 'x' 2>/dev/null; assert_rc $? 1
    t_case "$action: an extra folder that is a flag is refused"
    provider_call antigravity command "$action" ask '' "$T_TMP" '' 'x' '--add-dir=/' 2>/dev/null; assert_rc $? 1
    t_case "$action: a model that is not offered is refused"
    provider_call antigravity command "$action" ask '--model=x' "$T_TMP" '' 'x' 2>/dev/null; assert_rc $? 1
done
t_case 'resume is refused in plain words (not declared)'
assert_contains "$(provider_call antigravity command resume ask '' "$T_TMP" "$U1" '' 2>&1)" 'This AI cannot do that.'
t_case 'second opinion is refused in plain words (not declared)'
assert_contains "$(provider_call antigravity command second_opinion ask '' "$T_TMP" '' 'q' 2>&1)" 'This AI cannot do that.'
t_case 'no chat id is handed out (core must use the tool own carry-on)'
assert_eq "$(provider_call antigravity new_chat_id)" ''
t_case 'list_chats and chat_since say nothing'
assert_eq "$(provider_call antigravity list_chats "$T_TMP")$(provider_call antigravity chat_since "$T_TMP" 0)" ''

# ---- installed / install / update
t_case 'installed with the stub on PATH'
provider_call antigravity installed; assert_rc $? 0
t_case 'update runs: agy update'
assert_contains "$(provider_call antigravity update)" 'agy updated'

cat >"$T_TMP/bin/curl" <<'CURL'
#!/usr/bin/env bash
out=''; url=''
while [ $# -gt 0 ]; do
    case "$1" in -o) out="$2"; shift ;; --max-time) shift ;; -*) ;; *) url="$1" ;; esac
    shift
done
printf 'CURL %s\n' "$url" >>"$STUB_LOG"
[ -n "${STUB_CURL_FAIL:-}" ] && exit 22
{
    printf '#!/bin/bash\necho INSTALLER RAN\n'
    [ -n "${STUB_INSTALLER_KILL:-}" ] && printf 'kill -%s "$PPID"\nsleep 1\n' "${STUB_INSTALLER_KILL/#1/TERM}"
    [ -n "${STUB_INSTALLER_RC:-}" ] && printf 'exit %s\n' "$STUB_INSTALLER_RC"
} >"$out"
exit 0
CURL
chmod +x "$T_TMP/bin/curl"
mkdir -p "$T_TMP/tmpd"
left() { find "$T_TMP/tmpd" -mindepth 1 | wc -l | tr -d ' '; }
t_case 'install downloads the official installer then runs it'
assert_eq "$(TMPDIR="$T_TMP/tmpd" provider_call antigravity install)" 'INSTALLER RAN'
t_case 'install used the official address'
assert_contains "$(t_stub_log)" 'CURL https://antigravity.google/cli/install.sh'
t_case 'install leaves no temporary file'
assert_eq "$(left)" '0'
t_case 'a failed download leaves no file and fails'
STUB_CURL_FAIL=1 TMPDIR="$T_TMP/tmpd" provider_call antigravity install >/dev/null 2>&1; rc=$?
[ "$rc" -eq 1 ] && [ "$(left)" = 0 ] && t_ok || t_bad "rc $rc"
t_case 'an installer that fails keeps its status and leaves no file'
STUB_INSTALLER_RC=42 TMPDIR="$T_TMP/tmpd" provider_call antigravity install >/dev/null 2>&1; rc=$?
[ "$rc" -eq 42 ] && [ "$(left)" = 0 ] && t_ok || t_bad "rc $rc"
t_case 'a terminated installer leaves no file'
( STUB_INSTALLER_KILL=1 TMPDIR="$T_TMP/tmpd" provider_call antigravity install >/dev/null 2>&1 ); rc=$?
[ "$rc" -eq 143 ] && [ "$(left)" = 0 ] && t_ok || t_bad "rc $rc"
t_case 'an interrupted installer leaves no file'
( STUB_INSTALLER_KILL=INT TMPDIR="$T_TMP/tmpd" provider_call antigravity install >/dev/null 2>&1 ); rc=$?
[ "$rc" -eq 130 ] && [ "$(left)" = 0 ] && t_ok || t_bad "rc $rc"
t_case 'the caller own traps are untouched'
trap 'echo mine' USR1
provider_call antigravity install >/dev/null 2>&1
assert_eq "$(trap -p USR1)" "trap -- 'echo mine' SIGUSR1"
trap - USR1

t_case 'a fresh install that is only in ~/.local/bin is found'
t_only_stubs
mkdir -p "$HOME/.local/bin"; ln -s "$TESTS_DIR/stubs/agy" "$HOME/.local/bin/agy"
provider_call antigravity installed; assert_rc $? 0
t_case 'and it is then on PATH for the commands'
command -v agy >/dev/null; assert_rc $? 0
t_only_stubs
t_case 'building a command also finds it'
provider_call antigravity command new ask '' "$T_TMP" '' 'hi' && command -v agy >/dev/null; assert_rc $? 0
rm -rf "$HOME/.local/bin"
export PATH="$T_TMP/bin:/usr/bin:/bin"
t_case 'missing AI is not installed'
provider_call antigravity installed; assert_rc $? 1

# ---- existing route and start checks
export PATH="$TESTS_DIR/stubs:$PATH"; hash -r
routes_set antigravity existing
t_case 'existing route chosen on purpose: counts without verification, even if agy usage says out'
refresh 0; provider_call antigravity signed_in; assert_rc $? 0
rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"
t_case 'account route: settings that select the key provider are refused at start'
mkdir -p "$HOME/.gemini/antigravity-cli"
printf '{"modelProvider":"gemini"}\n' >"$HOME/.gemini/antigravity-cli/settings.json"
routes_set antigravity account
out="$(provider_call antigravity command new ask '' "$T_TMP" '' 'hi' 2>&1)"; rc=$?
assert_rc "$rc" 1
assert_contains "$out" 'Antigravity is set to use a key'
t_case 'the key and existing routes are not refused for that'
routes_set antigravity key; provider_call antigravity command new ask '' "$T_TMP" '' 'hi' >/dev/null 2>&1; assert_rc $? 0
t_case 'account route: a stray GEMINI_API_KEY in the shell is removed'
rm -f "$HOME/.gemini/antigravity-cli/settings.json"; routes_set antigravity account
: >"$STUB_LOG"; provider_call antigravity command new ask '' "$T_TMP" '' 'hi'
hash -r
GEMINI_API_KEY="$KEY" keys_run_with antigravity "${SOA_CMD[@]}"
assert_contains "$(t_stub_log)" 'BIN=agy'
assert_not_contains "$(t_stub_log)" 'ENVSET'
t_case 'a key that is not shaped like one is refused before saving'
printf 'short\n' | provider_call antigravity sign_in key >/dev/null 2>&1; assert_rc $? 1

# ---- tracing never shows a key, on every route
TSEC='AIzaTRACESECRETaaaaaaaaaaaaaaaa'
tr_out="$T_TMP/atrace"
traced() { : >"$tr_out"; exec 9>"$tr_out"; BASH_XTRACEFD=9; set -x; "$@" >/dev/null 2>&1; set +x; exec 9>&-; unset BASH_XTRACEFD; }
printf '%s\n' "$TSEC" | keys_set GEMINI_API_KEY >/dev/null 2>&1
printf '{"modelProvider":"gemini"}\n' >"$HOME/.gemini/antigravity-cli/settings.json"
for r in key account existing; do
    routes_set antigravity "$r"
    t_case "signed_in on the $r route leaves the secret out of the trace"
    GEMINI_API_KEY="$TSEC" traced provider_call antigravity signed_in
    assert_eq "$(grep -cF -- "$TSEC" "$tr_out")" '0'
done
rm -f "$HOME/.gemini/antigravity-cli/settings.json" "$XDG_CONFIG_HOME/son-of-anton/routes"; keys_remove GEMINI_API_KEY

t_finish
