#!/usr/bin/env bash
# Gemini provider: exact verified argument sets, nothing a person supplies
# becomes a flag, honest notes, and only verified capabilities.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2119,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
cp "$SOA_ROOT/providers/gemini.sh" "$T_TMP/providers/"
unset GEMINI_API_KEY GOOGLE_API_KEY GOOGLE_GENAI_USE_VERTEXAI GEMINI_CLI_HOME
t_load

joined() { local IFS='|'; printf '%s' "$*"; }
U1=11111111-2222-4333-8444-555555555555
weird="$T_TMP/it's a \"dir\" \$(x) & ; * \\ back"
mkdir -p "$weird"

for fn in "${SOA_PROVIDER_FUNCS[@]}"; do
    t_case "gemini provides $fn"
    provider_has gemini "$fn"; assert_rc $? 0
done
t_case 'gemini is available'
provider_available gemini; assert_rc $? 0
t_case 'label'
assert_eq "$(provider_call gemini label)" 'Gemini'
t_case 'about is plain English (no CLI)'
assert_not_contains "$(provider_call gemini about)" 'CLI'
t_case 'about says what is needed'
assert_contains "$(provider_call gemini about)" 'business'
t_case 'only verified capabilities are declared'
assert_eq "$(provider_call gemini caps)" 'new carry_on careful'
t_case 'no second opinion: it cannot be the second AI'
provider_can gemini second_opinion; assert_rc $? 1
t_case 'no older chats: listing could not be verified'
provider_can gemini older_chats; assert_rc $? 1
t_case 'models: first is the usual one and means no model flag'
assert_eq "$(provider_call gemini models | head -n1 | cut -d'|' -f1)" ''
t_case 'models offer the documented aliases'
assert_eq "$(provider_call gemini models | cut -d'|' -f1 | tr '\n' ' ')" ' pro flash flash-lite '
t_case 'second opinion model is the usual one'
assert_eq "$(provider_call gemini opinion_model)" ''
t_case 'process names'
assert_eq "$(provider_call gemini process_names)" 'gemini'

# ---- careful mode
check_args() { provider_call gemini careful_args "$1" "$2"; assert_eq "$(joined "${SOA_ARGS[@]}")" "$3"; }
for use in new resume carry_on; do
    t_case "ask $use"; check_args ask "$use" '--approval-mode=default'
    t_case "go $use"; check_args go "$use" '--approval-mode=yolo'
done
for mode in ask go; do
    t_case "second opinion is refused in $mode mode (no verified read-only set)"
    provider_call gemini careful_args "$mode" second_opinion; assert_rc $? 1
    t_case "second opinion note is refused in $mode mode"
    provider_call gemini careful_note "$mode" second_opinion >/dev/null; assert_rc $? 1
done
t_case 'unknown careful values are refused'
provider_call gemini careful_args wild new; assert_rc $? 1
for mode in ask go; do
    for use in new resume carry_on; do
        t_case "careful note for $mode $use is one sentence"
        note="$(provider_call gemini careful_note "$mode" "$use")"
        [ -n "$note" ] && [ "$(printf '%s\n' "$note" | wc -l)" -eq 1 ] && t_ok || t_bad "[$note]"
    done
done
t_case 'ask note admits what was already allowed'
assert_contains "$(provider_call gemini careful_note ask new)" 'always allow'
t_case 'ask note does not promise more than it checked'
assert_not_contains "$(provider_call gemini careful_note ask new)" 'never'
t_case 'go note says it acts without asking'
assert_contains "$(provider_call gemini careful_note go new)" 'without asking'

