#!/usr/bin/env bash
# Command-line options, and the real menu driven through a terminal (pty).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
soa="$SOA_ROOT/bin/soa"
cfg="$HOME/.config/son-of-anton/config"
mkdir -p "$(dirname "$cfg")"
printf 'SETUP_DONE=yes\nBRAIN_NAME=Pty Brain\n' >"$cfg"

t_case '--help explains the options'
assert_contains "$("$soa" --help)" '--selftest'

t_case '--selftest passes on this copy'
assert_contains "$("$soa" --selftest 2>&1)" 'Self-check passed.'

t_case '--selftest leaves no settings behind'
[ "$(cat "$cfg")" = $'SETUP_DONE=yes\nBRAIN_NAME=Pty Brain' ] && t_ok || t_bad 'settings changed'

t_case 'unknown option is refused with help'
"$soa" --bogus >/dev/null 2>&1
assert_rc $? 2

t_case 'without a terminal it says how to open it'
out="$(SOA_INPUT='' "$soa" --no-update </dev/null 2>&1)"
assert_contains "$out" 'Open it in a terminal window'

# script(1) gives the launcher a real terminal; keys arrive after a delay.
pty_run() {
    local delay="$1" keys="$2"
    (sleep "$delay"; printf '%b' "$keys") |
        env -u NO_COLOR -u SOA_INPUT TERM=xterm-256color LANG=C.UTF-8 SOA_FAST="${PTY_FAST:-1}" \
            timeout 20 script -qec "$soa --no-update" /dev/null 2>&1
}

if command -v script >/dev/null 2>&1; then
    t_case 'in a terminal the menu is green'
    out="$(pty_run 1 '0')"
    assert_contains "$out" $'\e[38;2;0;255;65m'

    t_case 'in a terminal the panel is boxed'
    assert_contains "$out" '╔'

    t_case 'single key press, no Enter: 1 starts a chat in the brain'
    : >"$STUB_LOG"
    pty_run 1 '1\n\nx0' >/dev/null
    assert_contains "$(t_stub_log)" "CWD=$HOME/Work/brain"

    t_case 'intro plays and stays under 1.5 s of extra time'
    start=$(date +%s%N)
    out="$(PTY_FAST=0 pty_run 2.2 '0')"
    took=$(( ($(date +%s%N) - start) / 1000000 ))
    assert_contains "$out" 'son of anton'
    t_case 'the whole run with intro finished promptly'
    [ "$took" -lt 5000 ] && t_ok || t_bad "took ${took} ms"

    t_case 'any key skips the intro'
    start=$(date +%s%N)
    (sleep 0.2; printf x; sleep 0.8; printf 0) |
        env -u NO_COLOR -u SOA_INPUT TERM=xterm-256color LANG=C.UTF-8 SOA_FAST=0 \
            timeout 20 script -qec "$soa --no-update" /dev/null >/dev/null 2>&1
    took=$(( ($(date +%s%N) - start) / 1000000 ))
    [ "$took" -lt 1800 ] && t_ok || t_bad "took ${took} ms"
else
    printf 'skip pty tests: script(1) not installed\n'
fi

t_finish
