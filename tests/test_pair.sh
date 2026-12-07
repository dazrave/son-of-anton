#!/usr/bin/env bash
# Lane 2c, Pair up (A13): choose the main AI, the second AI and an optional
# project; the main AI starts as a normal chat in the brain with a brief that
# sends it to `soa second-opinion`. Stub AIs, no network.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
t_load
ui_init

brain="$HOME/Work/brain"
mkdir -p "$brain/projects/site"
config_set BRAIN_DIR "$brain"
nl=$'\n'
# shellcheck disable=SC2329
brain_conf_get() {
    [ "$1" = PROJECTS_DIR ] || return 1
    printf '%s\n' "$(brain_dir)/projects"
}
run_fn() { local keys="$1"; shift; "$@" >"$T_TMP/out" 2>&1 < <(printf '%s' "$keys"); T_RC=$?; T_OUT="$(cat "$T_TMP/out")"; }
arg_after() { awk -v f="ARG=$1" 'p { sub(/^ARG=/, ""); print; exit } $0 == f { p = 1 }' "$STUB_LOG"; }

proj="$HOME/Work/my site's \"x\" & \$HOME ; \\ y"
mkdir -p "$proj" && git -C "$proj" init -q -b main && printf 'a\n' >"$proj/a.txt" &&
    git -C "$proj" add a.txt && git -C "$proj" commit -q -m 'pair fixture commit'
printf 'name: Site {{ASK_COMMAND}}\nrepo: x\nsummary: The site\nstatus: active\n\n# Site\nSite page.\n' >"$brain/projects/site/README.md"
_project_record site "$proj"

# Keys below: claude is AI 1, codex is AI 2 (both are ready and can double-check).
t_case 'Pair up starts the main AI in the brain (claude main, codex second)'
: >"$STUB_LOG"
run_fn "1211y" pair_menu   # main 1, second 2, project 1 (none), model 1, yes
assert_contains "$(t_stub_log)" "BIN=claude"
t_case 'it runs in the brain folder'
assert_contains "$(t_stub_log)" "CWD=$brain"
t_case 'with no project there is no extra folder'
assert_eq "$(grep -c -- '--add-dir' "$STUB_LOG")" '0'
log="$(t_stub_log)"
t_case 'the brief names the exact ask command'
assert_contains "$log" 'soa second-opinion --ai codex --ask handoff/ASK-brain.md'
t_case 'the brief says where the answer is saved'
assert_contains "$log" 'handoff/OPINION-brain.md'
t_case 'the brief says when to ask: before'
assert_contains "$log" 'Before you start anything that is not trivial'
t_case 'the brief says when to ask: after, against the real changes'
assert_contains "$log" 'check the result against the real changes'
t_case 'the brief says when to ask: when unsure'
assert_contains "$log" 'Whenever you are unsure'
t_case 'the brief says to tell the person what the second AI said and changed'
assert_contains "$log" 'tell the person in plain words what the second AI said and what you changed as a result'
t_case 'the brief says the second AI never changes anything'
assert_contains "$log" 'never changes anything'
t_case 'no raw AI command is in the brief'
for raw in 'codex exec' 'claude -p' '--sandbox' '--permission-mode plan'; do
    case "$(awk '/^ARG=--$/ { f = 1 } f' "$STUB_LOG")" in *"$raw"*) t_bad "found $raw"; continue 2 ;; esac
done
t_ok
t_case 'history records the main chat with role pair and no project'
assert_eq "$(cut -f4,5,6 "$(history_file)" | tail -n 1)" "claude		pair"
t_case 'it showed what each AI may do before starting'
assert_contains "$T_OUT" 'cannot change files'

# ---- with a project
: >"$STUB_LOG"
t_case 'with a project: the project is the one extra folder'
run_fn "1221y" pair_menu
assert_eq "$(arg_after --add-dir)" "$proj"
log="$(t_stub_log)"
t_case 'and the ask command carries the project name'
assert_contains "$log" 'soa second-opinion --ai codex --project site --ask handoff/ASK-site.md'
t_case 'and the brief holds the project page and rules'
assert_contains "$log" 'Site page.'
t_case 'the project facts include recent commits'
assert_contains "$log" 'pair fixture commit'
t_case 'a brace marker in the page is not expanded'
assert_contains "$log" 'Site {{ASK_COMMAND}}'
t_case 'history records the slug and role pair'
assert_eq "$(cut -f4,5,6 "$(history_file)" | tail -n 1)" "claude	site	pair"

# ---- the other way round
: >"$STUB_LOG"
t_case 'codex main, claude second'
run_fn "2111y" pair_menu
assert_contains "$(t_stub_log)" 'BIN=codex'
t_case 'codex is started in the brain'
assert_eq "$(arg_after --cd)" "$brain"
t_case 'and told to ask claude'
assert_contains "$(t_stub_log)" 'soa second-opinion --ai claude --ask handoff/ASK-brain.md'

# ---- same AI twice, and a single AI
t_only_stubs claude
: >"$STUB_LOG"
t_case 'one AI ready: it can be both, with no AI questions'
run_fn "11y" pair_menu
assert_not_contains "$T_OUT" 'Which AI?'
t_case 'and the brief names it as the second AI'
assert_contains "$(t_stub_log)" 'soa second-opinion --ai claude --ask handoff/ASK-brain.md'

# ---- nothing can double-check
t_case 'no AI can give a second opinion: says so and starts nothing'
prov_claude_caps() { printf 'new carry_on older_chats careful\n'; }
: >"$STUB_LOG"
run_fn "" pair_menu
[ "$T_RC" -eq 1 ] && [ -z "$(t_stub_log)" ] && [[ "$T_OUT" == *'can give a second opinion yet'* ]] && t_ok || t_bad "$T_RC $T_OUT"
t_load

# ---- back at every question
config_set BRAIN_DIR "$brain"
brain_conf_get() { [ "$1" = PROJECTS_DIR ] || return 1; printf '%s\n' "$(brain_dir)/projects"; }
t_only_stubs claude codex
for keys in "0" "10" "120" "121"$'\033' "1210" "1211n"; do
    : >"$STUB_LOG"
    t_case "backing out ($(printf '%q' "$keys")) starts nothing"
    run_fn "$keys" pair_menu
    [ -z "$(t_stub_log)" ] && [ "$T_RC" -eq 1 ] && t_ok || t_bad "rc $T_RC log $(t_stub_log)"
done

t_finish
