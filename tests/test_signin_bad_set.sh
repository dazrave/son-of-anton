#!/usr/bin/env bash
# Sign-in sets (A20): a SOA_SIGNIN_SET that is not a set that exists. A normal
# start warns once and uses this computer's sign-ins; `soa second-opinion` and
# `soa msg` refuse and start nothing.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2034
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/signin_world.sh"
signin_world
printf 'Question\n' >"$T_TMP/ask.txt"
refusal='I could not find the sign-in set you asked for, so I did not start.'

for bad in ghost '../..' 'A/b' '-x'; do
    : >"$STUB_LOG"
    out="$(SOA_SIGNIN_SET="$bad" "$SOA_ROOT/bin/soa" second-opinion --ai codex --ask "$T_TMP/ask.txt" 2>&1)"; rc=$?
    t_case "second-opinion [$bad]: refused with a plain line"
    assert_contains "$out" "$refusal"
    t_case "second-opinion [$bad]: exit status 2"
    assert_rc "$rc" 2
    t_case "second-opinion [$bad]: no AI was started"
    assert_eq "$(grep -c '^BIN=\|^CHECK=' "$STUB_LOG")" '0'
    out="$(SOA_SIGNIN_SET="$bad" "$SOA_ROOT/bin/soa" msg list 2>&1)"; rc=$?
    t_case "msg [$bad]: refused with a plain line"
    assert_contains "$out" "$refusal"
    t_case "msg [$bad]: exit status 2"
    assert_rc "$rc" 2
done

t_case 'default word: second-opinion is not refused for "default"'
out="$(SOA_SIGNIN_SET=default STUB_ANSWER=fine "$SOA_ROOT/bin/soa" second-opinion --ai codex --ask "$T_TMP/ask.txt" 2>&1)"
assert_not_contains "$out" "$refusal"

t_case 'normal start: a missing set warns once and the menu still opens'
t_run_keys 'x0' >/dev/null
out="$(printf 'x0' | SOA_SIGNIN_SET=ghost SOA_INPUT=pipe NO_COLOR=1 timeout 20 "$SOA_ROOT/bin/soa" --no-update 2>&1)"
assert_eq "$(printf '%s\n' "$out" | grep -c 'I could not find the sign-in set you asked for, so I am using this computer')" '1'
t_case 'normal start: and it is the only thing said about it'
assert_not_contains "$out" 'did not start'
t_case 'normal start: no warning when nothing is asked for'
out="$(printf 'x0' | SOA_INPUT=pipe NO_COLOR=1 timeout 20 "$SOA_ROOT/bin/soa" --no-update 2>&1)"
assert_not_contains "$out" 'sign-in set'

t_case 'normal start: a chat started with a missing set uses the default (nothing applied)'
: >"$STUB_LOG"
SOA_SIGNIN_SET=ghost _chat_go new claude '' 11111111-1111-4111-8111-111111111111 hi >/dev/null 2>&1
assert_eq "$(signin_seen_lines)" ''

t_case 'refusal text has no jargon'
case "$refusal" in *profile*|*config*|*env*|*path*|*token*) t_bad "$refusal" ;; *) t_ok ;; esac

t_finish
