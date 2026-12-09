#!/usr/bin/env bash
# Follow-up fixes to core: --setup-only, menu width, Node on demand, Carry on
# modes, the no-AI line, wizard end of input, one-pass briefs, the self-check
# in a throwaway home, and the keys hooks.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2317,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox

cfg="$HOME/.config/son-of-anton/config"
mkdir -p "$(dirname "$cfg")" "$HOME/Work/brain"

# ---- 1 soa --setup-only
t_case 'help lists --setup-only'
t_run_keys '' --help
assert_contains "$T_OUT" '--setup-only'

# Every wizard step answered (none reads input), so the run can complete; end of
# input now stops the wizard at any step (see test_setup_eof.sh).
cat >"$T_TMP/complete.sh" <<EOS
source "$TESTS_DIR/fixtures/lanes.sh"
for _s in "\${SOA_WIZARD_STEPS[@]}"; do eval "\${_s%%|*}() { return 0; }"; done
EOS
t_case 'setup-only runs the wizard and skips the menu'
rm -f "$cfg"
SOA_EXTRA_LIB="$T_TMP/complete.sh" t_run_keys '' --setup-only
case "$T_OUT" in *'All set.'*) case "$T_OUT" in *'What would you like to do?'*) t_bad 'menu shown' ;; *) t_ok ;; esac ;; *) t_bad "no wizard: $T_OUT" ;; esac

t_case 'setup-only exits 0 when setup completed'
assert_rc "$T_RC" 0

t_case 'setup-only marks setup done'
assert_contains "$(cat "$cfg")" 'SETUP_DONE=yes'

t_case 'setup-only when already done says so in one line and exits 0'
t_run_keys '' --setup-only
assert_contains "$T_OUT" 'already'
t_case 'setup-only already done: status 0'
assert_rc "$T_RC" 0
t_case 'setup-only already done: no menu'
assert_not_contains "$T_OUT" 'What would you like to do?'

t_case 'setup-only exits non-zero when cancelled'
rm -f "$cfg"
cat >"$T_TMP/cancel.sh" <<EOS
source "$TESTS_DIR/fixtures/lanes.sh"
setup_git_name_step() { ui_read_key; return 10; }
EOS
SOA_EXTRA_LIB="$T_TMP/cancel.sh" t_run_keys '' --setup-only
[ "$T_RC" -ne 0 ] && [ "$T_RC" -ne 124 ] && t_ok || t_bad "status $T_RC"
t_case 'setup-only cancelled leaves setup not done'
assert_not_contains "$(cat "$cfg" 2>/dev/null)" 'SETUP_DONE=yes'

# ---- 2 menu rows fit
t_load
ui_init
t_case 'Pair up note is exact'
assert_contains "$(menu_show </dev/null 2>&1)" 'a second AI checks the work'

t_case 'every main-menu row fits the menu width'
out="$(menu_show </dev/null 2>&1)"
top="$(printf '%s\n' "$out" | grep -a -m1 "$G_TL")"
bad=''
while IFS= read -r line; do
    [ "${#line}" -eq "${#top}" ] || bad="$line"
done < <(printf '%s\n' "$out" | grep -a "^  [$G_V$G_ML$G_BL]")
[ -z "$bad" ] && t_ok || t_bad "row not the box width: [$bad]"

# ---- 3 Node on demand
fake="$T_TMP/fakebin"
mkdir -p "$fake" "$T_TMP/root"
t_wrap_tool "$(command -v bash)" "$fake" bash
printf '#!/bin/sh\nexit 0\n' | t_stub_in "$fake" node
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s/npm.log"\nexit "${NPM_RC:-0}"\n' "$T_TMP" | t_stub_in "$fake" npm
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >"%s/install.log"\nexit "${INSTALL_RC:-0}"\n' "$T_TMP" >"$T_TMP/root/install.sh"
npm_log() { cat "$T_TMP/npm.log" 2>/dev/null; }

