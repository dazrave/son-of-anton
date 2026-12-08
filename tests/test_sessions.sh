#!/usr/bin/env bash
# History (per brain, unique entries, locked writes), briefs, building and
# running a chat in the brain folder, and the chat-start vs brain-update race.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load
ui_init
exec </dev/null

U1=11111111-2222-4333-8444-555555555555
U2=aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee
brain="$HOME/Work/my brain"
config_set BRAIN_DIR "$brain"
mkdir -p "$brain"

t_case 'history starts empty'
assert_eq "$(history_last)" ''

t_case 'history add prints a unique entry id'
e1="$(history_add 100 claude '' solo "$U1" opus)"
e2="$(history_add 100 claude '' solo "$U1" opus)"
[ -n "$e1" ] && [ "$e1" != "$e2" ] && t_ok || t_bad "$e1 / $e2"

t_case 'history line holds entry, start, brain, ai, project, role, chat, model'
assert_eq "$(history_last | cut -f2-)" $'100\t'"$brain"$'\tclaude\t\tsolo\t'"$U1"$'\topus'

t_case 'history last picks the newest start'
history_add 300 codex website pair '' '' >/dev/null
e3="$(history_add 200 codex '' solo '' '')"
assert_eq "$(history_last | cut -f2)" '300'

t_case 'history last can filter by AI and "no project"'
assert_eq "$(history_last codex - | cut -f2)" '200'

t_case 'history rejects a tab in a field'
history_add 400 claude $'we\tird' solo '' '' 2>/dev/null
assert_rc $? 1
t_case 'history rejects a bad project slug'
history_add 400 claude 'Bad Name' solo '' '' 2>/dev/null
assert_rc $? 1
t_case 'history rejects an unknown role'
history_add 400 claude '' boss '' '' 2>/dev/null
assert_rc $? 1

t_case 'filling in a chat id uses the entry id, even with equal start times'
history_set_chat_id "$e3" "$U2"
assert_eq "$(history_last codex - | cut -f7)" "$U2"
t_case 'filling in does not touch other lines'
assert_eq "$(awk -F '\t' -v e="$e1" '$1 == e { print $7 }' "$(history_file)")" "$U1"

t_case 'another brain has its own history'
config_set BRAIN_DIR "$HOME/Work/other brain"
assert_eq "$(history_last)" ''
t_case 'a link to the same brain shares its history'
ln -s "$brain" "$HOME/Work/brain-link"
config_set BRAIN_DIR "$HOME/Work/brain-link"
assert_eq "$(history_last | cut -f2)" '300'
config_set BRAIN_DIR "$brain"

t_case 'two writers at once lose nothing'
before="$(grep -c . "$(history_file)")"
for i in $(seq 1 20); do history_add "$((500 + i))" claude '' solo '' '' >/dev/null & done
wait
assert_eq "$(grep -c . "$(history_file)")" "$((before + 20))"
t_case 'and every entry id is unique'
assert_eq "$(cut -f1 "$(history_file)" | sort | uniq -d | wc -l)" '0'

t_case 'brief fills placeholders literally'
printf 'Hello {{NAME}}, brain at {{DIR}}. {{NAME}} again.\n' >"$T_TMP/b.md"
assert_eq "$(brief_render "$T_TMP/b.md" 'NAME=a $(b) & c' "DIR=/x y")" 'Hello a $(b) & c, brain at /x y. a $(b) & c again.'
t_case 'solo brief exists and names the brain'
out="$(brief_render "$SOA_ROOT/briefs/solo.md" BRAIN_NAME=Zed "BRAIN_DIR=$T_TMP" AI_NAME=Claude TODAY=2026-01-01)"
assert_contains "$out" 'Zed'

t_case 'building a chat uses the brain folder and careful mode'
session_build new claude opus "$U1" 'hi'
assert_eq "$SOA_CMD_CWD|${SOA_CMD[*]}" "$brain|claude --model opus --session-id $U1 --permission-mode default -- hi"

