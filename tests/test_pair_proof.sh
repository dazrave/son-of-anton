#!/usr/bin/env bash
# Amendment A13 proof, end to end with stubs: in a pair-up the main AI does
# the work in the brain and asks a second AI through `soa second-opinion`.
# The second AI runs read-only, in the project folder, with no extra
# folders, reads the question on standard input; its answer is printed and
# saved in the brain; only one second opinion runs at a time.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load
ui_init
exec </dev/null

brain="$HOME/Work/brain"
project="$HOME/Work/my site's \"code\" & more"
mkdir -p "$brain" "$project"
config_set BRAIN_DIR "$brain"
ln -s "$SOA_ROOT/bin/soa" "$T_TMP/bin/soa"
export SOA_TEST_PROJECT="$project"

# One stub for both AIs. "claude" without -p is the main AI; "claude -p" and
# "codex exec" are the second AI.
cat >"$T_TMP/ai-stub" <<'EOF'
#!/usr/bin/env bash
name="${0##*/}"
case "$1" in auth|login|--version|update) exit 0 ;; esac
{ echo "BIN=$name"; echo "CWD=$PWD"; for a in "$@"; do printf 'ARG=%s\n' "$a"; done; echo END; } >>"$STUB_LOG"
if [ "$1" = -p ] || [ "$1" = exec ]; then
    printf 'START %s\n' "$(date +%s%N)" >>"$STUB_LOG.times"
    question="$(cat)"
    sleep "${STUB_SECS:-0}"
    printf 'Second opinion from %s on: %s\n' "$name" "$question"
    printf 'END %s\n' "$(date +%s%N)" >>"$STUB_LOG.times"
    exit "${STUB_RC:-0}"
fi
# The main AI: does its work, asks for a second opinion, reports it.
mkdir -p handoff
printf 'Is the new title too big?\n' >handoff/ASK-my-site.md
soa second-opinion --ai codex --project "$SOA_TEST_PROJECT" --ask handoff/ASK-my-site.md >handoff/opinion-output.txt 2>&1
printf '%s\n' "$?" >handoff/opinion-status.txt
EOF
chmod +x "$T_TMP/ai-stub"
ln -sf "$T_TMP/ai-stub" "$T_TMP/bin/claude"
ln -sf "$T_TMP/ai-stub" "$T_TMP/bin/codex"
ro_claude='ARG=-p ARG=--permission-mode ARG=plan ARG=--restricted ARG=--tools ARG=Read,Grep,Glob ARG=--strict-mcp-config END'
ro_codex='ARG=exec ARG=--sandbox ARG=read-only ARG=--skip-git-repo-check ARG=--cd'
oneline() { tr '\n' ' ' <"$STUB_LOG"; }

t_case 'the main AI starts in the brain'
session_build new claude opus "$(provider_call claude new_chat_id)" 'Work on my site.'
history_add "$(date +%s)" claude my-site pair '' opus >/dev/null
session_run >/dev/null
assert_contains "$(t_stub_log)" "CWD=$brain"

t_case 'second-opinion finished with the second AI status'
assert_eq "$(cat "$brain/handoff/opinion-status.txt")" '0'
t_case 'the second AI ran in the project folder'
assert_contains "$(t_stub_log)" "CWD=$project"
t_case 'the second AI was started read-only'
assert_contains "$(oneline)" "$ro_codex"
t_case 'the second AI got no extra folders'
assert_eq "$(grep -c 'ARG=--add-dir' "$STUB_LOG")" '0'
t_case 'the answer was printed for the main AI'
assert_contains "$(cat "$brain/handoff/opinion-output.txt")" 'Second opinion from codex on: Is the new title too big?'
t_case 'the answer was saved in the brain'
name="$(basename "$project" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9-' '-' | tr -s '-')"; name="${name#-}"; name="${name%-}"
assert_contains "$(cat "$brain/handoff/OPINION-$name.md" 2>/dev/null)" 'on: Is the new title too big?'
t_case 'it said what the second AI may do'
assert_contains "$(cat "$brain/handoff/opinion-output.txt")" 'cannot change files'
t_case 'history records the main AI and the second opinion'
assert_eq "$(cut -f6 "$(history_file)" | sort | tr '\n' ' ')" 'pair second '