t_case 'soa_need_node: both present returns 0 without installing'
rm -f "$T_TMP/install.log"
(PATH="$fake" SOA_ROOT="$T_TMP/root"; soa_need_node </dev/null >/dev/null 2>&1); assert_rc $? 0
t_case 'soa_need_node: present does not run the installer'
[ ! -e "$T_TMP/install.log" ] && t_ok || t_bad 'installer ran'

mv "$fake/node" "$fake/node.off"
t_case 'soa_need_node: missing, yes runs the installer with its flags'
out="$(PATH="$fake" SOA_ROOT="$T_TMP/root"; printf y | soa_need_node 2>&1)"
assert_eq "$(cat "$T_TMP/install.log")" '--only node --yes'
t_case 'soa_need_node: explains and asks in plain words'
assert_contains "$out" 'free helper program called Node'
t_case 'soa_need_node: asks Go ahead?'
assert_contains "$out" 'Go ahead?'
t_case 'soa_need_node: returns the installer status'
(export PATH="$fake" SOA_ROOT="$T_TMP/root" INSTALL_RC=7; printf y | soa_need_node >/dev/null 2>&1); assert_rc $? 7
t_case 'soa_need_node: no does not install and fails'
rm -f "$T_TMP/install.log"
(PATH="$fake" SOA_ROOT="$T_TMP/root"; printf n | soa_need_node >/dev/null 2>&1); rc=$?
[ "$rc" -ne 0 ] && [ ! -e "$T_TMP/install.log" ] && t_ok || t_bad "rc $rc"
t_case 'soa_need_node: no installer file says Node is needed and fails'
mkdir -p "$T_TMP/empty"
out="$(PATH="$fake" SOA_ROOT="$T_TMP/empty"; soa_need_node </dev/null 2>&1)"; rc=$?
[ "$rc" -eq 1 ] && assert_contains "$out" 'Node' || t_bad "rc $rc"

t_case 'soa_npm_install uses the home prefix, never a system folder'
rm -f "$T_TMP/npm.log"
(PATH="$fake"; soa_npm_install some-pkg@latest >/dev/null 2>&1)
assert_eq "$(npm_log)" "install -g --prefix $HOME/.local some-pkg@latest"
t_case 'soa_npm_install returns npm status'
(export PATH="$fake" NPM_RC=3; soa_npm_install x >/dev/null 2>&1); assert_rc $? 3

mv "$fake/node.off" "$fake/node"

# ---- 4 Carry on modes
t_sandbox
t_load
ui_init
mkdir -p "$(dirname "$HOME/.config/son-of-anton/config")" "$HOME/Work/brain"
printf 'SETUP_DONE=yes\n' >"$HOME/.config/son-of-anton/config"
t_only_stubs codex
id1='11111111-1111-4111-8111-111111111111'
args() { tr '\n' ' ' <"$STUB_LOG"; }

t_case 'carry on: saved id and resume supported -> resumes that chat'
history_add "$(date +%s)" codex '' solo "$id1" '' >/dev/null
printf 'y' | chat_carry_on >/dev/null 2>&1
assert_contains "$(args)" "ARG=-- ARG=$id1"

t_case 'carry on: saved id but no resume support -> continues the latest'
: >"$STUB_LOG"
prov_codex_caps() { printf 'new carry_on careful\n'; }
out="$(printf 'y' | chat_carry_on 2>&1)"
assert_contains "$(args)" 'ARG=resume ARG=--last'
t_case 'carry on: no resume support never passes the saved id'
assert_not_contains "$(args)" "$id1"
t_case 'carry on: no resume support does not fail'
assert_not_contains "$out" 'Could not start'

t_case 'carry on: no saved id -> continues the latest'
: >"$STUB_LOG"
rm -f "$(history_file)"
history_add "$(date +%s)" codex '' solo '' '' >/dev/null
prov_codex_caps() { printf 'new carry_on older_chats careful\n'; }
printf 'y' | chat_carry_on >/dev/null 2>&1
assert_contains "$(args)" 'ARG=resume ARG=--last'

