#!/usr/bin/env bash
# Grok provider (xAI's official Grok Build CLI): exact verified argument sets,
# nothing a person supplies becomes a flag, honest notes, only verified caps.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2119
source "$(dirname "$0")/helpers.sh"
t_sandbox
cp "$SOA_ROOT/providers/grok.sh" "$T_TMP/providers/"
unset XAI_API_KEY GROK_HOME
t_load

joined() { local IFS='|'; printf '%s' "$*"; }
U1=11111111-2222-4333-8444-555555555555
weird="$T_TMP/it's a \"dir\" \$(x) & ; * \\ back"
mkdir -p "$weird"

for fn in "${SOA_PROVIDER_FUNCS[@]}"; do
    t_case "grok provides $fn"
    provider_has grok "$fn"; assert_rc $? 0
done
t_case 'grok is available (an official xAI tool exists)'
provider_available grok; assert_rc $? 0
t_case 'label'
assert_eq "$(provider_call grok label)" 'Grok'
t_case 'only verified capabilities are declared'
assert_eq "$(provider_call grok caps)" 'new carry_on careful'
t_case 'no second opinion: no verified way to switch off add-on tools'
provider_can grok second_opinion; assert_rc $? 1
t_case 'no older chats: listing could not be verified'
provider_can grok older_chats; assert_rc $? 1
t_case 'models: only the usual one (no id could be verified for the supported release)'
assert_eq "$(provider_call grok models)" '|Usual|your Grok default'
t_case 'no relative labels such as newest'
assert_not_contains "$(provider_call grok models)" 'newest'
t_case 'about is plain English (no CLI, no beta jargon)'
assert_not_contains "$(provider_call grok about)" 'CLI'
t_case 'process names'
assert_eq "$(provider_call grok process_names)" 'grok grok-native agent-host'

# ---- careful mode
check_args() { provider_call grok careful_args "$1" "$2"; assert_eq "$(joined "${SOA_ARGS[@]}")" "$3"; }
for use in new resume carry_on; do
    t_case "ask $use"; check_args ask "$use" '--permission-mode|default'
    t_case "go $use"; check_args go "$use" '--always-approve'
done
for mode in ask go; do
    t_case "second opinion is refused in $mode mode"
    provider_call grok careful_args "$mode" second_opinion; assert_rc $? 1
    t_case "second opinion note is refused in $mode mode"
    provider_call grok careful_note "$mode" second_opinion >/dev/null; assert_rc $? 1
    for use in new resume carry_on; do
        t_case "careful note for $mode $use is one sentence"
        note="$(provider_call grok careful_note "$mode" "$use")"
        [ -n "$note" ] && [ "$(printf '%s\n' "$note" | wc -l)" -eq 1 ] && t_ok || t_bad "[$note]"
    done
done
t_case 'careful values outside ask and go are refused'
provider_call grok careful_args wild new; assert_rc $? 1
t_case 'ask note: reads and read-only commands free, asks before changes'
assert_contains "$(provider_call grok careful_note ask new)" 'asks before it changes a file'
t_case 'ask note admits what was already allowed'
assert_contains "$(provider_call grok careful_note ask new)" 'always allow'
t_case 'go note says it acts without asking'
assert_contains "$(provider_call grok careful_note go new)" 'without asking'

