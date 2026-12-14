#!/usr/bin/env bash
# Update only the AI executable that runs, using a private mise inventory.
# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"
t_sandbox
cp "$SOA_ROOT/providers/gemini.sh" "$SOA_ROOT/providers/grok.sh" "$T_TMP/providers/"
t_load
ui_init
mkdir -p "$(state_dir)" "$T_TMP/usr/bin"

export MISE_DATA_DIR="$T_TMP/mise data" MISE_STATE="$T_TMP/mise.json" MISE_UPGRADES="$T_TMP/mise-upgrades"
export MISE_CALLS="$T_TMP/mise-calls" MISE_INSTALLED_STATE="$T_TMP/mise-installed.json"
export MISE_QUIET_AT_UPGRADE="$T_TMP/mise-quiet-at-upgrade"
mkdir -p "$MISE_DATA_DIR/shims"
t_stub mise <<'EOS'
#!/usr/bin/env bash
which_install() {
    local dir
    dir="$(jq -er --arg tool "$2" '.[$tool][] | select(.requested_version == "latest") | .install_path' "$MISE_STATE")" || return 1
    printf '%s/bin/%s\n' "$dir" "$1"
}
printf '%s\n' "$*" >>"$MISE_CALLS"
case "$*" in
    'ls --current --json')
        [ "${MISE_LIST_FAIL:-0}" = 0 ] || exit 1
        cat "$MISE_STATE" ;;
    'ls --installed --json') cat "$MISE_INSTALLED_STATE" ;;
    'which codex --tool=codex') which_install codex codex ;;
    'which claude') which_install claude "${MISE_CLAUDE_TOOL:-claude}" ;;
    'which claude --tool=npm:@anthropic-ai/claude-code') which_install claude npm:@anthropic-ai/claude-code ;;
    'which grok --tool=npm:@xai-official/grok') which_install grok npm:@xai-official/grok ;;
    'upgrade '*)
        printf '%s\n' "$*" >>"$MISE_UPGRADES"
        printf '%s\n' "${MISE_QUIET-unset}" >"$MISE_QUIET_AT_UPGRADE"
        [ "${MISE_FAIL:-0}" = 0 ] || exit 3
        [ "${MISE_SILENT_SUCCESS:-0}" = 0 ] || exit 0
        if [ "${MISE_WARN:-0}" = 1 ]; then echo 'mise WARN could not fetch newer versions' >&2; fi
        if [ "${MISE_CURRENT:-0}" = 1 ]; then
            echo 'mise All tools are up to date' >&2
            exit 0
        fi
        old="$(jq -er --arg tool "$2" '.[$tool][] | select(.requested_version == "latest") | .install_path' "$MISE_STATE")" || exit 1
        version="${MISE_NEW_VERSION:-2.1.346}"
        new="${old%/*}/$version"
        [ "$old" != "$new" ] || exit 0
        cp -a -- "$old" "$new" && ln -sfn -- "$new" "${old%/*}/latest" &&
            jq --arg tool "$2" --arg new "$new" --arg version "$version" '
                (.[$tool][] | select(.requested_version == "latest")) |= (.version = $version | .install_path = $new)
            ' "$MISE_STATE" >"$MISE_STATE.new" &&
            mv "$MISE_STATE.new" "$MISE_STATE" || exit 1
        if [ "${MISE_PIN_INSTALLED_ONLY:-0}" = 1 ]; then
            cp -- "$MISE_STATE" "$MISE_INSTALLED_STATE" &&
                jq 'del(.codex[] | select(.version == "0.166.0"))' "$MISE_INSTALLED_STATE" >"$MISE_STATE"
        fi ;;
    *) printf 'Unexpected mise call: %s\n' "$*" >>"$STUB_LOG"; exit 1 ;;
esac
EOS
t_stub npm <<'EOS'
#!/bin/sh
printf 'Unexpected npm call\n' >>"$STUB_LOG"
exit 1
EOS
for ai in codex claude gemini grok; do
    t_stub_in "$T_TMP/usr/bin" "$ai" <<'EOS'
