#!/usr/bin/env bash
# Version number: VERSION and CHANGELOG.md in this repo agree (CI fails when
# only one is bumped), the number is read strictly, and --version shows it.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox

# check_pair VERSION_FILE CHANGELOG_FILE: 0 when both are valid and agree.
check_pair() {
    local -a v
    local section
    mapfile -t v <"$1" || return 1
    [ "${#v[@]}" -eq 1 ] && [[ "${v[0]}" =~ ^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$ ]] || return 1
    section="$(awk '
        /^## / {
            if (release) exit
            if (++headings == 1 && $0 == "## Unreleased") next
            release = 1
        }
        release
    ' "$2")" || return 1
    [[ "${section%%$'\n'*}" == "## ${v[0]}" ]] || return 1
    section="${section#*$'\n'}"
    [[ "${section%%$'\n'*}" =~ ^Released\ [0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || return 1
    grep -q '^- ' <<<"$section"
}

t_case 'VERSION is one valid line and the first release in CHANGELOG.md matches it'
check_pair "$SOA_ROOT/VERSION" "$SOA_ROOT/CHANGELOG.md" && t_ok || t_bad 'VERSION and CHANGELOG.md disagree'

t_case 'the check fails when VERSION is bumped without the changelog'
printf '9.9.9\n' >"$T_TMP/v"
check_pair "$T_TMP/v" "$SOA_ROOT/CHANGELOG.md" && t_bad 'accepted a mismatch' || t_ok

t_case 'the check fails when the changelog is bumped without VERSION'
{ printf '## 9.9.9\nReleased 2026-01-01\n- x\n\n'; cat "$SOA_ROOT/CHANGELOG.md"; } >"$T_TMP/c"
check_pair "$SOA_ROOT/VERSION" "$T_TMP/c" && t_bad 'accepted a mismatch' || t_ok

t_case 'one opening Unreleased section may precede the first release'
printf '## Unreleased\n\n## 0.1.0\nReleased 2026-01-01\n- latest\n' >"$T_TMP/c"
check_pair "$SOA_ROOT/VERSION" "$T_TMP/c" && t_ok || t_bad 'rejected Unreleased'
t_case 'an empty first release fails even with unreleased bullets and two older releases'
printf '## Unreleased\n- next\n\n## 0.1.0\nReleased 2026-01-01\n\n## 0.0.9\n- old\n\n## 0.0.8\n- older\n' >"$T_TMP/c"
check_pair "$SOA_ROOT/VERSION" "$T_TMP/c" && t_bad 'accepted an empty section' || t_ok

# A copy of the launcher with a chosen VERSION file.
mkdir -p "$T_TMP/copy"
cp -r "$SOA_ROOT/bin" "$SOA_ROOT/lib" "$SOA_ROOT/providers" "$SOA_ROOT/briefs" "$T_TMP/copy/"
ver_of() { "$T_TMP/copy/bin/soa" --version 2>&1; }

t_case '--version shows the number (no git: just the number)'
printf '0.1.0\n' >"$T_TMP/copy/VERSION"
assert_eq "$(ver_of)" 'son of anton 0.1.0'

t_case '--version in a git copy also shows the short id in brackets'
mkdir -p "$T_TMP/gitcopy"
cp -r "$T_TMP/copy/bin" "$T_TMP/copy/lib" "$T_TMP/copy/providers" "$T_TMP/copy/briefs" "$T_TMP/gitcopy/"
printf '0.1.0\n' >"$T_TMP/gitcopy/VERSION"
git -C "$T_TMP/gitcopy" init -q -b main && git -C "$T_TMP/gitcopy" add -A && git -C "$T_TMP/gitcopy" commit -q -m x
out="$("$T_TMP/gitcopy/bin/soa" --version 2>&1)"
[[ "$out" =~ ^son\ of\ anton\ 0\.1\.0\ \([0-9a-f]{7,}\)$ ]] && t_ok || t_bad "got: $out"

t_case 'this repo prints its own version number'
out="$("$SOA_ROOT/bin/soa" --version 2>&1)"
[[ "$out" == "son of anton $(cat "$SOA_ROOT/VERSION") "* ]] && t_ok || t_bad "got: $out"

bad_version() {
    t_case "a VERSION of $1 reads as unknown"
    printf '%b' "$2" >"$T_TMP/copy/VERSION"
    assert_eq "$(ver_of)" 'son of anton unknown'
}
bad_version 'two numbers' '0.1\n'
bad_version 'a leading v' 'v0.1.0\n'
bad_version 'a second line' '0.1.0\nextra\n'
bad_version 'a blank second line' '0.1.0\n\n'
bad_version 'a leading zero' '01.2.3\n'
bad_version 'a trailing space' '0.1.0 \n'
bad_version 'four numbers' '0.1.0.1\n'
bad_version 'a command' '$(id)\n'
bad_version 'nothing' ''
bad_version 'a very long line' "$(head -c 500 /dev/zero | tr '\0' '1')\\n"
rm -f "$T_TMP/copy/VERSION"
t_case 'a missing VERSION reads as unknown'
assert_eq "$(ver_of)" 'son of anton unknown'

t_case '--version is listed in --help'
assert_contains "$("$SOA_ROOT/bin/soa" --help)" '--version'

t_finish