t_case 'go mode is used once chosen'
config_set CAREFUL go
session_build new claude '' '' ''
assert_eq "${SOA_CMD[*]}" 'claude --dangerously-skip-permissions'
config_set CAREFUL ask

t_case 'phone remote flags go before the prompt'
config_set PHONE_REMOTE on
session_build new claude '' '' 'hi'
assert_eq "${SOA_CMD[*]:1:2}|${SOA_CMD[-2]}|${SOA_CMD[-1]}" '--permission-mode default|--|hi'
t_case 'the phone-remote name is one argument that cannot become an option'
config_set BRAIN_NAME '--dangerously-skip-permissions'
session_build new claude '' '' 'hi'
remote_arg="${SOA_CMD[3]}"
[ "${remote_arg%% *}" = '--remote-control=--dangerously-skip-permissions' ] && [ "${#SOA_CMD[@]}" -eq 6 ] && t_ok || t_bad "$(printf '[%s]' "${SOA_CMD[@]}")"
config_set BRAIN_NAME 'My brain'
t_case 'phone remote is left out for AIs without it'
session_build new codex '' '' ''
assert_not_contains "${SOA_CMD[*]}" 'remote'
config_set PHONE_REMOTE off

t_case 'running a chat starts in the brain folder'
session_build new claude sonnet '' 'go on'
session_run >/dev/null
assert_contains "$(t_stub_log)" "CWD=$brain"
t_case 'the prompt arrives as one argument'
assert_contains "$(t_stub_log)" 'ARG=go on'
t_case 'no running-chat record is left behind'
assert_eq "$(find "$(state_dir)/running" -type f 2>/dev/null | wc -l)" '0'

t_case 'the chat is recorded while it runs'
cat >"$T_TMP/bin/claude" <<'EOF'
#!/usr/bin/env bash
ls "$SOA_STATE_PROBE" >"$STUB_LOG.running"
EOF
chmod +x "$T_TMP/bin/claude"
SOA_STATE_PROBE="$(state_dir)/running"
export SOA_STATE_PROBE
session_build new claude '' '' ''
session_run >/dev/null
[ -s "$STUB_LOG.running" ] && t_ok || t_bad 'no record during the chat'
rm -f "$T_TMP/bin/claude"

t_case 'the exit status of the AI is passed back'
STUB_CHAT_RC=4 session_run >/dev/null
assert_rc $? 4

# ---- Chat start vs brain update (item 7)
t_case 'a chat waits while the brain is being updated, then starts'
: >"$STUB_LOG"
( soa_with_lock brain 5 bash -c ': >"$1"; sleep 1.5; date +%s%N >"$2"' _ "$T_TMP/pull-held" "$T_TMP/pull-done" ) &
holder=$!
t_wait_for test -e "$T_TMP/pull-held"
session_build new claude '' '' ''
session_run >/dev/null
wait "$holder"
started_ns="$(date +%s%N)"
[ -s "$T_TMP/pull-done" ] && grep -q 'BIN=claude' "$STUB_LOG" && [ "$(cat "$T_TMP/pull-done")" -le "$started_ns" ] && t_ok || t_bad 'started during the update'

t_case 'if the brain stays busy the chat is not started'
: >"$STUB_LOG"
( soa_with_lock brain 5 bash -c ': >"$1"; sleep 3' _ "$T_TMP/busy-held" ) &
holder=$!
t_wait_for test -e "$T_TMP/busy-held"
session_build new claude '' '' ''
out="$(SOA_BRAIN_LOCK_WAIT=1 session_run 2>&1)"
rc=$?
wait "$holder"
[ "$rc" -eq 75 ] && [ ! -s "$STUB_LOG" ] && t_ok || t_bad "rc=$rc log=$(cat "$STUB_LOG")"
t_case 'and says why in plain words'
assert_contains "$out" 'Your brain is being updated just now.'

