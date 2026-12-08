#!/usr/bin/env bash
# Sign-in sets (A20): a SOA_SIGNIN_SET that is not a set that exists is refused
# everywhere, in one plain line, and nothing starts (never the default sign-ins).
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

# ---- S1: an unknown set refuses everywhere (colour on: the screen clear is real) ----
ESC=$'\033'
for args in '--no-update' '--setup-only'; do
    : >"$STUB_LOG"
    out="$(printf 'x0' | SOA_SIGNIN_SET=ghost SOA_INPUT=pipe timeout 20 "$SOA_ROOT/bin/soa" $args 2>&1)"; rc=$?
    t_case "start [$args]: stops with the plain line"
    assert_contains "$out" "$refusal"
    t_case "start [$args]: exit status 2"
    assert_rc "$rc" 2
    t_case "start [$args]: nothing is cleared off the screen, so the line stays"
    assert_not_contains "$out" "${ESC}[2J"
    t_case "start [$args]: no AI was started"
    assert_eq "$(grep -c '^BIN=\|^CHECK=' "$STUB_LOG")" '0'
done
for args in '--help' '--version'; do
    out="$(SOA_SIGNIN_SET=ghost "$SOA_ROOT/bin/soa" $args 2>&1)"; rc=$?
    t_case "[$args] still answers with a missing set"
    assert_rc "$rc" 0
    t_case "[$args] does not use the missing set's sign-ins or start anything"
    assert_eq "$(grep -c '^BIN=\|^CHECK=' "$STUB_LOG")" '0'
done
t_case 'start: no line at all when nothing is asked for'
out="$(printf 'x0' | SOA_INPUT=pipe NO_COLOR=1 timeout 20 "$SOA_ROOT/bin/soa" --no-update 2>&1)"
assert_not_contains "$out" 'sign-in set'

: >"$STUB_LOG"
out="$(SOA_SIGNIN_SET=ghost _chat_go new claude '' 11111111-1111-4111-8111-111111111111 hi 2>&1)"
t_case 'chat start with a missing set: refused with the plain line'
assert_contains "$out" "$refusal"
t_case 'chat start with a missing set: the AI never started'
assert_eq "$(grep -c '^BIN=' "$STUB_LOG")" '0'

t_case 'a sign-in check with a missing set is refused, not answered from the default'
out="$(SOA_SIGNIN_SET=ghost provider_call claude signed_in 2>&1)"; rc=$?
assert_contains "$out" "$refusal"

t_case 'a set removed while the launcher is open: the next start is refused'
signin_set_create work Work >/dev/null 2>&1
signin_set_select work
rm -rf "$(signin_root)/work"
: >"$STUB_LOG"
out="$(_chat_go new claude '' 11111111-1111-4111-8111-111111111111 hi 2>&1)"
assert_contains "$out" "$refusal"
t_case '... and nothing started'
assert_eq "$(grep -c '^BIN=' "$STUB_LOG")" '0'
unset SOA_SIGNIN_SET

t_case 'key save with a missing set: refused, and the default keys file is untouched'
before="$(cat "$(keys_file)" 2>/dev/null | cksum)"
printf 'SOME-KEY-VALUE-1234567890\n' | SOA_SIGNIN_SET=ghost keys_set GEMINI_API_KEY >"$T_TMP/o" 2>&1; rc=$?
assert_rc "$rc" 1
t_case 'key save with a missing set: the default keys file is the same as before'
assert_eq "$(cat "$(keys_file)" 2>/dev/null | cksum)" "$before"
t_case 'the keys and routes files of a missing set are never the default ones'
assert_eq "$([ "$(SOA_SIGNIN_SET=ghost keys_file)" != "$(keys_file)" ] && [ "$(SOA_SIGNIN_SET=ghost routes_file)" != "$(routes_file)" ] && echo yes)" 'yes'
t_case 'a route choice with a missing set is refused'
SOA_SIGNIN_SET=ghost routes_set claude key >/dev/null 2>&1; assert_rc $? 1

t_case 'refusal text has no jargon'
case "$refusal" in *profile*|*config*|*env*|*path*|*token*) t_bad "$refusal" ;; *) t_ok ;; esac

t_finish
