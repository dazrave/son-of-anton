#!/usr/bin/env bash
# Provider contract: every provider supplies the same functions, the commands
# they build are exact bash arrays, and no value can turn into a flag.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load

joined() { local IFS='|'; printf '%s' "$*"; }
U1=11111111-2222-4333-8444-555555555555
U2=aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee

t_case 'providers come from the providers folder'
assert_eq "$(joined "${PROVIDER_IDS[@]}")" 'claude|codex'

for id in claude codex; do
    for fn in "${SOA_PROVIDER_FUNCS[@]}"; do
        t_case "$id provides $fn"
        provider_has "$id" "$fn"; assert_rc $? 0
    done
done

t_case 'labels'
assert_eq "$(provider_call claude label)/$(provider_call codex label)" 'Claude/Codex'

t_case 'ready list has both when installed and signed in'
assert_eq "$(providers_ready | tr '\n' ' ')" 'claude codex '

t_case 'signed-out AI is installed but not ready'
assert_eq "$(STUB_CODEX_SIGNED_IN=0 providers_ready | tr '\n' ' ')" 'claude '

t_case 'missing AI is not installed'
t_only_stubs claude
assert_eq "$(providers_installed | tr '\n' ' ')" 'claude '
t_only_stubs claude codex

t_case 'capabilities'
provider_can codex older_chats; assert_rc $? 0
t_case 'codex has no phone remote'
provider_can codex remote; assert_rc $? 1
t_case 'unknown capability is no'
provider_can claude teleport; assert_rc $? 1

t_case 'first model is the default and means no model flag'
assert_eq "$(provider_call claude models | head -n1 | cut -d'|' -f1)" ''
t_case 'second opinions use the usual model'
assert_eq "$(provider_call claude opinion_model)/$(provider_call codex opinion_model)" '/'

# ---- Careful mode: exact argument sets
check_args() { provider_call "$1" careful_args "$2" "$3"; assert_eq "$(joined "${SOA_ARGS[@]}")" "$4"; }
for use in new resume carry_on; do
    t_case "claude ask $use asks before edits"
    check_args claude ask "$use" '--permission-mode|default'
    t_case "codex ask $use uses the read-only safe area with questions"
    check_args codex ask "$use" '--sandbox|read-only|--ask-for-approval|on-request|-c|approvals_reviewer="user"'
done
for mode in ask go; do
    t_case "claude second opinion is read-only in $mode mode"
    check_args claude "$mode" second_opinion '--permission-mode|plan|--restricted|--tools|Read,Grep,Glob|--strict-mcp-config'
    t_case "codex second opinion is read-only in $mode mode"
    check_args codex "$mode" second_opinion '--sandbox|read-only|--skip-git-repo-check|-c|approval_policy="never"|-c|web_search="disabled"'
done
t_case 'the old one_shot setting is gone'
provider_call claude careful_args ask one_shot; assert_rc $? 1
for use in new resume carry_on; do
    t_case "claude go $use"; check_args claude go "$use" '--dangerously-skip-permissions'
    t_case "codex go $use"; check_args codex go "$use" '--dangerously-bypass-approvals-and-sandbox'
done
t_case 'careful mode rejects unknown values'
provider_call claude careful_args wild new; assert_rc $? 1

# ---- Careful notes: one honest sentence for every mode and use
for id in claude codex; do
    for mode in ask go; do
        for use in new resume carry_on second_opinion; do
            t_case "$id $mode $use has a careful note"
            note="$(provider_call "$id" careful_note "$mode" "$use")"
            [ -n "$note" ] && [ "$(printf '%s\n' "$note" | wc -l)" -eq 1 ] && t_ok || t_bad "[$note]"
        done
    done
done
t_case 'claude ask note admits what is already always allowed'
assert_contains "$(provider_call claude careful_note ask new)" 'except for things you have already told it to always allow'
t_case 'codex ask note admits what is already allowed'
assert_contains "$(provider_call codex careful_note ask new)" 'except for anything you have already told Codex to allow'
t_case 'codex second opinion note mentions add-ons and the internet'
assert_contains "$(provider_call codex careful_note ask second_opinion)" 'use the internet or use your Codex add-ons'
for id in claude codex; do
    for mode in ask go; do
        t_case "$id second opinion note says it cannot change files ($mode)"
        assert_contains "$(provider_call "$id" careful_note "$mode" second_opinion)" 'cannot change files'
    done
done

# ---- Commands
weird="$T_TMP/it's a \"dir\" \$(x) & ; * \\ back"
mkdir -p "$weird"

