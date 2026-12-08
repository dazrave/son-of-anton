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

# Seconds the slow files take on a quiet machine (from a full run; "took N s"
# lines show new ones). They weigh more than their line count suggests.
declare -A SLOW_SECONDS=(
    [test_install.sh]=397 [test_runner.sh]=333 [test_brain_save.sh]=132 [test_brain_update.sh]=71
    [test_github.sh]=38 [test_state.sh]=35 [test_msg_cmd.sh]=33 [test_name_screens.sh]=25
    [test_name_briefs.sh]=20 [test_integration_installer.sh]=20
)

# Every test file, the same on every machine: heaviest first (lines plus 12
# per known second), each given to the share with the least weight so far
# (ties go to the lower share number).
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
            printf '%08d %s\n' "$((99999999 - $(wc -l <"$f") - 12 * ${SLOW_SECONDS[${f##*/}]:-0}))" "$f"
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
# What the run folder was when it was made: physical parent, name and identity.
RUN_PARENT="$(cd -P -- "$RUN_DIR/.." && pwd -P)" || exit 2
RUN_NAME="${RUN_DIR##*/}"
RUN_ID="$(stat -c %d:%i -- "$RUN_DIR")" || exit 2

# Remove the run folder only if it is still the one that was made: not a link,
# the same device and inode, found by its relative name from inside its
# recorded physical parent (never by a freshly resolved absolute path).
remove_run_dir() {
    [ -n "${RUN_NAME:-}" ] || return 0
    case "$RUN_NAME" in soa-run.*) ;; *) return 0 ;; esac
    (
        cd -P -- "$RUN_PARENT" 2>/dev/null && [ "$(pwd -P)" = "$RUN_PARENT" ] || { echo "run folder not removed (its parent changed): $RUN_PARENT/$RUN_NAME" >&2; exit 0; }
        [ -e "./$RUN_NAME" ] || [ -L "./$RUN_NAME" ] || exit 0
        if [ -L "./$RUN_NAME" ] || [ "$(stat -c %d:%i -- "./$RUN_NAME" 2>/dev/null)" != "$RUN_ID" ]; then
            echo "run folder not removed (it is no longer the folder that was made): $RUN_PARENT/$RUN_NAME" >&2
            exit 0
        fi
        # Folders only (never through a link), so the removal can get in; one file system.
        find "./$RUN_NAME" -xdev -type d -exec chmod u+rwx -- {} \; 2>/dev/null
        rm -rf --one-file-system -- "./$RUN_NAME"
    )
}
# run_dir_intact: the run folder is still the one that was made (not a link,
# same identity, and its parent still resolves to the recorded path). Checked
# before every write the guard makes into it.
run_dir_intact() {
    (
        cd -P -- "$RUN_PARENT" 2>/dev/null && [ "$(pwd -P)" = "$RUN_PARENT" ] &&
            [ ! -L "./$RUN_NAME" ] && [ "$(stat -c %d:%i -- "./$RUN_NAME" 2>/dev/null)" = "$RUN_ID" ]
    )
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
# against stand-ins. The values are read once, here, by this process: a test
# file runs in its own process and cannot change them. The guard only reads
# (find, stat, cksum, git with optional locks off).
readonly GUARD_CHECKOUT="${SOA_GUARD_CHECKOUT:-$ROOT}"
readonly GUARD_STUBS="${SOA_GUARD_STUBS:-$ROOT/tests/stubs}"
readonly GUARD_HOME="${SOA_GUARD_HOME:-$REAL_HOME}"
readonly GUARD_GITCONFIG="${SOA_GUARD_GITCONFIG:-$REAL_HOME/.gitconfig:${XDG_CONFIG_HOME:-$REAL_HOME/.config}/git/config}"
GUARD_DIR="$RUN_DIR/.guard"
mkdir -p "$GUARD_DIR"
# More untracked files than this: hash their names, sizes and times, not contents.
GUARD_UNTRACKED_MAX="${SOA_GUARD_UNTRACKED_MAX:-3000}"

# Every git call of the guard goes through here: nothing from the caller's
# environment can point it at another repository or another config.
guard_git() {
    env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES \
        -u GIT_COMMON_DIR -u GIT_NAMESPACE -u GIT_CEILING_DIRECTORIES -u GIT_CONFIG -u GIT_CONFIG_SYSTEM \
        -u GIT_CONFIG_PARAMETERS -u GIT_PREFIX -u GIT_INDEX_VERSION -u GIT_REPLACE_REF_BASE -u GIT_QUARANTINE_PATH \
        -u GIT_CONFIG_COUNT GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_OPTIONAL_LOCKS=0 \
        git -C "$GUARD_CHECKOUT" "$@"
}

# A regular file's content is hashed up to this size; above it only its size,
# mode and time are recorded (and the record says so).
GUARD_HASH_MAX=67108864
GUARD_WHY=''

# guard_file_facts PATH: type, size, mode, time (to the nanosecond) of what PATH
# resolves to, and its content hash when it is a regular file within the limit.
guard_file_facts() {
    local p="$1" size
    if [ ! -e "$p" ]; then printf 'dangling %s\n' "$p"; return 0; fi
    stat -L -c 'target %n %F %s %a %y' -- "$p" || return 1
    if [ -f "$p" ]; then
        size="$(stat -L -c %s -- "$p")" || return 1
        if [ "$size" -le "$GUARD_HASH_MAX" ]; then
            printf 'content %s ' "$p"; cksum <"$p" || return 1
        else
            printf 'content %s not hashed (%s bytes is over the limit)\n' "$p" "$size"
        fi
    fi
}

# guard_place_one PATH [DEPTH-ARGS...]: one place, see guard_place. Returns 1
# when any command failed.
guard_place_one() {
    local p="$1" l
    shift
    find "$p" -maxdepth 0 -printf 'self %p %y %l\n' || return 1
    find -H "$p" "$@" -printf '%p %y %s %m %T@ %l\n' | LC_ALL=C sort || return 1
    if [ -L "$p" ]; then guard_file_facts "$p" || return 1; fi
    find -H "$p" "$@" -type l -print0 >"$GUARD_DIR/links.tmp" || return 1
    LC_ALL=C sort -z "$GUARD_DIR/links.tmp" >"$GUARD_DIR/links.sorted" || return 1
    while IFS= read -r -d '' l; do guard_file_facts "$l" || return 1; done <"$GUARD_DIR/links.sorted"
    if [ -f "$p" ] && [ ! -L "$p" ]; then guard_file_facts "$p" || return 1; fi
    return 0
}

# guard_place [-maxdepth N] PATH...: for each place, the entry itself (a link
# is recorded as a link), what it points at (guard_file_facts), and the tree
# at its resolved location (command-line links followed; every link inside it
# shown with its target's facts). A place that does not exist is recorded as
# absent; any other failure to look returns 1 and sets GUARD_WHY to the place.
guard_place() {
    local depth=() p rc=0
    if [ "${1:-}" = -maxdepth ]; then depth=(-maxdepth "$2"); shift 2; fi
    for p in "$@"; do
        if [ ! -e "$p" ] && [ ! -L "$p" ]; then printf 'absent %s\n' "$p"; continue; fi
        guard_place_one "$p" "${depth[@]}" || { GUARD_WHY="$p"; rc=1; }
    done
    return "$rc"
}

# guard_checkout OUTFILE: succeeds only if git answered properly and every
# untracked file could be hashed (more than GUARD_UNTRACKED_MAX is a failure:
# raise SOA_GUARD_UNTRACKED_MAX; nothing is skipped silently). On failure
# GUARD_ERR says why.
guard_checkout() {
    local out="$1" n head
    if [ ! -e "$GUARD_CHECKOUT/.git" ]; then
        guard_place "$GUARD_CHECKOUT" >"$out" || { GUARD_ERR="could not inspect $GUARD_WHY"; return 1; }
        return 0
    fi
    GUARD_ERR='git could not read the working checkout'
    head="$(guard_git rev-parse HEAD 2>/dev/null)" || return 1
    [ -n "$head" ] || return 1
    n="$(guard_git ls-files -o --exclude-standard -z | tr -cd '\0' | wc -c)" || return 1
    if [ "${n:-0}" -gt "$GUARD_UNTRACKED_MAX" ]; then
        GUARD_ERR="the checkout has $n untracked files, more than the limit of $GUARD_UNTRACKED_MAX; set SOA_GUARD_UNTRACKED_MAX to a larger number, or remove them"
        return 1
    fi
    {
        printf 'head %s\n' "$head"
        guard_git status --porcelain -uall || return 1
        guard_git ls-files -s || return 1
        guard_git diff HEAD | cksum || return 1
        printf 'untracked contents:\n'
        guard_git ls-files -o --exclude-standard -z | (cd "$GUARD_CHECKOUT" && xargs -0 -r cksum --) || return 1
    } >"$out" 2>/dev/null
}

# guard_take DIR: one labelled piece of text per thing guarded, into DIR.
# Returns 3 when the run folder is no longer the one that was made (nothing is
# written then), 1 when it could not look (GUARD_ERR says what), else 0.
guard_take() {
    local out="$1" p
    GUARD_ERR=''
    GUARD_WHY=''
    run_dir_intact || { GUARD_ERR='the run folder is no longer the folder that was made'; return 3; }
    mkdir -p "$out"
    guard_checkout "$out/checkout" || return 1
    {
        guard_place "$GUARD_STUBS" &&
            { find -H "$GUARD_STUBS" -type f -print0 | LC_ALL=C sort -z | xargs -0 -r cat -- | cksum; }
    } >"$out/stubfolder" || { GUARD_ERR="could not inspect ${GUARD_WHY:-$GUARD_STUBS}"; return 1; }
    guard_place "$GUARD_HOME/.config/son-of-anton" "$GUARD_HOME/.local/state/son-of-anton" \
        "$GUARD_HOME/.local/share/son-of-anton" "$GUARD_HOME/.cache/son-of-anton" >"$out/home-folders" ||
        { GUARD_ERR="could not inspect $GUARD_WHY"; return 1; }
    guard_place -maxdepth 0 "$GUARD_HOME/.local/bin/soa" >"$out/home-soa" ||
        { GUARD_ERR="could not inspect $GUARD_WHY"; return 1; }
    guard_place -maxdepth 1 "$GUARD_HOME/.local/bin" >"$out/home-local-bin" ||
        { GUARD_ERR="could not inspect $GUARD_WHY"; return 1; }
    : >"$out/git-config"
    local IFS=:
    for p in $GUARD_GITCONFIG; do
        [ -n "$p" ] || continue
        guard_place -maxdepth 0 "$p" >>"$out/git-config" || { GUARD_ERR="could not inspect $GUARD_WHY"; return 1; }
    done
    return 0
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
# make the new state the snapshot (so one escape is reported once). Returns 1
# on a change and 2 when the guard could not look.
guard_compare() {
    local name="$1" f label bad=0 trc
    run_dir_intact || { echo "FAIL guard: the run folder was replaced during $name; stopping, nothing was written"; return 3; }
    rm -rf -- "${GUARD_DIR:?}/now"
    guard_take "$GUARD_DIR/now"; trc=$?
    if [ "$trc" -ne 0 ]; then
        echo "FAIL guard: could not look after $name ($GUARD_ERR)"
        return "$((trc == 3 ? 3 : 2))"
    fi
    for f in "$GUARD_DIR/before"/*; do
        label="${f##*/}"
        if ! cmp -s "$f" "$GUARD_DIR/now/$label"; then
            bad=1
            echo "FAIL guard: $name changed $(guard_label "$label"):"
            diff "$f" "$GUARD_DIR/now/$label" | head -6 | sed 's/^/    /'
        fi
    done
    run_dir_intact || { echo "FAIL guard: the run folder was replaced during $name; stopping, nothing was written"; return 3; }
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
guard_ok=1
guard_take "$GUARD_DIR/before"; brc=$?
if [ "$brc" -ne 0 ]; then
    echo "FAIL guard: could not look before the first test ($GUARD_ERR). No test was run."
    exit 1
fi
while IFS= read -r t; do
    [ -n "$t" ] || continue
    [ -n "$pattern" ] && [[ "$t" != *"$pattern"* ]] && continue
    t_start=$SECONDS
    out="$(bash "$t" 2>&1 </dev/null)"
    rc=$?
    [ $((SECONDS - t_start)) -ge 20 ] && echo "  ($(basename "$t") took $((SECONDS - t_start)) s)"
    printf '%s\n' "$out" | grep -av '^ok ' || true
    p="$(printf '%s\n' "$out" | grep -ac '^ok ')"
    f="$(printf '%s\n' "$out" | grep -ac '^FAIL ')"
    total_pass=$((total_pass + p))
    total_fail=$((total_fail + f))
    [ "$rc" -ne 0 ] && [ "$f" -eq 0 ] && { echo "  $(basename "$t") exited with $rc"; total_fail=$((total_fail + 1)); }
    if [ "$guard_ok" -eq 1 ]; then
        gout="$(guard_compare "$(basename "$t")")"; grc=$?
        if [ "$grc" -ne 0 ]; then
            printf '%s\n' "$gout"
            total_fail=$((total_fail + 1))
            [ "$grc" -eq 2 ] && guard_ok=0
            [ "$grc" -eq 3 ] && break
        fi
    fi
done < <(shard_files)
echo "== total: $total_pass passed, $total_fail failed"
[ "$total_fail" -eq 0 ] && [ "$failed" -eq 0 ]
