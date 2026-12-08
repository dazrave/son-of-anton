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


# ---- the other ways a chat can fail to start leave no history line either
n0="$(lines)"
t_case 'control: a chat that starts prints "Back from" and keeps its line'
out="$(_chat_go new claude '' "$(new_uuid)" 'brief' 2>&1 </dev/null)"
assert_contains "$out" 'Back from'
assert_eq "$(lines)" "$((n0 + 1))"

n0="$(lines)"
mkdir -p "$T_TMP/notadir"; : >"$T_TMP/notadir/file"
config_set BRAIN_DIR "$T_TMP/notadir/file/brain"
t_case 'a working folder that cannot be made: said plainly, no line, no "Back from"'
out="$(_chat_go new claude '' "$(new_uuid)" 'brief' 2>&1 </dev/null)"
assert_contains "$out" 'Could not open the folder'
assert_eq "$(lines)" "$n0"
assert_not_contains "$out" 'Back from'
config_set BRAIN_DIR "$brain"

t_only_stubs
t_case 'the AI program is gone (status 127 territory): said plainly, no line, no "Back from"'
out="$(_chat_go new claude '' "$(new_uuid)" 'brief' 2>&1 </dev/null)"
assert_contains "$out" 'is not on this computer any more'
assert_eq "$(lines)" "$n0"
assert_not_contains "$out" 'Back from'
t_case 'the same for a project chat'
out="$(_project_chat_go solo claude '' site "$proj" 'brief' 2>&1 </dev/null)"
assert_eq "$(lines)|$(printf '%s' "$out" | grep -c 'Back from')" "$n0|0"
t_only_stubs claude

# Stand-ins for session_run, to reach the exits that cannot be made on demand.
session_run() { return 127; }
t_case 'the AI program fails to run (127 from the shell): no line, no "Back from"'
out="$(_chat_go new claude '' "$(new_uuid)" 'brief' 2>&1 </dev/null)"
assert_eq "$(lines)|$(printf '%s' "$out" | grep -c 'Back from')" "$n0|0"
session_run() { return 130; }
t_case 'Ctrl-C before the AI registered itself: no line, no "Back from"'
out="$(_chat_go new claude '' "$(new_uuid)" 'brief' 2>&1 </dev/null)"
assert_eq "$(lines)|$(printf '%s' "$out" | grep -c 'Back from')" "$n0|0"
t_case 'the same for a project chat'
out="$(_project_chat_go solo claude '' site "$proj" 'brief' 2>&1 </dev/null)"
assert_eq "$(lines)|$(printf '%s' "$out" | grep -c 'Back from')" "$n0|0"
session_run() { mkdir -p "$(state_dir)/running"; printf '%s\t%s\n' "$PWD" claude >"$(state_dir)/running/99999"; sleep 1; return 130; }
t_case 'control: Ctrl-C after the AI registered itself keeps the line and says "Back from"'
out="$(_chat_go new claude '' "$(new_uuid)" 'brief' 2>&1 </dev/null)"
assert_eq "$(lines)|$(printf '%s' "$out" | grep -c 'Back from')" "$((n0 + 1))|1"
rm -f "$(state_dir)/running/99999"
n0=$((n0 + 1))
for code in 126 127; do
    session_run() { mkdir -p "$(state_dir)/running"; printf '%s\t%s\n' "$PWD" claude >"$(state_dir)/running/99999"; sleep 1; return "$code"; }
    t_case "N3: an AI that ran and itself exits $code keeps its line and says Back from"
    out="$(_chat_go new claude '' "$(new_uuid)" 'brief' 2>&1 </dev/null)"
    assert_eq "$(lines)|$(printf '%s' "$out" | grep -c 'Back from')" "$((n0 + 1))|1"
    n0=$((n0 + 1))
    rm -f "$(state_dir)/running/99999"
done

# ---- N4: the start watcher ends by itself and leaves nothing
t_case 'N4: no start-flag file is left after any of the cases above'
ls "$(state_dir)"/start-flag.* >/dev/null 2>&1 && t_bad 'a start-flag file is left' || t_ok
t_case 'N4: a launcher killed before the chat registers leaves no watcher polling and no flag'
( _chat_watch_start "" "$(state_dir)/start-flag.test"; echo "$_CHAT_WATCHER" >"$T_TMP/watcher"; sleep 30 ) &
LAUNCHER=$!
t_wait_for test -s "$T_TMP/watcher"
kill -KILL "$LAUNCHER"; wait "$LAUNCHER" 2>/dev/null
W="$(cat "$T_TMP/watcher")"
t0=$SECONDS
for _ in $(seq 50); do kill -0 "$W" 2>/dev/null || break; sleep 0.1; done
kill -0 "$W" 2>/dev/null && t_bad 'the watcher is still polling 5 s after its launcher was killed' || t_ok
t_case 'N4: and it left no flag file'
[ ! -e "$(state_dir)/start-flag.test" ] && t_ok || t_bad 'flag left'
t_case 'N4: the watcher of a launcher that stays up still ends within the chat-start window'
SOA_BRAIN_LOCK_WAIT=1 _chat_watch_start "" "$(state_dir)/start-flag.test2"
W="$_CHAT_WATCHER"
t_wait_for bash -c "! kill -0 $W 2>/dev/null" && t_ok || t_bad 'the watcher outlived its time limit'
rm -f "$(state_dir)"/start-flag.test2
t_cleanup
