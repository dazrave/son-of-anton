#!/usr/bin/env bash
# The "How careful" wizard step (A23): the same screen as Settings, Careful
# mode, asked during first-time setup. Inside this test's own temp folder only.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
export SOA_PROVIDERS_DIR="$SOA_ROOT/providers"
t_load
ui_init

# typed KEYS FUNCTION: run it with those keys; output on stdout, status in TYPED_RC.
typed() { local k="$1"; shift; printf '%b' "$k" | "$@" 2>&1; }
# run_step KEYS: run the real step in this shell (so config shows); sets RC and OUT.
run_step() { OUT="$(printf '%b' "$1" | careful_setup_step 2>&1)"; RC=$?; }
step_rc() { printf '%b' "$1" | careful_setup_step >/dev/null 2>&1; RC=$?; }

t_case 'wizard: the step sits between Your first AI and A shortcut, titled How careful'
assert_eq "$(printf '%s\n' "${SOA_WIZARD_STEPS[@]}" | sed -n 6,8p | tr '\n' ',')" 'setup_wizard_ai_step|Your first AI,careful_setup_step|How careful,setup_shortcut_step|A shortcut,'
t_case 'wizard: there are eight steps'
assert_eq "${#SOA_WIZARD_STEPS[@]}" 8

t_case 'step: Enter keeps Ask first, saves it and carries on'
config_set CAREFUL go
step_rc '\n'
assert_eq "$RC-$(config_get CAREFUL)" '0-ask'

t_case 'step: Just go then no keeps Ask first and carries on'
config_set CAREFUL ask
step_rc '2n'
assert_eq "$RC-$(config_get CAREFUL)" '0-ask'
t_case 'step: Just go then Enter (not a yes) keeps Ask first'
step_rc '2\n'
assert_eq "$RC-$(config_get CAREFUL)" '0-ask'
t_case 'step: Just go then Esc (not a yes) keeps Ask first'
step_rc '2\033'
assert_eq "$RC-$(config_get CAREFUL)" '0-ask'
t_case 'step: Just go then the input ending writes nothing, claims nothing, returns 1 with UI_EOF 1'
config_set CAREFUL go
OUT="$(printf '2' | careful_setup_step 2>&1)"
assert_eq "$(config_get CAREFUL)-$(grep -c 'stays on Ask first\|will act without\|will ask before' <<<"$OUT")" 'go-0'
printf '2' | { careful_setup_step >/dev/null 2>&1; echo "$? $UI_EOF" >"$T_TMP/eof"; }
assert_eq "$(cat "$T_TMP/eof")" '1 1'
config_set CAREFUL ask

t_case 'step: Just go then no puts a setting that said go back on Ask first'
config_set CAREFUL go
step_rc '2n'
assert_eq "$RC-$(config_get CAREFUL)" '0-ask'

t_case 'step: Just go then yes saves go'
step_rc '2y'
assert_eq "$RC-$(config_get CAREFUL)" '0-go'

t_case 'step: Esc goes back a step and changes nothing'
config_set CAREFUL ask
step_rc '\033'
assert_eq "$RC-$(config_get CAREFUL)" '10-ask'
t_case 'step: 0 goes back a step too'
step_rc '0'
assert_eq "$RC-$(config_get CAREFUL)" '10-ask'
t_case 'step: the input ending is a skip (status 1), changes nothing'
config_set CAREFUL go
step_rc ''
assert_eq "$RC-$(config_get CAREFUL)" '1-go'
config_set CAREFUL ask

