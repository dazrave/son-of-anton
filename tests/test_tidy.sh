#!/usr/bin/env bash
# Settings, Tidy up, and the report-only "What else is using space".
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
t_load
ui_init
exec </dev/null

root="$(scratch_root)"
mkdir -p "$root/.locks" "$(state_dir)"
export SOA_MOUNTINFO="$T_TMP/mountinfo"
printf '1 0 8:1 / / rw - ext4 /dev/sda1 rw\n' >"$SOA_MOUNTINFO"
export SOA_NOW=2000000000
DAY=86400
GB=1048576
T_HOLDERS=()
export TIDY_DOCKER=no-such-docker-here
A=20250101-000001-1 B=20250101-000002-2 C=20250101-000003-3

printf '#!/usr/bin/env bash\necho "Filesystem 1024-blocks Used Available Capacity Mounted"\necho "/dev/x %s 1 %s 1%% /"\n' $((100 * GB)) $((60 * GB)) | t_stub df

mkws() {
    mkdir -p "$root/$1/tmp"
    printf 'created=1\nai=x\nproject=/x\npid=1\nlauncher=1\n' >"$root/$1/.soa-scratch"
    printf 'ended=%s\n' $((SOA_NOW - $2 * DAY)) >"$root/$1/.soa-ended"
    head -c 4096 /dev/zero >"$root/$1/f.bin"
}

hold_lock() {
    ( exec {fd}>>"$root/.locks/$1.lock"; flock -n "$fd" || exit 1; : >"$T_TMP/held.$1"; exec sleep 60 ) &
    T_HOLDERS+=("$!")
    t_wait_for test -e "$T_TMP/held.$1"
}

release_holders() {
    local p
    for p in "${T_HOLDERS[@]}"; do kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; done
    T_HOLDERS=()
}

t_case 'the summary shows free space and what the launcher holds'
mkws $A 30; mkws $B 1
out="$(tidy_summary 2>&1)"
assert_contains "$out" 'Free space on this computer: 60.0 GB.'
t_case 'the summary counts the folders and how many can be cleared now'
assert_contains "$out" 'holds 2 test folders'
t_case 'the summary says how much can be cleared'
assert_contains "$out" 'can be cleared now'

t_case 'clear old: lists first, and Enter (the default) clears nothing'
out="$(tidy_clear_old 2>&1 <<<$'\n')"
if [ -d "$root/$A" ] && [[ "$out" == *"$A"* ]] && [[ "$out" == *'Nothing was cleared'* ]]; then t_ok; else t_bad "[$out]"; fi
t_case 'clear old: yes clears the old one only'
tidy_clear_old >/dev/null 2>&1 <<<y
if [ ! -d "$root/$A" ] && [ -d "$root/$B" ]; then t_ok; else t_bad 'wrong folders'; fi

t_case 'clear everything: skips one in use and says why'
mkws $C 1
hold_lock $C
scratch_list
out="$(tidy_clear_all 2>&1 <<<y)"
if [ -d "$root/$C" ] && [ ! -d "$root/$B" ] && [[ "$out" == *"Left alone: $C (still in use by a chat)"* ]]; then t_ok; else t_bad "[$out]"; fi
release_holders

t_case 'clear everything: the default is No'
mkws $A 1
scratch_list
tidy_clear_all >/dev/null 2>&1 <<<$'\n'
[ -d "$root/$A" ] && t_ok || t_bad 'cleared on Enter'

t_case 'clear everything: asks before anything goes'
scratch_list
out="$(tidy_clear_all 2>&1 <<<n)"
assert_contains "$out" 'Clear all'

t_case 'a folder that fails a check is listed as left alone with a short reason'
ln -s "$T_TMP" "$root/20250101-000009-9"
scratch_list
out="$(tidy_clear_all 2>&1 <<<n)"
assert_contains "$out" 'Left alone: 20250101-000009-9 (is a link or not a folder)'
rm -f "$root/20250101-000009-9"

