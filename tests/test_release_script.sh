#!/usr/bin/env bash
# scripts/release.sh against local bare repositories: every refusal of
# --check, and --go (typed confirmation, fast-forward only, never forces).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox

REL="$SOA_ROOT/scripts/release.sh"
origin="$T_TMP/origin.git"
work="$T_TMP/work"

# A fresh world: origin with main at 0.1.0 (nothing released yet), a clone.
new_world() {
    rm -rf "$origin" "$work" "$T_TMP/seed"
    mkdir -p "$T_TMP/seed/scripts"
    printf '0.1.0\n' >"$T_TMP/seed/VERSION"
    printf '# What is new\n\n## 0.1.0\nReleased 2026-12-08\n- first\n' >"$T_TMP/seed/CHANGELOG.md"
    cp "$REL" "$T_TMP/seed/scripts/release.sh"
    git -C "$T_TMP/seed" init -q -b main && git -C "$T_TMP/seed" add -A && git -C "$T_TMP/seed" commit -q -m first
    git clone -q --bare "$T_TMP/seed" "$origin"
    git clone -q "$origin" "$work"
}
bump() { # VERSION [bullet]
    printf '%s\n' "$1" >"$work/VERSION"
    { printf '# What is new\n\n## %s\nReleased 2026-12-09\n%s\n\n' "$1" "${2:-- more}"; sed -n '/^## /,$p' "$work/CHANGELOG.md"; } >"$work/c.new" && mv "$work/c.new" "$work/CHANGELOG.md"
    git -C "$work" add -A && git -C "$work" commit -q -m "v$1" && git -C "$work" push -q origin main
}
rel() { # ARGS: runs the script in the work copy, typed text from TYPED
    T_OUT="$(cd "$work" && printf '%s\n' "${TYPED:-}" | SOA_RELEASE_TEST_ALLOW_PIPE="${PIPE_OK-yes}" bash scripts/release.sh "$@" 2>&1)"
    T_RC=$?
}
refused() { # NAME TEXT
    t_case "--check refuses: $1"
    rel --check
    assert_rc "$T_RC" 1
    assert_contains "$T_OUT" "Refused: $2"
}

new_world
t_case '--check passes on a clean main level with origin and a good changelog'
rel --check
assert_rc "$T_RC" 0
assert_contains "$T_OUT" 'Ready to release 0.1.0'

t_case 'no option does nothing and says how to use it'
rel
assert_rc "$T_RC" 2
assert_contains "$T_OUT" 'Usage'

t_case 'an unknown option does nothing'
rel --nope
assert_rc "$T_RC" 2

new_world; printf 'x\n' >>"$work/VERSION"
refused 'changes that are not committed' 'the folder has changes'
new_world; : >"$work/untracked.txt"
refused 'an untracked file' 'the folder has changes'
new_world; git -C "$work" checkout -q -b side
refused 'not on main' "you are not on main (you are on 'side')"
new_world; printf 'x\n' >"$work/f"; git -C "$work" add f; git -C "$work" commit -q -m local
refused 'ahead of origin/main' 'main is not level with origin/main'
new_world
git clone -q "$origin" "$T_TMP/other"; printf 'x\n' >"$T_TMP/other/f"; git -C "$T_TMP/other" add f; git -C "$T_TMP/other" commit -q -m remote; git -C "$T_TMP/other" push -q origin main; rm -rf "$T_TMP/other"
refused 'behind origin/main' 'main is not level with origin/main'
for v in '0.1' 'v0.1.0' '0.1.0 ' '01.0.0'; do
    new_world; printf '%s\n' "$v" >"$work/VERSION"; git -C "$work" commit -qam bad; git -C "$work" push -q origin main
    refused "VERSION of '$v'" 'VERSION must be one line of three numbers'
done
new_world; printf '0.1.0\nmore\n' >"$work/VERSION"; git -C "$work" commit -qam bad; git -C "$work" push -q origin main
refused 'VERSION with a second line' 'VERSION must be one line'
new_world; git -C "$work" rm -q VERSION; git -C "$work" commit -qm gone; git -C "$work" push -q origin main
refused 'no VERSION file' 'there is no VERSION file'
new_world; git -C "$work" tag v0.1.0 && git -C "$work" push -q origin v0.1.0
refused 'VERSION equal to the newest tag' 'VERSION 0.1.0 is not newer than the last release 0.1.0'
new_world; bump 0.2.0; git -C "$work" tag v0.3.0; git -C "$work" push -q origin v0.3.0
refused 'VERSION older than the newest tag on the origin' 'VERSION 0.2.0 is not newer than the last release 0.3.0'
new_world; git -C "$work" tag v0.10.0   # a local tag only; 0.2.0 < 0.10.0 numerically, not as text
bump 0.2.0
refused 'VERSION older than a local tag (compared as numbers)' 'VERSION 0.2.0 is not newer than the last release 0.10.0'
new_world; git -C "$work" tag not-a-version; git -C "$work" tag v1.2; git -C "$work" tag v0.1.0-rc1
t_case '--check ignores tags that are not plain vX.Y.Z'
rel --check
assert_rc "$T_RC" 0
new_world; printf '# What is new\n\n## 0.0.9\nReleased 2026-01-01\n- old\n' >"$work/CHANGELOG.md"; git -C "$work" commit -qam c; git -C "$work" push -q origin main
refused 'CHANGELOG has no section for this version' "CHANGELOG.md has no '## 0.1.0' section"
new_world; printf '# What is new\n\n## 0.1.0\nReleased 2026-01-01\n\n## 0.0.9\n- old\n' >"$work/CHANGELOG.md"; git -C "$work" commit -qam c; git -C "$work" push -q origin main
refused 'the version section has no bullet' "CHANGELOG.md has no '## 0.1.0' section"
new_world; git -C "$work" rm -q CHANGELOG.md; git -C "$work" commit -qm gone; git -C "$work" push -q origin main
refused 'no CHANGELOG file' 'there is no CHANGELOG.md'
# stable holds something this commit does not
new_world
git clone -q "$origin" "$T_TMP/other"; git -C "$T_TMP/other" checkout -q -b stable; printf 'x\n' >"$T_TMP/other/f"; git -C "$T_TMP/other" add f; git -C "$T_TMP/other" commit -q -m diverged; git -C "$T_TMP/other" push -q origin stable; rm -rf "$T_TMP/other"
bump 0.2.0
refused 'stable is not an ancestor' 'stable has something this commit does not'

