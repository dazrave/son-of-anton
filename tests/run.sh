#!/usr/bin/env bash
# Runs every check: syntax, shellcheck (when installed) and all test files.
# Usage: tests/run.sh [--keep] [--shard N/M] [--no-static] [--list] [test_name_pattern]
#   --keep       keep the run folder (all the soa-test.* folders) and print its path
#   --shard N/M  run only share N of M of the test files (static checks run in share 1)
#   --no-static  skip the syntax and shellcheck steps
#   --list       print the test files this run would use and stop
# Between test files the runner checks that nothing a test must never touch has
# changed (see tests/README.md, "What the guard checks").
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REAL_HOME="${HOME:-}"
pattern=''
keep=0
shard=''
static=1
list_only=0
while [ $# -gt 0 ]; do
    case "$1" in
        --keep) keep=1 ;;
        --no-static) static=0 ;;
        --list) list_only=1 ;;
        --shard)
            shift
            shard="${1:-}"
            ;;
        --shard=*) shard="${1#--shard=}" ;;
        -*) echo "unknown option: $1" >&2; exit 2 ;;
        *) pattern="$1" ;;
    esac
    shift
done

# ---- which test files (sorted, then split by size so the shares are even)
shard_n=1
shard_m=1
if [ -n "$shard" ]; then
    if ! [[ "$shard" =~ ^([0-9]+)/([0-9]+)$ ]]; then echo "bad --shard value [$shard], expected N/M" >&2; exit 2; fi
    shard_n="${BASH_REMATCH[1]}"
    shard_m="${BASH_REMATCH[2]}"
    if [ "$shard_m" -lt 1 ] || [ "$shard_n" -lt 1 ] || [ "$shard_n" -gt "$shard_m" ]; then echo "bad --shard value [$shard]" >&2; exit 2; fi
fi

# Every test file, the same on every machine: biggest first, each given to the
# share with the fewest lines so far (ties go to the lower share number).
shard_files() {
    local f lines i best
    local -a weight=()
    for ((i = 1; i <= shard_m; i++)); do weight[i]=0; done
    while read -r lines f; do
        best=1
        for ((i = 2; i <= shard_m; i++)); do [ "${weight[i]}" -lt "${weight[best]}" ] && best="$i"; done
        weight[best]=$((weight[best] + lines + 1))
        [ "$best" -eq "$shard_n" ] && printf '%s\n' "$f"
    done < <(
        find "$ROOT/tests" -maxdepth 1 -name 'test_*.sh' -type f | while IFS= read -r f; do
            printf '%08d %s\n' "$((99999999 - $(wc -l <"$f")))" "$f"
        done | LC_ALL=C sort | while read -r key f; do printf '%d %s\n' "$((99999999 - 10#$key))" "$f"; done
    ) | LC_ALL=C sort
}

if [ "$list_only" -eq 1 ]; then
    shard_files
    exit 0
fi

# ---- the run folder: every soa-test.* folder of every test file lands here
RUN_BASE="${TMPDIR:-/tmp}"
RUN_DIR="$(mktemp -d "$RUN_BASE/soa-run.XXXXXX")" || { echo 'cannot make the run folder' >&2; exit 2; }

remove_run_dir() {
    local d="${RUN_DIR:-}" real
    [ -n "$d" ] && [ -d "$d" ] && [ ! -L "$d" ] || return 0
    real="$(cd -P "$d" 2>/dev/null && pwd)" || return 0
    case "${real##*/}" in soa-run.*) ;; *) return 0 ;; esac
    [ "$real" != / ] && [ "$real" != "$REAL_HOME" ] || return 0
    chmod -R u+rwX -- "$real" 2>/dev/null
    rm -rf -- "$real"
}
finish_run_dir() {
    if [ "$keep" -eq 1 ]; then
        echo "== kept run folder: $RUN_DIR"
    else
        remove_run_dir
    fi
}
trap finish_run_dir EXIT
trap 'exit 130' INT
trap 'exit 129' HUP
trap 'exit 143' TERM
export TMPDIR="$RUN_DIR"
# With --keep the sandboxes stay too, so a failure can be looked at afterwards.
[ "$keep" -eq 1 ] && export SOA_TEST_KEEP=1

# ---- the guard: things no test may change, checked between test files.
# Every place can be moved with a variable so the guard itself can be tested
# against stand-ins. It only reads (find, stat, git with optional locks off).
GUARD_CHECKOUT="${SOA_GUARD_CHECKOUT:-$ROOT}"
GUARD_STUBS="${SOA_GUARD_STUBS:-$ROOT/tests/stubs}"
GUARD_HOME="${SOA_GUARD_HOME:-$REAL_HOME}"
GUARD_GITCONFIG="${SOA_GUARD_GITCONFIG:-$REAL_HOME/.gitconfig:${XDG_CONFIG_HOME:-$REAL_HOME/.config}/git/config}"
GUARD_DIR="$RUN_DIR/.guard"
mkdir -p "$GUARD_DIR"