#!/bin/sh
echo "${0##*/} $*" >>"$STUB_LOG"
EOS
done

# Register a tool and create the corresponding executable inside mise's data.
installed() {
    local tool="$1" slug="$2" bin="$3" dir
    dir="$MISE_DATA_DIR/installs/$slug/1.0.0"
    mkdir -p "$dir/bin"
    t_stub_in "$dir/bin" "$bin" <<'EOS'
#!/bin/sh
echo 'Unexpected installed AI call' >>"$STUB_LOG"
exit 1
EOS
    jq --arg tool "$tool" --arg dir "$dir" '
        .[$tool] = [{version:"1.0.0", requested_version:"latest", installed:true, install_path:$dir}]
    ' "$MISE_STATE" >"$MISE_STATE.new" && mv "$MISE_STATE.new" "$MISE_STATE"
    ln -sfn -- "$dir" "${dir%/*}/latest"
    install_bin="${dir%/*}/latest/bin/$bin"
}

printf '{}\n' >"$MISE_STATE"
installed codex codex codex
ln -s "$install_bin" "$T_TMP/bin/codex"
installed claude claude claude
ln -s "$T_TMP/bin/mise" "$MISE_DATA_DIR/shims/claude"
installed npm:@google/gemini-cli npm-google-gemini-cli gemini
ln -s "$install_bin" "$T_TMP/bin/gemini"
installed npm:@xai-official/grok npm-xai-official-grok grok
t_stub grok <<'EOS'
#!/bin/bash
export MISE_MINIMUM_RELEASE_AGE=0
mise use -g --quiet "npm:@xai-official/grok" || exit 1
exec mise x "npm:@xai-official/grok" -- "grok" "$@"
EOS
export PATH="$MISE_DATA_DIR/shims:$PATH"

t_case 'daily update upgrades Codex via a link that follows the current mise installation'
tools_update_background
log="$(state_dir)/tools-update.log"
t_wait_for grep -q 'Grok was updated' "$log" || t_bad 'background update did not finish'
t_wait_background 30
for label in Claude Codex Gemini Grok; do
    assert_contains "$(cat "$log")" "$label was updated."
done
assert_eq "$(readlink -f "$T_TMP/bin/codex")" "$MISE_DATA_DIR/installs/codex/2.1.346/bin/codex"
t_case 'the Claude shim, Grok Omarchy wrapper and direct paths choose their exact mise tools'
assert_eq "$(cat "$MISE_UPGRADES")" $'upgrade claude\nupgrade codex\nupgrade npm:@google/gemini-cli\nupgrade npm:@xai-official/grok'
t_case 'mise-managed copies avoid npm and self-update'
assert_eq "$(cat "$STUB_LOG")" ''

# Exercise the foreground report with only the provider under test.
providers_installed() { printf '%s\n' "$ONLY_AI"; }

t_case 'a clean unchanged mise upgrade reports Claude is up to date'
out="$(ONLY_AI=claude MISE_CURRENT=1 tools_update_now 2>&1)"
assert_contains "$out" 'Claude is up to date.'
t_case 'a successful mise upgrade with warnings only reports the unchanged version'
out="$(ONLY_AI=claude MISE_CURRENT=1 MISE_WARN=1 tools_update_now 2>&1)"
assert_contains "$out" "Claude's version has not changed."
t_case 'mise warnings do not get printed and the report makes no freshness claim'
assert_not_contains "$out" 'mise WARN'
t_case 'the warning case does not claim Claude is up to date'
assert_not_contains "$out" 'up to date'

t_case 'silent offline-style success reports an unchanged version without claiming freshness'
out="$(ONLY_AI=claude MISE_OFFLINE=1 MISE_QUIET=1 MISE_SILENT_SUCCESS=1 tools_update_now 2>&1)"
assert_contains "$out" "Claude's version has not changed."
assert_not_contains "$out" 'up to date'
t_case 'mise upgrade receives no inherited MISE_QUIET setting'
assert_eq "$(cat "$MISE_QUIET_AT_UPGRADE")" unset

