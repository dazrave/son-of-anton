#!/usr/bin/env bash
# Codex install and update work on the copy that actually runs.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2317,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load
ui_init

fake="$T_TMP/fakebin"; sys="$T_TMP/sysbin"
mkdir -p "$fake" "$sys" "$HOME/.local/bin"
for tool in bash mkdir chmod ln cp dirname readlink basename; do ln -s "$(command -v "$tool")" "$fake/$tool"; done
printf '#!/bin/sh\necho v22.0.0\n' >"$fake/node"
cat >"$fake/npm" <<EOS
#!/bin/bash
printf '%s\n' "\$*" >>"$T_TMP/npm.log"
# install -g --prefix P PKG: make the package, like npm does.
if [ "\$1" = install ] && [ "\${NPM_RC:-0}" = 0 ]; then
    mkdir -p "\$4/lib/node_modules/@openai/codex/bin" "\$4/bin"
    printf '#!/bin/sh\necho "npm-copy \$*" >>"$T_TMP/codex.log"\n' >"\$4/lib/node_modules/@openai/codex/bin/codex.js"
    chmod +x "\$4/lib/node_modules/@openai/codex/bin/codex.js"
    ln -sf "\$4/lib/node_modules/@openai/codex/bin/codex.js" "\$4/bin/codex"
fi
[ -z "\${NPM_FRONT:-}" ] || cp "$sys/codex" "\$NPM_FRONT/codex"
exit "\${NPM_RC:-0}"
EOS
printf '#!/bin/sh\necho "native $*" >>"%s/codex.log"\nexit "${CODEX_UPDATE_RC:-0}"\n' "$T_TMP" >"$sys/codex"
chmod +x "$fake/node" "$fake/npm" "$sys/codex"
printf '#!/bin/sh\nexit 0\n' >"$T_TMP/install.sh"
npm_log() { cat "$T_TMP/npm.log" 2>/dev/null; }
codex_log() { cat "$T_TMP/codex.log" 2>/dev/null; }
reset() { rm -f "$T_TMP/npm.log" "$T_TMP/codex.log"; rm -rf "$HOME/.local/lib" "$HOME/.local/bin/codex"; }
run() { ( PATH="$fake:$HOME/.local/bin${EXTRA:+:$EXTRA}"; "$@" ) 2>&1; }
prefix_args="install -g --prefix $HOME/.local @openai/codex@latest"

t_case 'update: a system copy in front never runs npm'
reset
EXTRA="$sys" run provider_call codex update >/dev/null; rc=$?
assert_eq "$(npm_log)" ''
t_case 'update: a system copy is updated with its own command'
assert_contains "$(codex_log)" 'native update'
t_case 'update: a system copy that updates returns 0'
assert_rc "$rc" 0

t_case 'update: a failing own command is not called up to date and explains'
reset
out="$(CODEX_UPDATE_RC=1 EXTRA="$sys" run provider_call codex update)"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" 'installed another way' || t_bad "rc $rc"

t_case 'update: the launcher own npm copy updates through the prefix'
reset
run provider_call codex install >/dev/null
rm -f "$T_TMP/npm.log"
run provider_call codex update >/dev/null
assert_eq "$(npm_log)" "$prefix_args"

t_case 'update: a native file at ~/.local/bin/codex is not the npm copy'
reset
cp "$sys/codex" "$HOME/.local/bin/codex"
run provider_call codex update >/dev/null
[ ! -e "$T_TMP/npm.log" ] && assert_contains "$(codex_log)" 'native update' || t_bad 'npm ran'

t_case 'update: no codex at all fails and never runs npm'
reset
run provider_call codex update >/dev/null; rc=$?
[ "$rc" -ne 0 ] && assert_eq "$(npm_log)" '' || t_bad "rc $rc"

t_case 'install: no codex anywhere installs through the prefix'
reset
(SOA_ROOT="$T_TMP"; run provider_call codex install >/dev/null); rc=$?
assert_eq "$(npm_log)" "$prefix_args"
t_case 'install: verifies the new copy is the one that runs'
assert_rc "$rc" 0

t_case 'install: a codex already on PATH is left alone'
reset
EXTRA="$sys" run provider_call codex install >/dev/null
assert_eq "$(npm_log)" ''

t_case 'install: a native file in ~/.local/bin is never overwritten'
reset
cp "$sys/codex" "$HOME/.local/bin/codex"
PATH_SAVE="$PATH"
out="$( ( PATH="$fake"; provider_call codex install ) 2>&1 )"; rc=$?
[ "$rc" -ne 0 ] && [ ! -e "$T_TMP/npm.log" ] && assert_contains "$out" 'did not install' || t_bad "rc $rc"

t_case 'install: another copy in front of the new one is said plainly'
reset
mkdir -p "$T_TMP/front"; rm -f "$T_TMP/front/codex"
out="$( ( export NPM_FRONT="$T_TMP/front"; PATH="$T_TMP/front:$fake:$HOME/.local/bin"; SOA_ROOT="$T_TMP"; provider_call codex install ) 2>&1 )"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" 'another copy of Codex' || t_bad "rc $rc out $out"

# ---- exact package: only the launcher's own copy of THIS package is ours
mkcopy() { # a codex program under ~/.local/lib/node_modules/RELATIVE_DIR
    mkdir -p "$HOME/.local/lib/node_modules/$1/bin" "$HOME/.local/bin"
    cp "$sys/codex" "$HOME/.local/lib/node_modules/$1/bin/codex"
    ln -sf "$HOME/.local/lib/node_modules/$1/bin/codex" "$HOME/.local/bin/codex"
}
t_case 'update: a nested copy inside another package is not ours'
reset; mkcopy 'other/node_modules/@openai/codex'
CODEX_UPDATE_RC=1 run provider_call codex update >/dev/null; rc=$?
[ "$rc" -ne 0 ] && assert_eq "$(npm_log)" '' || t_bad "rc $rc"
t_case 'update: a different package providing codex is not ours'
reset; mkcopy 'some-other-tool'
CODEX_UPDATE_RC=1 run provider_call codex update >/dev/null; rc=$?
[ "$rc" -ne 0 ] && assert_eq "$(npm_log)" '' || t_bad "rc $rc"
t_case 'update: the exact package is ours'
reset; mkcopy '@openai/codex'
run provider_call codex update >/dev/null; rc=$?
[ "$rc" -eq 0 ] && assert_eq "$(npm_log)" "$prefix_args" || t_bad "rc $rc"

t_finish