t_case 'claude new chat: options, then --, then the prompt'
provider_call claude command new ask opus "$weird" "$U1" 'hello there' "$weird"
assert_eq "$(joined "${SOA_CMD[@]}")" "claude|--model|opus|--session-id|$U1|--permission-mode|default|--add-dir|$weird|--|hello there"
t_case 'command records the folder to run in'
assert_eq "$SOA_CMD_CWD" "$weird"
t_case 'claude new chat with default model and no prompt'
provider_call claude command new ask '' "$T_TMP" '' ''
assert_eq "$(joined "${SOA_CMD[@]}")" 'claude|--permission-mode|default'
t_case 'claude carry on'
provider_call claude command carry_on go '' "$T_TMP" '' ''
assert_eq "$(joined "${SOA_CMD[@]}")" 'claude|--continue|--dangerously-skip-permissions'
t_case 'claude resume by id'
provider_call claude command resume ask sonnet "$T_TMP" "$U1" ''
assert_eq "$(joined "${SOA_CMD[@]}")" "claude|--resume|$U1|--model|sonnet|--permission-mode|default"
t_case 'claude second opinion'
provider_call claude command second_opinion go sonnet "$weird" '' 'Check the plan'
assert_eq "$(joined "${SOA_CMD[@]}")" 'claude|-p|--model|sonnet|--permission-mode|plan|--restricted|--tools|Read,Grep,Glob|--strict-mcp-config|--|Check the plan'
t_case 'claude second opinion reading standard input'
provider_call claude command second_opinion ask '' "$weird" '' -
assert_eq "$(joined "${SOA_CMD[@]}")" 'claude|-p|--permission-mode|plan|--restricted|--tools|Read,Grep,Glob|--strict-mcp-config'
for id in claude codex; do
    t_case "$id second opinion cannot be given extra folders"
    provider_call "$id" command second_opinion ask '' "$weird" '' - "$T_TMP" 2>/dev/null
    assert_rc $? 1
done
t_case 'extra options go before the --'
SOA_EXTRA_OPTS=('--remote-control=my phone')
provider_call claude command new ask '' "$T_TMP" '' 'hi'
SOA_EXTRA_OPTS=()
assert_eq "$(joined "${SOA_CMD[@]}")" 'claude|--permission-mode|default|--remote-control=my phone|--|hi'

t_case 'codex new chat'
provider_call codex command new ask gpt-6-luna "$weird" '' 'hi' "$T_TMP/x"
assert_eq "$(joined "${SOA_CMD[@]}")" "codex|--model|gpt-6-luna|--sandbox|read-only|--ask-for-approval|on-request|-c|approvals_reviewer=\"user\"|--cd|$weird|--|hi"
t_case 'codex carry on uses the last chat in this folder'
provider_call codex command carry_on ask '' "$T_TMP" '' ''
assert_eq "$(joined "${SOA_CMD[@]}")" "codex|resume|--last|--sandbox|read-only|--ask-for-approval|on-request|-c|approvals_reviewer=\"user\"|--cd|$T_TMP|--"
t_case 'codex resume by id'
provider_call codex command resume go '' "$T_TMP" "$U2" ''
assert_eq "$(joined "${SOA_CMD[@]}")" "codex|resume|--dangerously-bypass-approvals-and-sandbox|--cd|$T_TMP|--|$U2"
ro_codex_args='--sandbox|read-only|--skip-git-repo-check|-c|approval_policy="never"|-c|web_search="disabled"'
t_case 'codex second opinion, no add-ons configured'
provider_call codex command second_opinion go gpt-6-luna "$weird" '' -
assert_eq "$(joined "${SOA_CMD[@]}")" "codex|exec|--model|gpt-6-luna|$ro_codex_args|--cd|$weird|--|-"
t_case 'the add-on list is read in the working folder'
assert_eq "$(cat "$STUB_LOG.mcp-cwd")" "$weird"
t_case 'codex second opinion with two add-ons switches each one off'
STUB_CODEX_MCP='[{"name":"files","enabled":true},{"name":"web-2_x","enabled":false}]' \
    provider_call codex command second_opinion ask '' "$weird" '' -
