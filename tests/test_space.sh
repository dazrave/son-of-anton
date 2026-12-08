#!/usr/bin/env bash
# Free space, cached sizes, the clear plan (cap logic) and the launch check.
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
T_HOLDERS=()
GB=1048576

# fake_df TOTAL_KB FREE_KB: a df of our own, first on PATH for this test only.
fake_df() {
    printf '#!/usr/bin/env bash\necho "Filesystem 1024-blocks Used Available Capacity Mounted"\necho "/dev/x %s 1 %s 1%% /"\n' "$1" "$2" >"$T_TMP/bin/df"
    chmod +x "$T_TMP/bin/df"
}

# mkws NAME DAYS_AGO SIZE_KB: a test folder that ended DAYS_AGO, with a cached size.
mkws() {
    mkdir -p "$root/$1/tmp"
    printf 'created=1\nai=x\nproject=/x\npid=1\nlauncher=1\n' >"$root/$1/.soa-scratch"
    printf 'ended=%s\n' $((SOA_NOW - $2 * DAY)) >"$root/$1/.soa-ended"
    printf '%s\t%s\t%s\n' "$1" "$3" "$SOA_NOW" >>"$(space_cache_file)"
}

hold_lock() {
    ( exec {fd}>>"$root/.locks/$1.lock"; flock -s -n "$fd" || exit 1; : >"$T_TMP/held.$1"; exec sleep 60 ) &
    T_HOLDERS+=("$!")
    t_wait_for test -e "$T_TMP/held.$1"
}

release_holders() {
    local p
    for p in "${T_HOLDERS[@]}"; do kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; done
    T_HOLDERS=()
}

