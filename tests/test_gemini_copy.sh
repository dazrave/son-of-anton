#!/usr/bin/env bash
# Gemini install and update go through Node on demand (lib/node.sh) and work
# on the copy that actually runs, the same rule as Codex (test_codex_copy.sh).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2317,SC2030,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
cp "$SOA_ROOT/providers/gemini.sh" "$T_TMP/providers/"
t_load
ui_init

fake="$T_TMP/fakebin"; sys="$T_TMP/sysbin"
mkdir -p "$fake" "$sys" "$HOME/.local/bin"
for tool in bash mkdir chmod ln cp rm dirname readlink basename; do t_wrap_tool "$(command -v "$tool")" "$fake" "$tool"; done
printf '#!/bin/sh\necho v22.0.0\n' | t_stub_in "$fake" node
t_stub_in "$fake" npm <<EOS
#!/bin/bash
printf '%s\n' "\$*" >>"$T_TMP/npm.log"
# install -g --prefix P PKG: make the package, like npm does.
if [ "\$1" = install ] && [ "\${NPM_RC:-0}" = 0 ]; then
    mkdir -p "\$4/lib/node_modules/@google/gemini-cli/bin" "\$4/bin"
    printf '#!/bin/sh\necho "npm-copy \$*" >>"$T_TMP/gemini.log"\n' >"\$4/lib/node_modules/@google/gemini-cli/bin/gemini"
    chmod +x "\$4/lib/node_modules/@google/gemini-cli/bin/gemini"
    ln -sf "\$4/lib/node_modules/@google/gemini-cli/bin/gemini" "\$4/bin/gemini"
fi
[ -z "\${NPM_FRONT:-}" ] || cp "$sys/gemini" "\$NPM_FRONT/gemini"
[ -z "\${NPM_REPOINT:-}" ] || { rm -f "\$HOME/.local/bin/gemini"; cp "$sys/gemini" "\$HOME/.local/bin/gemini"; }
exit "\${NPM_RC:-0}"
EOS
printf '#!/bin/sh\necho "native $*" >>"%s/gemini.log"\nexit 0\n' "$T_TMP" | t_stub_in "$sys" gemini
printf '#!/bin/sh\nexit 0\n' >"$T_TMP/install.sh"
npm_log() { cat "$T_TMP/npm.log" 2>/dev/null; }
gemini_log() { cat "$T_TMP/gemini.log" 2>/dev/null; }
reset() { rm -f "$T_TMP/npm.log" "$T_TMP/gemini.log"; rm -rf "$HOME/.local/lib" "$HOME/.local/bin/gemini"; }
run() { ( PATH="$fake:$HOME/.local/bin${EXTRA:+:$EXTRA}"; "$@" ) 2>&1; }
prefix_args="install -g --prefix $HOME/.local @google/gemini-cli@latest"

t_case 'update: a system copy in front never runs npm'
reset
EXTRA="$sys" run provider_call gemini update >/dev/null; rc=$?
assert_eq "$(npm_log)" ''
t_case 'update: a system copy is not touched and the person is told why'
reset
out="$(EXTRA="$sys" run provider_call gemini update)"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" 'installed another way' || t_bad "rc $rc"
t_case 'update: a system copy is never run with a made-up update command'
assert_eq "$(gemini_log)" ''

t_case 'update: the launcher own npm copy updates through the prefix'
reset
run provider_call gemini install >/dev/null
rm -f "$T_TMP/npm.log"
run provider_call gemini update >/dev/null; rc=$?
assert_eq "$(npm_log)" "$prefix_args"
t_case 'update: the launcher own npm copy returns 0'
assert_rc "$rc" 0

t_case 'update: a native file at ~/.local/bin/gemini is not the npm copy'
reset
cp "$sys/gemini" "$HOME/.local/bin/gemini"
run provider_call gemini update >/dev/null; rc=$?
[ ! -e "$T_TMP/npm.log" ] && [ "$rc" -ne 0 ] && t_ok || t_bad "npm ran or rc $rc"

t_case 'update: no gemini at all fails and never runs npm'
reset
run provider_call gemini update >/dev/null; rc=$?
[ "$rc" -ne 0 ] && assert_eq "$(npm_log)" '' || t_bad "rc $rc"

t_case 'update: an npm copy without Node says so and fails'
reset
run provider_call gemini install >/dev/null
rm -f "$fake/npm.keep"; mv "$fake/npm" "$fake/npm.keep"
out="$(run provider_call gemini update)"; rc=$?
mv "$fake/npm.keep" "$fake/npm"
[ "$rc" -ne 0 ] && assert_contains "$out" 'Node' || t_bad "rc $rc out $out"