assert_eq "$(joined "${SOA_CMD[@]}")" "codex|exec|$ro_codex_args|-c|mcp_servers.files.enabled=false|-c|mcp_servers.web-2_x.enabled=false|--cd|$weird|--|-"
t_case 'an unreadable add-on list refuses the second opinion, plainly'
out="$(STUB_CODEX_MCP_RC=1 provider_call codex command second_opinion ask '' "$weird" '' - 2>&1)"; rc=$?
[ "$rc" -eq 1 ] && [[ "$out" == *'could not check which Codex add-ons you have'* ]] && t_ok || t_bad "$rc [$out]"
t_case 'a list that is not a list refuses too'
STUB_CODEX_MCP='{"oops":1}' provider_call codex command second_opinion ask '' "$weird" '' - 2>/dev/null
assert_rc $? 1
t_case 'garbage instead of a list refuses too'
STUB_CODEX_MCP='WARNING: nope' provider_call codex command second_opinion ask '' "$weird" '' - 2>/dev/null
assert_rc $? 1
t_case 'an add-on name that is not safe to pass on refuses'
for bad in 'a b' 'x"y' 'a.b' 'a\nb' ''; do
    STUB_CODEX_MCP="$(jq -nc --arg n "$(printf '%b' "$bad")" '[{name: $n}]')" provider_call codex command second_opinion ask '' "$weird" '' - 2>/dev/null
    [ $? -eq 1 ] && t_ok || t_bad "accepted [$bad]"
done
t_case 'without jq the add-on list cannot be read, so it refuses'
( t_only_stubs codex nojq; provider_call codex command second_opinion ask '' "$weird" '' - 2>/dev/null ); rc=$?
[ -n "$T_JQ" ] && t_wrap_tool "$T_JQ" "$T_TMP/bin" jq
t_only_stubs claude codex
assert_rc "$rc" 1
t_case 'chats never read the add-on list'
rm -f "$STUB_LOG.mcp-cwd"
provider_call codex command new ask '' "$weird" '' 'hi'
[ ! -e "$STUB_LOG.mcp-cwd" ] && t_ok || t_bad 'asked for the list'

