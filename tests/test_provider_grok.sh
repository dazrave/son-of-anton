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
t_case 'models: usual first, then the ones the tool lists'
assert_eq "$(provider_call grok models | cut -d'|' -f1 | tr '\n' ' ')" ' grok-4.6 grok-4.5 '
t_case 'process names'
assert_eq "$(provider_call grok process_names)" 'grok grok-native'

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
provider_call grok command new ask grok-4.5 "$weird" "$U1" 'hello there' "$T_TMP/extra"
assert_eq "$(joined "${SOA_CMD[@]}")" "grok|--model|grok-4.5|--session-id|$U1|--permission-mode|default|--add-dir|$T_TMP/extra|--|hello there"
t_case 'command records the folder to run in'
assert_eq "$SOA_CMD_CWD" "$weird"
t_case 'new chat, usual model, no prompt, no id'
provider_call grok command new go '' "$T_TMP" '' ''
assert_eq "$(joined "${SOA_CMD[@]}")" 'grok|--always-approve'
t_case 'carry on continues the latest chat in this folder'
provider_call grok command carry_on ask '' "$T_TMP" '' 'again'
assert_eq "$(joined "${SOA_CMD[@]}")" 'grok|--continue|--permission-mode|default|--|again'
t_case 'carry on leaves extra folders to the saved chat (Grok forbids both)'
provider_call grok command carry_on ask '' "$T_TMP" '' '' "$T_TMP/extra"
assert_eq "$(joined "${SOA_CMD[@]}")" 'grok|--continue|--permission-mode|default'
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
t_case 'new chat id looks like a uuid (Grok accepts a chosen one)'
chat_id_ok "$(provider_call grok new_chat_id)"; assert_rc $? 0
t_case 'list_chats and chat_since say nothing'
assert_eq "$(provider_call grok list_chats "$T_TMP")$(provider_call grok chat_since "$T_TMP" 0)" ''

# ---- installed / signed in / install / update
t_case 'installed with the stub on PATH'
provider_call grok installed; assert_rc $? 0
t_case 'signed out in a fresh home'
provider_call grok signed_in; assert_rc $? 1
t_case 'signed in with a saved sign-in'
mkdir -p "$HOME/.grok"; printf '{"k":1}\n' >"$HOME/.grok/auth.json"
provider_call grok signed_in; assert_rc $? 0
: >"$HOME/.grok/auth.json"
t_case 'an empty sign-in file is signed out'
provider_call grok signed_in; assert_rc $? 1
rm -f "$HOME/.grok/auth.json"
t_case 'signed in with an API key'
XAI_API_KEY=x provider_call grok signed_in; assert_rc $? 0
t_case 'an empty API key is signed out'
XAI_API_KEY='' provider_call grok signed_in; assert_rc $? 1
t_case 'GROK_HOME moves the folder that is checked'
mkdir -p "$T_TMP/gh"; printf '{"k":1}\n' >"$T_TMP/gh/auth.json"
GROK_HOME="$T_TMP/gh" provider_call grok signed_in; assert_rc $? 0

t_case 'sign in uses the code flow and explains it'
out="$(provider_call grok sign_in 2>&1)"
assert_contains "$out" 'short code'
t_case 'sign in runs: grok login --device-auth'
assert_contains "$(t_stub_log | tr '\n' ' ')" 'ARG=login ARG=--device-auth'
t_case 'update runs: grok update'
assert_contains "$(provider_call grok update)" 'grok updated'

# Install: the official installer is downloaded to a file, then run.
cat >"$T_TMP/bin/curl" <<'CURL'
#!/usr/bin/env bash
out=''; url=''
while [ $# -gt 0 ]; do
    case "$1" in -o) out="$2"; shift ;; --max-time) shift ;; -*) ;; *) url="$1" ;; esac
    shift
done
printf 'CURL %s\n' "$url" >>"$STUB_LOG"
[ -n "${STUB_CURL_FAIL:-}" ] && exit 22
printf '#!/bin/bash\necho INSTALLER RAN\n' >"$out"
CURL
chmod +x "$T_TMP/bin/curl"
t_case 'install downloads the official installer then runs it'
out="$(provider_call grok install)"
assert_eq "$out" 'INSTALLER RAN'
t_case 'install used the official address'
assert_contains "$(t_stub_log)" 'CURL https://x.ai/cli/install.sh'
t_case 'a failed download is a failure, not a run'
STUB_CURL_FAIL=1 provider_call grok install >/dev/null 2>&1; assert_rc $? 1

t_case 'a fresh install that is only in the Grok folder is found'
t_only_stubs
mkdir -p "$HOME/.grok/bin"; ln -s "$TESTS_DIR/stubs/grok" "$HOME/.grok/bin/grok"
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

t_finish
