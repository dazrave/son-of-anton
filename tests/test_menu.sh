#!/usr/bin/env bash
# The main menu end to end, with stub AIs: items 1-3 start the right command
# in the brain folder; 4, 5 and Settings reach their screens.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox

brain="$HOME/Work/brain"
cfg="$HOME/.config/son-of-anton/config"
mkdir -p "$(dirname "$cfg")"
printf 'SETUP_DONE=yes\nBRAIN_NAME=Test Brain\n' >"$cfg"

arg_after() { awk -v f="ARG=$1" 'p { sub(/^ARG=/, ""); print; exit } $0 == f { p = 1 }' "$STUB_LOG"; }

t_case 'main menu shows every item'
t_run_keys '0'
for label in 'New chat' 'Carry on' 'Older chats' 'Work on a project' 'Pair up' 'Settings' 'Close'; do
    case "$T_OUT" in *"$label"*) ;; *) t_bad "missing $label"; continue 2 ;; esac
done
t_ok

t_case 'banner shows the brain name'
assert_contains "$T_OUT" 'Test Brain'

t_case 'close exits cleanly'
assert_rc "$T_RC" 0

# ---- 1 New chat with only Claude ready: no "Which AI?" question
t_only_stubs claude
t_case 'new chat starts Claude'
t_run_keys '1\nx0'
assert_contains "$(t_stub_log)" 'BIN=claude'

t_case 'new chat runs in the brain folder'
assert_contains "$(t_stub_log)" "CWD=$brain"

t_case 'new chat asks before acting by default'
assert_eq "$(arg_after --permission-mode)" 'default'

t_case 'new chat gets the opening brief'
assert_contains "$(t_stub_log)" 'Test Brain'

t_case 'new chat id is chosen up front'
first_id="$(arg_after --session-id)"
[ -n "$first_id" ] && t_ok || t_bad 'no session id'

t_case 'only one AI ready: no AI question'
assert_not_contains "$T_OUT" 'Which AI?'

t_case 'the chat is remembered'
assert_contains "$(cat "$HOME/.local/state/son-of-anton/history.tsv")" "$first_id"

t_case 'greeting mentions the last chat'
t_run_keys '0'
assert_contains "$T_OUT" 'Last time: Claude'

# ---- 2 Carry on reopens exactly the remembered chat
t_case 'carry on names what it will reopen'
: >"$STUB_LOG"
t_run_keys '2yx0'
assert_contains "$T_OUT" 'Claude chat from'

t_case 'carry on resumes that exact chat'
assert_eq "$(arg_after --resume)" "$first_id"

t_case 'carry on runs in the brain folder'
assert_contains "$(t_stub_log)" "CWD=$brain"

t_case 'saying no to carry on starts nothing'
: >"$STUB_LOG"
t_run_keys '2n0'
assert_eq "$(t_stub_log)" ''

# ---- Model choice
t_case 'picking a model passes it on'
: >"$STUB_LOG"
t_run_keys '13x0'
assert_eq "$(arg_after --model)" 'sonnet'

t_case 'back from the model question starts nothing'
: >"$STUB_LOG"
t_run_keys '100'
assert_eq "$(t_stub_log)" ''

# ---- Both AIs ready
t_sandbox
brain="$HOME/Work/brain"
cfg="$HOME/.config/son-of-anton/config"
mkdir -p "$(dirname "$cfg")"
printf 'SETUP_DONE=yes\n' >"$cfg"

t_case 'two AIs ready: asks which'
t_run_keys '12\nx0'
assert_contains "$T_OUT" 'Which AI?'

t_case 'codex chat starts in the brain folder'
assert_contains "$(t_stub_log)" "CWD=$brain"
t_case 'codex is told its folder too'
assert_eq "$(arg_after --cd)" "$brain"

t_case 'carry on codex without a known id says so and uses its last chat here'
: >"$STUB_LOG"
t_run_keys '2yx0'
assert_contains "$T_OUT" 'most recent Codex chat'
t_case 'codex carry on command'
assert_contains "$(t_stub_log)" $'ARG=resume\nARG=--last'

# ---- 3 Older chats
t_case 'older chats lists and resumes the picked chat'
cdir="$HOME/.claude/projects/${brain//[^A-Za-z0-9]/-}"
mkdir -p "$cdir"
OLD=12345678-1234-4234-8234-123456789abc
printf '{"type":"user","message":{"role":"user","content":"Old idea"}}\n' >"$cdir/$OLD.jsonl"
: >"$STUB_LOG"
t_run_keys '311x0'
assert_eq "$(arg_after --resume)" "$OLD"

t_case 'older chats shows the chat title'
assert_contains "$T_OUT" 'Old idea'

t_case 'older chats runs in the brain folder'
assert_contains "$(t_stub_log)" "CWD=$brain"

# ---- Careful mode go
t_case 'go mode reaches the AI'
printf 'CAREFUL=go\n' >>"$cfg"
: >"$STUB_LOG"
t_run_keys '11\nx0'
assert_contains "$(t_stub_log)" 'ARG=--dangerously-skip-permissions'
sed -i '/^CAREFUL=/d' "$cfg"

# ---- 4, 5 and Settings
t_case 'work on a project reaches its screen'
t_run_keys '4x0'
assert_contains "$T_OUT" 'FIXTURE projects'

t_case 'pair up reaches its screen'
t_run_keys '5x0'
assert_contains "$T_OUT" 'FIXTURE pair'

t_case 'settings opens and goes back'
t_run_keys 's00'
assert_contains "$T_OUT" 'Careful mode'

# ---- No AI ready
t_only_stubs
t_case 'no AI: first launch says so'
t_run_keys '0'
assert_contains "$T_OUT" 'no AI set up yet'

t_case 'no AI: new chat explains instead of starting'
t_run_keys '1x0'
assert_contains "$T_OUT" 'No AI is ready yet'

t_finish
