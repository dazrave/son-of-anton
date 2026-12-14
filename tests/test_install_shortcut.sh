#!/usr/bin/env bash
# Linux shortcut (the shortcut step): a .desktop entry named after the brain.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
t_load
ui_init
config_set BRAIN_NAME 'Tom & Jerry notes'
# Optional library files replace the stubs only when they load.
t_case 'the library file defines the step'
grep -q '^setup_shortcut_step()' "$SOA_ROOT/lib/setup-shortcut.sh" && t_ok || t_bad 'missing'

apps="$HOME/.local/share/applications"
entry="$apps/son-of-anton.desktop"
printf '#!/bin/sh\nexit 0\n' | t_stub xterm
export SOA_PLATFORM=linux SOA_TERMINAL_LIST='nosuchterm xterm'

out="$(printf 'y' | setup_shortcut_step 2>&1)"
rc=$?
t_case 'making the shortcut returns 0'
assert_rc "$rc" 0
t_case 'an entry is written to the apps menu'
assert_file "$entry"
t_case 'it is named after the brain'
assert_contains "$(cat "$entry")" 'Name=Tom & Jerry notes'
icon="$(sed -n 's/^Icon=//p' "$entry")"
t_case 'it has an icon that exists'
assert_file "$icon"
t_case 'it opens the first terminal that is installed, running soa'
assert_contains "$(cat "$entry")" 'Exec=xterm -e bash -lic "exec soa"'
t_case 'it says what it did, with a tick'
assert_contains "$out" 'shortcut'
t_case 'the entry is a launcher, not a terminal app itself'
assert_contains "$(cat "$entry")" 'Type=Application'
t_case 'no placeholder is left behind'
assert_not_contains "$(cat "$entry")" '@'
if command -v desktop-file-validate >/dev/null 2>&1; then
    t_case 'the entry passes desktop-file-validate'
    desktop-file-validate "$entry" >/dev/null 2>&1 && t_ok || t_bad "$(desktop-file-validate "$entry" 2>&1)"
fi

t_case 'no Desktop folder: none is created'
[ ! -e "$HOME/Desktop" ] && t_ok || t_bad 'created Desktop'

t_case 'running again changes nothing'
before="$(stat -c %Y "$entry")"
sleep 1
printf 'y' | setup_shortcut_step >/dev/null 2>&1
assert_eq "$(stat -c %Y "$entry")" "$before"

mkdir -p "$HOME/Desktop"
printf 'y' | setup_shortcut_step >/dev/null 2>&1
t_case 'a Desktop folder gets a copy too'
assert_file "$HOME/Desktop/son-of-anton.desktop"
t_case 'the Desktop copy can be run'
[ -x "$HOME/Desktop/son-of-anton.desktop" ] && t_ok || t_bad 'not executable'

t_case 'saying no makes nothing and returns 1'
rm -rf "$apps" "$HOME/Desktop"
printf 'n' | setup_shortcut_step >/dev/null 2>&1
rc=$?
[ "$rc" -eq 1 ] && [ ! -e "$entry" ] && t_ok || t_bad "rc=$rc"

t_case 'no terminal program: says so plainly and makes nothing'
out="$(SOA_TERMINAL_LIST='nosuchterm' setup_shortcut_step </dev/null 2>&1)"
rc=$?
[ "$rc" -eq 1 ] && [ ! -e "$entry" ] && t_ok || t_bad "rc=$rc"
t_case 'the no-terminal message tells what to do instead'
assert_contains "$out" 'type soa'

t_case 'on WSL it says the Windows setup makes the shortcut and returns 0'
out="$(SOA_PLATFORM=wsl setup_shortcut_step </dev/null 2>&1)"
rc=$?
[ "$rc" -eq 0 ] && t_ok || t_bad "rc=$rc"
t_case 'WSL message names the Windows setup'
assert_contains "$out" 'Windows setup'
t_case 'WSL: no entry is written'
[ ! -e "$entry" ] && t_ok || t_bad 'wrote an entry'

