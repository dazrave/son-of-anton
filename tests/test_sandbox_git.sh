#!/usr/bin/env bash
# The sandbox keeps git away from any repository or config the machine running
# the tests has set up: a child process that starts with git's redirecting
# variables pointing at a decoy repository (inside this test's own folder) does
# a test-style add and commit after t_sandbox, and the decoy is not touched.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"
t_sandbox

decoy="$T_TMP/decoy"
git init -q "$decoy" 2>/dev/null
printf 'one\n' >"$decoy/a.txt"
git -C "$decoy" add a.txt
git -C "$decoy" -c user.name=t -c user.email=t@example.invalid commit -qm first
decoy_state() { (cd "$decoy" && find . -type f -exec cksum {} + | sort; find . | sort); }
before="$(decoy_state)"
printf '[user]\n\tname = decoy\n' >"$decoy/decoy-config"

child_out="$(env GIT_DIR="$decoy/.git" GIT_WORK_TREE="$decoy" GIT_INDEX_FILE="$decoy/.git/index" \
    GIT_OBJECT_DIRECTORY="$decoy/.git/objects" GIT_COMMON_DIR="$decoy/.git" GIT_NAMESPACE=decoy \
    GIT_CONFIG_GLOBAL="$decoy/decoy-config" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=decoy \
    TMPDIR="$T_TMP/tmp" bash -c '
    source "$SOA_ROOT/tests/helpers.sh"; t_sandbox
    mkdir -p "$T_TMP/work" && cd "$T_TMP/work" || exit 1
    git init -q && printf "x\n" >f && git add f && git commit -qm child
    echo "CHILD-COMMITS=$(git rev-list --count HEAD)"
    echo "CHILD-TOP=$(git rev-parse --show-toplevel)"
    echo "CHILD-GLOBAL=$GIT_CONFIG_GLOBAL"
    t_cleanup' 2>&1)"

t_case 'the child made its own commit in its own sandbox repository'
assert_contains "$child_out" 'CHILD-COMMITS=1'
t_case 'the child repository is under the child sandbox, not the decoy'
assert_not_contains "$child_out" "CHILD-TOP=$decoy"
t_case 'the child git config file is a sandbox file, not the inherited one'
assert_not_contains "$child_out" "CHILD-GLOBAL=$decoy"
t_case 'the decoy repository is byte for byte untouched (files, checksums, index, objects)'
rm -f "$decoy/decoy-config"
assert_eq "$(decoy_state)" "$before"
t_case 'the decoy still has exactly its one first commit'
assert_eq "$(git -C "$decoy" rev-list --count HEAD)" 1

t_finish
