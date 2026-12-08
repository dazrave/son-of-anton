#!/usr/bin/env bash
# Integration: Antigravity's account check can be "unknown" (never checked, no
# network). Core must never show that as signed out. One wording everywhere:
# "set up", "needs sign-in", "not checked yet".
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
cp "$SOA_ROOT"/providers/*.sh "$T_TMP/providers/"
mkdir -p "$HOME/.config/son-of-anton" "$HOME/Work/brain"
printf 'SETUP_DONE=yes\nCAREFUL=go\n' >"$HOME/.config/son-of-anton/config"
ln -sf "$TESTS_DIR/stubs/gh" "$T_TMP/bin/gh"
t_load
ui_init

cache="$(state_dir)/antigravity-signin"
set_cache() { mkdir -p "$(dirname "$cache")"; if [ -n "$1" ]; then printf '%s %s\n' "$(date +%s)" "$1" >"$cache"; else rm -f "$cache"; fi; }
row() { printf '%s\n' "$T_OUT" | grep -a 'Antigravity' | head -n 1; }

t_only_stubs agy
routes_set antigravity account

set_cache unknown
t_run_keys 's1000'
t_case 'Add an AI: an unknown check says "not checked yet"'
assert_contains "$(row)" 'not checked yet'
t_case 'Add an AI: an unknown check is not shown as needing sign-in'
assert_not_contains "$(row)" 'needs sign-in'
t_case 'Add an AI: an unknown check is not shown as plain set up either'
case "$(row)" in *'set up'*) t_bad "$(row)" ;; *) t_ok ;; esac

set_cache ''
t_run_keys 's1000'
t_case 'Add an AI: never checked says "not checked yet"'
assert_contains "$(row)" 'not checked yet'

set_cache out
t_only_stubs agy claude
t_run_keys 's1000'
t_case 'Add an AI: a definite sign-out says "needs sign-in"'
assert_contains "$(row)" 'needs sign-in'

set_cache in
t_only_stubs agy
t_run_keys 's1000'
t_case 'Add an AI: a good check says "set up"'
assert_contains "$(row)" 'set up'
t_case 'Add an AI: a good check does not say "not checked yet"'
assert_not_contains "$(row)" 'not checked yet'

# The unknown case through the main menu: it counts as usable.
set_cache unknown
t_only_stubs agy
t_run_keys '1\n\nx0'
t_case 'menu: with only Antigravity unknown, no "no AI set up" question is asked'
assert_not_contains "$T_OUT" 'You have no AI set up yet'
t_case 'menu: New chat starts Antigravity'
assert_contains "$(t_stub_log)" 'BIN=agy'
t_case 'menu: no sign-in wording is shown on the way'
assert_not_contains "$T_OUT" 'needs sign-in'
t_case 'menu: Which AI never lists it as not set up'
assert_not_contains "$T_OUT" 'No AI is set up yet'

# Wizard line.
t_only_stubs agy
t_case 'first run: the wizard step uses the same wording'
out="$(setup_wizard_ai_step 2>&1)"
assert_contains "$out" 'not checked yet'
t_case 'first run: the wizard step does not ask for a first AI'
assert_not_contains "$out" 'Which would you like'

# A definite sign-out is a real sign-out everywhere.
set_cache out
t_only_stubs agy
t_run_keys '0'
t_case 'menu: a definite sign-out asks for a first AI'
assert_contains "$T_OUT" 'You have no AI set up yet'

# Default AI selection: Antigravity unknown and Claude set up, Enter picks the
# configured default and neither is hidden.
set_cache unknown
t_only_stubs agy claude
config_set DEFAULT_AI antigravity
: >"$STUB_LOG"
t_run_keys '1\n\n\nx0'
t_case 'default AI: Antigravity unknown is still offered and chosen with Enter'
assert_contains "$(t_stub_log)" 'BIN=agy'

# A refused change from the "not checked yet" state is a failure, not a success.
rm -f "$T_TMP/bin/agy"
cat >"$T_TMP/bin/agy" <<'EOS'
#!/usr/bin/env bash
case "${1:-}" in --version) echo 9.9.9; exit 0 ;; usage) echo 'network is down'; exit 1 ;; esac
exit 0
EOS
chmod +x "$T_TMP/bin/agy"
set_cache unknown
routes_set antigravity account
out="$(printf 'y0' | _setup_ai_pick antigravity 2>&1)"; rc=$?
t_case 'unchecked: backing out of a sign-in change returns non-zero'
[ "$rc" -ne 0 ] && t_ok || t_bad "rc $rc"
t_case 'unchecked: nothing is reported as changed'
assert_not_contains "$out" 'from now on'
t_case 'unchecked: the saved route is untouched'
assert_eq "$(routes_get antigravity)" 'account'

# No cache file at all: quiet, and the state is "not checked".
t_only_stubs agy
set_cache ''
routes_set antigravity account
err="$(provider_state antigravity 2>&1 >/dev/null)"
t_case 'no cache file: provider_state prints nothing on stderr'
assert_eq "$err" ''
t_case 'no cache file: the state is not_checked'
assert_eq "$(provider_state antigravity 2>/dev/null)" 'not_checked'
err="$(setup_wizard_ai_step 2>&1 >/dev/null)"
t_case 'no cache file: the wizard step prints nothing on stderr'
assert_eq "$err" ''
t_run_keys 's1000'
t_case 'no cache file: Add an AI shows no shell error'
assert_not_contains "$T_OUT" 'No such file'

t_finish
