#!/usr/bin/env bash
# U3: a brain folder reached through a link still shows its older chats. The
# AIs record chats under the folder they really ran in (links resolved).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2317,SC2031,SC2030
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
t_load
ui_init
t_only_stubs claude codex

real="$T_TMP/disk/brain"; mkdir -p "$real"
ln -s "$T_TMP/disk" "$HOME/Work/linked"
link="$HOME/Work/linked/brain"
config_set BRAIN_DIR "$link"
id=11111111-2222-4333-8444-555555555555

# Claude's own record: named for the real folder.
d="$(_claude_chat_dir "$(resolve_path "$real")")"; mkdir -p "$d"
printf '{"type":"user","message":{"content":"hello there"}}\n' >"$d/$id.jsonl"
# Codex's own record: the session's folder is the real one.
cx="$HOME/.codex/sessions/2026/01/02"; mkdir -p "$cx"
printf '{"type":"session_meta","payload":{"id":"%s","cwd":"%s"}}\n' "$id" "$(resolve_path "$real")" >"$cx/rollout-x.jsonl"

t_case 'U3 claude: older chats found through a linked brain path'
assert_contains "$(provider_call claude list_chats "$(brain_dir)")" "$id"
t_case 'U3 codex: older chats found through a linked brain path'
assert_contains "$(provider_call codex list_chats "$(brain_dir)")" "$id"
t_case 'U3 claude: chat_since fills in the id through a linked brain path'
assert_eq "$(provider_call claude chat_since "$(brain_dir)" 1)" "$id"
t_case 'U3 codex: chat_since fills in the id through a linked brain path'
assert_eq "$(provider_call codex chat_since "$(brain_dir)" 1)" "$id"
t_case 'control: the real path always worked'
assert_contains "$(provider_call claude list_chats "$real")" "$id"
t_cleanup
