#!/usr/bin/env bash
# AI updates use mise only for its current, installed tools.
# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"
t_sandbox
cp "$SOA_ROOT/providers/gemini.sh" "$SOA_ROOT/providers/grok.sh" "$T_TMP/providers/"
t_load
ui_init
mkdir -p "$(state_dir)"

export MISE_STATE="$T_TMP/mise.json" MISE_UPGRADES="$T_TMP/mise-upgrades"
t_stub mise <<'EOS'
#!/usr/bin/env bash
case "$*" in
    'ls --current --installed --json') cat "$MISE_STATE" ;;
    'upgrade '*)
        printf '%s\n' "$*" >>"$MISE_UPGRADES"
        [ "${MISE_FAIL:-0}" = 0 ] || exit 3
        [ "${MISE_CURRENT:-0}" = 0 ] || exit 0
        jq --arg tool "$2" '.[$tool][0].version = "2.1.346"' "$MISE_STATE" >"$MISE_STATE.new" &&
            mv "$MISE_STATE.new" "$MISE_STATE" ;;
    *) printf 'Unexpected mise call: %s\n' "$*" >>"$MISE_UPGRADES"; exit 1 ;;
esac
EOS
t_stub npm <<'EOS'
#!/bin/sh
printf 'Unexpected npm call\n' >>"$STUB_LOG"
exit 1
EOS
for ai in codex claude gemini grok; do
    t_stub "$ai" <<'EOS'
#!/bin/sh
echo "${0##*/} $*" >>"$STUB_LOG"
EOS
done

cat >"$MISE_STATE" <<'JSON'
{
  "codex": [{"version":"1.0.0","installed":true}],
  "claude": [{"version":"2.1.334","installed":true}],
  "npm:@google/gemini-cli": [{"version":"1.0.0","installed":true}],
  "npm:@xai-official/grok": [{"version":"1.0.0","installed":true}]
}
JSON

t_case 'daily update upgrades Codex through mise'
tools_update_background
log="$(state_dir)/tools-update.log"
t_wait_for grep -q 'Grok was updated' "$log" || t_bad 'background update did not finish'
t_wait_background 30
assert_contains "$(cat "$log")" 'Codex was updated.'
t_case 'the exact existing mise tool names are upgraded'
assert_eq "$(cat "$MISE_UPGRADES")" $'upgrade claude\nupgrade codex\nupgrade npm:@google/gemini-cli\nupgrade npm:@xai-official/grok'
t_case 'mise-managed copies avoid npm and self-update'
assert_eq "$(cat "$STUB_LOG")" ''

t_case 'Claude reports up to date when mise leaves its version unchanged'
out="$(MISE_CURRENT=1 tools_update_now 2>&1)"
assert_contains "$out" 'Claude is up to date.'
t_case 'Claude reports updated when mise changes its version'
printf '%s\n' '{"npm:@anthropic-ai/claude-code":[{"version":"1.0.0","installed":true}]}' >"$MISE_STATE"
out="$(tools_update_now 2>&1)"
assert_contains "$out" 'Claude was updated.'
t_case 'an AI missing from the mise list still uses its own updater'
assert_contains "$(cat "$STUB_LOG")" 'codex update'

t_case 'an uninstalled mise entry never triggers an upgrade'
printf '%s\n' '{"codex":[{"version":"latest","installed":false}]}' >"$MISE_STATE"
: >"$MISE_UPGRADES"
: >"$STUB_LOG"
provider_call codex update
assert_eq "$(cat "$MISE_UPGRADES")|$(cat "$STUB_LOG")" '|codex update'

t_case 'a mise upgrade failure is reported and never falls back'
printf '%s\n' '{"codex":[{"version":"1.0.0","installed":true}]}' >"$MISE_STATE"
: >"$STUB_LOG"
out="$(MISE_FAIL=1 tools_update_now 2>&1)"
assert_contains "$out" 'Codex could not update just now.'
t_case 'a failed mise upgrade never runs the Codex self-updater'
assert_not_contains "$(cat "$STUB_LOG")" 'codex update'

t_case 'without mise Claude still uses its own updater'
mv "$T_TMP/bin/mise" "$T_TMP/mise-stub"
: >"$STUB_LOG"
PATH="$T_TMP/bin" prov_claude_update
assert_eq "$(cat "$STUB_LOG")" 'claude update'

t_finish
