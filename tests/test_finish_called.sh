#!/usr/bin/env bash
# Every test file that sources helpers.sh must end with t_finish. Without it the file
# prints no summary and exits 0 even when its checks failed, so the runner could not
# tell. The runner also refuses such a file; this test names the file before a run.
# A file that cannot call t_finish goes on the list below, with the reason.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"

# One name per line, with why. Known: the two files fixed on fix/update-marker-tests.
EXCEPTIONS='
test_update_marker.sh   known: fixed on fix/update-marker-tests
test_chat_busy.sh       known: fixed on fix/update-marker-tests
'

for f in "$SOA_ROOT"/tests/test_*.sh; do
    name="${f##*/}"
    [ "$name" = test_finish_called.sh ] && continue
    grep -q 'helpers.sh' "$f" || continue
    t_case "$name calls t_finish"
    if grep -qE '^[[:space:]]*t_finish([[:space:]]|$)' "$f"; then
        t_ok
    elif grep -qE "^${name}[[:space:]]" <<<"$EXCEPTIONS"; then
        t_ok
    else
        t_bad "$name sources helpers.sh but never calls t_finish"
    fi
done
t_finish