# ---- commands: every value is glued to its option, so none can be a flag
t_case 'new chat'
provider_call gemini command new ask pro "$weird" '' 'hello there' "$T_TMP/extra"
assert_eq "$(joined "${SOA_CMD[@]}")" "gemini|--model=pro|--approval-mode=default|--include-directories=$T_TMP/extra|--prompt-interactive=hello there"
t_case 'command records the folder to run in'
assert_eq "$SOA_CMD_CWD" "$weird"
t_case 'new chat, usual model, no prompt'
provider_call gemini command new go '' "$T_TMP" '' ''
assert_eq "$(joined "${SOA_CMD[@]}")" 'gemini|--approval-mode=yolo'
t_case 'carry on continues the latest chat in this folder'
provider_call gemini command carry_on ask flash "$T_TMP" '' ''
assert_eq "$(joined "${SOA_CMD[@]}")" 'gemini|--model=flash|--approval-mode=default|--resume=latest'
t_case 'prompt keeps spaces, quotes, dollar, ampersand, semicolon and star'
p='say "hi" $(x) & y; * '"'"'z'"'"
provider_call gemini command new ask '' "$T_TMP" '' "$p"
assert_eq "${SOA_CMD[${#SOA_CMD[@]}-1]}" "--prompt-interactive=$p"
t_case 'a folder with odd characters stays one element'
provider_call gemini command new ask '' "$T_TMP" '' '' "$weird"
assert_eq "${SOA_CMD[${#SOA_CMD[@]}-1]}" "--include-directories=$weird"
t_case 'extra options sit before the prompt'
SOA_EXTRA_OPTS=(--screen-reader)
provider_call gemini command new ask '' "$T_TMP" '' 'hi'
SOA_EXTRA_OPTS=()
assert_eq "$(joined "${SOA_CMD[@]}")" 'gemini|--approval-mode=default|--screen-reader|--prompt-interactive=hi'
t_case 'a folder with a comma is refused (Gemini would split it)'
provider_call gemini command new ask '' "$T_TMP" '' 'x' "$T_TMP/a,b" 2>/dev/null; assert_rc $? 1

danger=(--yolo --approval-mode=yolo -p -- --include-directories=/)
for action in new carry_on; do
    for bad in "${danger[@]}"; do
        t_case "$action: prompt $bad stays inside its option"
        provider_call gemini command "$action" ask '' "$T_TMP" '' "$bad" || { t_bad refused; continue; }
        hit=0
        for el in "${SOA_CMD[@]}"; do [ "$el" = "$bad" ] && hit=1; done
        [ "$hit" -eq 0 ] && [ "${SOA_CMD[${#SOA_CMD[@]}-1]}" = "--prompt-interactive=$bad" ] && t_ok || t_bad "$(joined "${SOA_CMD[@]}")"
    done
    t_case "$action: a saved chat name that is a flag is refused"
    provider_call gemini command "$action" ask '' "$T_TMP" '--yolo' 'x' 2>/dev/null; assert_rc $? 1
    t_case "$action: a folder that is a flag is refused"
    provider_call gemini command "$action" ask '' '-C/' '' 'x' 2>/dev/null; assert_rc $? 1
    t_case "$action: a relative folder is refused"
    provider_call gemini command "$action" ask '' 'brain' '' 'x' 2>/dev/null; assert_rc $? 1
    t_case "$action: an extra folder that is a flag is refused"
    provider_call gemini command "$action" ask '' "$T_TMP" '' 'x' '--yolo' 2>/dev/null; assert_rc $? 1
    t_case "$action: a model that is not offered is refused"
    provider_call gemini command "$action" ask '--yolo' "$T_TMP" '' 'x' 2>/dev/null; assert_rc $? 1
done
t_case 'resume is refused in plain words (not declared)'
assert_contains "$(provider_call gemini command resume ask '' "$T_TMP" "$U1" '' 2>&1)" 'This AI cannot do that.'
t_case 'second opinion is refused in plain words (not declared)'
assert_contains "$(provider_call gemini command second_opinion ask '' "$T_TMP" '' 'q' 2>&1)" 'This AI cannot do that.'
t_case 'new chat id: Gemini picks its own'
assert_eq "$(provider_call gemini new_chat_id)" ''
t_case 'list_chats and chat_since say nothing'
assert_eq "$(provider_call gemini list_chats "$T_TMP")$(provider_call gemini chat_since "$T_TMP" 0)" ''