t_case 'step: the notes say the safe choice and YOLO, and fit the box'
run_step '\n'
assert_contains "$OUT" 'the safe choice: it asks first'
assert_contains "$OUT" 'no questions (some say YOLO)'
box="$(grep -a '^  [╔║╠╚]' <<<"$OUT" | while IFS= read -r l; do printf '%s\n' "${#l}"; done | sort -u | tr '\n' ' ')"
t_case 'step: every box line is the same width'
assert_eq "$box" "$(grep -a '^  ╔' <<<"$OUT" | while IFS= read -r l; do printf '%s ' "${#l}"; done)"

# ---- the same code as Settings ---------------------------------------------------------
# Only the AIs set up here that cannot ask add a line in setup, so the
# comparison is made with that line left out.
no_cannot() { grep -v 'cannot ask before it acts'; }
set_out="$(typed '0' settings_careful)"
step_out="$(typed '\033' careful_setup_step | no_cannot)"
t_case 'Settings and setup show byte-identical question, notes and menu'
assert_eq "$step_out" "$set_out"
t_case 'Settings and setup show byte-identical Just go warning (setup adds one closing line)'
set_go="$(typed '2n' settings_careful)"
step_go="$(typed '2n' careful_setup_step | no_cannot | grep -v 'It stays on Ask first')"
assert_eq "$step_go" "$set_go"
t_case 'the warning is the plain one'
assert_contains "$step_go" 'In this mode the AI can change or delete files and run commands without checking with you.'
t_case 'the setup step has no copy of the Settings wording'
assert_eq "$(grep -c 'asks before it changes files' "$SOA_ROOT/lib/setup.sh")" 1

# ---- an AI that cannot ask ------------------------------------------------------------
t_case 'an AI that cannot ask first is named in one plain line'
providers_ready() { printf 'antigravity\n'; }
out="$(typed '\033' careful_setup_step)"
assert_contains "$out" 'Antigravity cannot ask before it acts. It will make changes on its own.'
t_case 'the same line is the one careful_ok uses'
assert_contains "$(declare -f careful_ok)" 'cannot ask before it acts. It will make changes on its own.'
providers_ready() { printf 'claude\ncodex\n'; }
t_case 'no such line when every set up AI can ask'
out="$(typed '\033' careful_setup_step)"
assert_not_contains "$out" 'cannot ask before it acts'
unset -f providers_ready

# ---- a settings folder that cannot be written ----------------------------------------
cfgdir="$(dirname "$(config_file)")"
config_set CAREFUL go
chmod a-w "$cfgdir"
if [ -w "$cfgdir" ]; then ro=0; else ro=1; fi
t_case 'read-only settings folder: the test can make one'
assert_eq "$ro" 1
out="$(printf '2n' | careful_setup_step 2>&1)"; rc=$?
t_case 'read-only settings folder: setup Just go then no says so, returns 1, never claims Ask first'
assert_eq "$rc-$(grep -c 'Could not save that' <<<"$out")-$(grep -c 'stays on Ask first' <<<"$out")-$(config_get CAREFUL)" '1-1-0-go'
out="$(printf '\n' | careful_setup_step 2>&1)"; rc=$?
t_case 'read-only settings folder: setup Enter says so and returns 1'
assert_eq "$rc-$(grep -c 'Could not save that' <<<"$out")-$(grep -c 'will ask before acting' <<<"$out")" '1-1-0'
out="$(printf '2y' | careful_setup_step 2>&1)"; rc=$?
t_case 'read-only settings folder: yes to Just go says so and returns 1'
assert_eq "$rc-$(grep -c 'Could not save that' <<<"$out")-$(grep -c 'will act without' <<<"$out")" '1-1-0'
out="$(printf '1' | settings_careful 2>&1)"; rc=$?
t_case 'read-only settings folder: Settings, Careful mode says so and returns 1'
assert_eq "$rc-$(grep -c 'Could not save that' <<<"$out")-$(grep -c 'will ask before acting' <<<"$out")" '1-1-0'
chmod u+w "$cfgdir"
config_set CAREFUL ask

# ---- the wizard as a whole ------------------------------------------------------------
setup_git_name_step() { return 0; }
setup_github_step() { return 0; }
brain_link_step() { return 0; }
name_setup_step() { return 0; }
talk_setup_step() { return 0; }
setup_wizard_ai_step() { return 0; }
setup_shortcut_step() { return 0; }
t_case 'wizard: a run to the end with Enter leaves CAREFUL=ask, and says Step 7 of 8'
config_set CAREFUL go
out="$(printf '\n\n\n\n\n\n\n\n' | setup_wizard 2>&1)"
assert_eq "$(config_get CAREFUL)-$(grep -c 'Step 7 of 8' <<<"$out")-$(config_get SETUP_DONE)" 'ask-1-yes'
t_case 'wizard: Esc on this step returns to the AI step, then it is asked again'
setup_wizard_ai_step() { echo x >>"$T_TMP/ai-calls"; return 0; }
printf '\033\n' | setup_wizard >/dev/null 2>&1
assert_eq "$(wc -l <"$T_TMP/ai-calls" | tr -d ' ')" 2
t_case 'wizard: Just go with a yes in the wizard saves go'
printf '2y\n' | setup_wizard >/dev/null 2>&1
assert_eq "$(config_get CAREFUL)" go

# ---- people already set up are never asked again ----------------------------------------
t_sandbox
t_load
ui_init
config_set SETUP_DONE yes
mkdir -p "$HOME/Work/brain" && git init -q -b main "$HOME/Work/brain" && config_set BRAIN_DIR "$HOME/Work/brain"
t_run_keys '0'
t_case 'already set up: opening the launcher never shows the How careful step'
assert_not_contains "$T_OUT" 'How careful'
config_set SETUP_DONE no
t_run_keys ''
t_case 'control: a person not yet set up does get the wizard, with 8 steps'
assert_contains "$T_OUT" 'Step 1 of 8'

t_finish
