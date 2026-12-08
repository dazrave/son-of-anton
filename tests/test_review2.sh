#!/usr/bin/env bash
# Review round 2: Carry on and second opinions, typed-ahead input, saving
# setup, stale AI ids, an interrupted self-check, empty placeholders.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2317,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
mkdir -p "$HOME/.config/son-of-anton" "$HOME/Work/brain"
printf 'SETUP_DONE=yes\n' >"$HOME/.config/son-of-anton/config"
t_load
ui_init
t_only_stubs codex

# ---- 2 Carry on never reopens a second opinion
id1='11111111-1111-4111-8111-111111111111'
id2='22222222-2222-4222-8222-222222222222'
line='The last thing this AI did here was a second opinion, and it cannot reopen an earlier chat. Start a new chat instead.'
prov_codex_caps() { printf 'new carry_on careful\n'; }
fresh() { rm -f "$(history_file)"; : >"$STUB_LOG"; }

t_case 'carry on: saved id, no resume support, second opinion since -> starts nothing'
fresh
history_add 100 codex '' solo "$id1" '' >/dev/null
history_add 200 codex '' second "$id2" '' >/dev/null
out="$(printf 'y' | chat_carry_on 2>&1)"
assert_eq "$(tr '\n' ' ' <"$STUB_LOG")" ''
t_case 'carry on: saved id, no resume support, second opinion since -> says why'
assert_contains "$out" "$line"

t_case 'carry on: no saved id, no resume support, second opinion since -> starts nothing'
fresh
history_add 100 codex '' solo '' '' >/dev/null
history_add 200 codex '' second "$id2" '' >/dev/null
out="$(printf 'y' | chat_carry_on 2>&1)"
[ ! -s "$STUB_LOG" ] && assert_contains "$out" "$line" || t_bad 'started a chat'

t_case 'carry on: no history, no resume support, second opinion recorded -> starts nothing'
fresh
history_add 200 codex '' second "$id2" '' >/dev/null
out="$(printf 'y' | chat_carry_on 2>&1)"
[ ! -s "$STUB_LOG" ] && assert_contains "$out" "$line" || t_bad 'started a chat'

t_case 'carry on: no second opinion -> still continues the latest'
fresh
history_add 100 codex '' solo "$id1" '' >/dev/null
printf 'y' | chat_carry_on >/dev/null 2>&1
assert_contains "$(tr '\n' ' ' <"$STUB_LOG")" 'ARG=resume ARG=--last'

# ---- 3 typed-ahead input survives Back at step one
t_case 'wizard: input typed ahead survives Back at the first step'
setup_git_name_step() { if [ -z "${went:-}" ]; then went=1; return "$SOA_BACK"; fi; return 0; }
setup_github_step() { return 0; }
brain_link_step() { return 0; }
name_setup_step() { return 0; }
talk_setup_step() { return 0; }
setup_wizard_ai_step() { return 0; }
setup_shortcut_step() { return 0; }
printf 'AB' >"$T_TMP/typed"
rest=''
{ setup_wizard >/dev/null; IFS= read -rn2 rest; } <"$T_TMP/typed"
assert_eq "$rest" 'AB'

# ---- 4 setup completion must be saved
t_case 'wizard: a failed save is not reported as success'
config_set() { return 1; }
out="$(setup_wizard 2>&1)"; rc=$?
[ "$rc" -ne 0 ] && assert_not_contains "$out" 'All set.' || t_bad "rc $rc"
t_case 'wizard: a failed save says so plainly'
assert_contains "$out" 'could not be saved'
unset -f config_set
t_load

t_case 'setup-only: an unwritable settings folder is not success'
if [ "$(id -u)" -eq 0 ]; then t_ok; else
    rm -f "$HOME/.config/son-of-anton/config"
    chmod 555 "$HOME/.config/son-of-anton"
    SOA_EXTRA_LIB="$TESTS_DIR/fixtures/lanes.sh" t_run_keys '' --setup-only
    chmod 755 "$HOME/.config/son-of-anton"
    [ "$T_RC" -ne 0 ] && assert_not_contains "$T_OUT" 'All set.' || t_bad "rc $T_RC: $T_OUT"
fi

# ---- 5 a stale AI id never reaches the hook
t_case 'a failed build for one AI never leaks its id to the next start'
keys_run_with() { printf '%s\n' "$1" >>"$T_TMP/keys.log"; shift; "$@"; }
rm -f "$T_TMP/keys.log"
session_build new codex nonexistent-model '' 'hi' >/dev/null 2>&1
SOA_CMD=(true) SOA_CMD_CWD="$HOME"
session_run
assert_eq "$(cat "$T_TMP/keys.log")" 'true'
unset -f keys_run_with

t_case 'a successful build is cleared after the run'
prov_codex_caps() { printf 'new carry_on older_chats careful\n'; }
session_build new codex '' '' 'hi' >/dev/null 2>&1
keys_run_with() { shift; "$@"; }
SOA_CMD=(true) SOA_CMD_CWD="$HOME"; session_run
assert_eq "$SOA_CMD_AI" ''
unset -f keys_run_with

# ---- 6 an interrupted self-check cleans up
t_case 'selftest: TERM removes its temporary home'
if ! command -v setsid >/dev/null 2>&1; then t_ok; else
    mkdir -p "$T_TMP/tmp"
    rm -f "$T_TMP/bin/codex"
    cat >"$T_TMP/bin/codex" <<EOS
#!/usr/bin/env bash
case "\$1" in
    --version) echo 'codex-cli 9.9.9' ;;
    login) exit 0 ;;
    mcp) ps -o sid= -p \$\$ | tr -d ' ' >"$T_TMP/sid"; : >"$T_TMP/mcp-started"; sleep 30; echo '[]' ;;
esac
EOS
    chmod +x "$T_TMP/bin/codex"
    TMPDIR="$T_TMP/tmp" setsid "$SOA_ROOT/bin/soa" --selftest >/dev/null 2>&1 &
    pid=$!
    t_wait_for test -e "$T_TMP/mcp-started"
    pkill -TERM -s "$(cat "$T_TMP/sid")" 2>/dev/null
    wait "$pid" 2>/dev/null
    sleep 1
    assert_eq "$(find "$T_TMP/tmp" -mindepth 1 | wc -l)" 0
fi

# ---- 7 empty placeholders stay as written
t_case 'brief_render: empty and odd placeholders stay literal, silently'
printf '{{}} {{@}} {{*}} {{ }} {{A}}\n' >"$T_TMP/b.md"
out="$(brief_render "$T_TMP/b.md" 'A=1' '=x' 2>&1)"; rc=$?
assert_eq "$out" '{{}} {{@}} {{*}} {{ }} 1'
t_case 'brief_render: odd placeholders return 0'
assert_rc "$rc" 0

t_case 'brief_render: a malformed span holding another opener passes through unchanged'
printf '{{odd {{A}}}} {{{{A}}\n' >"$T_TMP/b2.md"
out="$(brief_render "$T_TMP/b2.md" 'A=1' 2>&1)"
assert_eq "$out" '{{odd {{A}}}} {{{{A}}'

t_case 'ui_read_key: a successful read after end of input clears the flag'
ui_read_key </dev/null
ended=$UI_EOF
ui_read_key <<<'x'
[ "$ended" = 1 ] && assert_eq "$UI_EOF" 0 || t_bad "flag was $ended after end of input"

t_finish