t_case 'macOS: not available, skipped'
out="$(SOA_PLATFORM=mac setup_shortcut_step </dev/null 2>&1)"
rc=$?
[ "$rc" -eq 1 ] && t_ok || t_bad "rc=$rc"

t_case 'end of input counts as no'
setup_shortcut_step </dev/null >/dev/null 2>&1
[ $? -eq 1 ] && [ ! -e "$entry" ] && t_ok || t_bad 'made one'

# ---- never clobber ----
rm -rf "$apps" "$HOME/Desktop"; mkdir -p "$HOME/Desktop"
printf 'someone elses\n' >"$HOME/Desktop/son-of-anton.desktop"
printf 'yn' | setup_shortcut_step >/dev/null 2>&1
t_case 'a Desktop file we did not make is kept when you say no'
assert_eq "$(cat "$HOME/Desktop/son-of-anton.desktop")" 'someone elses'
t_case 'the apps-menu entry is still made'
assert_file "$entry"
printf 'yy' | setup_shortcut_step >/dev/null 2>&1
t_case 'it is replaced only when you say yes'
assert_contains "$(cat "$HOME/Desktop/son-of-anton.desktop")" 'X-SonOfAnton=true'

rm -rf "$apps" "$HOME/Desktop"; mkdir -p "$apps" "$HOME/elsewhere"
printf 'precious\n' >"$HOME/elsewhere/target"
ln -s "$HOME/elsewhere/target" "$entry"
out="$(printf 'y' | setup_shortcut_step 2>&1)"
rc=$?
t_case 'a link at the destination is refused and its target untouched'
assert_eq "$(cat "$HOME/elsewhere/target")" 'precious'
t_case 'the refusal says so and the step is skipped'
[ "$rc" -eq 1 ] && [[ "$out" == *'is a link'* ]] && t_ok || t_bad "rc=$rc $out"

# Keep the host's terminals off PATH so their presence cannot change the pick.
term_path="$T_TMP/terminals"
mkdir -p "$term_path"
read -r -a terminal_names <<<"$SOA_TERMINAL_CANDIDATES"
t_mirror_tools "$term_path" xdg-terminal-exec "${terminal_names[@]}"
rm -f "$entry"
unset SOA_TERMINAL_LIST

shortcut_exec_line() {
    printf 'y' | PATH="$T_TMP/bin:$term_path" TERMINAL="$1" setup_shortcut_step >/dev/null 2>&1 &&
        sed -n '/^Exec=/p' "$entry"
}
for term in xdg-terminal-exec foot ghostty wezterm; do
    printf '#!/bin/sh\nexit 0\n' | t_stub_in "$term_path" "$term"
done
t_case 'xdg-terminal-exec takes priority and needs no flag'
assert_eq "$(shortcut_exec_line ghostty)" 'Exec=xdg-terminal-exec bash -lic "exec soa"'
t_case 'the test override still takes priority over the desktop terminal'
assert_eq "$(SOA_TERMINAL_LIST=foot shortcut_exec_line ghostty)" 'Exec=foot bash -lic "exec soa"'
rm -f "$term_path/xdg-terminal-exec" "$T_TMP/bin/xterm"
t_case 'the installed program from TERMINAL takes priority over fallbacks'
assert_eq "$(shortcut_exec_line ghostty)" 'Exec=ghostty -e bash -lic "exec soa"'
t_case 'an unavailable TERMINAL falls back to foot with no flag'
assert_eq "$(shortcut_exec_line nosuchterm)" 'Exec=foot bash -lic "exec soa"'
t_case 'TERMINAL with arguments falls back to the first installed terminal'
assert_eq "$(shortcut_exec_line 'ghostty --server')" 'Exec=foot bash -lic "exec soa"'
t_case 'a terminal given by absolute path gets the same flags'
mkdir -p "$T_TMP/terminal tools"
printf '#!/bin/sh\nexit 0\n' | t_stub_in "$T_TMP/terminal tools" wezterm
assert_eq "$(shortcut_exec_line "$T_TMP/terminal tools/wezterm")" "Exec=\"$T_TMP/terminal tools/wezterm\" start -- bash -lic \"exec soa\""

t_finish