# ---- installed / signed in / install / update
t_case 'installed with the stub on PATH'
provider_call gemini installed; assert_rc $? 0
t_case 'signed out in a fresh home'
provider_call gemini signed_in; assert_rc $? 1
KEY=AIzaSyDUMMYDUMMYDUMMYDUMMYDUMMY12345
t_case 'signed in with an API key of the right shape'
GEMINI_API_KEY="$KEY" provider_call gemini signed_in; assert_rc $? 0
t_case 'an empty API key is not signed in'
GEMINI_API_KEY='' provider_call gemini signed_in; assert_rc $? 1
t_case 'a too-short API key is not signed in'
GEMINI_API_KEY=abc provider_call gemini signed_in; assert_rc $? 1
t_case 'an API key with a space in it is not signed in'
GEMINI_API_KEY="AIza dummy dummy dummy dummy dummy" provider_call gemini signed_in; assert_rc $? 1
t_case 'Vertex key needs the Vertex switch'
GOOGLE_API_KEY="$KEY" provider_call gemini signed_in; assert_rc $? 1
t_case 'Vertex key with the Vertex switch counts'
GOOGLE_API_KEY="$KEY" GOOGLE_GENAI_USE_VERTEXAI=true provider_call gemini signed_in; assert_rc $? 0

mkdir -p "$HOME/.gemini"
creds="$HOME/.gemini/oauth_creds.json"
t_case 'a saved Google sign-in with a refresh token counts'
printf '{"access_token":"a","refresh_token":"r","expiry_date":1}\n' >"$creds"
provider_call gemini signed_in; assert_rc $? 0
t_case 'the old test file {"a":1} is NOT a sign-in'
printf '{"a":1}\n' >"$creds"
provider_call gemini signed_in; assert_rc $? 1
t_case 'malformed JSON is not a sign-in'
printf '{"refresh_token":"r"' >"$creds"
provider_call gemini signed_in; assert_rc $? 1
t_case 'an empty refresh token is not a sign-in'
printf '{"refresh_token":""}\n' >"$creds"
provider_call gemini signed_in; assert_rc $? 1
t_case 'a refresh token of the wrong type is not a sign-in'
printf '{"refresh_token":5}\n' >"$creds"
provider_call gemini signed_in; assert_rc $? 1
t_case 'a JSON list is not a sign-in'
printf '["refresh_token"]\n' >"$creds"
provider_call gemini signed_in; assert_rc $? 1
t_case 'an empty file is not a sign-in'
: >"$creds"
provider_call gemini signed_in; assert_rc $? 1
rm -f "$creds"
t_case 'a chosen sign-in method in settings alone is NOT a sign-in'
printf '{"security":{"auth":{"selectedType":"oauth-personal"}}}\n' >"$HOME/.gemini/settings.json"
provider_call gemini signed_in; assert_rc $? 1
t_case 'without jq a saved sign-in cannot be confirmed'
printf '{"refresh_token":"r"}\n' >"$creds"
OLD_PATH="$PATH"; _t_hide_jq
provider_call gemini signed_in; assert_rc $? 1
export PATH="$OLD_PATH"; ln -sf "$T_JQ" "$T_TMP/bin/jq"
rm -f "$creds"
t_case 'GEMINI_CLI_HOME moves the folder that is checked'
mkdir -p "$T_TMP/other/.gemini"; printf '{"refresh_token":"r"}\n' >"$T_TMP/other/.gemini/oauth_creds.json"
GEMINI_CLI_HOME="$T_TMP/other" provider_call gemini signed_in; assert_rc $? 0

