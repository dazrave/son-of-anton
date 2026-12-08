#!/usr/bin/env bash
# For the maintainer only (not part of what people run). Publishes a version.
#
#   scripts/release.sh --check   look only: can this commit be released?
#   scripts/release.sh --go      check, ask you to type the version, then
#                                push this commit to "stable" and tag it
#
# It never forces, never deletes and never rewrites anything. Without --check
# or --go it does nothing. The remote is "origin".
set -o pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)" || exit 1
cd "$ROOT" || exit 1
REMOTE=origin
VER_RE='^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$'
VERSION_NOW=''

refuse() { printf 'Refused: %s\n' "$1" >&2; return 1; }

# True when version $1 is newer than version $2.
ver_gt() {
    local -a a b
    local i
    IFS=. read -r -a a <<<"$1"
    IFS=. read -r -a b <<<"$2"
    for i in 0 1 2; do
        [ "$((10#${a[i]}))" -gt "$((10#${b[i]}))" ] && return 0
        [ "$((10#${a[i]}))" -lt "$((10#${b[i]}))" ] && return 1
    done
    return 1
}

# The newest vX.Y.Z tag, here or on the remote; empty when there is none.
newest_tag_version() {
    local name v best=''
    while IFS= read -r name; do
        name="${name#refs/tags/}"
        name="${name%^\{\}}"
        [[ "$name" == v* ]] || continue
        v="${name#v}"
        [[ "$v" =~ $VER_RE ]] || continue
        if [ -z "$best" ] || ver_gt "$v" "$best"; then best="$v"; fi
    done < <({ git for-each-ref --format='%(refname)' 'refs/tags/v*'; git ls-remote --tags "$REMOTE" 'v*' 2>/dev/null | cut -f2; })
    printf '%s\n' "$best"
}

check_tree() {
    [ -z "$(git status --porcelain 2>/dev/null)" ] || refuse 'the folder has changes that are not committed.'
}

check_main() {
    local branch head up
    branch="$(git symbolic-ref --short -q HEAD)" || branch=''
    [ "$branch" = main ] || { refuse "you are not on main (you are on '${branch:-nothing}')."; return 1; }
    git fetch --quiet "$REMOTE" 'refs/heads/main:refs/remotes/origin/main' 2>/dev/null || { refuse 'could not read main from origin.'; return 1; }
    head="$(git rev-parse HEAD)"
    up="$(git rev-parse --verify --quiet 'refs/remotes/origin/main^{commit}')" || { refuse 'origin has no main.'; return 1; }
    [ "$head" = "$up" ] || refuse 'main is not level with origin/main. Push or pull first.'
}

check_version() {
    local -a lines
    local newest
    [ -f VERSION ] || { refuse 'there is no VERSION file.'; return 1; }
    mapfile -t lines < <(head -c 64 VERSION)
    if [ "${#lines[@]}" -ne 1 ] || ! [[ "${lines[0]}" =~ $VER_RE ]]; then
        refuse 'VERSION must be one line of three numbers, like 0.2.0.'; return 1
    fi
    VERSION_NOW="${lines[0]}"
    newest="$(newest_tag_version)"
    if [ -n "$newest" ] && ! ver_gt "$VERSION_NOW" "$newest"; then
        refuse "VERSION $VERSION_NOW is not newer than the last release $newest."; return 1
    fi
}

check_changelog() {
    local line in=0 bullets=0
    [ -f CHANGELOG.md ] || { refuse 'there is no CHANGELOG.md.'; return 1; }
    while IFS= read -r line || [ -n "$line" ]; do
        if [[ "$line" == '## '* ]]; then
            if [ "$line" = "## $VERSION_NOW" ]; then in=1; else in=0; fi
            continue
        fi
        [ "$in" = 1 ] && [[ "$line" == '- '* ]] && bullets=$((bullets + 1))
    done < <(head -c 200000 CHANGELOG.md)
    [ "$bullets" -gt 0 ] || refuse "CHANGELOG.md has no '## $VERSION_NOW' section with at least one '- ' line."
}

check_stable() {
    if git ls-remote --exit-code --heads "$REMOTE" stable >/dev/null 2>&1; then
        git fetch --quiet "$REMOTE" 'refs/heads/stable:refs/remotes/origin/stable' 2>/dev/null || { refuse 'could not read stable from origin.'; return 1; }
        git merge-base --is-ancestor 'refs/remotes/origin/stable' HEAD 2>/dev/null ||
            refuse 'stable has something this commit does not. It can only move forward.'
    fi
}

run_checks() {
    check_tree && check_main && check_version && check_changelog && check_stable || return 1
    printf 'Ready to release %s (commit %s).\n' "$VERSION_NOW" "$(git rev-parse --short HEAD)"
}

go() {
    local typed
    run_checks || return 1
    # The words are typed by a person at a terminal. Piped input is refused.
    # SOA_RELEASE_TEST_ALLOW_PIPE=yes exists only so the tests can drive it.
    if [ ! -t 0 ] && [ "${SOA_RELEASE_TEST_ALLOW_PIPE:-}" != yes ]; then
        refuse 'the confirmation must be typed at a terminal, not piped in. Nothing was changed.'
        return 1
    fi
    printf 'This will publish version %s to stable and tag it v%s.\n' "$VERSION_NOW" "$VERSION_NOW"
    printf 'Type "release %s" to go ahead: ' "$VERSION_NOW"
    IFS= read -r typed || typed=''
    [ "$typed" = "release $VERSION_NOW" ] || { printf '\nNot confirmed. Nothing was changed.\n' >&2; return 1; }
    # A plain push: the remote refuses it unless stable only moves forward,
    # and refuses a tag that already exists. Both go together or neither does.
    git push --atomic "$REMOTE" "HEAD:refs/heads/stable" "HEAD:refs/tags/v$VERSION_NOW" || { refuse 'the push was not accepted. Nothing was forced.'; return 1; }
    git tag "v$VERSION_NOW" HEAD >/dev/null 2>&1 || true
    printf 'Released %s.\n' "$VERSION_NOW"
}

case "${1:-}" in
    --check) [ $# -eq 1 ] || { echo 'Usage: scripts/release.sh --check | --go' >&2; exit 2; }; run_checks ;;
    --go) [ $# -eq 1 ] || { echo 'Usage: scripts/release.sh --check | --go' >&2; exit 2; }; go ;;
    *) echo 'Usage: scripts/release.sh --check | --go' >&2; exit 2 ;;
esac