t_case 'a link outside the shims directory still resolves to the mise shim'
: >"$MISE_UPGRADES"
ln -s "$MISE_DATA_DIR/shims/claude" "$T_TMP/bin/claude"
PATH="$T_TMP/bin:$PATH" provider_call claude update
assert_eq "$(cat "$MISE_UPGRADES")" 'upgrade claude'

t_case 'a system Codex ahead of the mise installation uses the system copy updater'
: >"$MISE_UPGRADES"
PATH="$T_TMP/usr/bin:$PATH" provider_call codex update
assert_eq "$(cat "$MISE_UPGRADES")|$(cat "$STUB_LOG")" '|codex update'

installed npm:@anthropic-ai/claude-code npm-anthropic-ai-claude-code claude
t_case 'when both Claude identities are installed, the shim follows mise which'
: >"$MISE_UPGRADES"
MISE_CLAUDE_TOOL=npm:@anthropic-ai/claude-code provider_call claude update
assert_eq "$(cat "$MISE_UPGRADES")" 'upgrade npm:@anthropic-ai/claude-code'

t_case 'a wrapper with mise exec resolves its explicit tool when both Claude identities are installed'
: >"$MISE_UPGRADES"
t_stub claude <<'EOS'
#!/usr/bin/env bash
exec mise exec npm:@anthropic-ai/claude-code -- claude "$@"
EOS
PATH="$T_TMP/bin:$PATH" provider_call claude update
assert_eq "$(cat "$MISE_UPGRADES")" 'upgrade npm:@anthropic-ai/claude-code'

t_case 'a shim with two matching inventory identities fails without invoking either updater'
jq '.["npm:@anthropic-ai/claude-code"][0].install_path = .claude[0].install_path' "$MISE_STATE" >"$MISE_STATE.new" &&
    mv "$MISE_STATE.new" "$MISE_STATE"
: >"$MISE_UPGRADES"
: >"$STUB_LOG"
provider_call claude update
assert_rc $? 1
t_case 'ambiguous ownership leaves mise and the Claude shim untouched'
assert_eq "$(cat "$MISE_UPGRADES")|$(cat "$STUB_LOG")" '|'

t_case 'one missing Claude request among two current requests prevents all updates'
jq 'del(.["npm:@anthropic-ai/claude-code"])
    | .claude[0].version = "2.1.346"
    | .claude += [{version:"2.1.345", requested_version:"2.1.345", installed:false,
        install_path:(.claude[0].install_path + "-missing")}]
' "$MISE_STATE" >"$MISE_STATE.new" && mv "$MISE_STATE.new" "$MISE_STATE"
provider_call claude update
assert_rc $? 1
t_case 'a mixed Claude request reports failure and leaves both updaters untouched'
out="$(ONLY_AI=claude tools_update_now 2>&1)"
assert_contains "$out" 'Claude could not update just now.'
t_case 'neither upgrade nor self-update runs with a missing Claude request'
assert_eq "$(cat "$MISE_UPGRADES")|$(cat "$STUB_LOG")" '|'

installed claude-code claude-code claude
t_case 'the Claude shim can be supplied by the claude-code registry identity'
out="$(MISE_CLAUDE_TOOL=claude-code ONLY_AI=claude tools_update_now 2>&1)"
assert_contains "$out" 'Claude was updated.'
t_case 'mise gets the claude-code identity'
assert_eq "$(cat "$MISE_UPGRADES")" 'upgrade claude-code'
installed gemini-cli gemini-cli gemini
t_case 'a direct Gemini executable can be supplied by the gemini-cli registry identity'
PATH="${install_bin%/*}:$PATH" provider_call gemini update
assert_eq "$(tail -1 "$MISE_UPGRADES")" 'upgrade gemini-cli'

pin_codex() {
    installed codex codex codex
    codex_pinned="${install_bin%/latest/bin/codex}/0.166.0"
    mkdir -p "$codex_pinned/bin"
    cp -- "$install_bin" "$codex_pinned/bin/codex"
    jq --arg dir "$codex_pinned" '
        .codex += [{version:"0.166.0", requested_version:"0.166.0", installed:true, install_path:$dir}]
    ' "$MISE_STATE" >"$MISE_STATE.new" && mv "$MISE_STATE.new" "$MISE_STATE"
}