# ---- commands
t_case 'new chat with a chosen chat id, extra folder and opening brief'
provider_call grok command new ask '' "$weird" "$U1" 'hello there' "$T_TMP/extra"
assert_eq "$(joined "${SOA_CMD[@]}")" "grok|--session-id|$U1|--permission-mode|default|--add-dir|$T_TMP/extra|--|hello there"
t_case 'command records the folder to run in'
assert_eq "$SOA_CMD_CWD" "$weird"
t_case 'new chat, usual model, no prompt, no id'
provider_call grok command new go '' "$T_TMP" '' ''
assert_eq "$(joined "${SOA_CMD[@]}")" 'grok|--always-approve'
t_case 'carry on continues the latest chat in this folder'
provider_call grok command carry_on ask '' "$T_TMP" '' 'again'
assert_eq "$(joined "${SOA_CMD[@]}")" 'grok|--continue|--permission-mode|default|--|again'
t_case 'carry on with an extra folder is refused, not silently dropped'
out="$(provider_call grok command carry_on ask '' "$T_TMP" '' '' "$T_TMP/extra" 2>&1)"; rc=$?
assert_rc "$rc" 1
t_case 'and the refusal says why in plain words'
assert_contains "$out" 'Grok cannot add a folder when it picks up an earlier chat.'
t_case 'carry on with only empty extra folders is fine'
provider_call grok command carry_on ask '' "$T_TMP" '' '' ''; assert_rc $? 0
t_case 'prompt keeps spaces, quotes, dollar, ampersand, semicolon and star'
p='say "hi" $(x) & y; * '"'"'z'"'"
provider_call grok command new ask '' "$T_TMP" '' "$p"
assert_eq "$(joined "${SOA_CMD[@]}")" "grok|--permission-mode|default|--|$p"
t_case 'a folder with odd characters stays one element'
provider_call grok command new ask '' "$T_TMP" '' '' "$weird"
assert_eq "${SOA_CMD[${#SOA_CMD[@]}-1]}" "$weird"
t_case 'extra options go before the --'
SOA_EXTRA_OPTS=(--no-memory)
provider_call grok command new ask '' "$T_TMP" '' 'hi'
SOA_EXTRA_OPTS=()
assert_eq "$(joined "${SOA_CMD[@]}")" 'grok|--permission-mode|default|--no-memory|--|hi'