reset_ws() { find "$root" -mindepth 1 -maxdepth 1 -name '2*' -exec rm -rf --one-file-system -- {} +; : >"$(space_cache_file)"; rm -f "$(state_dir)"/*.stamp; }

A=20250101-000001-1 B=20250101-000002-2 C=20250101-000003-3 D=20250101-000004-4

t_case 'TIDY: nothing set means ask'
assert_eq "$(tidy_mode)" ask
t_case 'TIDY: auto and off are kept'
config_set TIDY auto; a="$(tidy_mode)"; config_set TIDY off; b="$(tidy_mode)"
assert_eq "$a $b" 'auto off'
t_case 'TIDY: anything else is treated as ask'
config_set TIDY banana; a="$(tidy_mode)"; printf 'TIDY=\n' >>"$(config_file)"
assert_eq "$a $(tidy_mode)" 'ask ask'
config_set TIDY ask

t_case 'cap: default 5 GB, a number is used, junk falls back to 5 GB'
a="$(space_cap_kb)"; config_set SCRATCH_CAP_GB 2; b="$(space_cap_kb)"; config_set SCRATCH_CAP_GB nope; c="$(space_cap_kb)"
assert_eq "$a $b $c" "$((5 * GB)) $((2 * GB)) $((5 * GB))"
config_set SCRATCH_CAP_GB 5

# ---- free space -------------------------------------------------------------

t_case 'free space: under 5 GB is low'
fake_df $((100 * GB)) $((4 * GB))
space_is_low && t_ok || t_bad 'not low'
t_case 'free space: under 5 percent is low even above 5 GB'
fake_df $((400 * GB)) $((10 * GB))
space_is_low && t_ok || t_bad 'not low'
t_case 'free space: plenty is not low'
fake_df $((100 * GB)) $((60 * GB))
space_is_low && t_bad 'low' || t_ok
t_case 'free space: a df that fails is not an error and not low'
printf '#!/usr/bin/env bash\nexit 1\n' >"$T_TMP/bin/df"
space_is_low && t_bad 'low' || t_ok

# ---- measuring --------------------------------------------------------------

t_case 'measure now writes a cache of sizes and the launch reads it back'
mkdir -p "$root/$A/tmp"
printf 'created=1\n' >"$root/$A/.soa-scratch"
head -c 20480 /dev/zero >"$root/$A/x.bin"
space_measure_now
space_cache_load
kb="$(space_size_kb "$root/$A")"
[ -n "$kb" ] && [ "$kb" -ge 20 ] && t_ok || t_bad "kb=$kb"
t_case 'a failed du leaves that folder out and is not an error'
printf '#!/usr/bin/env bash\nexit 1\n' >"$T_TMP/bin/du"
chmod +x "$T_TMP/bin/du"
space_measure_now
space_cache_load
assert_eq "$(space_size_kb "$root/$A")" ''
rm -f "$T_TMP/bin/du"

t_case 'background measuring returns at once and holds no terminal'
reset_ws
mkdir -p "$root/$A/tmp"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"%s/du.log"\nsleep 3\necho "100 $4"\n' "$T_TMP" >"$T_TMP/bin/du"
chmod +x "$T_TMP/bin/du"
start=$SECONDS
out="$(space_measure_bg)"
elapsed=$((SECONDS - start))
[ "$elapsed" -lt 2 ] && t_ok || t_bad "took ${elapsed}s"
t_case 'background measuring happens at most once a day'
sleep 0.5
space_measure_bg
space_measure_bg
sleep 0.5
assert_eq "$(grep -c . "$T_TMP/du.log")" 1
t_case 'a day later it measures again'
SOA_NOW=$((SOA_NOW + DAY + 5)) space_measure_bg
du_twice() { [ "$(grep -c . "$T_TMP/du.log")" -ge 2 ]; }
t_wait_for du_twice && t_ok || t_bad 'no second measure'
t_wait_for test -s "$(space_cache_file)"
rm -f "$T_TMP/bin/du"
sleep 3.5

# ---- the clear plan (cap logic) ---------------------------------------------

t_case 'plan: old ones go first and it stops once under the cap'
reset_ws
mkws $A 30 $((3 * GB)); mkws $B 8 $((1 * GB)); mkws $C 2 $((2 * GB)); mkws $D 0 $((3 * GB))
space_cache_load
space_plan
names=''; for p in "${SPACE_PLAN[@]}"; do names+="${p##*/} "; done
assert_eq "$names" "$A $B "
t_case 'plan: over the cap takes the oldest of the rest next, then stops'
config_set SCRATCH_CAP_GB 3
space_plan
names=''; for p in "${SPACE_PLAN[@]}"; do names+="${p##*/} "; done
assert_eq "$names" "$A $B $C "
t_case 'plan: the size of the plan is what it would free'
assert_eq "$SPACE_PLAN_KB" "$((6 * GB))"
t_case 'plan: a lower cap takes everything that may go, oldest first'
config_set SCRATCH_CAP_GB 1
space_plan
names=''; for p in "${SPACE_PLAN[@]}"; do names+="${p##*/} "; done
assert_eq "$names" "$A $B $C $D "
t_case 'plan: a chat that is in use is never in the plan, even over the cap'
hold_lock $D
space_plan
names=''; for p in "${SPACE_PLAN[@]}"; do names+="${p##*/} "; done
assert_eq "$names" "$A $B $C "
t_case 'plan: in-use folders still count towards the total held'
assert_eq "$SPACE_TOTAL_HELD_KB" "$((9 * GB))"
t_case 'plan: a still-running chat with no ended stamp is never touched'
release_holders
rm -f "$root/$C/.soa-ended"
hold_lock $C
space_plan
names=''; for p in "${SPACE_PLAN[@]}"; do names+="${p##*/} "; done
assert_eq "$names" "$A $B $D "
release_holders
config_set SCRATCH_CAP_GB 5

# mkws_made NAME CREATED_DAYS_AGO SIZE_KB: made long ago, never stamped as ended.
mkws_unstamped() {
    mkdir -p "$root/$1/tmp"
    printf 'created=%s\nai=x\nproject=/x\npid=1\nlauncher=1\n' $((SOA_NOW - $2 * DAY)) >"$root/$1/.soa-scratch"
    printf '%s\t%s\t%s\n' "$1" "$3" "$SOA_NOW" >>"$(space_cache_file)"
}