t_case 'Codex update fails when PATH selects an older version-specific install'
pin_codex
PATH="$codex_pinned/bin:$PATH" MISE_NEW_VERSION=2.1.347 provider_call codex update
assert_rc $? 1
assert_file "$MISE_DATA_DIR/installs/codex/2.1.347/bin/codex"

t_case 'a direct link still runs the old Codex when the old version leaves the current inventory'
pin_codex
mkdir "$T_TMP/pinned"
ln -s "$codex_pinned/bin/codex" "$T_TMP/pinned/codex"
out="$(PATH="$T_TMP/pinned:$PATH" ONLY_AI=codex MISE_NEW_VERSION=0.177.4 MISE_PIN_INSTALLED_ONLY=1 tools_update_now 2>&1)"
assert_contains "$out" 'The copy that runs is still the old one (Codex).'
assert_not_contains "$out" 'Codex was updated.'
assert_eq "$(readlink -f "$T_TMP/pinned/codex")" "$codex_pinned/bin/codex"
assert_file "$MISE_DATA_DIR/installs/codex/0.177.4/bin/codex"

t_case 'a clean subsequent upgrade still fails with Codex 0.166.0 running and 0.177.4 current'
PATH="$codex_pinned/bin:$PATH" MISE_CURRENT=1 provider_call codex update
assert_rc $? 1
out="$(PATH="$codex_pinned/bin:$PATH" ONLY_AI=codex MISE_CURRENT=1 tools_update_now 2>&1)"
assert_contains "$out" 'The copy that runs is still the old one (Codex).'
assert_not_contains "$out" 'up to date'

t_case 'a mise upgrade failure is reported and never falls back'
installed codex codex codex
: >"$MISE_UPGRADES"
: >"$STUB_LOG"
out="$(ONLY_AI=codex MISE_FAIL=1 tools_update_now 2>&1)"
assert_contains "$out" 'Codex could not update just now.'
assert_eq "$(cat "$MISE_UPGRADES")" 'upgrade codex'
t_case 'a failed mise upgrade never runs the Codex self-updater'
assert_eq "$(cat "$STUB_LOG")" ''

: >"$MISE_UPGRADES"
for invalid in 'not json' '[]' '{"claude":[{"installed":"true"}]}' '{} {}'; do
    printf '%s\n' "$invalid" >"$MISE_STATE"
    t_case "invalid mise inventory fails safely [$invalid]"
    PATH="$T_TMP/usr/bin:$PATH" provider_call claude update
    assert_rc $? 1
done
t_case 'a nonzero mise inventory lookup reports a failed update'
out="$(PATH="$T_TMP/usr/bin:$PATH" ONLY_AI=claude MISE_LIST_FAIL=1 tools_update_now 2>&1)"
assert_contains "$out" 'Claude could not update just now.'
t_case 'no updater runs after failed or malformed inventory reads'
assert_eq "$(cat "$MISE_UPGRADES")|$(cat "$STUB_LOG")" '|'

t_case 'a successful inventory lookup with no match uses the external updater'
printf '{}\n' >"$MISE_STATE"
PATH="$T_TMP/usr/bin:$PATH" provider_call claude update
assert_eq "$(cat "$MISE_UPGRADES")|$(cat "$STUB_LOG")" '|claude update'

t_case 'an external JavaScript launcher containing Promise reaches its own updater'
: >"$STUB_LOG"
mkdir "$T_TMP/js"
t_stub_in "$T_TMP/js" codex <<'EOS'
#!/usr/bin/env node
Promise.resolve().then(() => console.log(process.argv[2]));
EOS
t_stub_in "$T_TMP/js" node <<'EOS'
#!/bin/sh
printf '%s %s\n' "${1##*/}" "$2" >>"$STUB_LOG"
EOS
PATH="$T_TMP/js:$PATH" provider_call codex update
assert_rc $? 0
assert_eq "$(cat "$MISE_UPGRADES")|$(cat "$STUB_LOG")" '|codex update'

