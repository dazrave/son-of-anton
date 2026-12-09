#!/usr/bin/env bash
# Shared set-up for the release tests: a seed copy of the launcher, a local
# bare repository standing in for GitHub, and helpers to publish versions.
# Sourced by tests/test_release_*.sh after helpers.sh and t_sandbox.

# rw_make_seed DIR: DIR holds a git copy of the launcher on "main".
rw_make_seed() {
    local seed="$1"
    mkdir -p "$seed"
    cp -r "$SOA_ROOT/bin" "$SOA_ROOT/lib" "$SOA_ROOT/providers" "$SOA_ROOT/briefs" "$SOA_ROOT/VERSION" "$SOA_ROOT/CHANGELOG.md" "$seed/"
    git -C "$seed" init -q -b main
    git -C "$seed" add -A && git -C "$seed" commit -q -m 'first'
}

# rw_release SEED VERSION BULLET...: a commit on the seed's current branch
# that sets VERSION and adds a changelog section (newest first).
rw_release() {
    local seed="$1" ver="$2" b
    shift 2
    printf '%s\n' "$ver" >"$seed/VERSION"
    {
        printf '# What'"'"'s new\n\n## %s\nReleased 2026-12-09\n' "$ver"
        for b in "$@"; do printf '%s\n' "$b"; done
        printf '\n'
        sed -n '/^## /,$p' "$seed/CHANGELOG.md"
    } >"$seed/CHANGELOG.new"
    mv "$seed/CHANGELOG.new" "$seed/CHANGELOG.md"
    git -C "$seed" add -A && git -C "$seed" commit -q -m "version $ver"
}

# rw_launch INSTALLED [ARGS]: start the launcher once, feeding "0" (close).
rw_launch() {
    local dir="$1" cfg
    shift
    # These tests are about updating, not first-time setup: mark it done, as it
    # is for anyone who has used the launcher before (an input that ends mid-wizard
    # leaves setup undone, so it would otherwise run again at every launch).
    cfg="${SOA_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/son-of-anton}/config"
    mkdir -p "$(dirname "$cfg")"
    grep -q '^SETUP_DONE=' "$cfg" 2>/dev/null || printf 'SETUP_DONE=yes\n' >>"$cfg"
    T_OUT="$(printf '0' | timeout 30 "$dir/bin/soa" "$@" 2>&1)"
    T_RC=$?
}