t_case 'carry on: AI without carry_on explains it is not available'
: >"$STUB_LOG"
prov_codex_caps() { printf 'new older_chats careful\n'; }
out="$(printf 'y' | chat_carry_on 2>&1)"
assert_contains "$out" 'Carry on is not available for Codex'
t_case 'carry on: not available starts nothing'
assert_eq "$(args)" ''

# ---- 5 the no-AI line prints once
t_sandbox
mkdir -p "$HOME/.config/son-of-anton" "$HOME/Work/brain"
printf 'SETUP_DONE=yes\n' >"$HOME/.config/son-of-anton/config"
t_only_stubs
cat >"$T_TMP/ai-lane.sh" <<EOS
source "$TESTS_DIR/fixtures/lanes.sh"
setup_ai_first_run() { ui_say 'You have no AI set up yet. Which would you like?'; return 1; }
EOS
SOA_EXTRA_LIB="$T_TMP/ai-lane.sh" t_run_keys '0'
t_case 'first launch with no AI says the line once'
assert_eq "$(printf '%s\n' "$T_OUT" | grep -ac 'You have no AI set up yet')" 1
t_case 'first launch with no AI and the lane stub says it once'
unset SOA_EXTRA_LIB
t_run_keys '0'
assert_eq "$(printf '%s\n' "$T_OUT" | grep -ac 'You have no AI set up yet')" 1

# ---- 6 wizard stops at end of input
t_sandbox
t_load
ui_init
setup_git_name_step() { ui_read_key; return "$SOA_BACK"; }
run_limited 15 setup_wizard >/dev/null 2>&1 </dev/null
rc=$?
t_case 'wizard: back at the first step with no input stops'
[ "$rc" -ne 124 ] && t_ok || t_bad 'looped until the time limit'
t_case 'wizard: back at the first step with no input is non-zero'
[ "$rc" -ne 0 ] && t_ok || t_bad 'returned 0'

# ---- 7 brief_render is one pass
t_sandbox
t_load
printf '{{A}} | {{B}} | {{C}} | {{UNKNOWN}}\n' >"$T_TMP/brief.md"
t_case 'brief_render: inserted text is never scanned again'
out="$(brief_render "$T_TMP/brief.md" 'A=x {{B}} {{C}} {{A}}' 'B=b {{A}}' 'C=c')"
assert_eq "$out" 'x {{B}} {{C}} {{A}} | b {{A}} | c | {{UNKNOWN}}'
t_case 'brief_render: plain values still work'
assert_eq "$(brief_render "$T_TMP/brief.md" A=1 B=2 C=3)" '1 | 2 | 3 | {{UNKNOWN}}'

# ---- 8 selftest ignores the person's own files
t_sandbox
mkdir -p "$HOME/.codex"
printf 'bad = [\n' >"$HOME/.codex/config.toml"
chmod 000 "$HOME/.codex/config.toml"
t_stub codex <<'EOS'
#!/usr/bin/env bash
case "$1" in
    --version) echo 'codex-cli 9.9.9' ;;
    login) exit 0 ;;
    mcp) f="${CODEX_HOME:-$HOME/.codex}/config.toml"; [ ! -e "$f" ] || cat "$f" >/dev/null 2>&1 || exit 1; echo '[]' ;;
    *) exit 0 ;;
esac
EOS
t_case 'selftest passes with an unreadable Codex config in the real HOME'
if [ "$(id -u)" -eq 0 ]; then
    t_ok
else
    out="$("$SOA_ROOT/bin/soa" --selftest 2>&1)"
    assert_contains "$out" 'Self-check passed.'
fi
chmod 600 "$HOME/.codex/config.toml"