t_case 'item 3: an idle folder with no ended stamp is not eligible, and is stamped now'
reset_ws; config_set SCRATCH_CAP_GB 5
mkws_unstamped $A 10 $((1 * GB))
space_cache_load
space_plan
if [ "${#SPACE_PLAN[@]}" -eq 0 ] && [ "$(_scratch_marker_get "$root/$A/.soa-ended" ended)" = "$SOA_NOW" ]; then t_ok; else t_bad "plan=${#SPACE_PLAN[@]} stamp=$(cat "$root/$A/.soa-ended" 2>&1)"; fi
t_case 'item 3: a later pass more than 7 days on clears it'
SOA_NOW=$((SOA_NOW + 8 * DAY)) space_plan
assert_eq "${SPACE_PLAN[*]##*/}" "$A"
t_case 'item 3: a stamp that is a link is not written through'
reset_ws
mkws_unstamped $B 10 100
mkdir -p "$T_TMP/elsewhere"
ln -s "$T_TMP/elsewhere/target" "$root/$B/.soa-ended"
space_plan
[ ! -e "$T_TMP/elsewhere/target" ] && t_ok || t_bad 'wrote through a link'

t_case 'item 4: over the cap, the one that ended first goes first, not the one named first'
reset_ws; config_set SCRATCH_CAP_GB 1
mkws $A 1 $((1 * GB)); mkws $B 3 $((1 * GB)); mkws $C 2 $((1 * GB))
space_cache_load
space_plan
names=''; for p in "${SPACE_PLAN[@]}"; do names+="${p##*/} "; done
assert_eq "$names" "$B $C "
config_set SCRATCH_CAP_GB 5

t_case 'item 6: planning scans running programs once, and each removal scans afresh'
reset_ws
mkws $A 30 100; mkws $B 20 100; mkws $C 10 100
space_cache_load
printf '#!/usr/bin/env bash\nprintf "x\\n" >>"%s/find.log"\nexec /usr/bin/find "$@"\n' "$T_TMP" >"$T_TMP/bin/find"
chmod +x "$T_TMP/bin/find"
hash -r
rm -f "$T_TMP/find.log"
space_plan
plan_scans="$(grep -c . "$T_TMP/find.log")"
space_clear "${SPACE_PLAN[@]}"
total_scans="$(grep -c . "$T_TMP/find.log")"
rm -f "$T_TMP/bin/find"
hash -r
assert_eq "$plan_scans $total_scans" "1 4"

# ---- the launch check -------------------------------------------------------

fake_df $((100 * GB)) $((60 * GB))
reset_ws
du_log="$T_TMP/du2.log"
printf '#!/usr/bin/env bash\nprintf "called\\n" >>"%s"\nexit 1\n' "$du_log" >"$T_TMP/bin/du"
chmod +x "$T_TMP/bin/du"
_space_stamp scratch-measured

t_case 'launch: under the cap and nothing big and old means no question'
mkws $A 30 $((100 * 1024)); mkws $B 1 $((200 * 1024))
out="$(space_launch_check 2>&1)"
assert_eq "$out" ''
t_case 'launch: reads only the cache, never runs du'
assert_eq "$(cat "$du_log" 2>/dev/null)" ''

reset_ws; _space_stamp scratch-measured
mkws $A 30 $((2 * GB)); mkws $B 1 $((1 * GB))
t_case 'launch: more than 1 GB old enough to clear asks, and Enter means not now'
out="$(space_launch_check 2>&1 <<<$'\n')"
assert_contains "$out" 'Clear the old ones?'
t_case 'launch: Not now clears nothing'
[ -d "$root/$A" ] && t_ok || t_bad 'cleared'
t_case 'launch: asks at most once a day'
out="$(space_launch_check 2>&1 <<<$'\n')"
assert_not_contains "$out" 'Clear the old ones?'
t_case 'launch: asks again the next day'
printf '%s\n' $((SOA_NOW + DAY + 1)) >"$(state_dir)/scratch-measured.stamp"
out="$(SOA_NOW=$((SOA_NOW + DAY + 1)) space_launch_check 2>&1 <<<$'\n')"
_space_stamp scratch-measured
assert_contains "$out" 'Clear the old ones?'
t_case 'launch: the question gives the size the way people read it'
assert_contains "$out" 'using 3.0 GB'
t_case 'launch: Clear them now clears the old one and keeps the recent one'
rm -f "$(state_dir)/scratch-asked.stamp"
out="$(space_launch_check 2>&1 <<<1)"
if [ ! -d "$root/$A" ] && [ -d "$root/$B" ]; then t_ok; else t_bad "wrong folders [$out]"; fi
t_case 'launch: Always do this for me switches automatic on'
assert_eq "$(tidy_mode)" ask
reset_ws; _space_stamp scratch-measured; mkws $A 30 $((2 * GB))
space_launch_check >/dev/null 2>&1 <<<2
assert_eq "$(tidy_mode) $([ -d "$root/$A" ] && echo kept || echo cleared)" 'auto cleared'

