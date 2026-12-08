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
assert_contains "$T_OUT" 'No AI is set up yet'

# ---- Carry on never reopens a second opinion
t_sandbox
brain="$HOME/Work/brain"
cfg="$HOME/.config/son-of-anton/config"
mkdir -p "$(dirname "$cfg")" "$brain"
printf 'SETUP_DONE=yes\n' >"$cfg"
t_only_stubs claude
hist="$HOME/.local/state/son-of-anton/history.tsv"
mkdir -p "$(dirname "$hist")"
cbrain="$(cd -P "$brain" && pwd)"
M=11111111-2222-4333-8444-555555555555
S=aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee
now="$(date +%s)"
hline() { printf '%s\t%s\t%s\tclaude\t%s\t%s\t%s\t\n' "$1" "$2" "$cbrain" "$3" "$4" "$5" >>"$hist"; }
chat_file() { mkdir -p "$HOME/.claude/projects/${brain//[^A-Za-z0-9]/-}"; printf '{"type":"user","message":{"role":"user","content":"%s"}}\n' "$2" >"$HOME/.claude/projects/${brain//[^A-Za-z0-9]/-}/$1.jsonl"; }

t_case 'a main chat then an opinion, both ids known: carry on reopens the main chat'
hline e1 "$((now - 7200))" '' solo "$M"
hline e2 "$((now - 60))" '' second "$S"
t_case 'the greeting talks about the main chat, not the opinion'
t_run_keys '0'
# The main chat is hours old, the opinion a minute old: only hours may show.
[[ "$T_OUT" == *' h ago'* && "$T_OUT" != *'min ago'* && "$T_OUT" != *'just now'* ]] && t_ok || t_bad "$T_OUT"
t_case 'carry on reopens the main chat'
: >"$STUB_LOG"
t_run_keys '2yx0'
assert_eq "$(arg_after --resume)" "$M"

t_case 'main chat without a known id, opinion with one: the other chat is chosen by name, never the opinion'
rm -f "$hist"
hline e1 "$((now - 7200))" '' solo ''
hline e2 "$((now - 60))" '' second "$S"
chat_file "$M" 'the real work'
chat_file "$S" 'a question for you'
: >"$STUB_LOG"
t_run_keys '2yx0'
assert_eq "$(arg_after --resume)" "$M"

t_case 'main chat without an id, opinion id unknown: it says it cannot tell and starts nothing'
rm -f "$hist"
hline e1 "$((now - 7200))" '' solo ''
hline e2 "$((now - 60))" '' second ''
: >"$STUB_LOG"
t_run_keys '2yx0'
[[ "$T_OUT" == *'cannot tell which Claude chat is yours'* ]] && [ ! -s "$STUB_LOG" ] && t_ok || t_bad "$T_OUT"

t_case 'only an opinion in the history: it is never reopened, the other chat is offered'
rm -f "$hist"
hline e2 "$((now - 60))" '' second "$S"
: >"$STUB_LOG"
t_run_keys '2yyx0'
assert_eq "$(arg_after --resume)" "$M"
t_case 'only an opinion with an unknown id: nothing is reopened'
rm -f "$hist"
hline e2 "$((now - 60))" '' second ''
: >"$STUB_LOG"
t_run_keys '2yyx0'
[ ! -s "$STUB_LOG" ] && t_ok || t_bad "$(t_stub_log)"
t_case 'an opinion asked in a project does not get in the way of carry on'
rm -f "$hist"
hline e1 "$((now - 7200))" '' solo ''
hline e2 "$((now - 60))" my-site second ''
: >"$STUB_LOG"
t_run_keys '2yx0'
assert_contains "$(t_stub_log)" 'ARG=--continue'

t_finish