cat >"$T_TMP/bin/npm" <<'NPM'
#!/usr/bin/env bash
printf 'NPM'; printf ' %s' "$@"; printf '\n'
NPM
printf '#!/bin/sh\necho v22.0.0\n' >"$T_TMP/bin/node"
chmod +x "$T_TMP/bin/npm" "$T_TMP/bin/node"
# Core's Node helpers: installs and updates go under ~/.local (no admin rights)
# and only for the copy that runs (see test_gemini_copy.sh for the full set).
t_case 'install uses the official npm package, under the launcher prefix'
out="$( ( PATH="$T_TMP/bin:/usr/bin:/bin"; rm -f "$T_TMP/bin/gemini"; provider_call gemini install ) 2>&1 )"
assert_contains "$out" "NPM install -g --prefix $HOME/.local @google/gemini-cli@latest"
t_case 'update uses the official npm package, under the launcher prefix'
mkdir -p "$HOME/.local/lib/node_modules/@google/gemini-cli/bin" "$HOME/.local/bin"
printf '#!/bin/sh\nexit 0\n' >"$HOME/.local/lib/node_modules/@google/gemini-cli/bin/gemini"
chmod +x "$HOME/.local/lib/node_modules/@google/gemini-cli/bin/gemini"
ln -sf "$HOME/.local/lib/node_modules/@google/gemini-cli/bin/gemini" "$HOME/.local/bin/gemini"
out="$( ( PATH="$HOME/.local/bin:$T_TMP/bin:/usr/bin:/bin"; provider_call gemini update ) 2>&1 )"
assert_eq "$out" "NPM install -g --prefix $HOME/.local @google/gemini-cli@latest"
rm -f "$HOME/.local/bin/gemini" "$T_TMP/bin/node"
rm -f "$T_TMP/bin/npm"
# Hide every real npm so nothing is ever installed for real.
mkdir -p "$T_TMP/nonpm"
for f in /usr/bin/* /bin/*; do [ "${f##*/}" = npm ] || ln -sf "$f" "$T_TMP/nonpm/${f##*/}" 2>/dev/null; done
OLD_PATH="$PATH"; export PATH="$T_TMP/bin:$T_TMP/nonpm"
t_case 'install without Node says so plainly and fails'
out="$(provider_call gemini install 2>&1)"; rc=$?
[ "$rc" -eq 1 ] && t_ok || t_bad "rc $rc"
t_case 'install message has no jargon command lines'
assert_contains "$out" 'free helper program called Node'
export PATH="$OLD_PATH"
t_case 'sign in tells the person how to get back'
assert_contains "$(provider_call gemini sign_in 2>&1 </dev/null)" '/quit'

t_case 'missing AI is not installed'
t_only_stubs
provider_call gemini installed; assert_rc $? 1

export PATH="$T_TMP/bin:$TESTS_DIR/stubs:/usr/local/bin:/usr/bin:/bin"
SAVEKEY='AIzaSyDUMMYDUMMYDUMMYDUMMYDUMMY12345'

# ---- sign-in routes and saved keys
rm -f "$HOME/.gemini/settings.json"
t_case 'routes: the key suggested first'
assert_eq "$(provider_call gemini sign_in_methods | cut -d'|' -f1 | tr '\n' ' ')" 'key account existing '
t_case 'every route line has id, label and a note'
bad=0; while IFS='|' read -r a b c d; do [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ -z "$d" ] || bad=1; done < <(provider_call gemini sign_in_methods)
assert_eq "$bad" '0'
t_case 'the key route says pay as you go'
assert_contains "$(provider_call gemini sign_in_methods | grep '^key|')" 'pay as you go'
t_case 'the account route says what plan it needs'
assert_contains "$(provider_call gemini sign_in_methods | grep '^account|')" 'business'
t_case 'the variable the tool reads'
assert_eq "$(provider_call gemini key_env)" 'GEMINI_API_KEY'
t_case 'an unknown route is refused'
provider_call gemini sign_in bogus >/dev/null 2>&1; assert_rc $? 1
t_case 'the key route saves the key with hidden input'
out="$(printf '%s\n' "$SAVEKEY" | provider_call gemini sign_in key 2>&1)"
assert_not_contains "$out" "$SAVEKEY"
t_case 'and it is saved under the right name'
assert_eq "$(keys_get GEMINI_API_KEY)" "$SAVEKEY"
routes_set gemini key
t_case 'a saved key counts as signed in'
provider_call gemini signed_in; assert_rc $? 0
t_case 'a saved key that is too short does not count'
keys_remove GEMINI_API_KEY; printf 'abc\n' | keys_set GEMINI_API_KEY >/dev/null 2>&1
provider_call gemini signed_in; assert_rc $? 1
keys_remove GEMINI_API_KEY
t_case 'after removing the key it is signed out again'
provider_call gemini signed_in; assert_rc $? 1
t_case 'keys_env_for hands the saved key over on the key route'
printf '%s\n' "$SAVEKEY" | keys_set GEMINI_API_KEY >/dev/null 2>&1
keys_env_for gemini
assert_eq "${KEYS_ENV[*]}" "GEMINI_API_KEY=$SAVEKEY"
t_case 'keys_run_with delivers the key in the AI environment (ENVSET marker required)'
: >"$STUB_LOG"
provider_call gemini command new ask '' "$T_TMP" '' 'hi' && keys_run_with gemini "${SOA_CMD[@]}"
assert_contains "$(t_stub_log)" 'ENVSET=GEMINI_API_KEY'
t_case 'and the key is nowhere in the logged arguments'
assert_not_contains "$(t_stub_log)" "$SAVEKEY"
t_case 'on the account route nothing is handed over'
routes_set gemini account; : >"$STUB_LOG"
provider_call gemini command new ask '' "$T_TMP" '' 'hi' && keys_run_with gemini "${SOA_CMD[@]}"
assert_not_contains "$(t_stub_log)" 'ENVSET'
t_case 'with no route chosen nothing is handed over either'
rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"; : >"$STUB_LOG"
provider_call gemini command new ask '' "$T_TMP" '' 'hi' && keys_run_with gemini "${SOA_CMD[@]}"
assert_not_contains "$(t_stub_log)" 'ENVSET'
t_case 'a saved key does not count on the account route'
routes_set gemini account
provider_call gemini signed_in; assert_rc $? 1
keys_remove GEMINI_API_KEY

# ---- routes decide which credentials count
rm -f "$HOME/.gemini/oauth_creds.json"; unset GEMINI_API_KEY GOOGLE_API_KEY GOOGLE_GENAI_USE_VERTEXAI
mkdir -p "$HOME/.gemini"; printf '{"refresh_token":"r"}\n' >"$HOME/.gemini/oauth_creds.json"
t_case 'account route: a saved Google sign-in counts'
routes_set gemini account; provider_call gemini signed_in; assert_rc $? 0
t_case 'account route: a key in the environment does not count'
rm -f "$HOME/.gemini/oauth_creds.json"
GEMINI_API_KEY="$SAVEKEY" provider_call gemini signed_in; assert_rc $? 1
t_case 'key route: a saved Google sign-in does not count'
printf '{"refresh_token":"r"}\n' >"$HOME/.gemini/oauth_creds.json"
routes_set gemini key; provider_call gemini signed_in; assert_rc $? 1
t_case 'key route: a key in the environment counts'
GEMINI_API_KEY="$SAVEKEY" provider_call gemini signed_in; assert_rc $? 0
t_case 'existing route: a saved Google sign-in counts'
routes_set gemini existing; provider_call gemini signed_in; assert_rc $? 0
rm -f "$HOME/.gemini/oauth_creds.json"
t_case 'existing route: Vertex express mode (GOOGLE_API_KEY) counts'
GOOGLE_API_KEY="$SAVEKEY" GOOGLE_GENAI_USE_VERTEXAI=true provider_call gemini signed_in; assert_rc $? 0
t_case 'existing route chosen on purpose: counts without verification'
provider_call gemini signed_in; assert_rc $? 0
rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"
t_case 'no route chosen and nothing there: not signed in'
provider_call gemini signed_in; assert_rc $? 1
routes_set gemini existing
t_case 'the existing route says nothing is handed over'
printf '%s\n' "$SAVEKEY" | keys_set GEMINI_API_KEY >/dev/null 2>&1
: >"$STUB_LOG"
provider_call gemini command new ask '' "$T_TMP" '' 'hi' && keys_run_with gemini "${SOA_CMD[@]}"
assert_not_contains "$(t_stub_log)" 'ENVSET'
keys_remove GEMINI_API_KEY; rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"
t_case 'the existing route recognises every cloud variable it relies on, declared consistently'
assert_eq "$(provider_call gemini key_env)" 'GEMINI_API_KEY'

# ---- a failed account sign-in keeps its status
cat >"$T_TMP/bin/gemini" <<'G'
#!/usr/bin/env bash
exit "${STUB_ACCOUNT_RC:-0}"
G
chmod +x "$T_TMP/bin/gemini"
t_case 'a failed account sign-in keeps its own status'
STUB_ACCOUNT_RC=42 provider_call gemini sign_in account >/dev/null 2>&1; assert_rc $? 42
t_case 'a clean exit is success'
STUB_ACCOUNT_RC=0 provider_call gemini sign_in account >/dev/null 2>&1; assert_rc $? 0
rm -f "$T_TMP/bin/gemini"
t_case 'a failed key save keeps its status'
provider_call gemini sign_in key </dev/null >/dev/null 2>&1; assert_rc $? 1
t_case 'the existing route needs nothing and succeeds'
provider_call gemini sign_in existing >/dev/null 2>&1; assert_rc $? 0

t_case 'cost wording: business licence or paid key, never a personal paid plan'
all="$(provider_call gemini about; provider_call gemini sign_in_methods)"
assert_contains "$all" 'business licence or paid key'
t_case 'and no personal Pro or Ultra plan is offered'
assert_not_contains "$all" 'Pro'

# ---- key shape: a bad paste never replaces a good key
rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"
t_case 'the key route refuses something that does not look like a key'
printf '%s\n' "$SAVEKEY" | provider_call gemini sign_in key >/dev/null 2>&1
printf 'short\n' | provider_call gemini sign_in key >/dev/null 2>&1; assert_rc $? 1
t_case 'and the earlier key is still there'
assert_eq "$(keys_get GEMINI_API_KEY)" "$SAVEKEY"

# ---- the chosen route is what is used at start
hash -r
export GEMINI_CLI_SYSTEM_SETTINGS_PATH="$T_TMP/sys/settings.json" GEMINI_CLI_SYSTEM_DEFAULTS_PATH="$T_TMP/sys/system-defaults.json"
mkdir -p "$T_TMP/sys"
unset GEMINI_API_KEY GOOGLE_API_KEY GOOGLE_GENAI_USE_VERTEXAI
envseen() { : >"$STUB_LOG"; provider_call gemini command new ask '' "$T_TMP" '' 'hi' && keys_run_with gemini "${SOA_CMD[@]}"; t_stub_log; }
routes_set gemini account
t_case 'account route: a stray key in the shell is removed from the AI environment'
out="$(GEMINI_API_KEY="$SAVEKEY" envseen)"
assert_contains "$out" 'BIN=gemini'
assert_not_contains "$out" 'ENVSET'
t_case 'key route: another key variable (GOOGLE_API_KEY) is removed, the saved key is delivered'
routes_set gemini key
out="$(GOOGLE_API_KEY=other-stray-key-value-123456 GOOGLE_GENAI_USE_VERTEXAI=true envseen)"
assert_contains "$out" 'ENVSET=GEMINI_API_KEY'
cat >"$T_TMP/bin/gemini" <<'G'
#!/usr/bin/env bash
printf 'G=%s V=%s K=%s\n' "${GOOGLE_API_KEY:-}" "${GOOGLE_GENAI_USE_VERTEXAI:-}" "${GEMINI_API_KEY:+set}"
G
chmod +x "$T_TMP/bin/gemini"
t_case 'key route: the child really sees no GOOGLE_API_KEY or Vertex flag'
assert_contains "$(GOOGLE_API_KEY=x-stray GOOGLE_GENAI_USE_VERTEXAI=true keys_run_with gemini gemini)" 'G= V= K=set'
routes_set gemini existing
t_case 'existing route: the environment passes through untouched'
assert_contains "$(GOOGLE_API_KEY=x-stray GOOGLE_GENAI_USE_VERTEXAI=true keys_run_with gemini gemini)" 'G=x-stray V=true K='
rm -f "$T_TMP/bin/gemini"
keys_remove GEMINI_API_KEY
mkdir -p "$HOME/.gemini"
t_case 'a saved sign-in type that disagrees with the route is refused at start, in plain words'
printf '{"security":{"auth":{"selectedType":"oauth-personal"}}}\n' >"$HOME/.gemini/settings.json"
routes_set gemini key
out="$(provider_call gemini command new ask '' "$T_TMP" '' 'hi' 2>&1)"; rc=$?
assert_rc "$rc" 1
assert_contains "$out" 'Gemini is set to sign in a different way.'
t_case 'the account route agrees with oauth-personal'
routes_set gemini account; provider_call gemini command new ask '' "$T_TMP" '' 'hi' >/dev/null 2>&1; assert_rc $? 0
t_case 'the account route disagrees with gemini-api-key'
printf '{"security":{"auth":{"selectedType":"gemini-api-key"}}}\n' >"$HOME/.gemini/settings.json"
provider_call gemini command new ask '' "$T_TMP" '' 'hi' >/dev/null 2>&1; assert_rc $? 1
t_case 'the existing route is never refused for this'
routes_set gemini existing; provider_call gemini command new ask '' "$T_TMP" '' 'hi' >/dev/null 2>&1; assert_rc $? 0
t_case 'a type saved in the project folder counts too'
rm -f "$HOME/.gemini/settings.json"; mkdir -p "$T_TMP/.gemini"
printf '{"security":{"auth":{"selectedType":"vertex-ai"}}}\n' >"$T_TMP/.gemini/settings.json"
routes_set gemini key; provider_call gemini command new ask '' "$T_TMP" '' 'hi' >/dev/null 2>&1; assert_rc $? 1
rm -rf "$T_TMP/.gemini" "$XDG_CONFIG_HOME/son-of-anton/routes"

# ---- tracing never shows a key (BASH_XTRACEFD), on every route
TSEC='AIzaTRACESECRETaaaaaaaaaaaaaaaa'
tr_out="$T_TMP/gtrace"
traced() { : >"$tr_out"; exec 9>"$tr_out"; BASH_XTRACEFD=9; set -x; "$@" >/dev/null 2>&1; set +x; exec 9>&-; unset BASH_XTRACEFD; }
printf '%s\n' "$TSEC" | keys_set GEMINI_API_KEY >/dev/null 2>&1
printf '{"refresh_token":"%s"}\n' "$TSEC" >"$HOME/.gemini/oauth_creds.json"
for r in key account existing; do
    routes_set gemini "$r"
    t_case "signed_in on the $r route leaves the secret out of the trace"
    GEMINI_API_KEY="$TSEC" GOOGLE_API_KEY="$TSEC" traced provider_call gemini signed_in
    assert_eq "$(grep -cF -- "$TSEC" "$tr_out")" '0'
done
t_case 'tracing is restored for the caller'
set -x; provider_call gemini signed_in 2>/dev/null; case "$-" in *x*) set +x; t_ok ;; *) t_bad 'lost' ;; esac
rm -f "$HOME/.gemini/oauth_creds.json" "$XDG_CONFIG_HOME/son-of-anton/routes"; keys_remove GEMINI_API_KEY