t_case 'launch: automatic clears and reports in one line, without asking'
reset_ws; _space_stamp scratch-measured; mkws $A 30 $((2 * GB)); mkws $B 1 $((1 * GB))
out="$(space_launch_check 2>&1)"
assert_eq "$(printf '%s\n' "$out" | grep -c .) $(printf '%s' "$out" | grep -c 'Cleared 1 old test folders (2.0 GB)')" '1 1'
t_case 'launch: automatic leaves recent folders alone'
[ -d "$root/$B" ] && t_ok || t_bad 'recent one cleared'

t_case 'launch: off means no question and no clearing'
config_set TIDY off
reset_ws; _space_stamp scratch-measured; mkws $A 30 $((2 * GB))
out="$(space_launch_check 2>&1 <<<1)"
if [ -z "$out" ] && [ -d "$root/$A" ]; then t_ok; else t_bad "[$out]"; fi

t_case 'launch: Off chosen on the Tidy up screen means no question and no clearing'
config_set TIDY ask
tidy_choose_mode >/dev/null 2>&1 <<<3
reset_ws; _space_stamp scratch-measured; mkws $A 30 $((2 * GB))
out="$(space_launch_check 2>&1 <<<1)"
if [ "$(tidy_mode)" = off ] && [ -z "$out" ] && [ -d "$root/$A" ]; then t_ok; else t_bad "[$out]"; fi

t_case 'launch: low space shows one plain line pointing at Settings'
config_set TIDY ask
reset_ws
fake_df $((100 * GB)) $((2 * GB))
out="$(space_launch_check 2>&1)"
assert_contains "$out" 'running low on space (2.0 GB free). Settings, then Tidy up'
t_case 'launch: plenty of space shows nothing'
fake_df $((100 * GB)) $((60 * GB))
assert_eq "$(space_launch_check 2>&1)" ''

t_case 'launch: a missing cache is not an error'
reset_ws; rm -f "$(space_cache_file)"; mkdir -p "$root/$A/tmp"; printf 'created=1\n' >"$root/$A/.soa-scratch"; _space_stamp scratch-measured
space_launch_check >/dev/null 2>&1
assert_rc $? 0

# ---- wired into the real launcher --------------------------------------------

t_case 'wiring: the launcher shows the low-space line before the menu'
reset_ws
export SOA_EXTRA_LIB="$TESTS_DIR/fixtures/lanes.sh"
mkdir -p "$(config_dir)" "$HOME/Work/brain"
printf 'SETUP_DONE=yes\n' >"$(config_file)"
t_only_stubs claude
fake_df $((100 * GB)) $((2 * GB))
t_run_keys '0'
assert_contains "$T_OUT" 'running low on space (2.0 GB free)'

t_case 'wiring: a chat started from the menu leaves no empty test folder behind'
fake_df $((100 * GB)) $((60 * GB))
t_run_keys '1\nx0'
n=0; for d in "$root"/2*; do [ -e "$d" ] && n=$((n + 1)); done
if [[ "$(t_stub_log)" == *BIN=claude* ]] && [ "$n" -eq 0 ]; then t_ok; else t_bad "chat ran? folders left: $n"; fi
unset SOA_EXTRA_LIB

release_holders
t_finish
