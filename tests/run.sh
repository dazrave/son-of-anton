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
# From here on the run folder is spelled by its physical path only (no link in
# TMPDIR is ever followed again): physical parent, name and identity.
RUN_DIR="$(cd -P -- "$RUN_DIR" && pwd -P)" || exit 2
RUN_PARENT="${RUN_DIR%/*}"
[ -n "$RUN_PARENT" ] || RUN_PARENT=/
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

# The guard creates, removes and moves no files at all: a snapshot is a piece
# of text on standard output, held by the runner in a variable. On failure a
# function prints a line "!FAIL message" and returns 1.

# guard_exists PATH: 0 the name is there, 1 it is genuinely absent, 2 cannot
# tell. Absent only when the parent folder can be listed and the name is not in
# it (or the parent is itself genuinely absent). Never reads error text.
guard_exists() {
    local p="$1" parent name list rc
    [ "$p" = / ] && return 0
    p="${p%/}"
    parent="${p%/*}"
    [ -n "$parent" ] || parent=/
    name="${p##*/}"
    if list="$(LC_ALL=C find -H "$parent" -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null)"; then
        case $'\n'"$list"$'\n' in *$'\n'"$name"$'\n'*) return 0 ;; esac
        return 1
    fi
    guard_exists "$parent"; rc=$?
    [ "$rc" -eq 1 ] && return 1
    return 2
}