danger=(--always-approve --permission-mode=bypassPermissions -p --add-dir=/ --yolo)
for action in new carry_on; do
    for bad in "${danger[@]}"; do
        t_case "$action: prompt $bad stays a prompt after --"
        provider_call grok command "$action" ask '' "$T_TMP" '' "$bad" || { t_bad refused; continue; }
        last=$(( ${#SOA_CMD[@]} - 1 ))
        [ "${SOA_CMD[last]}" = "$bad" ] && [ "${SOA_CMD[last - 1]}" = '--' ] && t_ok || t_bad "$(joined "${SOA_CMD[@]}")"
    done
    t_case "$action: a saved chat name that is a flag is refused"
    provider_call grok command "$action" ask '' "$T_TMP" '--always-approve' 'x' 2>/dev/null; assert_rc $? 1
    t_case "$action: a folder that is a flag is refused"
    provider_call grok command "$action" ask '' '-C/' '' 'x' 2>/dev/null; assert_rc $? 1
    t_case "$action: a relative folder is refused"
    provider_call grok command "$action" ask '' 'brain' '' 'x' 2>/dev/null; assert_rc $? 1
    t_case "$action: an extra folder that is a flag is refused"
    provider_call grok command "$action" ask '' "$T_TMP" '' 'x' '--yolo' 2>/dev/null; assert_rc $? 1
    t_case "$action: a model that is not offered is refused"
    provider_call grok command "$action" ask '--yolo' "$T_TMP" '' 'x' 2>/dev/null; assert_rc $? 1
done
t_case 'resume is refused in plain words (not declared)'
assert_contains "$(provider_call grok command resume ask '' "$T_TMP" "$U1" '' 2>&1)" 'This AI cannot do that.'
t_case 'second opinion is refused in plain words (not declared)'
assert_contains "$(provider_call grok command second_opinion ask '' "$T_TMP" '' 'q' 2>&1)" 'This AI cannot do that.'
t_case 'no chat id is handed out: core must use the tool own carry-on'
assert_eq "$(provider_call grok new_chat_id)" ''
t_case 'list_chats and chat_since say nothing'
assert_eq "$(provider_call grok list_chats "$T_TMP")$(provider_call grok chat_since "$T_TMP" 0)" ''

# ---- installed / signed in / install / update
t_case 'installed with the stub on PATH'
provider_call grok installed; assert_rc $? 0
t_case 'signed out in a fresh home'
provider_call grok signed_in; assert_rc $? 1
XKEY=xai-dummydummydummydummydummy
mkdir -p "$HOME/.grok"
auth="$HOME/.grok/auth.json"
t_case 'signed in with a saved sign-in that holds a key'
printf '{"https://accounts.x.ai/sign-in":{"key":"abc","other":1}}\n' >"$auth"
provider_call grok signed_in; assert_rc $? 0
t_case 'the old test file {"k":1} is NOT a sign-in'
printf '{"k":1}\n' >"$auth"
provider_call grok signed_in; assert_rc $? 1
t_case 'an entry with an empty key is not a sign-in'
printf '{"x":{"key":""}}\n' >"$auth"
provider_call grok signed_in; assert_rc $? 1
t_case 'an entry with a key of the wrong type is not a sign-in'
printf '{"x":{"key":5}}\n' >"$auth"
provider_call grok signed_in; assert_rc $? 1
t_case 'malformed JSON is not a sign-in'
printf '{"x":{"key":"abc"' >"$auth"
provider_call grok signed_in; assert_rc $? 1
t_case 'a JSON list is not a sign-in'
printf '[{"key":"abc"}]\n' >"$auth"
provider_call grok signed_in; assert_rc $? 1
t_case 'an empty sign-in file is signed out'
: >"$auth"
provider_call grok signed_in; assert_rc $? 1
rm -f "$auth"
t_case 'signed in with an API key that starts xai-'
XAI_API_KEY="$XKEY" provider_call grok signed_in; assert_rc $? 0
t_case 'an API key that does not start xai- is not a sign-in'
XAI_API_KEY=x provider_call grok signed_in; assert_rc $? 1
t_case 'a too-short xai- key is not a sign-in'
XAI_API_KEY=xai-abc provider_call grok signed_in; assert_rc $? 1
t_case 'an empty API key is signed out'
XAI_API_KEY='' provider_call grok signed_in; assert_rc $? 1
t_case 'GROK_HOME moves the folder that is checked'
mkdir -p "$T_TMP/gh"; printf '{"a":{"key":"abc"}}\n' >"$T_TMP/gh/auth.json"
GROK_HOME="$T_TMP/gh" provider_call grok signed_in; assert_rc $? 0

t_case 'sign in uses the code flow and explains it'
out="$(provider_call grok sign_in 2>&1)"
assert_contains "$out" 'short code'
t_case 'sign in runs: grok login --device-auth'
assert_contains "$(t_stub_log | tr '\n' ' ')" 'ARG=login ARG=--device-auth'
t_case 'update runs: grok update'
assert_contains "$(provider_call grok update)" 'grok updated'

# Install: the official installer is downloaded to a file, then run.
t_stub curl <<'CURL'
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
t_case 'install downloads the official installer then runs it'
out="$(provider_call grok install)"
assert_eq "$out" 'INSTALLER RAN'
t_case 'install used the official address'
assert_contains "$(t_stub_log)" 'CURL https://x.ai/cli/unified/install.sh'
t_case 'install leaves no temporary file behind'
mkdir -p "$T_TMP/tmpd"
TMPDIR="$T_TMP/tmpd" provider_call grok install >/dev/null
assert_eq "$(find "$T_TMP/tmpd" -mindepth 1 | wc -l | tr -d ' ')" '0'
t_case 'a failed download leaves no temporary file'
STUB_CURL_FAIL=1 TMPDIR="$T_TMP/tmpd" provider_call grok install >/dev/null 2>&1
assert_eq "$(find "$T_TMP/tmpd" -mindepth 1 | wc -l | tr -d ' ')" '0'
t_case 'an installer that fails keeps its status and leaves no file'
STUB_INSTALLER_RC=42 TMPDIR="$T_TMP/tmpd" provider_call grok install >/dev/null 2>&1; rc=$?
[ "$rc" -eq 42 ] && [ "$(find "$T_TMP/tmpd" -mindepth 1 | wc -l | tr -d ' ')" -eq 0 ] && t_ok || t_bad "rc $rc"
t_case 'an installer that is cancelled (terminated) leaves no file'
( STUB_INSTALLER_KILL=1 TMPDIR="$T_TMP/tmpd" provider_call grok install >/dev/null 2>&1 ); rc=$?
[ "$rc" -eq 143 ] && [ "$(find "$T_TMP/tmpd" -mindepth 1 | wc -l | tr -d ' ')" -eq 0 ] && t_ok || t_bad "rc $rc"
t_case 'an installer that is interrupted (Ctrl-C) leaves no file'
( STUB_INSTALLER_KILL=INT TMPDIR="$T_TMP/tmpd" t_sigint_default bash -c 'source "$SOA_ROOT/lib/load.sh"; soa_load_libs; provider_call grok install' >/dev/null 2>&1 ); rc=$?
[ "$rc" -eq 130 ] && [ "$(find "$T_TMP/tmpd" -mindepth 1 | wc -l | tr -d ' ')" -eq 0 ] && t_ok || t_bad "rc $rc"
t_case 'the caller own traps are not changed by an install'
trap 'echo mine' USR1
provider_call grok install >/dev/null 2>&1
assert_eq "$(trap -p USR1)" "trap -- 'echo mine' SIGUSR1"
trap - USR1
t_case 'a failed download is a failure, not a run'
STUB_CURL_FAIL=1 provider_call grok install >/dev/null 2>&1; assert_rc $? 1

t_case 'a fresh install that is only in the Grok folder is found'
t_only_stubs
mkdir -p "$HOME/.grok/bin"; t_wrap_tool "$TESTS_DIR/stubs/grok" "$HOME/.grok/bin" grok
provider_call grok installed; assert_rc $? 0
t_case 'and it is then on PATH for the commands'
command -v grok >/dev/null; assert_rc $? 0
t_only_stubs
t_case 'building a command also finds it'
provider_call grok command new ask '' "$T_TMP" '' 'hi' && command -v grok >/dev/null; assert_rc $? 0
rm -rf "$HOME/.grok/bin"
export PATH="$T_TMP/bin:/usr/bin:/bin"
t_case 'missing AI is not installed'
provider_call grok installed; assert_rc $? 1

export PATH="$T_TMP/bin:$TESTS_DIR/stubs:/usr/local/bin:/usr/bin:/bin"
SAVEKEY='xai-dummydummydummydummydummy'

# ---- sign-in routes and saved keys
t_case 'routes: the account suggested first'
assert_eq "$(provider_call grok sign_in_methods | cut -d'|' -f1 | tr '\n' ' ')" 'account key existing '
t_case 'every route line has id, label and a note'
bad=0; while IFS='|' read -r a b c d; do [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ -z "$d" ] || bad=1; done < <(provider_call grok sign_in_methods)
assert_eq "$bad" '0'
t_case 'the key route says pay as you go'
assert_contains "$(provider_call grok sign_in_methods | grep '^key|')" 'pay as you go'
t_case 'the account route says what plan it needs'
assert_contains "$(provider_call grok sign_in_methods | grep '^account|')" 'Grok plan'
t_case 'the variable the tool reads'
assert_eq "$(provider_call grok key_env)" 'XAI_API_KEY'
t_case 'an unknown route is refused'
provider_call grok sign_in bogus >/dev/null 2>&1; assert_rc $? 1
t_case 'the key route saves the key with hidden input'
out="$(printf '%s\n' "$SAVEKEY" | provider_call grok sign_in key 2>&1)"
assert_not_contains "$out" "$SAVEKEY"
t_case 'and it is saved under the right name'
assert_eq "$(keys_get XAI_API_KEY)" "$SAVEKEY"
routes_set grok key
t_case 'a saved key counts as signed in'
provider_call grok signed_in; assert_rc $? 0
t_case 'a saved key that is too short does not count'
keys_remove XAI_API_KEY; printf 'abc\n' | keys_set XAI_API_KEY >/dev/null 2>&1
provider_call grok signed_in; assert_rc $? 1
keys_remove XAI_API_KEY
t_case 'after removing the key it is signed out again'
provider_call grok signed_in; assert_rc $? 1
t_case 'keys_env_for hands the saved key over on the key route'
printf '%s\n' "$SAVEKEY" | keys_set XAI_API_KEY >/dev/null 2>&1
keys_env_for grok
assert_eq "${KEYS_ENV[*]}" "XAI_API_KEY=$SAVEKEY"
t_case 'keys_run_with delivers the key in the AI environment (ENVSET marker required)'
: >"$STUB_LOG"
provider_call grok command new ask '' "$T_TMP" '' 'hi' && keys_run_with grok "${SOA_CMD[@]}"
assert_contains "$(t_stub_log)" 'ENVSET=XAI_API_KEY'
t_case 'and the key is nowhere in the logged arguments'
assert_not_contains "$(t_stub_log)" "$SAVEKEY"
t_case 'on the account route nothing is handed over'
routes_set grok account; : >"$STUB_LOG"
provider_call grok command new ask '' "$T_TMP" '' 'hi' && keys_run_with grok "${SOA_CMD[@]}"
assert_not_contains "$(t_stub_log)" 'ENVSET'
t_case 'with no route chosen nothing is handed over either'
rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"; : >"$STUB_LOG"
provider_call grok command new ask '' "$T_TMP" '' 'hi' && keys_run_with grok "${SOA_CMD[@]}"
assert_not_contains "$(t_stub_log)" 'ENVSET'
t_case 'a saved key does not count on the account route'
routes_set grok account
provider_call grok signed_in; assert_rc $? 1
keys_remove XAI_API_KEY

# ---- routes decide which credentials count
mkdir -p "$HOME/.grok"
printf '{"https://x":{"key":"session-key-value"}}\n' >"$HOME/.grok/auth.json"
unset XAI_API_KEY GROK_HOME
t_case 'account route: a login session counts'
routes_set grok account; provider_call grok signed_in; assert_rc $? 0
t_case 'key route: a login session does not count'
routes_set grok key; provider_call grok signed_in; assert_rc $? 1
t_case 'key route: a key in the environment counts'
XAI_API_KEY="$SAVEKEY" provider_call grok signed_in; assert_rc $? 0
rm -f "$HOME/.grok/auth.json"
t_case 'account route: a key in the environment does not count'
routes_set grok account; XAI_API_KEY="$SAVEKEY" provider_call grok signed_in; assert_rc $? 1
t_case 'existing route: a per-model api_key in Grok own settings counts'
routes_set grok existing
printf '[model.grok-build]\napi_key = "xai-dummydummydummy"\n' >"$HOME/.grok/config.toml"
provider_call grok signed_in; assert_rc $? 0
t_case 'existing route: an external sign-in command counts'
printf '[auth]\nauth_provider_command = "/usr/local/bin/provider"\n' >"$HOME/.grok/config.toml"
provider_call grok signed_in; assert_rc $? 0
rm -f "$HOME/.grok/config.toml"
t_case 'existing route chosen on purpose: counts without verification'
provider_call grok signed_in; assert_rc $? 0
rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"
t_case 'no route chosen and nothing there: not signed in'
provider_call grok signed_in; assert_rc $? 1
t_case 'no route chosen: an empty api_key does not count'
printf '[model.x]\napi_key = ""\n' >"$HOME/.grok/config.toml"
provider_call grok signed_in; assert_rc $? 1
rm -f "$HOME/.grok/config.toml"
routes_set grok existing
t_case 'a key cannot be added while a login session exists (Grok uses the session first)'
printf '{"https://x":{"key":"session-key-value"}}\n' >"$HOME/.grok/auth.json"
out="$(printf '%s\n' "$SAVEKEY" | provider_call grok sign_in key 2>&1)"; rc=$?
assert_rc "$rc" 1
t_case 'and it says how to switch, in plain words'
assert_contains "$out" 'grok logout'
t_case 'and no key was saved'
keys_get XAI_API_KEY >/dev/null; assert_rc $? 1
rm -f "$HOME/.grok/auth.json" "$XDG_CONFIG_HOME/son-of-anton/routes"
t_case 'the cost wording does not claim a full plan list'
assert_not_contains "$(provider_call grok sign_in_methods)" 'SuperGrok'

# ---- a failed account sign-in keeps its status
t_stub grok <<'G'
#!/usr/bin/env bash
exit "${STUB_ACCOUNT_RC:-0}"
G
t_case 'a failed account sign-in keeps its own status'
STUB_ACCOUNT_RC=42 provider_call grok sign_in account >/dev/null 2>&1; assert_rc $? 42
rm -f "$T_TMP/bin/grok"

# ---- the chosen route is what is used at start
hash -r
unset XAI_API_KEY; rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"
printf '%s\n' "$SAVEKEY" | keys_set XAI_API_KEY >/dev/null 2>&1
routes_set grok key
t_case 'key route: a login added AFTER key setup is caught at start'
printf '{"https://x":{"key":"session-key-value"}}\n' >"$HOME/.grok/auth.json"
out="$(provider_call grok command new ask '' "$T_TMP" '' 'hi' 2>&1)"; rc=$?
assert_rc "$rc" 1
t_case 'with a plain message saying what to do'
assert_contains "$out" 'grok logout'
rm -f "$HOME/.grok/auth.json"
t_case 'key route: a key in Grok own settings is caught at start too'
printf '[model.a]\napi_key = "xai-something-else-aaaa"\n' >"$HOME/.grok/config.toml"
provider_call grok command new ask '' "$T_TMP" '' 'hi' >/dev/null 2>&1; assert_rc $? 1
t_case 'account route: a key in Grok own settings beats the login, so it is caught'
routes_set grok account; provider_call grok command new ask '' "$T_TMP" '' 'hi' >/dev/null 2>&1; assert_rc $? 1
rm -f "$HOME/.grok/config.toml"
t_case 'no competing login: it starts'
routes_set grok key; provider_call grok command new ask '' "$T_TMP" '' 'hi' >/dev/null 2>&1; assert_rc $? 0
t_case 'account route: a stray XAI_API_KEY in the shell is removed'
routes_set grok account
: >"$STUB_LOG"; provider_call grok command new ask '' "$T_TMP" '' 'hi'
XAI_API_KEY="$SAVEKEY" keys_run_with grok "${SOA_CMD[@]}"
assert_contains "$(t_stub_log)" 'BIN=grok'
assert_not_contains "$(t_stub_log)" 'ENVSET'
t_case 'existing route: nothing is removed'
routes_set grok existing
: >"$STUB_LOG"; provider_call grok command new ask '' "$T_TMP" '' 'hi'
XAI_API_KEY="$SAVEKEY" keys_run_with grok "${SOA_CMD[@]}"
assert_contains "$(t_stub_log)" 'ENVSET=XAI_API_KEY'
t_case 'a key that is not shaped like one is refused before saving'
printf 'short\n' | provider_call grok sign_in key >/dev/null 2>&1; assert_rc $? 1
assert_eq "$(keys_get XAI_API_KEY)" "$SAVEKEY"

# ---- tracing never shows a key, on every route
TSEC='xai-TRACESECRETaaaaaaaaaaaaaaaa'
tr_out="$T_TMP/ktrace"
traced() { : >"$tr_out"; exec 9>"$tr_out"; BASH_XTRACEFD=9; set -x; "$@" >/dev/null 2>&1; set +x; exec 9>&-; unset BASH_XTRACEFD; }
printf '%s\n' "$TSEC" | keys_set XAI_API_KEY >/dev/null 2>&1
printf '{"https://x":{"key":"%s"}}\n' "$TSEC" >"$HOME/.grok/auth.json"
for r in key account existing; do
    routes_set grok "$r"
    t_case "signed_in on the $r route leaves the secret out of the trace"
    XAI_API_KEY="$TSEC" traced provider_call grok signed_in
    assert_eq "$(grep -cF -- "$TSEC" "$tr_out")" '0'
done
t_case 'the start check leaves the secret out of the trace too'
XAI_API_KEY="$TSEC" traced provider_call grok command new ask '' "$T_TMP" '' 'hi'
assert_eq "$(grep -cF -- "$TSEC" "$tr_out")" '0'
rm -f "$HOME/.grok/auth.json" "$XDG_CONFIG_HOME/son-of-anton/routes"; keys_remove XAI_API_KEY

# ---- conservative: ANY uncommented api_key or env_key counts on account and key
unset XAI_API_KEY; rm -f "$HOME/.grok/auth.json"
keys_set XAI_API_KEY </dev/null >/dev/null 2>&1
starts() { provider_call grok command new ask '' "$T_TMP" '' 'hi' >/dev/null 2>&1; }
conf() { printf '%s\n' "$1" >"$HOME/.grok/config.toml"; }
for r in account key; do
    routes_set grok "$r"
    t_case "$r route: a single-quoted api_key is competing"
    conf "[model.a]
api_key = 'xai-aaaaaaaaaaaaaaaaaaaa'"; starts; assert_rc $? 1
    t_case "$r route: an env_key naming another variable is competing"
    conf '[model.a]
env_key = "MY_OWN_KEY"'; starts; assert_rc $? 1
    t_case "$r route: extra spacing does not hide it"
    conf '[model.a]
   api_key     =     "x"'; starts; assert_rc $? 1
    t_case "$r route: no spaces at all does not hide it"
    conf '[model.a]
api_key="x"'; starts; assert_rc $? 1
    t_case "$r route: an inline table does not hide it"
    conf 'model = { a = { api_key = "x", other = 1 } }'; starts; assert_rc $? 1
    t_case "$r route: a quoted key name does not hide it"
    conf '[model.a]
"api_key" = "x"'; starts; assert_rc $? 1
    t_case "$r route: a # inside a string earlier on the line does not hide api_key"
    conf 'model = { name = "a#b", api_key = "x" }'; starts; assert_rc $? 1
    t_case "$r route: a # inside a string earlier on the line does not hide env_key"
    conf 'name = "a#b", env_key = "X"'; starts; assert_rc $? 1
    t_case "$r route: a trailing comment that mentions api_key counts (deliberate false alarm)"
    conf 'model = "x"  # api_key = old'; starts; assert_rc $? 1
    t_case "$r route: an indented whole-line comment is not competing"
    conf '   	# api_key = "x"'; starts; assert_rc $? 0
    t_case "$r route: an escaped quoted key (\\u0061pi_key) is cannot-tell, refused"
    conf '[model.a]
"\u0061pi_key" = "x"'; starts; assert_rc $? 1
    t_case "$r route: an escaped env_key in an inline table is refused"
    conf 'm = { "\U00000065nv_key" = "NAME" }'; starts; assert_rc $? 1
    t_case "$r route: an escape only inside a comment is not competing"
    conf '# "\u0061pi_key" = "x"'; starts; assert_rc $? 0
    t_case "$r route: a commented-out line is not competing"
    conf '[model.a]
# api_key = "x"
  # env_key = "Y"'; starts; assert_rc $? 0
    t_case "$r route: a similar name (my_api_keys) is not competing"
    conf '[model.a]
my_api_keys = 1'; starts; assert_rc $? 0
    t_case "$r route: the refusal never prints the value and points to the existing route"
    conf '[model.a]
api_key = "SHOULD-NOT-APPEAR"'
    out="$(provider_call grok command new ask '' "$T_TMP" '' 'hi' 2>&1)"
    assert_not_contains "$out" 'SHOULD-NOT-APPEAR'
    assert_contains "$out" 'Use what is already set up on this computer'
done
routes_set grok existing
t_case 'existing route: still starts with a key in the config'
conf '[model.a]
env_key = "MY_OWN_KEY"
api_key = '"'"'x'"'"; starts; assert_rc $? 0
rm -f "$HOME/.grok/config.toml" "$XDG_CONFIG_HOME/son-of-anton/routes"

t_finish