# ---- Nothing a person or a file supplies can become a flag
danger=(--dangerously-skip-permissions --dangerously-bypass-approvals-and-sandbox -p --add-dir=/)
for id in claude codex; do
    for action in new carry_on resume second_opinion; do
        for bad in "${danger[@]}"; do
            t_case "$id $action: prompt $bad stays a prompt after --"
            cid=''; [ "$action" = resume ] && cid="$U1"
            provider_call "$id" command "$action" ask '' "$T_TMP" "$cid" "$bad" || { t_bad 'refused'; continue; }
            last=$(( ${#SOA_CMD[@]} - 1 ))
            [ "${SOA_CMD[last]}" = "$bad" ] && { [ "${SOA_CMD[last - 1]}" = '--' ] || [ "${SOA_CMD[last - 2]}" = '--' ]; } && t_ok || t_bad "$(joined "${SOA_CMD[@]}")"
        done
        t_case "$id $action: a saved chat id that is a flag is refused"
        provider_call "$id" command "$action" ask '' "$T_TMP" '--dangerously-skip-permissions' 'x' 2>/dev/null
        assert_rc $? 1
        t_case "$id $action: a folder that is a flag is refused"
        provider_call "$id" command "$action" ask '' '-C/' "$U1" 'x' 2>/dev/null
        assert_rc $? 1
        t_case "$id $action: a relative folder is refused"
        provider_call "$id" command "$action" ask '' 'brain' "$U1" 'x' 2>/dev/null
        assert_rc $? 1
        t_case "$id $action: an extra folder that is a flag is refused"
        provider_call "$id" command "$action" ask '' "$T_TMP" "$U1" 'x' '--add-dir=/' 2>/dev/null
        assert_rc $? 1
        t_case "$id $action: a model that is not offered is refused"
        provider_call "$id" command "$action" ask '--dangerously-skip-permissions' "$T_TMP" "$U1" 'x' 2>/dev/null
        assert_rc $? 1
    done
done

t_case 'resume without an id is refused in plain words'
assert_contains "$(provider_call claude command resume ask '' "$T_TMP" '' '' 2>&1)" 'No saved chat was chosen.'
t_case 'second opinion without a question is refused in plain words'
assert_contains "$(provider_call codex command second_opinion ask '' "$T_TMP" '' '' 2>&1)" 'A second opinion needs a question.'

t_case 'claude new chat id looks like a uuid'
chat_id_ok "$(provider_call claude new_chat_id)"; assert_rc $? 0
t_case 'codex picks its own chat id'
assert_eq "$(provider_call codex new_chat_id)" ''

# ---- An AI that is not available yet
cat >"$T_TMP/providers/later.sh" <<'EOF'
prov_later_label() { printf 'Later\n'; }
prov_later_about() { printf 'not out yet\n'; }
prov_later_available() { return 1; }
prov_later_caps() { printf 'new\n'; }
prov_later_process_names() { printf 'later\n'; }
prov_later_installed() { return 0; }
prov_later_install() { echo INSTALLED; }
prov_later_signed_in() { return 0; }
prov_later_sign_in() { echo SIGNED; }
prov_later_update() { echo UPDATED; }
prov_later_models() { printf '|Usual|\n'; }
prov_later_opinion_model() { printf '\n'; }
prov_later_careful_args() { SOA_ARGS=(); }
prov_later_careful_note() { echo note; }
prov_later_command() { SOA_CMD=(later); }
prov_later_new_chat_id() { echo; }
prov_later_list_chats() { :; }
prov_later_chat_since() { :; }
EOF
providers_load
t_case 'unavailable AI refuses to install, plainly'
out="$(provider_call later install 2>&1)"; rc=$?
[ "$rc" -eq 1 ] && [ "$out" = 'Later is not available yet.' ] && t_ok || t_bad "$rc [$out]"
for fn in sign_in update command careful_note list_chats; do
    t_case "unavailable AI refuses $fn"
    provider_call later "$fn" >/dev/null 2>&1; assert_rc $? 1
done
t_case 'unavailable AI is never ready'
assert_eq "$(providers_ready | tr '\n' ' ')" 'claude codex '
t_case 'unavailable AI has no capabilities'
provider_can later new; assert_rc $? 1
rm -f "$T_TMP/providers/later.sh"
providers_load

# ---- Past chats (read with jq)
brain="$T_TMP/My brain \"quoted\" back\\slash_1.x"
mkdir -p "$brain"
cdir="$HOME/.claude/projects/${brain//[^A-Za-z0-9]/-}"
mkdir -p "$cdir"
printf '{"type" : "user", "message" : {"role":"user","content":"Fix the \\"website\\" now"}}\n' >"$cdir/$U1.jsonl"
touch -d '2 hours ago' "$cdir/$U1.jsonl"
printf 'not json\n{"type":"user","message":{"role":"user","content":[{"type":"text","text":"Plan the trip"}]}}\n' >"$cdir/$U2.jsonl"
printf '{"type":"user"}\n' >"$cdir/not-a-chat.jsonl"

t_case 'claude lists past chats in this folder, newest first'
assert_eq "$(provider_call claude list_chats "$brain" | cut -f1 | tr '\n' ' ')" "$U2 $U1 "
t_case 'claude chat titles are decoded properly'
assert_eq "$(provider_call claude list_chats "$brain" | cut -f3 | tr '\n' '/')" 'Plan the trip/Fix the "website" now/'

t_case 'chat_since gives nothing when two chats changed (never guess)'
assert_eq "$(provider_call claude chat_since "$brain" 0)" ''
t_case 'chat_since gives the one chat changed since'
assert_eq "$(provider_call claude chat_since "$brain" $(( $(date +%s) - 60 )))" "$U2"

sdir="$HOME/.codex/sessions/2026/01/01"
mkdir -p "$sdir"
jq -nc --arg cwd "$brain" --arg id "$U1" '{type:"session_meta",payload:{id:$id,cwd:$cwd}}' >"$sdir/rollout-1.jsonl"
printf '%s\n' '{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"<env>x</env>"},{"type":"input_text","text":"Tidy \"notes\""}]}}' >>"$sdir/rollout-1.jsonl"
jq -nc --arg id "$U2" '{type:"session_meta",payload:{id:$id,cwd:"/elsewhere"}}' >"$sdir/rollout-2.jsonl"

t_case 'codex lists only chats started in this exact folder'
assert_eq "$(provider_call codex list_chats "$brain" | cut -f1 | tr '\n' ' ')" "$U1 "
t_case 'codex title skips setup text and decodes quotes'
assert_eq "$(provider_call codex list_chats "$brain" | cut -f3)" 'Tidy "notes"'
t_case 'codex finds the one chat made after a time'
assert_eq "$(provider_call codex chat_since "$brain" 0)" "$U1"

# A file with a raw NUL (cut off or zero-filled after a crash) must give its title and no bash warning.
jq -nc '{type:"session_meta",payload:{id:"nul",cwd:"/x"}}' >"$sdir/rollout-3.jsonl"
printf '\0\n' >>"$sdir/rollout-3.jsonl"
printf '%s\n' '{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Hello there"}]}}' >>"$sdir/rollout-3.jsonl"
t_case 'codex title: a NUL byte in the file gives the title and no "ignored null byte" warning'
assert_eq "$(_codex_chat_title "$sdir/rollout-3.jsonl" 2>&1)" 'Hello there'

t_case 'without jq, older chats explain what to do'
t_only_stubs claude codex nojq
assert_contains "$(provider_call claude list_chats "$brain" 2>&1)" 'Please run the Son of Anton installer again'

t_finish
