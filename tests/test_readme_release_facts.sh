#!/usr/bin/env bash
# README facts for the release line: the one-line install commands agree with
# the installers, and the update wording agrees with what the code says. Each
# check has a mutated-README case that must fail.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox

README="$(cat "$SOA_ROOT/README.md")"
BASE='https://raw.githubusercontent.com/dazrave/son-of-anton'

# The address the installers use, read from their own text.
sh_line="$(sed -n '4p' "$SOA_ROOT/install.sh")"
ps_base="$(sed -nE "s/^ *\[string\]\\\$RawBase = '([^']*)'.*/\1/p" "$SOA_ROOT/install-windows.ps1")"
sh_base="$(sed -nE 's#.*curl -fsSL (https://[^ ]*)/install\.sh.*#\1#p' <<<"$sh_line")"

t_case 'the two installers name the same release line'
assert_eq "$sh_base" "$ps_base"
assert_eq "$ps_base" "$BASE/stable"

# commands_agree TEXT: every raw address in TEXT is under the installers' line.
commands_agree() {
    local url n=0
    while IFS= read -r url; do
        n=$((n + 1))
        case "$url" in "$ps_base/install.sh"|"$ps_base/install-windows.ps1") ;; *) return 1 ;; esac
    done < <(grep -o "$BASE/[A-Za-z0-9._/-]*" <<<"$1")
    [ "$n" -ge 4 ]
}

t_case 'every one-line command in the README uses the installers'"'"' release line'
commands_agree "$README" && t_ok || t_bad 'a README command points somewhere else'
t_case 'drift: a README command that points at main fails the check'
commands_agree "${README/stable\/install.sh/main/install.sh}" && t_bad 'accepted main' || t_ok
t_case 'drift: a README command with a tag in the path fails the check'
commands_agree "${README/stable\/install-windows.ps1/v0.1.0/install-windows.ps1}" && t_bad 'accepted a tag' || t_ok

# wording_agrees TEXT: each phrase the README promises is one the code prints.
wording_agrees() {
    local phrase
    for phrase in 'Updated to 0.2.0.' "What's new:" 'You have version 0.1.0.' 'That is the newest version.'; do
        [[ "$1" == *"\`$phrase\`"* ]] || return 1
    done
    grep -q 'Updated to $new\.' "$SOA_ROOT/lib/self-update.sh" &&
        grep -q "What's new:" "$SOA_ROOT/lib/self-update.sh" &&
        grep -q 'You have version \$num\.' "$SOA_ROOT/lib/setup.sh" &&
        grep -q 'That is the newest version\.' "$SOA_ROOT/lib/setup.sh"
}
t_case 'the update wording in the README is what the code prints'
wording_agrees "$README" && t_ok || t_bad 'wording differs from the code'
t_case "drift: README without the What's new line fails the check"
wording_agrees "${README//What\'s new:/What changed:}" && t_bad 'accepted' || t_ok
t_case 'drift: README with other Update now wording fails the check'
wording_agrees "${README//That is the newest version./You are up to date.}" && t_bad 'accepted' || t_ok

t_case 'the README tells people where to see their version and shows the --version shape'
assert_contains "$README" 'soa --version'
assert_contains "$README" 'son of anton 0.1.0 (abc1234)'
t_case 'the --version example has the shape the code prints'
out="$(SOA_ROOT="$SOA_ROOT" bash -c 'source "$SOA_ROOT/lib/self-update.sh"; soa_version_line' 2>&1)"
[[ "$out" =~ ^son\ of\ anton\ [0-9.]+\ \([0-9a-f]+\)$ ]] && t_ok || t_bad "got: $out"

t_case 'the README has a short Versions note naming the steady line and the changelog'
assert_contains "$README" '**Versions.**'
assert_contains "$README" '`stable`'
assert_contains "$README" '`CHANGELOG.md`'

t_finish