t_case 'install: no gemini anywhere installs through the prefix'
reset
(SOA_ROOT="$T_TMP"; run provider_call gemini install >/dev/null); rc=$?
assert_eq "$(npm_log)" "$prefix_args"
t_case 'install: verifies the new copy is the one that runs'
assert_rc "$rc" 0

t_case 'install: a gemini already on PATH is left alone'
reset
EXTRA="$sys" run provider_call gemini install >/dev/null
assert_eq "$(npm_log)" ''

t_case 'install: a native file in ~/.local/bin is never overwritten'
reset
cp "$sys/gemini" "$HOME/.local/bin/gemini"
out="$( ( PATH="$fake"; provider_call gemini install ) 2>&1 )"; rc=$?
[ "$rc" -ne 0 ] && [ ! -e "$T_TMP/npm.log" ] && assert_contains "$out" 'did not install' || t_bad "rc $rc"

t_case 'install: another copy in front of the new one is said plainly'
reset
mkdir -p "$T_TMP/front"; rm -f "$T_TMP/front/gemini"
out="$( ( export NPM_FRONT="$T_TMP/front"; PATH="$T_TMP/front:$fake:$HOME/.local/bin"; SOA_ROOT="$T_TMP"; provider_call gemini install ) 2>&1 )"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" 'another copy of Gemini' || t_bad "rc $rc out $out"

t_case 'install: no Node and no installer says plainly that Node is needed'
reset
mkdir -p "$T_TMP/fakebin2"
for t in bash mkdir dirname readlink basename; do t_wrap_tool "$(command -v "$t")" "$T_TMP/fakebin2" "$t"; done
out="$( ( export PATH="$T_TMP/fakebin2"; SOA_ROOT="$T_TMP/none"; provider_call gemini install ) 2>&1 )"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" 'free helper program called Node' || t_bad "rc $rc out $out"

t_case 'install: Node is offered through soa_need_node when an installer exists'
reset
rm -f "$fake/node.keep"; mv "$fake/node" "$fake/node.keep"
printf '#!/bin/sh\necho "installer $*" >>"%s/gemini.log"\ncase "$*" in *--can-help*) exit 0 ;; esac\nexit 1\n' "$T_TMP" >"$T_TMP/install.sh"
out="$( ( PATH="$fake:$HOME/.local/bin"; SOA_ROOT="$T_TMP"; printf 'y' | provider_call gemini install ) 2>&1 )"; rc=$?
mv "$fake/node.keep" "$fake/node"
[ "$rc" -ne 0 ] && assert_contains "$(gemini_log)" 'installer --only node --min 20 --yes' || t_bad "rc $rc out $out log $(gemini_log)"

# ---- exact package: only the launcher's own copy of THIS package is ours
mkcopy() { # mkcopy RELATIVE_DIR: a gemini program under ~/.local/lib/node_modules/RELATIVE_DIR
    mkdir -p "$HOME/.local/lib/node_modules/$1/bin" "$HOME/.local/bin"
    cp "$sys/gemini" "$HOME/.local/lib/node_modules/$1/bin/gemini"
    ln -sf "$HOME/.local/lib/node_modules/$1/bin/gemini" "$HOME/.local/bin/gemini"
}
t_case 'update: a copy nested inside another package is not ours'
reset; mkcopy 'other/node_modules/@google/gemini-cli'
out="$(run provider_call gemini update)"; rc=$?
[ "$rc" -ne 0 ] && [ ! -e "$T_TMP/npm.log" ] && assert_contains "$out" 'installed another way' || t_bad "rc $rc npm [$(npm_log)]"
t_case 'update: a different package providing the same program is not ours'
reset; mkcopy 'some-other-tool'
out="$(run provider_call gemini update)"; rc=$?
[ "$rc" -ne 0 ] && [ ! -e "$T_TMP/npm.log" ] && assert_contains "$out" 'installed another way' || t_bad "rc $rc npm [$(npm_log)]"
t_case 'update: the exact package is ours'
reset; mkcopy '@google/gemini-cli'
run provider_call gemini update >/dev/null; rc=$?
[ "$rc" -eq 0 ] && assert_eq "$(npm_log)" "$prefix_args" || t_bad "rc $rc"
t_case 'update: a copy that stops being the one that runs is said plainly'
reset; mkcopy '@google/gemini-cli'
out="$(NPM_REPOINT=1 run provider_call gemini update)"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" 'still not the one Son of Anton manages' || t_bad "rc $rc out $out"
t_case 'install: a foreign nested file at ~/.local/bin is not replaced'
reset; mkcopy 'other/node_modules/@google/gemini-cli'
out="$( ( PATH="$fake"; provider_call gemini install ) 2>&1 )"; rc=$?
[ "$rc" -ne 0 ] && [ ! -e "$T_TMP/npm.log" ] && assert_contains "$out" 'did not install' || t_bad "rc $rc"

t_finish
