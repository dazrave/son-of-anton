#!/usr/bin/env bash
# A chat refused because the brain is busy leaves no history line, so Carry on
# never offers a chat that never existed. Plain route and project route.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2317,SC2031,SC2030
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
export SOA_BRAIN_LOCK_WAIT=1
t_load
ui_init
t_only_stubs claude
brain="$HOME/Work/brain"; mkdir -p "$brain"
config_set BRAIN_DIR "$brain"
proj="$HOME/Work/site-code"; mkdir -p "$proj"
config_set SETUP_DONE yes

hold_start() {
    soa_with_lock brain 20 sleep 4 &
    HOLD_PID=$!
    local i
    for ((i = 0; i < 100; i++)); do soa_with_lock brain 0 true && sleep 0.1 || break; done
}
hold_end() { wait "$HOLD_PID" 2>/dev/null; return 0; }

lines() { local f; f="$(history_file)"; [ -f "$f" ] && wc -l <"$f" | tr -d ' ' || echo 0; }

t_case 'control (plain): a chat that starts is recorded'
_chat_go new claude '' "$(new_uuid)" 'brief' >/dev/null 2>&1 </dev/null
assert_eq "$(lines)" 1

t_case 'control (project): a chat that starts is recorded'
_project_chat_go solo claude '' site "$proj" 'brief' >/dev/null 2>&1 </dev/null
assert_eq "$(lines)" 2

hold_start
t_case 'D10 plain: brain busy, the chat is refused'
out="$(_chat_go new claude '' "$(new_uuid)" 'brief' 2>&1 </dev/null)"
assert_contains "$out" 'being updated'
t_case 'D10 plain: and no history line was left'
assert_eq "$(lines)" 2
t_case 'D10 project: brain busy, the chat is refused'
out="$(_project_chat_go solo claude '' site "$proj" 'brief' 2>&1 </dev/null)"
assert_contains "$out" 'being updated'
t_case 'D10 project: and no history line was left'
assert_eq "$(lines)" 2
hold_end

t_case 'the last chat is still the real one'
assert_eq "$(history_last claude | awk -F '\t' '{print $5}')" site

# ---- U4: no chat starts while an AI update is in flight
hold_tools() { soa_with_lock tools 20 sleep "$1" & HOLD_PID=$!; local i
    for ((i = 0; i < 100; i++)); do soa_with_lock tools 0 true && sleep 0.1 || break; done; }
: >"$STUB_LOG"
export SOA_UPDATE_WAIT=1
hold_tools 4
t_case 'U4 plain: update in flight longer than the wait: said in plain words'
out="$(_chat_go new claude '' "$(new_uuid)" 'brief' 2>&1 </dev/null)"
assert_contains "$out" 'being updated just now'
t_case 'U4 plain: nothing ran and nothing was recorded'
assert_eq "$([ -s "$STUB_LOG" ] && echo ran || echo clean)|$(lines)" 'clean|2'
t_case 'U4 project: the same'
out="$(_project_chat_go solo claude '' site "$proj" 'brief' 2>&1 </dev/null)"
assert_eq "$([ -s "$STUB_LOG" ] && echo ran || echo clean)|$(lines)" 'clean|2'
hold_end
export SOA_UPDATE_WAIT=15
hold_tools 2
t_case 'U4: an update that ends within the wait: the chat starts after it'
out="$(_chat_go new claude '' "$(new_uuid)" 'brief' 2>&1 </dev/null)"
assert_eq "$([ -s "$STUB_LOG" ] && echo ran || echo clean)|$(lines)" 'ran|3'
hold_end
t_cleanup