# "Clear old test folders" says so when an old folder was skipped by a check.
wipe_ws() { release_holders; find "$root" -mindepth 1 -maxdepth 1 -name '2*' -exec rm -rf --one-file-system -- {} +; rm -f "$root"/.locks/*.lock; }
wipe_ws
t_case 'clear old: an old folder held by a chat shows the reason and not "Nothing is old enough"'
mkws $A 30
hold_lock $A
out="$(tidy_clear_old 2>&1 <<<y)"
case "$out" in *'Nothing could be cleared just now.'*'1 left alone: still in use by a chat'*) [[ "$out" != *'Nothing is old enough'* ]] && t_ok || t_bad "$out" ;; *) t_bad "$out" ;; esac
t_case 'clear old: a mix of one cleared and one skipped shows both'
mkws $C 40
out="$(tidy_clear_old 2>&1 <<<y)"
case "$out" in *'Cleared 1 test folders'*'1 left alone: still in use by a chat'*) t_ok ;; *) t_bad "$out" ;; esac
t_case 'clear old: the skipped folder is still there, the cleared one is gone'
[ -d "$root/$A" ] && [ ! -d "$root/$C" ] && t_ok || t_bad 'wrong folders'
wipe_ws
t_case 'clear old: no old folders still says "Nothing is old enough to clear."'
mkws $B 1
out="$(tidy_clear_old 2>&1)"
assert_contains "$out" 'Nothing is old enough to clear.'
t_case 'clear old: a recent folder held by a chat is not reported as skipped'
hold_lock $B
out="$(tidy_clear_old 2>&1)"
assert_not_contains "$out" 'left alone'
wipe_ws

# The three-way choice: Ask me first / Do it for me / Off (nothing is cleared).
raw_tidy() { grep -E '^TIDY=' "$(config_file)" | tail -n 1; }
ws_names() { find "$root" -mindepth 1 -maxdepth 1 -name '2*' -printf '%f\n' | sort; }
# run_choice START KEYS: set TIDY=START, type KEYS into the choice screen.
run_choice() {
    config_set TIDY "$1"
    tidy_choose_mode >/dev/null 2>&1 <<<"$2"
}
mkws $A 30; mkws $B 1
folders_before="$(ws_names)"
for start in ask auto off; do
    for pick in '1 TIDY=ask' '2 TIDY=auto' '3 TIDY=off'; do
        t_case "Tidy up choice: from $start, key ${pick% *} stores the line ${pick#* }"
        run_choice "$start" "${pick% *}"
        assert_eq "$(raw_tidy)" "${pick#* }"
    done
    for keys in $'\n' 0; do
        t_case "Tidy up choice: from $start, $([ "$keys" = 0 ] && echo 0 || echo Enter) leaves the whole config file as it was"
        config_set TIDY "$start"
        before="$(cat "$(config_file)")"
        tidy_choose_mode >/dev/null 2>&1 <<<"$keys"
        assert_eq "$(cat "$(config_file)")" "$before"
    done
    t_case "Tidy up choice: from $start, no path through the screen removes a test folder"
    assert_eq "$(ws_names)" "$folders_before"
done
t_case 'Tidy up choice: shows the three choices and marks the current one'
config_set TIDY off
out="$(tidy_choose_mode 2>&1 <<<0)"
case "$out" in *'Ask me first'*'Do it for me'*'Off (nothing is cleared)'*current*) t_ok ;; *) t_bad "$out" ;; esac
t_case 'Tidy up choice: what is written is exactly TIDY=off'
run_choice ask 3
assert_eq "$(grep -c '^TIDY=off$' "$(config_file)")" 1
t_case 'Tidy up choice: a wrong value written for Off would be caught by the raw-line check'
real_config_set="$(declare -f config_set)"
config_set() { if [ "$1" = TIDY ] && [ "$2" = off ]; then _real_config_set TIDY ask; else _real_config_set "$@"; fi; }
eval "${real_config_set/config_set/_real_config_set}"
run_choice auto 3
broken="$(raw_tidy)"
unset -f config_set _real_config_set
eval "$real_config_set"
[ "$broken" != 'TIDY=off' ] && t_ok || t_bad 'a wrong write was not noticed'
t_case 'Tidy up choice: the menu row shows the current choice'
config_set TIDY auto
out="$(tidy_menu 2>&1 <<<0)"
assert_contains "$out" 'Do it for me'
t_case 'Tidy up menu: the old-folders row says what it does'
assert_contains "$out" 'a week old, or over the limit'

t_case 'the Tidy up menu opens from Settings and Back returns'
out="$(settings_menu 2>&1 <<<'T00')"
assert_contains "$out" 'Tidy up'

t_case 'the menu shows free space and Back closes it'
out="$(tidy_menu 2>&1 <<<0)"
assert_contains "$out" 'Free space on this computer'

t_case 'on a computer that cannot tell, the menu still opens'
out="$(SOA_MOUNTINFO="$T_TMP/none" tidy_menu 2>&1 <<<0)"
assert_contains "$out" 'Free space on this computer'

# ---- what else is using space ----------------------------------------------

t_case 'report: extra git worktrees of listed projects are shown, not touched'
repo="$HOME/Work/site"
mkdir -p "$repo"
git -C "$repo" init -q . && git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m init
git -C "$repo" worktree add -q "$T_TMP/extra-tree" -b extra >/dev/null 2>&1
mkdir -p "$(config_dir)"
printf 'site\t%s\n' "$repo" >"$(projects_tsv)"
out="$(tidy_report 2>&1)"
assert_contains "$out" "site: $T_TMP/extra-tree"
t_case 'report: the main folder of the project is not listed as extra'
assert_not_contains "$out" "site: $repo ("
t_case 'report: nothing is deleted'
[ -d "$T_TMP/extra-tree" ] && [ -d "$repo" ] && t_ok || t_bad 'something went'

t_case 'report: only your own items in /tmp older than 7 days'
scan="$T_TMP/fakeTmp"
mkdir -p "$scan"
head -c 40960 /dev/zero >"$scan/old.bin"
touch -d '30 days ago' "$scan/old.bin"
head -c 40960 /dev/zero >"$scan/new.bin"
out="$(SOA_TMP_SCAN="$scan" tidy_report 2>&1)"
assert_contains "$out" '1 items, about'
t_case 'report: the old file is still there'
[ -f "$scan/old.bin" ] && [ -f "$scan/new.bin" ] && t_ok || t_bad 'deleted'

t_case 'report: Docker summary only when Docker is installed'
assert_not_contains "$out" 'Docker'
printf '#!/usr/bin/env bash\nprintf "TYPE TOTAL\\nImages 3\\n"\n' | t_stub docker
export TIDY_DOCKER=docker
out="$(SOA_TMP_SCAN="$scan" tidy_report 2>&1)"
assert_contains "$out" 'Images 3'

t_case 'report: a Docker that hangs is cut off and says it could not measure'
printf '#!/usr/bin/env bash\nsleep 20\n' | t_stub docker
start=$SECONDS
out="$(TIDY_PROBE_WAIT=1 SOA_TMP_SCAN="$scan" tidy_report 2>&1)"
[ $((SECONDS - start)) -lt 8 ] && [[ "$out" == *'Could not measure'* ]] && t_ok || t_bad "took $((SECONDS - start))s"

t_case 'report: a failing du is never an error, just "could not measure"'
printf '#!/usr/bin/env bash\nexit 1\n' | t_stub du
out="$(SOA_TMP_SCAN="$scan" tidy_report 2>&1)"
assert_contains "$out" 'could not measure'
rm -f "$T_TMP/bin/du" "$T_TMP/bin/docker"

t_case 'report: ends by saying the launcher never deletes these'
assert_contains "$out" 'never deletes any of these'

t_case 'wording: no dashes of the long kind in anything shown to people'
n="$(grep -c $'\xe2\x80\x94' "$SOA_ROOT/lib/scratch.sh" "$SOA_ROOT/lib/space.sh" "$SOA_ROOT/lib/tidy.sh" "$SOA_ROOT/briefs/common.md" | awk -F: '{ s += $2 } END { print s + 0 }')"
assert_eq "$n" 0
t_case 'wording: the screens say test folders and space, not scratch or workspace'
mkws $A 30
shown="$(tidy_menu 2>&1 <<<0; tidy_clear_old 2>&1 <<<n; tidy_clear_all 2>&1 <<<n; tidy_report 2>&1)"
# Where the temp folder is must not matter: its name may hold any of these words.
shown="${shown//"$T_TMP"/}"; shown="${shown//"$T_BASE_TMP"/}"; shown="${shown//"${TMPDIR:-/tmp}"/}"
shown="${shown,,}"
case "$shown" in *scratch*|*workspace*|*'disk usage'*) t_bad 'jargon on screen' ;; *) t_ok ;; esac

release_holders
t_finish