guard_listing() { find "$@" -printf '%p %y %s %m %T@ %l\n' 2>/dev/null | LC_ALL=C sort; }

# One labelled piece of text per thing guarded, into the folder named by $1.
guard_take() {
    local out="$1" p
    mkdir -p "$out"
    if [ -e "$GUARD_CHECKOUT/.git" ]; then
        {
            GIT_OPTIONAL_LOCKS=0 git -C "$GUARD_CHECKOUT" status --porcelain -uall 2>/dev/null
            GIT_OPTIONAL_LOCKS=0 git -C "$GUARD_CHECKOUT" ls-files -s 2>/dev/null
            GIT_OPTIONAL_LOCKS=0 git -C "$GUARD_CHECKOUT" diff HEAD 2>/dev/null | cksum
        } >"$out/checkout"
    else
        guard_listing "$GUARD_CHECKOUT" -type f >"$out/checkout"
    fi
    {
        guard_listing "$GUARD_STUBS"
        find "$GUARD_STUBS" -type f -print0 2>/dev/null | LC_ALL=C sort -z | xargs -0 -r cat -- 2>/dev/null | cksum
    } >"$out/stubfolder"
    guard_listing "$GUARD_HOME/.config/son-of-anton" "$GUARD_HOME/.local/state/son-of-anton" \
        "$GUARD_HOME/.local/share/son-of-anton" "$GUARD_HOME/.cache/son-of-anton" >"$out/home-folders"
    guard_listing "$GUARD_HOME/.local/bin/soa" -maxdepth 0 >"$out/home-soa"
    guard_listing "$GUARD_HOME/.local/bin" -maxdepth 1 >"$out/home-local-bin"
    : >"$out/git-config"
    local IFS=:
    for p in $GUARD_GITCONFIG; do
        [ -n "$p" ] && find "$p" -maxdepth 0 -printf '%p %s %T@\n' 2>/dev/null >>"$out/git-config"
    done
}

guard_label() {
    case "$1" in
        checkout) echo 'the working checkout' ;;
        stubfolder) echo 'the checked-in tests/stubs folder' ;;
        home-folders) echo "the launcher's folders in the real home" ;;
        home-soa) echo 'the soa program in the real ~/.local/bin' ;;
        home-local-bin) echo 'the real ~/.local/bin folder' ;;
        git-config) echo 'the real global git config' ;;
        *) echo "$1" ;;
    esac
}

# guard_compare TESTNAME: report what changed since the last snapshot, then
# make the new state the snapshot (so one escape is reported once).
guard_compare() {
    local name="$1" f label bad=0
    guard_take "$GUARD_DIR/now"
    for f in "$GUARD_DIR/before"/*; do
        label="${f##*/}"
        if ! cmp -s "$f" "$GUARD_DIR/now/$label"; then
            bad=1
            echo "FAIL guard: $name changed $(guard_label "$label"):"
            diff "$f" "$GUARD_DIR/now/$label" | head -6 | sed 's/^/    /'
        fi
    done
    rm -rf -- "${GUARD_DIR:?}/before"
    mv -- "$GUARD_DIR/now" "$GUARD_DIR/before"
    return "$bad"
}

failed=0

if [ "$static" -eq 1 ] && [ "$shard_n" -eq 1 ]; then
    shell_files() {
        printf '%s\n' "$ROOT/bin/soa"
        local f
        for f in "$ROOT"/*.sh "$ROOT"/linux/*.sh "$ROOT"/windows/*.sh; do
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
fi

echo '== tests'
total_pass=0
total_fail=0
guard_take "$GUARD_DIR/before"
while IFS= read -r t; do
    [ -n "$t" ] || continue
    [ -n "$pattern" ] && [[ "$t" != *"$pattern"* ]] && continue
    out="$(bash "$t" 2>&1 </dev/null)"
    rc=$?
    printf '%s\n' "$out" | grep -av '^ok ' || true
    p="$(printf '%s\n' "$out" | grep -ac '^ok ')"
    f="$(printf '%s\n' "$out" | grep -ac '^FAIL ')"
    total_pass=$((total_pass + p))
    total_fail=$((total_fail + f))
    [ "$rc" -ne 0 ] && [ "$f" -eq 0 ] && { echo "  $(basename "$t") exited with $rc"; total_fail=$((total_fail + 1)); }
    gout="$(guard_compare "$(basename "$t")")" || { printf '%s\n' "$gout"; total_fail=$((total_fail + 1)); }
done < <(shard_files)
echo "== total: $total_pass passed, $total_fail failed"
[ "$total_fail" -eq 0 ] && [ "$failed" -eq 0 ]