t_case '--check passes when stable is an ancestor'
new_world; git -C "$work" push -q origin main:stable; bump 0.2.0
rel --check
assert_rc "$T_RC" 0

# ---- --go
t_case '--go with the wrong typed words changes nothing'
new_world; bump 0.2.0
before="$(git -C "$origin" for-each-ref | md5sum)"
TYPED='yes' rel --go
assert_rc "$T_RC" 1
assert_contains "$T_OUT" 'Not confirmed. Nothing was changed.'
assert_eq "$(git -C "$origin" for-each-ref | md5sum)" "$before"

t_case '--go with no typed words (end of input) changes nothing'
T_OUT="$(cd "$work" && SOA_RELEASE_TEST_ALLOW_PIPE=yes bash scripts/release.sh --go </dev/null 2>&1)"
assert_contains "$T_OUT" 'Nothing was changed'
assert_eq "$(git -C "$origin" for-each-ref | md5sum)" "$before"

t_case '--go refuses input that is not typed at a terminal, even with the right words'
before="$(git -C "$origin" for-each-ref | md5sum)"
PIPE_OK='' TYPED='release 0.2.0' rel --go
assert_rc "$T_RC" 1
assert_contains "$T_OUT" 'typed at a terminal'
assert_eq "$(git -C "$origin" for-each-ref | md5sum)" "$before"

t_case '--go does not even ask when the check fails'
git -C "$work" tag v0.9.0; git -C "$work" push -q origin v0.9.0
TYPED='release 0.2.0' rel --go
assert_rc "$T_RC" 1
assert_not_contains "$T_OUT" 'Type "release'

t_case '--go with the typed words publishes stable and the tag'
new_world; bump 0.2.0
TYPED='release 0.2.0' rel --go
assert_rc "$T_RC" 0
assert_eq "$(git -C "$origin" rev-parse refs/heads/stable)|$(git -C "$origin" rev-parse refs/tags/v0.2.0)" "$(git -C "$work" rev-parse HEAD)|$(git -C "$work" rev-parse HEAD)"

t_case 'the next release moves stable forward by fast-forward'
bump 0.3.0
TYPED='release 0.3.0' rel --go
assert_rc "$T_RC" 0
assert_eq "$(git -C "$origin" rev-parse refs/heads/stable)" "$(git -C "$work" rev-parse HEAD)"

t_case 'a second --go for the same version is refused'
TYPED='release 0.3.0' rel --go
assert_rc "$T_RC" 1
assert_contains "$T_OUT" 'is not newer than the last release 0.3.0'

t_case '--go never forces: a stable that moved on is refused and left alone'
new_world; git -C "$work" push -q origin main:stable; bump 0.2.0
git clone -q "$origin" "$T_TMP/other"; git -C "$T_TMP/other" checkout -q stable; printf 'y\n' >"$T_TMP/other/g"; git -C "$T_TMP/other" add g; git -C "$T_TMP/other" commit -q -m ahead; git -C "$T_TMP/other" push -q origin stable; rm -rf "$T_TMP/other"
before="$(git -C "$origin" rev-parse refs/heads/stable)"
TYPED='release 0.2.0' rel --go
assert_rc "$T_RC" 1
assert_eq "$(git -C "$origin" rev-parse refs/heads/stable)" "$before"
t_case 'and no tag was made on the origin'
assert_eq "$(git -C "$origin" tag -l)" ''

t_case 'the script has no force, delete or rewrite in it'
if grep -Eq -- '--force|--delete|push +-f|push +-d|\+refs/|--mirror|reset --hard|rebase|filter-branch|tag +-d|branch +-D' "$REL"; then t_bad 'found a forbidden word'; else t_ok; fi

t_case 'nothing in the script pushes except the one atomic push'
assert_eq "$(grep -c 'git push' "$REL")" '1'

t_case 'the installer and the self-check do not look at scripts/'
assert_eq "$(grep -c 'scripts' "$SOA_ROOT/lib/selftest.sh" "$SOA_ROOT/install.sh" | tr '\n' ' ')" "$SOA_ROOT/lib/selftest.sh:0 $SOA_ROOT/install.sh:0 "

t_finish
