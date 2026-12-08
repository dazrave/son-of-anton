#!/usr/bin/env bash
# tests/run.sh also checks top-level *.sh, linux/*.sh and windows/*.sh.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
real_sc="$(command -v shellcheck || true)"
[ -n "$real_sc" ] || { [ -x "$HOME/.local/bin/shellcheck" ] && real_sc="$HOME/.local/bin/shellcheck"; }
t_sandbox
[ -z "$real_sc" ] || ln -s "$real_sc" "$T_TMP/bin/shellcheck"

copy="$T_TMP/repo"
mkdir -p "$copy"
(cd "$SOA_ROOT" && tar --exclude=.git -cf - .) | tar -xf - -C "$copy"
# A pattern nothing matches: only the syntax and shellcheck steps run.
check() { (cd "$copy" && bash tests/run.sh no-such-test 2>&1); }

t_case 'runner: passes when there are no extra script folders'
check >/dev/null; assert_rc $? 0

printf 'echo "unterminated\n' >"$copy/install.sh"
t_case 'runner: a broken top-level script fails the run'
out="$(check)"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" "install.sh" || t_bad "rc $rc"
rm -f "$copy/install.sh"

mkdir -p "$copy/linux" "$copy/windows"
printf 'if then\n' >"$copy/linux/setup.sh"
t_case 'runner: a broken linux script fails the run'
out="$(check)"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" "linux/setup.sh" || t_bad "rc $rc"
rm -f "$copy/linux/setup.sh"

printf 'if then\n' >"$copy/windows/setup.sh"
t_case 'runner: a broken windows script fails the run'
out="$(check)"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" "windows/setup.sh" || t_bad "rc $rc"
rm -f "$copy/windows/setup.sh"

printf 'x=$(echo hi)\necho $x\n' >"$copy/linux/warn.sh"
t_case 'runner: a shellcheck warning in a linux script fails the run'
check >/dev/null; rc=$?
{ [ -z "$real_sc" ] || [ "$rc" -ne 0 ]; } && t_ok || t_bad 'passed'

t_finish
