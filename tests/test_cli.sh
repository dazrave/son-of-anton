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

    # pty_drive FIRST_KEYS FAST: send FIRST_KEYS at once, wait until the main
    # menu has been drawn (never a fixed delay), then press 0 to close it.
    # The output is left in $T_TMP/pty.out. Nothing here depends on how fast
    # the machine is: a slow one only makes the test slower.
    pty_drive() {
        local first="$1" fast="$2" out="$T_TMP/pty.out" fifo="$T_TMP/pty.in" pid
        rm -f "$fifo" "$out"
        mkfifo "$fifo"
        env -u NO_COLOR -u SOA_INPUT TERM=xterm-256color LANG=C.UTF-8 SOA_FAST="$fast" \
            timeout 120 script -qec "$soa --no-update" /dev/null <"$fifo" >"$out" 2>&1 &
        pid=$!
        exec 8>"$fifo"
        [ -z "$first" ] || printf '%b' "$first" >&8
        t_wait_for grep -aqF 'New chat' "$out"
        printf '0' >&8
        exec 8>&-
        wait "$pid"
    }
    # The reveal draws the name at a cursor position (the banner does not).
    revealed() { grep -aqP '\e\[[0-9]+;[0-9]+H.*son of anton' "$T_TMP/pty.out"; }

    t_case 'the intro plays to its end: falling code, then the name is revealed'
    pty_drive '' 0
    revealed && t_ok || t_bad 'the name was never revealed'
    t_case 'the menu follows the intro'
    assert_contains "$(cat "$T_TMP/pty.out")" '╔'

    t_case 'any key skips the intro: the name is never revealed, the menu still appears'
    pty_drive 'x' 0
    ! revealed && t_ok || t_bad 'the intro was not skipped'
    t_case 'and the menu was reached after skipping'
    assert_contains "$(cat "$T_TMP/pty.out")" 'New chat'
else
    printf 'skip pty tests: script(1) not installed\n'
fi

t_finish
