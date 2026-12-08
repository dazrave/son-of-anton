#!/usr/bin/env bash
# Runs every check: syntax, shellcheck (when installed) and all test files.
# Usage: tests/run.sh [test_name_pattern]
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
pattern="${1:-}"
failed=0

shell_files() {
    printf '%s\n' "$ROOT/bin/soa"
    local f
    for f in "$ROOT"/*.sh "$ROOT"/scripts/*.sh "$ROOT"/linux/*.sh "$ROOT"/windows/*.sh; do
        [ -f "$f" ] && printf '%s\n' "$f"
    done
    find "$ROOT/lib" "$ROOT/providers" "$ROOT/tests" -name '*.sh' -type f | sort
    find "$ROOT/tests/stubs" -type f | sort
}

echo '== syntax (bash -n)'
while IFS= read -r f; do
    bash -n "$f" || { echo "syntax error: $f"; failed=1; }
done < <(shell_files)

SHELLCHECK="$(command -v shellcheck || true)"
[ -z "$SHELLCHECK" ] && [ -x "$HOME/.local/bin/shellcheck" ] && SHELLCHECK="$HOME/.local/bin/shellcheck"
if [ -n "$SHELLCHECK" ]; then
    echo '== shellcheck'
    mapfile -t files < <(shell_files)
    (cd "$ROOT" && "$SHELLCHECK" -x -s bash "${files[@]}") || failed=1
else
    echo '== shellcheck not installed; skipped'
fi

echo '== tests'
total_pass=0
total_fail=0
for t in "$ROOT"/tests/test_*.sh; do
    [ -n "$pattern" ] && [[ "$t" != *"$pattern"* ]] && continue
    out="$(bash "$t" 2>&1 </dev/null)"
    rc=$?
    printf '%s\n' "$out" | grep -av '^ok ' || true
    p="$(printf '%s\n' "$out" | grep -ac '^ok ')"
    f="$(printf '%s\n' "$out" | grep -ac '^FAIL ')"
    total_pass=$((total_pass + p))
    total_fail=$((total_fail + f))
    [ "$rc" -ne 0 ] && [ "$f" -eq 0 ] && { echo "  $(basename "$t") exited with $rc"; total_fail=$((total_fail + 1)); }
done
echo "== total: $total_pass passed, $total_fail failed"
[ "$total_fail" -eq 0 ] && [ "$failed" -eq 0 ]