# ---- 10 keys and routes hooks
t_sandbox
mkdir -p "$HOME/.config/son-of-anton" "$HOME/Work/brain"
printf 'SETUP_DONE=yes\n' >"$HOME/.config/son-of-anton/config"
t_case 'keys is the first optional lane lib'
# shellcheck source=/dev/null
source "$SOA_ROOT/lib/load.sh"
assert_eq "${SOA_LANE_LIBS[0]}" keys

cat >"$T_TMP/keys-lane.sh" <<EOS
source "$TESTS_DIR/fixtures/lanes.sh"
keys_run_with() { printf 'KEYS %s\n' "\$*" >>"$T_TMP/keys.log"; shift; "\$@"; }
EOS
t_only_stubs claude
t_case 'chat start goes through keys_run_with with the AI id first'
SOA_EXTRA_LIB="$T_TMP/keys-lane.sh" t_run_keys '1\nx0'
assert_contains "$(head -n1 "$T_TMP/keys.log" 2>/dev/null)" 'KEYS claude claude '
t_case 'chat still starts the AI through the hook'
assert_contains "$(t_stub_log)" 'BIN=claude'

t_case 'second opinion goes through keys_run_with with the AI id first'
rm -f "$T_TMP/keys.log"
printf 'a question\n' >"$T_TMP/q.md"
(
    export SOA_EXTRA_LIB="$T_TMP/keys-lane.sh"
    t_wrap_tool "$TESTS_DIR/stubs/codex" "$T_TMP/bin" codex
    t_load
    ui_init
    soa_opinion_main --ai codex --ask "$T_TMP/q.md" >/dev/null 2>&1 </dev/null
)
# (the sign-in status check now goes through the hook too, so the opinion's own run is not the first line)
assert_contains "$(cat "$T_TMP/keys.log" 2>/dev/null)" 'KEYS codex codex exec'

# The real lane files define these hooks; the "absent" cases hide them.
cat >"$T_TMP/no-hooks.sh" <<EOS
source "$TESTS_DIR/fixtures/lanes.sh"
unset -f keys_run_with setup_ai_remove_key
EOS
t_case 'without keys_run_with a chat starts as before'
rm -f "$T_TMP/bin/codex"
: >"$STUB_LOG"
SOA_EXTRA_LIB="$T_TMP/no-hooks.sh" t_run_keys '1\nx0'
assert_contains "$(t_stub_log)" 'BIN=claude'

cat >"$T_TMP/rm-lane.sh" <<EOS
source "$TESTS_DIR/fixtures/lanes.sh"
setup_ai_remove_key() { ui_say 'FIXTURE remove key'; return \${RM_RC:-1}; }
EOS
t_case 'settings: Remove a saved key hidden when the function is missing'
SOA_EXTRA_LIB="$T_TMP/no-hooks.sh" t_run_keys 's00'
assert_not_contains "$T_OUT" 'Remove a saved key'
t_case 'settings: Remove a saved key shown when the function exists'
SOA_EXTRA_LIB="$T_TMP/rm-lane.sh" t_run_keys 's00'
assert_contains "$T_OUT" 'Remove a saved key'
t_case 'settings: the row calls setup_ai_remove_key'
SOA_EXTRA_LIB="$T_TMP/rm-lane.sh" t_run_keys 's900'
assert_contains "$T_OUT" 'FIXTURE remove key'
t_case 'settings: the lane function owns the messages, core adds no line of its own'
assert_not_contains "$T_OUT" 'There is no saved key to remove.'
t_case 'settings: a removed key is not followed by the nothing-to-remove line'
RM_RC=0 SOA_EXTRA_LIB="$T_TMP/rm-lane.sh" t_run_keys 's900'
assert_not_contains "$T_OUT" 'There is no saved key to remove.'

t_case 'an AI that is set up is described as set up'
t_only_stubs claude
t_run_keys '1\nx0'
t_load
ui_init
out="$(setup_wizard_ai_step)"
assert_contains "$out" 'Claude is set up.'

t_finish
