#!/usr/bin/env bash
# Amendment A5 proof (wave 1): Claude leads and Claude builds, with stubs.
# The lead is an interactive chat in the brain; it runs the builder as a
# one-shot command whose text the launcher gives it. The builder works in the
# project folder only, on the cheaper builder model.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load
ui_init
exec </dev/null

brain="$HOME/Work/brain"
project="$HOME/Work/my site's \"code\" & more"
mkdir -p "$brain/handoff" "$project"
git -C "$project" init -q
printf 'Make the title bigger.\n' >"$brain/handoff/PLAN-my-site.md"

# A builder stub that edits the project, as a real builder would.
cat >"$T_TMP/bin/claude" <<'EOF'
#!/usr/bin/env bash
{ echo "BIN=claude"; echo "CWD=$PWD"; for a in "$@"; do printf 'ARG=%s\n' "$a"; done; echo END; } >>"$STUB_LOG"
if [ "$1" = -p ]; then
    [ -t 0 ] || { printf 'STDIN=' ; cat; } >>"$STUB_LOG"
    printf '<h1>Big</h1>\n' >index.html
fi
exit 0
EOF
chmod +x "$T_TMP/bin/claude"

plan="$(cat "$brain/handoff/PLAN-my-site.md")"

t_case 'builder command uses one-shot mode, the builder model and edit-only careful mode'
ai_one_shot_build claude "$(provider_call claude builder_model)" "$project" "$plan"
assert_eq "${SOA_CMD[*]}" 'claude -p --model sonnet --permission-mode acceptEdits Make the title bigger.'

t_case 'builder runs in the project folder'
assert_eq "$SOA_CMD_CWD" "$project"

t_case 'builder gets no extra folders (write access is the project only)'
assert_not_contains "${SOA_CMD[*]}" '--add-dir'

text="$(cmd_to_text)"

t_case 'the command text for the lead starts by moving into the project'
assert_contains "$text" 'cd '

t_case 'the lead brief can carry the builder command'
session_build new claude opus "$(provider_call claude new_chat_id)" "Plan, then run: $text"
assert_eq "$SOA_CMD_CWD" "$brain"

t_case 'the lead chat starts in the brain'
session_run >/dev/null
assert_contains "$(t_stub_log)" "CWD=$brain"

t_case 'running the text exactly as the lead would reaches the project'
: >"$STUB_LOG"
( cd "$brain" && bash -c "$text" )
assert_contains "$(t_stub_log)" "CWD=$project"

t_case 'the instructions arrive as one argument, unharmed'
assert_contains "$(t_stub_log)" 'ARG=Make the title bigger.'

t_case 'a plan written later can be fed in from its file'
: >"$STUB_LOG"
ai_one_shot_build claude sonnet "$project" -
assert_eq "${SOA_CMD[*]}" 'claude -p --model sonnet --permission-mode acceptEdits'
t_case 'the text form reads the plan file on standard input'
text2="$(cmd_to_text "$brain/handoff/PLAN-my-site.md")"
( cd "$brain" && bash -c "$text2" )
assert_contains "$(t_stub_log)" 'STDIN=Make the title bigger.'
t_case 'codex reads the plan from standard input with -'
ai_one_shot_build codex gpt-6-luna "$project" -
assert_eq "${SOA_CMD[-1]}" '-'
t_case 'running directly with a plan file feeds it in'
: >"$STUB_LOG"
ai_one_shot_build claude sonnet "$project" -
ai_run_one_shot "$brain/handoff/PLAN-my-site.md"
assert_contains "$(t_stub_log)" 'STDIN=Make the title bigger.'

t_case 'the builder changed the project'
assert_contains "$(git -C "$project" status --porcelain)" 'index.html'

t_case 'the builder did not touch the brain'
assert_eq "$(find "$brain" -newer "$brain/handoff/PLAN-my-site.md" -type f | wc -l)" '0'

t_case 'running the builder directly gives the same result'
: >"$STUB_LOG"
rm -f "$project/index.html"
ai_one_shot_build claude sonnet "$project" "$plan"
ai_run_one_shot >/dev/null
assert_contains "$(t_stub_log)" "CWD=$project"

t_case 'codex can build too'
ai_one_shot_build codex "$(provider_call codex builder_model)" "$project" "$plan"
assert_eq "${SOA_CMD[*]}" "codex exec --model gpt-6-luna --sandbox workspace-write --cd $project Make the title bigger."

t_case 'go mode builder skips questions'
config_set CAREFUL go
ai_one_shot_build claude sonnet "$project" "$plan"
assert_contains "${SOA_CMD[*]}" '--dangerously-skip-permissions'

t_finish
