#!/usr/bin/env bash
# History file, briefs, building and running a chat in the brain folder.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load
ui_init

t_case 'history starts empty'
assert_eq "$(history_last)" ''

t_case 'history add and read back'
history_add 100 claude '' solo id-1 opus
assert_eq "$(history_last)" $'100\tclaude\t\tsolo\tid-1\topus'

t_case 'history last picks the newest start'
history_add 300 codex website lead '' ''
history_add 200 claude '' solo id-2 ''
assert_eq "$(history_last | cut -f1)" '300'

t_case 'history last can filter by AI'
assert_eq "$(history_last claude | cut -f5)" 'id-2'

t_case 'history rejects a tab in a field'
history_add 400 claude $'we\tird' solo '' '' 2>/dev/null
assert_rc $? 1

t_case 'history rejects a bad project slug'
history_add 400 claude 'Bad Name' solo '' '' 2>/dev/null
assert_rc $? 1

t_case 'history rejects an unknown role'
history_add 400 claude '' boss '' '' 2>/dev/null
assert_rc $? 1

t_case 'history fills in a chat id found later'
history_set_chat_id 300 codex found-9
assert_eq "$(history_last codex | cut -f5)" 'found-9'

t_case 'filling in does not touch other lines'
assert_eq "$(grep -c . "$(history_file)")" '3'

t_case 'brief fills placeholders literally'
printf 'Hello {{NAME}}, brain at {{DIR}}. {{NAME}} again.\n' >"$T_TMP/b.md"
assert_eq "$(brief_render "$T_TMP/b.md" 'NAME=a $(b) & c' "DIR=/x y")" 'Hello a $(b) & c, brain at /x y. a $(b) & c again.'

t_case 'solo brief exists and names the brain'
out="$(brief_render "$SOA_ROOT/briefs/solo.md" BRAIN_NAME=Zed "BRAIN_DIR=$T_TMP" AI_NAME=Claude TODAY=2026-01-01)"
assert_contains "$out" 'Zed'

brain="$HOME/Work/my brain"
config_set BRAIN_DIR "$brain"

t_case 'building a chat uses the brain folder and careful mode'
session_build new claude opus 'id-x' 'hi'
assert_eq "$SOA_CMD_CWD|${SOA_CMD[*]}" "$brain|claude --model opus --session-id id-x --permission-mode default hi"

t_case 'go mode is used once chosen'
config_set CAREFUL go
session_build new claude '' '' ''
assert_eq "${SOA_CMD[*]}" 'claude --dangerously-skip-permissions'
config_set CAREFUL ask

t_case 'phone remote adds the remote flag for AIs that support it'
config_set PHONE_REMOTE on
session_build new claude '' '' ''
assert_contains "${SOA_CMD[*]}" '--remote-control'

t_case 'phone remote is left out for AIs without it'
session_build new codex '' '' ''
assert_not_contains "${SOA_CMD[*]}" 'remote'
config_set PHONE_REMOTE off

t_case 'running a chat starts in the brain folder (created if missing)'
session_build new claude sonnet '' 'go on'
session_run >/dev/null
assert_contains "$(t_stub_log)" "CWD=$brain"

t_case 'the prompt arrives as one argument'
assert_contains "$(t_stub_log)" 'ARG=go on'

t_case 'no running-chat record is left behind'
left="$(find "$(state_dir)/running" -type f 2>/dev/null | wc -l)"
assert_eq "$left" '0'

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

t_case 'after a Codex chat its new id is found and saved'
: >"$STUB_LOG"
history_add 500 codex '' solo '' ''
session_build new codex '' '' ''
STUB_CODEX_SESSION_ID=cx-77 session_run >/dev/null
session_after codex 500 '' >/dev/null
assert_eq "$(history_last codex | cut -f5)" 'cx-77'

t_case 'after a chat the summary counts changed notes'
mkdir -p "$brain/notes"
history_add 600 claude '' solo id-6 ''
start=$(( $(date +%s) - 5 ))
touch "$brain/notes/a.md" "$brain/notes/b.md"
out="$(session_after claude "$start" id-6)"
assert_contains "$out" '2 notes'

t_finish