# ---- soa second-opinion on its own
cd "$brain" || exit 1
printf 'Check this.\n' >ask.md
t_case 'claude as the second AI is read-only too, even in go mode'
config_set CAREFUL go
: >"$STUB_LOG"
soa second-opinion --ai claude --project "$project" --ask ask.md >/dev/null 2>&1
assert_contains "$(oneline)" "$ro_claude"
t_case 'and never gets the skip-questions flag'
assert_not_contains "$(oneline)" 'dangerously'
config_set CAREFUL ask
t_case 'without a project it runs in the brain'
: >"$STUB_LOG"
soa second-opinion --ai claude --ask ask.md >/dev/null 2>&1
assert_contains "$(t_stub_log)" "CWD=$brain"
t_case 'and saves OPINION-brain.md'
assert_contains "$(cat "$brain/handoff/OPINION-brain.md")" 'on: Check this.'
t_case 'a project name is found through project_path'
: >"$STUB_LOG"
SOA_FIXTURE_PROJECT="$project" soa second-opinion --ai codex --project fixture-site --ask ask.md >/dev/null 2>&1
assert_contains "$(t_stub_log)" "CWD=$project"
t_case 'and its answer is saved under the project name'
assert_file "$brain/handoff/OPINION-fixture-site.md"
t_case 'the second AI status is passed back, and no answer is saved'
rm -f "$brain/handoff/OPINION-brain.md"
STUB_RC=3 soa second-opinion --ai claude --ask ask.md >/dev/null 2>&1; rc=$?
[ "$rc" -eq 3 ] && [ ! -e "$brain/handoff/OPINION-brain.md" ] && t_ok || t_bad "rc=$rc"
t_case 'an unknown project name is refused plainly'
out="$(soa second-opinion --ai claude --project nowhere --ask ask.md 2>&1)"; rc=$?
[ "$rc" -eq 2 ] && [[ "$out" == *'I do not know a project called nowhere'* ]] && t_ok || t_bad "$rc $out"
t_case 'a missing question file is refused'
soa second-opinion --ai claude --ask nope.md >/dev/null 2>&1; assert_rc $? 2
t_case 'a model that is not offered is refused'
soa second-opinion --ai claude --ask ask.md --model --dangerously-skip-permissions >/dev/null 2>&1; assert_rc $? 2
t_case 'a relative project folder is refused'
soa second-opinion --ai claude --project ../x --ask ask.md >/dev/null 2>&1; assert_rc $? 2
t_case 'extra folders cannot be passed'
soa second-opinion --ai claude --add-dir / --ask ask.md >/dev/null 2>&1; assert_rc $? 2
t_case 'no answer is saved when handoff leads out of the brain'
mkdir -p "$T_TMP/elsewhere"
mv "$brain/handoff" "$brain/handoff.kept"
ln -s "$T_TMP/elsewhere" "$brain/handoff"
soa second-opinion --ai claude --ask ask.md >/dev/null 2>&1; rc=$?
[ "$rc" -eq 2 ] && [ -z "$(ls -A "$T_TMP/elsewhere")" ] && t_ok || t_bad "rc=$rc"
rm "$brain/handoff"; mv "$brain/handoff.kept" "$brain/handoff"

t_case 'two second opinions at once run one after the other'
: >"$STUB_LOG.times"
STUB_SECS=1 soa second-opinion --ai claude --ask ask.md >"$T_TMP/o1" 2>&1 &
p1=$!
STUB_SECS=1 soa second-opinion --ai codex --ask ask.md >"$T_TMP/o2" 2>&1 &
p2=$!
wait "$p1"; r1=$?; wait "$p2"; r2=$?
mapfile -t times < <(awk '{ print $2 }' "$STUB_LOG.times")
[ "$r1$r2" = 00 ] && [ "${#times[@]}" -eq 4 ] && [ "${times[1]}" -le "${times[2]}" ] && t_ok || t_bad "$r1 $r2 $(cat "$STUB_LOG.times")"
t_case 'the waiting one says why'
assert_contains "$(cat "$T_TMP/o1" "$T_TMP/o2")" 'Another second opinion is still running'
t_case 'one still busy after the wait gives up plainly'
STUB_SECS=3 soa second-opinion --ai claude --ask ask.md >/dev/null 2>&1 &
p1=$!
sleep 0.5
out="$(SOA_OPINION_WAIT=1 soa second-opinion --ai claude --ask ask.md 2>&1)"; rc=$?
wait "$p1"
[ "$rc" -eq 75 ] && [[ "$out" == *'Try again when it has finished'* ]] && t_ok || t_bad "$rc $out"

t_finish