# ---- the effective sign-in type across Gemini's four layers
setting() { printf '{"security":{"auth":{"selectedType":"%s"}}}\n' "$2" >"$1"; }
clear_layers() { rm -rf "$T_TMP/sys"/* "$HOME/.gemini/settings.json" "$T_TMP/proj"; mkdir -p "$T_TMP/proj/.gemini" "$HOME/.gemini"; }
starts() { provider_call gemini command new ask '' "$T_TMP/proj" '' 'hi' >/dev/null 2>&1; }
routes_set gemini key
clear_layers; setting "$T_TMP/sys/settings.json" oauth-personal
t_case 'the system settings file overrides: a disagreeing one is refused'
starts; assert_rc $? 1
clear_layers; setting "$T_TMP/sys/system-defaults.json" oauth-personal; setting "$HOME/.gemini/settings.json" gemini-api-key
t_case 'system defaults disagree but the user file agrees: allowed'
starts; assert_rc $? 0
clear_layers; setting "$HOME/.gemini/settings.json" oauth-personal; setting "$T_TMP/proj/.gemini/settings.json" gemini-api-key
t_case 'user disagrees but the project agrees (project wins): allowed'
starts; assert_rc $? 0
clear_layers; setting "$HOME/.gemini/settings.json" gemini-api-key; setting "$T_TMP/proj/.gemini/settings.json" oauth-personal
t_case 'user agrees but the project disagrees: refused'
starts; assert_rc $? 1
clear_layers; setting "$T_TMP/proj/.gemini/settings.json" oauth-personal; setting "$T_TMP/sys/settings.json" gemini-api-key
t_case 'project disagrees but the system settings agree (system wins): allowed'
starts; assert_rc $? 0
clear_layers; setting "$T_TMP/sys/system-defaults.json" oauth-personal
t_case 'only system defaults set, disagreeing: refused'
starts; assert_rc $? 1
clear_layers
t_case 'no layer sets it: allowed'
starts; assert_rc $? 0
t_case 'the path variables are honoured (a file at the default place is not read)'
GEMINI_CLI_SYSTEM_SETTINGS_PATH="$T_TMP/elsewhere.json"; setting "$T_TMP/elsewhere.json" oauth-personal
starts; assert_rc $? 1
export GEMINI_CLI_SYSTEM_SETTINGS_PATH="$T_TMP/sys/settings.json"
t_case 'defaults path variable alone moves the defaults file'
unset GEMINI_CLI_SYSTEM_DEFAULTS_PATH; mkdir -p "$T_TMP/sys"; setting "$T_TMP/sys/system-defaults.json" oauth-personal
starts; assert_rc $? 1
export GEMINI_CLI_SYSTEM_DEFAULTS_PATH="$T_TMP/sys/system-defaults.json"
clear_layers
t_case 'a malformed layer means cannot tell: refused in plain words'
printf '{"security":' >"$HOME/.gemini/settings.json"
out="$(provider_call gemini command new ask '' "$T_TMP/proj" '' 'hi' 2>&1)"; rc=$?
assert_rc "$rc" 1
assert_contains "$out" 'Gemini is set to sign in a different way.'
t_case 'an unreadable layer means cannot tell: refused'
clear_layers; setting "$HOME/.gemini/settings.json" gemini-api-key; chmod 000 "$HOME/.gemini/settings.json"
starts; rc=$?; chmod 600 "$HOME/.gemini/settings.json"; assert_rc "$rc" 1
t_case 'a layer with a non-text value means cannot tell: refused'
clear_layers; printf '{"security":{"auth":{"selectedType":5}}}\n' >"$HOME/.gemini/settings.json"
starts; assert_rc $? 1
t_case 'an empty layer file means cannot tell: refused'
clear_layers; : >"$HOME/.gemini/settings.json"
starts; assert_rc $? 1
t_case 'a whitespace-only layer file means cannot tell: refused'
clear_layers; printf '  \n\n' >"$HOME/.gemini/settings.json"
starts; assert_rc $? 1
t_case 'two JSON documents in one layer file: refused'
clear_layers; printf '{"security":{"auth":{"selectedType":"gemini-api-key"}}} {}\n' >"$HOME/.gemini/settings.json"
starts; assert_rc $? 1
t_case 'a top-level array: refused'
clear_layers; printf '[{"security":{"auth":{"selectedType":"gemini-api-key"}}}]\n' >"$HOME/.gemini/settings.json"
starts; assert_rc $? 1
t_case 'a top-level string: refused'
clear_layers; printf '"gemini-api-key"\n' >"$HOME/.gemini/settings.json"
starts; assert_rc $? 1
t_case 'the same checks apply to the system and project layers'
clear_layers; printf '{} {}\n' >"$T_TMP/sys/settings.json"; starts; assert_rc $? 1
clear_layers; printf '[]\n' >"$T_TMP/proj/.gemini/settings.json"; starts; assert_rc $? 1
t_case 'one valid object that sets nothing is fine'
clear_layers; printf '{}\n' >"$HOME/.gemini/settings.json"; starts; assert_rc $? 0
t_case 'the existing route is never refused for any of this'
routes_set gemini existing; starts; assert_rc $? 0
clear_layers; rm -f "$XDG_CONFIG_HOME/son-of-anton/routes"

t_finish