t_case 'an Omarchy wrapper with set -e fails without invoking mise or self-update'
write_claude_wrapper() {
    {
        printf '#!/bin/bash\n%s\n' "$1"
        printf '%s\n' 'mise use -g --quiet claude || exit 1'
        printf 'exec mise x claude -- claude "$@"%s\n' "$2"
    } | t_stub claude
}
check_inconclusive_claude() {
    : >"$MISE_CALLS"
    : >"$STUB_LOG"
    PATH="$T_TMP/bin:$PATH" provider_call claude update
    assert_rc $? 1
    assert_eq "$(cat "$MISE_CALLS")|$(cat "$STUB_LOG")" '|'
}
write_claude_wrapper 'set -e' ''
check_inconclusive_claude

t_case 'an Omarchy wrapper with a trailing comment fails without invoking mise or self-update'
write_claude_wrapper '' ' # Run Claude'
check_inconclusive_claude

t_case 'a standalone mention of mise in an unrecognized launcher stays inconclusive'
t_stub claude <<'EOS'
#!/bin/sh
# This script can also run under mise.
printf '%s\n' "$*" >>"$STUB_LOG"
EOS
check_inconclusive_claude

t_case 'a failed stat on the resolved Claude executable prevents both routes'
mkdir "$T_TMP/broken-stat"
t_stub_in "$T_TMP/broken-stat" stat <<'EOS'
#!/bin/sh
exit 1
EOS
write_claude_wrapper '' ''
PATH="$T_TMP/broken-stat:$PATH" check_inconclusive_claude

t_case 'a read error on a resolved executable prevents both routes'
mkdir "$T_TMP/broken-grep"
t_stub_in "$T_TMP/broken-grep" grep <<'EOS'
#!/bin/sh
exit 2
EOS
PATH="$T_TMP/broken-grep:$PATH" check_inconclusive_claude

t_case 'a copied binary is classified as external without a mise upgrade'
mkdir "$T_TMP/external-binary"
cp "$(type -P bash)" "$T_TMP/external-binary/codex"
PATH="$T_TMP/external-binary:$PATH" _mise_ai_source codex "$MISE_DATA_DIR" \
    "$MISE_DATA_DIR/installs" "$MISE_DATA_DIR/shims" kind source
assert_rc $? 2
assert_eq "$(cat "$MISE_UPGRADES")" ''

t_case 'an external shell launcher runs the provider updater'
mkdir "$T_TMP/external"
t_stub_in "$T_TMP/external" codex <<'EOS'
#!/bin/sh
printf '%s\n' "$1"
EOS
out="$(PATH="$T_TMP/external:$PATH" provider_call codex update)"
assert_rc $? 0
assert_eq "$out" update
assert_eq "$(cat "$MISE_UPGRADES")" ''

t_case 'a BSD-style stat still allows an external Codex to update itself'
mkdir "$T_TMP/bsd"
t_stub_in "$T_TMP/bsd" stat <<'EOS'
#!/bin/sh
case "$1 $2" in
    '-f %z') wc -c <"$3" ;;
    *) exit 1 ;;
esac
EOS
out="$(PATH="$T_TMP/bsd:$T_TMP/external:$PATH" provider_call codex update)"
assert_rc $? 0
assert_eq "$out" update

t_case 'an uninstalled mise entry never triggers an upgrade for a system executable'
printf '{"codex":[{"version":"latest","installed":false,"install_path":"/missing"}]}\n' >"$MISE_STATE"
: >"$STUB_LOG"
PATH="$T_TMP/usr/bin:$PATH" provider_call codex update
assert_eq "$(cat "$MISE_UPGRADES")|$(cat "$STUB_LOG")" '|codex update'

t_case 'without mise the external Claude updater still runs'
: >"$STUB_LOG"
PATH="$T_TMP/usr/bin" prov_claude_update
assert_eq "$(cat "$STUB_LOG")" 'claude update'

t_finish