# guard_file_facts PATH [DEPTH]: type, size, mode, time (to the nanosecond) of
# what PATH resolves to, and its content hash when it is a regular file within
# the limit. A link whose target is genuinely missing is "dangling"; a target
# that cannot be inspected is a failure.
guard_file_facts() {
    local p="$1" depth="${2:-0}" size rc t facts
    if facts="$(stat -L -c 'target %n %F %s %a %y' -- "$p" 2>/dev/null)"; then
        printf '%s\n' "$facts"
        if [ -f "$p" ]; then
            size="$(stat -L -c %s -- "$p")" || { printf '!FAIL could not inspect %s\n' "$p"; return 1; }
            if [ "$size" -le "$GUARD_HASH_MAX" ]; then
                printf 'content %s ' "$p"
                cksum <"$p" || { printf '!FAIL could not inspect %s\n' "$p"; return 1; }
            else
                printf 'content %s not hashed (%s bytes is over the limit)\n' "$p" "$size"
            fi
        fi
        return 0
    fi
    guard_exists "$p"; rc=$?
    if [ "$rc" -eq 1 ]; then printf 'dangling %s\n' "$p"; return 0; fi
    if [ "$rc" -eq 0 ] && [ "$depth" -lt 10 ] && t="$(readlink -- "$p")" && [ -n "$t" ]; then
        case "$t" in /*) ;; *) t="${p%/*}/$t" ;; esac
        guard_file_facts "$t" "$((depth + 1))"
        return
    fi
    printf '!FAIL could not inspect %s\n' "$p"
    return 1
}

# guard_place_one PATH [DEPTH-ARGS...]: one place, see guard_place.
guard_place_one() {
    local p="$1" l self tree links
    shift
    self="$(find "$p" -maxdepth 0 -printf 'self %p %y %l\n' 2>/dev/null)" || return 1
    tree="$(find -H "$p" "$@" -printf '%p %y %s %m %T@ %l\n' 2>/dev/null)" || return 1
    links="$(find -H "$p" "$@" -type l -printf '%p\n' 2>/dev/null)" || return 1
    printf '%s\n' "$self"
    printf '%s\n' "$tree" | LC_ALL=C sort
    if [ -L "$p" ]; then guard_file_facts "$p" || return 1; fi
    while IFS= read -r l; do
        [ -n "$l" ] || continue
        guard_file_facts "$l" || return 1
    done < <(printf '%s\n' "$links" | LC_ALL=C sort)
    if [ -f "$p" ] && [ ! -L "$p" ]; then guard_file_facts "$p" || return 1; fi
    return 0
}

# guard_place [-maxdepth N] PATH...: for each place, the entry itself (a link
# is recorded as a link), what it points at (guard_file_facts), and the tree
# at its resolved location (command-line links followed; every link inside it
# shown with its target's facts). A place is "absent" only when guard_exists
# says it genuinely is; anything that cannot be inspected fails.
guard_place() {
    local depth=() p rc o
    if [ "${1:-}" = -maxdepth ]; then depth=(-maxdepth "$2"); shift 2; fi
    for p in "$@"; do
        guard_exists "$p"; rc=$?
        if [ "$rc" -eq 1 ]; then printf 'absent %s\n' "$p"; continue; fi
        if [ "$rc" -ne 0 ]; then printf '!FAIL could not inspect %s\n' "$p"; return 1; fi
        o="$(guard_place_one "$p" "${depth[@]}")" || { printf '%s\n!FAIL could not inspect %s\n' "$o" "$p"; return 1; }
        printf '%s\n' "$o"
    done
}

# guard_checkout: succeeds only if git answered properly and every untracked
# file could be hashed (more than GUARD_UNTRACKED_MAX is a failure: raise
# SOA_GUARD_UNTRACKED_MAX; nothing is skipped silently).
guard_checkout() {
    local n head rc st idx dif unt
    guard_exists "$GUARD_CHECKOUT/.git"; rc=$?
    if [ "$rc" -eq 1 ]; then guard_place "$GUARD_CHECKOUT"; return; fi
    if [ "$rc" -ne 0 ]; then printf '!FAIL could not inspect %s\n' "$GUARD_CHECKOUT/.git"; return 1; fi
    head="$(guard_git rev-parse HEAD 2>/dev/null)" && [ -n "$head" ] ||
        { printf '!FAIL git could not read the working checkout\n'; return 1; }
    n="$(guard_git ls-files -o --exclude-standard -z | tr -cd '\0' | wc -c)" ||
        { printf '!FAIL git could not read the working checkout\n'; return 1; }
    if [ "${n:-0}" -gt "$GUARD_UNTRACKED_MAX" ]; then
        printf '!FAIL the checkout has %s untracked files, more than the limit of %s; set SOA_GUARD_UNTRACKED_MAX to a larger number, or remove them\n' "$n" "$GUARD_UNTRACKED_MAX"
        return 1
    fi
    if ! { st="$(guard_git status --porcelain -uall 2>/dev/null)" && idx="$(guard_git ls-files -s 2>/dev/null)" &&
        dif="$(guard_git diff HEAD 2>/dev/null | cksum)" &&
        unt="$(guard_git ls-files -o --exclude-standard -z 2>/dev/null | (cd "$GUARD_CHECKOUT" && xargs -0 -r cksum --) 2>/dev/null)"; }; then
        printf '!FAIL git could not read the working checkout\n'
        return 1
    fi
    printf 'head %s\n%s\n%s\n%s\nuntracked contents:\n%s\n' "$head" "$st" "$idx" "$dif" "$unt"
}

guard_stubs() {
    local files
    guard_place "$GUARD_STUBS" || return 1
    files="$(find -H "$GUARD_STUBS" -type f -print 2>/dev/null)" || { printf '!FAIL could not inspect %s\n' "$GUARD_STUBS"; return 1; }
    printf '%s\n' "$files" | LC_ALL=C sort | tr '\n' '\0' | xargs -0 -r cat -- 2>/dev/null | cksum ||
        { printf '!FAIL could not inspect %s\n' "$GUARD_STUBS"; return 1; }
}

guard_gitconfig() {
    local p
    local IFS=:
    for p in $GUARD_GITCONFIG; do
        [ -n "$p" ] || continue
        guard_place -maxdepth 0 "$p" || return 1
    done
}

# guard_part LABEL COMMAND...: one labelled section on standard output, or the
# single line "!ERR message" and status 1.
guard_part() {
    local label="$1" s rc msg
    shift
    s="$("$@")"; rc=$?
    if [ "$rc" -ne 0 ]; then
        msg="$(printf '%s\n' "$s" | grep -a '^!FAIL ' | head -1)"
        msg="${msg#!FAIL }"
        printf '!ERR %s\n' "${msg:-a command failed}"
        return 1
    fi
    printf '## %s\n%s\n' "$label" "$s"
}

# guard_take: the whole snapshot on standard output (sections "## label"), or
# a single "!ERR message" line and status 1. Run it in $( ), so nothing it sets
# outlives it; it writes no files.
guard_take() {
    set -o pipefail
    guard_part checkout guard_checkout || return 1
    guard_part stubfolder guard_stubs || return 1
    guard_part home-folders guard_place "$GUARD_HOME/.config/son-of-anton" "$GUARD_HOME/.local/state/son-of-anton" \
        "$GUARD_HOME/.local/share/son-of-anton" "$GUARD_HOME/.cache/son-of-anton" || return 1
    guard_part home-soa guard_place -maxdepth 0 "$GUARD_HOME/.local/bin/soa" || return 1
    guard_part home-local-bin guard_place -maxdepth 1 "$GUARD_HOME/.local/bin" || return 1
    guard_part git-config guard_gitconfig || return 1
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

# guard_section LABEL TEXT: the lines of one section of a snapshot.
guard_section() { printf '%s\n' "$2" | awk -v want="## $1" '$0 == want { on = 1; next } /^## / { on = 0 } on'; }

# guard_err_of OUTPUT: the message of the "!ERR" line of a failed snapshot.
guard_err_of() { printf '%s\n' "$1" | grep -a '^!ERR ' | tail -1 | cut -c6-; }

# The last snapshot, held in memory by the runner.
GUARD_BEFORE=''
GUARD_ERR=''

# guard_baseline: take the first snapshot; status 1 (GUARD_ERR says why) if it
# could not look.
guard_baseline() {
    local now rc
    now="$(guard_take)"; rc=$?
    if [ "$rc" -ne 0 ]; then GUARD_ERR="$(guard_err_of "$now")"; return 1; fi
    GUARD_BEFORE="$now"
}

# guard_compare TESTNAME: report what changed since the last snapshot, then
# make the new state the snapshot (so one escape is reported once). Returns 1
# on a change, 2 when the guard could not look, 3 when the run folder was
# replaced. Runs in the runner's own shell; writes no files.
guard_compare() {
    local name="$1" now trc label a b bad=0
    run_dir_intact || { echo "FAIL guard: the run folder was replaced during $name; stopping, nothing was written"; return 3; }
    now="$(guard_take)"; trc=$?
    if [ "$trc" -ne 0 ]; then
        echo "FAIL guard: could not look after $name ($(guard_err_of "$now"))"
        return 2
    fi
    for label in checkout stubfolder home-folders home-soa home-local-bin git-config; do
        a="$(guard_section "$label" "$GUARD_BEFORE")"
        b="$(guard_section "$label" "$now")"
        if [ "$a" != "$b" ]; then
            bad=1
            echo "FAIL guard: $name changed $(guard_label "$label"):"
            diff <(printf '%s\n' "$a") <(printf '%s\n' "$b") | head -6 | sed 's/^/    /'
        fi
    done
    GUARD_BEFORE="$now"
    return "$bad"
}

failed=0

if [ "$static" -eq 1 ] && [ "$shard_n" -eq 1 ]; then
    shell_files() {
        printf '%s\n' "$ROOT/bin/soa"
        local f
        for f in "$ROOT"/*.sh "$ROOT"/scripts/*.sh "$ROOT"/linux/*.sh "$ROOT"/windows/*.sh "$ROOT"/ci/*.sh; do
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
if ! guard_baseline; then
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
    guard_compare "$(basename "$t")"; grc=$?
    if [ "$grc" -ne 0 ]; then
        total_fail=$((total_fail + 1))
        # Could not look, or the run folder was replaced: no later test file runs uninspected.
        [ "$grc" -ge 2 ] && break
    fi
done < <(shard_files)
echo "== total: $total_pass passed, $total_fail failed"
[ "$total_fail" -eq 0 ] && [ "$failed" -eq 0 ]
