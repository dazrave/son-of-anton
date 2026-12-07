#!/usr/bin/env bash
# Provider contract: every provider file supplies the same functions, and the
# commands they build are exact bash arrays (no strings, no eval).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load

joined() { local IFS='|'; printf '%s' "$*"; }

t_case 'claude and codex are loaded'
assert_eq "$(joined "${PROVIDER_IDS[@]}")" 'claude|codex'

for id in "${PROVIDER_IDS[@]}"; do
    for fn in label about caps process_names installed install signed_in sign_in update models builder_model careful_args command new_chat_id list_chats; do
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
t_sandbox

t_case 'capabilities'
provider_can codex older_chats; assert_rc $? 0
t_case 'codex has no phone remote'
provider_can codex remote; assert_rc $? 1
t_case 'unknown capability is no'
provider_can claude teleport; assert_rc $? 1

t_case 'first model is the default and means no model flag'
assert_eq "$(provider_call claude models | head -n1 | cut -d'|' -f1)" ''

t_case 'builder model for claude'
assert_eq "$(provider_call claude builder_model)" 'sonnet'

# ---- Claude careful mode argument sets
t_case 'claude ask, new chat'
provider_call claude careful_args ask new; assert_eq "$(joined "${SOA_ARGS[@]}")" '--permission-mode|default'
t_case 'claude ask, resumed chat'
provider_call claude careful_args ask resume; assert_eq "$(joined "${SOA_ARGS[@]}")" '--permission-mode|default'
t_case 'claude ask, one-shot builder'
provider_call claude careful_args ask one_shot; assert_eq "$(joined "${SOA_ARGS[@]}")" '--permission-mode|acceptEdits'
t_case 'claude go, any use'
provider_call claude careful_args go new; assert_eq "$(joined "${SOA_ARGS[@]}")" '--dangerously-skip-permissions'
t_case 'careful mode rejects unknown values'
provider_call claude careful_args wild new; assert_rc $? 1

# ---- Codex careful mode argument sets
t_case 'codex ask, new chat'
provider_call codex careful_args ask new; assert_eq "$(joined "${SOA_ARGS[@]}")" '--sandbox|workspace-write|--ask-for-approval|on-request'
t_case 'codex ask, one-shot builder'
provider_call codex careful_args ask one_shot; assert_eq "$(joined "${SOA_ARGS[@]}")" '--sandbox|workspace-write'
t_case 'codex go'
provider_call codex careful_args go resume; assert_eq "$(joined "${SOA_ARGS[@]}")" '--dangerously-bypass-approvals-and-sandbox'

# ---- Commands
weird="$T_TMP/it's a \"dir\" \$(x) & ; *"
mkdir -p "$weird"

t_case 'claude new chat with preset id, model, prompt and extra folder'
provider_call claude command new ask opus "$weird" 1111-2222 'hello there' "$weird"
assert_eq "$(joined "${SOA_CMD[@]}")" "claude|--model|opus|--session-id|1111-2222|--permission-mode|default|hello there|--add-dir|$weird"

t_case 'command records the folder to run in'
assert_eq "$SOA_CMD_CWD" "$weird"

t_case 'claude new chat with default model has no model flag'
provider_call claude command new ask '' "$T_TMP" '' ''
assert_eq "$(joined "${SOA_CMD[@]}")" 'claude|--permission-mode|default'

t_case 'claude carry on'
provider_call claude command carry_on go '' "$T_TMP" '' ''
assert_eq "$(joined "${SOA_CMD[@]}")" 'claude|--continue|--dangerously-skip-permissions'

t_case 'claude resume by id'
provider_call claude command resume ask sonnet "$T_TMP" abc ''
assert_eq "$(joined "${SOA_CMD[@]}")" 'claude|--resume|abc|--model|sonnet|--permission-mode|default'

t_case 'resume without an id is refused'
provider_call claude command resume ask '' "$T_TMP" '' '' 2>/dev/null
assert_rc $? 1

t_case 'claude one-shot builder'
provider_call claude command one_shot ask sonnet "$weird" '' 'Read the plan'
assert_eq "$(joined "${SOA_CMD[@]}")" 'claude|-p|--model|sonnet|--permission-mode|acceptEdits|Read the plan'

t_case 'one-shot without a prompt is refused'
provider_call codex command one_shot ask '' "$T_TMP" '' '' 2>/dev/null
assert_rc $? 1

t_case 'codex new chat'
provider_call codex command new ask gpt-6-luna "$weird" '' 'hi' "$T_TMP/x"
assert_eq "$(joined "${SOA_CMD[@]}")" "codex|--model|gpt-6-luna|--sandbox|workspace-write|--ask-for-approval|on-request|--cd|$weird|--add-dir|$T_TMP/x|hi"

t_case 'codex carry on uses the last chat in this folder'
provider_call codex command carry_on ask '' "$T_TMP" '' ''
assert_eq "$(joined "${SOA_CMD[@]}")" "codex|resume|--last|--sandbox|workspace-write|--ask-for-approval|on-request|--cd|$T_TMP"

t_case 'codex resume by id'
provider_call codex command resume go '' "$T_TMP" 'id-9' ''
assert_eq "$(joined "${SOA_CMD[@]}")" "codex|resume|--dangerously-bypass-approvals-and-sandbox|--cd|$T_TMP|id-9"

t_case 'codex one-shot builder'
provider_call codex command one_shot ask gpt-6-luna "$weird" '' 'Build it'
assert_eq "$(joined "${SOA_CMD[@]}")" "codex|exec|--model|gpt-6-luna|--sandbox|workspace-write|--cd|$weird|Build it"

t_case 'claude new chat id looks like a uuid'
id="$(provider_call claude new_chat_id)"
[[ "$id" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] && t_ok || t_bad "$id"

t_case 'codex picks its own chat id'
assert_eq "$(provider_call codex new_chat_id)" ''

# ---- Past chats
brain="$T_TMP/My brain_1.x"
mkdir -p "$brain"
cdir="$HOME/.claude/projects/$(printf '%s' "$brain" | sed 's/[^A-Za-z0-9]/-/g')"
mkdir -p "$cdir"
printf '{"type":"user","message":{"role":"user","content":"Fix the website"}}\n' >"$cdir/aaa.jsonl"
touch -d '2 hours ago' "$cdir/aaa.jsonl"
printf '{"type":"user","message":{"role":"user","content":[{"type":"text","text":"Plan the trip"}]}}\n' >"$cdir/bbb.jsonl"

t_case 'claude lists past chats in this folder, newest first'
assert_eq "$(provider_call claude list_chats "$brain" | cut -f1 | tr '\n' ' ')" 'bbb aaa '

t_case 'claude chat titles come from the first message'
assert_eq "$(provider_call claude list_chats "$brain" | cut -f3 | tr '\n' '/')" 'Plan the trip/Fix the website/'

sdir="$HOME/.codex/sessions/2026/01/01"
mkdir -p "$sdir"
printf '{"type":"session_meta","payload":{"id":"c-1","cwd":"%s"}}\n{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Tidy notes"}]}}\n' "$brain" >"$sdir/rollout-1.jsonl"
printf '{"type":"session_meta","payload":{"id":"c-2","cwd":"/elsewhere"}}\n' >"$sdir/rollout-2.jsonl"

t_case 'codex lists only chats started in this folder'
assert_eq "$(provider_call codex list_chats "$brain" | cut -f1 | tr '\n' ' ')" 'c-1 '

t_case 'codex finds the chat id made after a time'
assert_eq "$(provider_call codex chat_since "$brain" 0)" 'c-1'

t_finish