t_case 'an update holding the brain lock sees a starting chat'
SOA_BRAIN_LOCK_WAIT=5
cat >"$T_TMP/bin/claude" <<'EOF'
#!/usr/bin/env bash
: >"$SOA_STATE_PROBE.started"
while [ ! -e "$SOA_STATE_PROBE.release" ]; do sleep 0.1; done
EOF
chmod +x "$T_TMP/bin/claude"
SOA_STATE_PROBE="$T_TMP/probe"
session_build new claude '' '' ''
session_run >/dev/null &
runner=$!
t_wait_for test -e "$T_TMP/probe.started"
soa_with_lock brain 5 ai_active_in "$brain"
rc=$?
: >"$T_TMP/probe.release"
wait "$runner"
assert_rc "$rc" 0
rm -f "$T_TMP/bin/claude"

# ---- After a chat
t_case 'after a Codex chat its new id is found and saved'
entry="$(history_add "$(date +%s)" codex '' solo '' '')"
session_build new codex '' '' ''
STUB_CODEX_SESSION_ID="$U2" session_run >/dev/null
session_after codex "$entry" 0 '' >/dev/null
assert_eq "$(awk -F '\t' -v e="$entry" '$1 == e { print $7 }' "$(history_file)")" "$U2"

t_case 'when two chats could match, the id stays unknown'
sdir="$HOME/.codex/sessions/2026/01/03"
mkdir -p "$sdir"
jq -nc --arg cwd "$brain" --arg id "$U1" '{type:"session_meta",payload:{id:$id,cwd:$cwd}}' >"$sdir/rollout-x.jsonl"
entry="$(history_add "$(date +%s)" codex '' solo '' '')"
session_after codex "$entry" 0 '' >/dev/null
assert_eq "$(awk -F '\t' -v e="$entry" '$1 == e { print $7 }' "$(history_file)")" ''

t_case 'after a chat the summary counts changed notes'
mkdir -p "$brain/notes"
start=$(( $(date +%s) - 5 ))
touch "$brain/notes/a.md" "$brain/notes/b.md"
out="$(session_after claude '' "$start" "$U1")"
assert_contains "$out" 'notes changed'

t_case 'pair notes say what the main AI may do'
out="$(pair_notes claude codex)"
assert_contains "$out" 'Claude: Claude can read your files without asking'
t_case 'pair notes say the second AI cannot change files'
assert_contains "$out" 'Codex can read files and run commands that only read; it cannot change files'
t_case 'running with input and output files feeds one and fills the other'
printf 'question\n' >"$T_TMP/q"
printf '#!/usr/bin/env bash\nprintf "answer to %%s\\n" "$(cat)"\n' >"$T_TMP/bin/claude"
chmod +x "$T_TMP/bin/claude"
session_build new claude '' '' ''
session_run "$T_TMP/q" "$T_TMP/answer" >/dev/null
assert_eq "$(cat "$T_TMP/answer")" 'answer to question'
rm -f "$T_TMP/bin/claude"

# ---- Backslashes in brain paths must not match another brain's history
t_case 'a backslash in the brain path does not match a path without it'
two="$HOME/Work/"'a\\b'
one="$HOME/Work/"'a\b'
mkdir -p "$two" "$one"
config_set BRAIN_DIR "$one"
history_add 700 claude '' solo '' '' >/dev/null
config_set BRAIN_DIR "$two"
assert_eq "$(history_last)" ''
t_case 'and each path still finds its own history'
history_add 800 claude '' solo '' '' >/dev/null
assert_eq "$(history_last | cut -f2)" '800'
config_set BRAIN_DIR "$one"
assert_eq "$(history_last | cut -f2)" '700'
t_case 'an id with a backslash is stored as it is'
e="$(history_add 900 claude '' solo '' '')"
history_set_chat_id "$e" 'x\ny' 
assert_eq "$(awk -F '\t' -v e="$e" '$1 == e { print $7 }' "$(history_file)")" 'x\ny'
config_set BRAIN_DIR "$brain"

t_finish
