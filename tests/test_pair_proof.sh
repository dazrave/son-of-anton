#!/usr/bin/env bash
# Amendment A5 proof, end to end with stubs: a lead chat in the brain writes
# a plan, runs `soa build`, checks the builder's changes and writes a review.
# The builder works in the project folder only, on the builder model, reads
# the plan on standard input, and only one builder runs at a time.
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
config_set BRAIN_DIR "$brain"
ln -s "$SOA_ROOT/bin/soa" "$T_TMP/bin/soa"
export SOA_TEST_PROJECT="$project"

# One stub plays both parts: without -p it is the lead, with -p the builder.
cat >"$T_TMP/bin/claude" <<'EOF'
#!/usr/bin/env bash
case "$1" in auth|--version|update) exit 0 ;; esac
{ echo "BIN=claude"; echo "CWD=$PWD"; for a in "$@"; do printf 'ARG=%s\n' "$a"; done; echo END; } >>"$STUB_LOG"
if [ "$1" = -p ]; then
    printf 'START %s\n' "$(date +%s%N)" >>"$STUB_LOG.times"
    printf 'STDIN=%s\n' "$(cat)" >>"$STUB_LOG"
    printf '<h1>Big</h1>\n' >index.html
    sleep "${STUB_BUILD_SECS:-0}"
    printf 'END %s\n' "$(date +%s%N)" >>"$STUB_LOG.times"
    exit "${STUB_BUILD_RC:-0}"
fi
# The lead: plan, hand over, check, review.
printf 'Make the title bigger.\n' >handoff/PLAN-my-site.md
soa build --ai claude --project "$SOA_TEST_PROJECT" --plan handoff/PLAN-my-site.md >handoff/build-output.txt 2>&1
printf '%s\n' "$?" >handoff/build-status.txt
{ echo '# Review'; git -C "$SOA_TEST_PROJECT" status --porcelain; } >handoff/REVIEW-my-site.md
EOF
chmod +x "$T_TMP/bin/claude"

t_case 'the lead chat starts in the brain'
session_build new claude opus "$(provider_call claude new_chat_id)" 'Lead this.'
history_add "$(date +%s)" claude my-site lead '' opus >/dev/null
session_run >/dev/null
assert_contains "$(t_stub_log)" "CWD=$brain"

t_case 'the lead wrote a plan in the brain'
assert_file "$brain/handoff/PLAN-my-site.md"
t_case 'soa build finished with the builder status'
assert_eq "$(cat "$brain/handoff/build-status.txt")" '0'
t_case 'the builder ran in the project folder'
assert_contains "$(t_stub_log)" "CWD=$project"
t_case 'the builder used builder mode, the builder model and the saved careful setting'
assert_contains "$(tr '\n' ' ' <"$STUB_LOG")" 'ARG=-p ARG=--model ARG=sonnet ARG=--permission-mode ARG=acceptEdits END'
t_case 'the builder got no extra folders'
assert_eq "$(grep -c 'ARG=--add-dir' "$STUB_LOG")" '0'
t_case 'the plan arrived on standard input'
assert_contains "$(t_stub_log)" 'STDIN=Make the title bigger.'
t_case 'soa build told the lead what the builder may do'
assert_contains "$(cat "$brain/handoff/build-output.txt")" 'Careful mode: The builder can change files'
t_case 'the lead saw the change and wrote its review'
assert_contains "$(cat "$brain/handoff/REVIEW-my-site.md")" 'index.html'
t_case 'the builder did not touch the brain beyond the lead files'
assert_eq "$(find "$brain" -type f ! -path '*/handoff/*' | wc -l)" '0'
t_case 'history records the lead step and a builder step'
assert_eq "$(cut -f6 "$(history_file)" | sort | tr '\n' ' ')" 'builder lead '

# ---- soa build on its own
cd "$brain" || exit 1
t_case 'the builder status is passed back'
STUB_BUILD_RC=3 soa build --ai claude --project "$project" --plan handoff/PLAN-my-site.md >/dev/null 2>&1
assert_rc $? 3
t_case 'a project name is found through project_path'
: >"$STUB_LOG"
SOA_FIXTURE_PROJECT="$project" soa build --ai claude --project fixture-site --plan handoff/PLAN-my-site.md >/dev/null 2>&1
assert_contains "$(t_stub_log)" "CWD=$project"
t_case 'an unknown project name is refused plainly'
out="$(soa build --ai claude --project nowhere --plan handoff/PLAN-my-site.md 2>&1)"; rc=$?
[ "$rc" -eq 2 ] && [[ "$out" == *'I do not know a project called nowhere'* ]] && t_ok || t_bad "$rc $out"
t_case 'a missing plan is refused'
soa build --ai claude --project "$project" --plan nope.md >/dev/null 2>&1; assert_rc $? 2
t_case 'a model that is not offered is refused'
soa build --ai claude --project "$project" --plan handoff/PLAN-my-site.md --model --dangerously-skip-permissions >/dev/null 2>&1
assert_rc $? 2
t_case 'a relative project folder is refused'
soa build --ai claude --project ../x --plan handoff/PLAN-my-site.md >/dev/null 2>&1; assert_rc $? 2
t_case 'an unknown option is refused'
soa build --ai claude --yolo 1 >/dev/null 2>&1; assert_rc $? 2
t_case 'go mode says nothing confines the builder'
config_set CAREFUL go
out="$(soa build --ai claude --project "$project" --plan handoff/PLAN-my-site.md 2>&1)"
assert_contains "$out" 'Nothing confines the builder'
t_case 'and the builder skips questions'
assert_contains "$(t_stub_log)" 'ARG=--dangerously-skip-permissions'
config_set CAREFUL ask

t_case 'codex can build too'
: >"$STUB_LOG"
soa build --ai codex --project "$project" --plan handoff/PLAN-my-site.md >/dev/null 2>&1
assert_contains "$(tr '\n' ' ' <"$STUB_LOG")" 'ARG=exec ARG=--model ARG=gpt-6-luna ARG=--sandbox ARG=workspace-write ARG=--cd'

t_case 'two builds at once run one after the other'
: >"$STUB_LOG.times"
STUB_BUILD_SECS=1 soa build --ai claude --project "$project" --plan handoff/PLAN-my-site.md >"$T_TMP/b1" 2>&1 &
p1=$!
STUB_BUILD_SECS=1 soa build --ai claude --project "$project" --plan handoff/PLAN-my-site.md >"$T_TMP/b2" 2>&1 &
p2=$!
wait "$p1"; r1=$?; wait "$p2"; r2=$?
mapfile -t times < <(awk '{ print $2 }' "$STUB_LOG.times")
[ "$r1$r2" = 00 ] && [ "${#times[@]}" -eq 4 ] && [ "${times[1]}" -le "${times[2]}" ] && t_ok || t_bad "$r1 $r2 $(cat "$STUB_LOG.times")"
t_case 'the waiting one says why'
assert_contains "$(cat "$T_TMP/b1" "$T_TMP/b2")" 'Another builder is still working'

t_case 'a builder still busy after the wait gives up plainly'
STUB_BUILD_SECS=3 soa build --ai claude --project "$project" --plan handoff/PLAN-my-site.md >/dev/null 2>&1 &
p1=$!
sleep 0.5
out="$(SOA_BUILD_WAIT=1 soa build --ai claude --project "$project" --plan handoff/PLAN-my-site.md 2>&1)"; rc=$?
wait "$p1"
[ "$rc" -eq 75 ] && [[ "$out" == *'Try again when it has finished'* ]] && t_ok || t_bad "$rc $out"

t_finish
