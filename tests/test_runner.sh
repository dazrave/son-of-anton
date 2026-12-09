#!/usr/bin/env bash
# tests/run.sh also checks top-level *.sh, linux/*.sh and windows/*.sh.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
real_sc="$(command -v shellcheck || true)"
[ -n "$real_sc" ] || { [ -x "$HOME/.local/bin/shellcheck" ] && real_sc="$HOME/.local/bin/shellcheck"; }
t_sandbox
[ -z "$real_sc" ] || t_wrap_tool "$real_sc" "$T_TMP/bin" shellcheck

copy="$T_TMP/repo"
mkdir -p "$copy"
(cd "$SOA_ROOT" && tar --exclude=.git -cf - .) | tar -xf - -C "$copy"
# A pattern nothing matches: only the syntax and shellcheck steps run.
check() { (cd "$copy" && bash tests/run.sh no-such-test 2>&1); }

t_case 'runner: passes when there are no extra script folders'
check >/dev/null; assert_rc $? 0

printf 'echo "unterminated\n' >"$copy/install.sh"
t_case 'runner: a broken top-level script fails the run'
out="$(check)"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" "install.sh" || t_bad "rc $rc"
rm -f "$copy/install.sh"

mkdir -p "$copy/linux" "$copy/windows"
printf 'if then\n' >"$copy/linux/setup.sh"
t_case 'runner: a broken linux script fails the run'
out="$(check)"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" "linux/setup.sh" || t_bad "rc $rc"
rm -f "$copy/linux/setup.sh"

printf 'if then\n' >"$copy/windows/setup.sh"
t_case 'runner: a broken windows script fails the run'
out="$(check)"; rc=$?
[ "$rc" -ne 0 ] && assert_contains "$out" "windows/setup.sh" || t_bad "rc $rc"
rm -f "$copy/windows/setup.sh"

printf 'x=$(echo hi)\necho $x\n' >"$copy/linux/warn.sh"
t_case 'runner: a shellcheck warning in a linux script fails the run'
check >/dev/null; rc=$?
{ [ -z "$real_sc" ] || [ "$rc" -ne 0 ]; } && t_ok || t_bad 'passed'

# ---- the guard, the clean-up, --keep and --shard ---------------------------
# A small stand-in project: the real runner and helpers, and fixture test files.
# Every place the guard watches is moved to a decoy inside this sandbox, so the
# guard is proved without ever touching the real home or the real checkout.
fx="$T_TMP/fx"
fx_make() {
    rm -rf "$fx"; mkdir -p "$fx/tests"
    cp "$SOA_ROOT/tests/run.sh" "$SOA_ROOT/tests/helpers.sh" "$fx/tests/"
    cp -R "$SOA_ROOT/tests/stubs" "$fx/tests/"
}
fx_make
decoy_home="$T_TMP/decoyhome"; decoy_git="$T_TMP/decoygit"; decoy_co="$T_TMP/decoyco"; given="$T_TMP/given"
mkdir -p "$decoy_home/.local/bin" "$given" "$decoy_co"
printf '[user]\n\tname = decoy\n' >"$decoy_git"
printf 'tracked\n' >"$decoy_co/file.txt"
git -C "$decoy_co" init -q && git -C "$decoy_co" add -A && git -C "$decoy_co" commit -q -m decoy
export DECOY_HOME="$decoy_home" DECOY_GIT="$decoy_git" DECOY_CO="$decoy_co" DECOY_STUBS="$fx/tests/stubs"

# fx_test NAME BODY: a fixture test file that passes one check and then runs BODY.
fx_test() {
    printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/helpers.sh"\nt_sandbox\nt_case fixture\nt_ok\n%s\nt_finish\n' "$2" >"$fx/tests/test_$1.sh"
}
# fx_run [ARGS...]: run the stand-in runner with the guard pointed at the decoys.
fx_run() {
    (cd "$fx" && TMPDIR="${FX_TMPDIR:-$given}" SOA_GUARD_OVERRIDE_OK=1 SOA_GUARD_HOME="$decoy_home" SOA_GUARD_GITCONFIG="${FX_GIT:-$decoy_git}" \
        SOA_GUARD_CHECKOUT="${FX_CO:-$decoy_co}" SOA_GUARD_STUBS="$fx/tests/stubs" bash tests/run.sh --no-static "$@" 2>&1 </dev/null)
}
# The fork-loop fixture text, shared by the fixtures that start one: LOOP_ROUNDS rounds
# of 0.2 s (default 300, about 60 s), so a loop nobody stops still ends by itself.
FORKLOOP='( exec >/dev/null 2>&1; n=0; while [ "$n" -lt "${LOOP_ROUNDS:-300}" ]; do mkdir -p "$HOME/w"; : >"$HOME/w/x"; sleep 0.2; n=$((n + 1)); done )'
# fx_raw NAME BODY: a test file written exactly as given (no t_finish added).
fx_raw() { printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/helpers.sh"\n%s\n' "$2" >"$fx/tests/test_$1.sh"; }
fx_reset() { rm -f "$fx"/tests/test_*.sh; }
left() { find "$given" -mindepth 1 | wc -l | tr -d ' '; }

fx_reset; fx_test clean ':'
t_case 'guard: a clean test file passes and the run succeeds'
out="$(fx_run)"; rc=$?
[ "$rc" -eq 0 ] && assert_contains "$out" '1 passed, 0 failed' || t_bad "rc $rc $out"

# Each case: NAME, what to say it changed, and the code a test file would run.
guard_case() {
    local name="$1" what="$2" body="$3" out rc
    fx_reset; fx_test "$name" "$body"
    t_case "guard: $what is caught and the test file is named"
    out="$(fx_run)"; rc=$?
    if [ "$rc" -ne 0 ] && [[ "$out" == *"FAIL guard: test_$name.sh changed"* ]]; then t_ok; else t_bad "rc $rc: $out"; fi
}
guard_case home_cfg "a new file in ~/.config/son-of-anton" 'mkdir -p "$DECOY_HOME/.config/son-of-anton" && echo x >"$DECOY_HOME/.config/son-of-anton/brain.conf"'
guard_case home_state "a new file in ~/.local/state/son-of-anton" 'mkdir -p "$DECOY_HOME/.local/state/son-of-anton" && echo x >"$DECOY_HOME/.local/state/son-of-anton/s"'
guard_case home_share "a new file in ~/.local/share/son-of-anton" 'mkdir -p "$DECOY_HOME/.local/share/son-of-anton" && echo x >"$DECOY_HOME/.local/share/son-of-anton/s"'
guard_case home_cache "a new file in ~/.cache/son-of-anton" 'mkdir -p "$DECOY_HOME/.cache/son-of-anton" && echo x >"$DECOY_HOME/.cache/son-of-anton/s"'
guard_case home_soa "a new ~/.local/bin/soa" 'echo x >"$DECOY_HOME/.local/bin/soa"'
guard_case home_bin "a new program in ~/.local/bin" 'echo x >"$DECOY_HOME/.local/bin/other"'
guard_case gitcfg "a change to the global git config" 'echo "[core]" >>"$DECOY_GIT"'
guard_case checkout_edit "an edit to a tracked file in the checkout" 'echo more >>"$DECOY_CO/file.txt"'
guard_case checkout_new "a new untracked file in the checkout" 'echo x >"$DECOY_CO/stray.txt"'
guard_case stubs_new "a new file in tests/stubs" 'echo x >"$DECOY_STUBS/newstub"'
guard_case stubs_edit "a same-size edit of a stub in tests/stubs" 'sed -i "0,/[a-z]/s//Z/" "$DECOY_STUBS/gh"'
guard_case stubs_mode "a mode change of a stub in tests/stubs" 'chmod 600 "$DECOY_STUBS/gh"'
guard_case stubs_gone "a deleted stub in tests/stubs" 'rm -f "$DECOY_STUBS/gh"'
# put the decoys back the way they were
rm -f "$decoy_home/.local/bin/soa" "$decoy_home/.local/bin/other" "$decoy_co/stray.txt"
rm -rf "$decoy_home/.config" "$decoy_home/.local/state" "$decoy_home/.local/share" "$decoy_home/.cache"
printf '[user]\n\tname = decoy\n' >"$decoy_git"; git -C "$decoy_co" checkout -q -- file.txt
fx_make

t_case 'guard: only the offending test file is named, once, and the files around it still pass'
fx_reset; fx_test a_before ':'; fx_test b_bad 'echo x >"$DECOY_HOME/.local/bin/other"'; fx_test c_after ':'
out="$(fx_run)"; rc=$?
nb="$(printf '%s\n' "$out" | grep -c 'FAIL guard')"
[ "$rc" -ne 0 ] && [ "$nb" -eq 1 ] && [[ "$out" == *'test_b_bad.sh'* ]] && [[ "$out" != *'test_a_before.sh changed'* ]] && [[ "$out" != *'test_c_after.sh changed'* ]] && t_ok || t_bad "rc $rc count $nb: $out"
rm -f "$decoy_home/.local/bin/other"

t_case 'guard: a folder that is missing before and after is a normal state'
fx_reset; fx_test clean2 ':'
out="$(fx_run)"; rc=$?
assert_rc "$rc" 0

t_case 'guard: the real home and the real checkout are the default, with no variables set'
grep -q 'GUARD_HOME="${SOA_GUARD_HOME:-$REAL_HOME}"' "$SOA_ROOT/tests/run.sh" && grep -q 'GUARD_CHECKOUT="${SOA_GUARD_CHECKOUT:-$ROOT}"' "$SOA_ROOT/tests/run.sh" && t_ok || t_bad 'defaults changed'

t_case 'guard: the guard only reads (the decoy checkout index is not rewritten)'
fx_reset; fx_test clean3 ':'
before="$(stat -c '%Y %s' "$decoy_co/.git/index")"; sleep 1.1
fx_run >/dev/null
assert_eq "$(stat -c '%Y %s' "$decoy_co/.git/index")" "$before"

# ---- clean-up ------------------------------------------------------------------
fx_reset; fx_test one ':'; fx_test two ':'; fx_test three 'exit 1'; fx_test four 't_sandbox; t_sandbox'
t_case 'clean-up: after a whole fixture suite nothing the project made remains in the given folder'
fx_run >/dev/null
assert_eq "$(left)" 0
t_case 'clean-up: ...also when the runner is given a failing run'
fx_reset; fx_test failing 't_bad boom'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [ "$(left)" = 0 ] && t_ok || t_bad "rc $rc left: $(find "$given" -mindepth 1)"

t_case 'clean-up: every test file sees TMPDIR inside the run folder'
fx_reset; fx_test seetmp 'case "$T_BASE_TMP" in "$GIVEN"/soa-run.*) ;; *) t_bad "base tmp is $T_BASE_TMP" ;; esac'
GIVEN="$given" out="$(GIVEN="$given" fx_run)"; rc=$?
[ "$rc" -eq 0 ] && t_ok || t_bad "rc $rc: $out"

# slow_run [PREFIX...]: start the runner in the background (PREFIX is run in front of
# it and must exec it) on a fixture test that waits two seconds, once it is running.
slow_run() {
    fx_reset; fx_test slowfile "${SLOW_BODY:-echo ready >\"\$READY\"; sleep 2}"
    rm -f "$T_TMP/ready"
    "$@" env -C "$fx" READY="$T_TMP/ready" SOA_GUARD_OVERRIDE_OK=1 TMPDIR="${SLOW_TMPDIR:-$given}" SOA_GUARD_HOME="$decoy_home" SOA_GUARD_GITCONFIG="$decoy_git" \
        SOA_GUARD_CHECKOUT="$decoy_co" SOA_GUARD_STUBS="$fx/tests/stubs" bash tests/run.sh --no-static >"$T_TMP/slow.out" 2>&1 </dev/null &
    run_pid=$!
    t_wait_for test -s "$T_TMP/ready"
}
t_case 'clean-up: a runner stopped with TERM removes its run folder and exits 143'
slow_run; kill -TERM "$run_pid" 2>/dev/null; wait "$run_pid"; rc=$?
[ "$rc" -eq 143 ] && [ "$(left)" = 0 ] && t_ok || t_bad "rc $rc left: $(find "$given" -mindepth 1)"
t_case 'clean-up: a runner stopped with Ctrl-C (INT) removes its run folder and exits 130'
# A background program ignores Ctrl-C from the start; perl puts it back first.
if command -v perl >/dev/null 2>&1; then
    slow_run perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV or exit 127' --; kill -INT "$run_pid" 2>/dev/null; wait "$run_pid"; rc=$?
    [ "$rc" -eq 130 ] && [ "$(left)" = 0 ] && t_ok || t_bad "rc $rc left: $(find "$given" -mindepth 1)"
else
    echo 'note: perl is not installed, so the Ctrl-C clean-up case is skipped'; t_ok
fi
t_case 'clean-up: a runner stopped with HUP removes its run folder'
slow_run; kill -HUP "$run_pid" 2>/dev/null; wait "$run_pid"; rc=$?
[ "$(left)" = 0 ] && t_ok || t_bad "rc $rc left: $(find "$given" -mindepth 1)"

t_case 'clean-up: the runner never removes a folder that is not its own run folder'
fx_reset; fx_test plain ':'
mkdir -p "$given/precious"; echo keep >"$given/precious/f"
fx_run >/dev/null
assert_eq "$(cat "$given/precious/f")" keep
rm -rf "$given/precious"

# ---- --keep -----------------------------------------------------------------
unset SOA_TEST_KEEP
t_case '--keep: the run folder stays, its path is printed, and it holds the sandboxes'
fx_reset; fx_test keepme ':'
out="$(fx_run --keep)"; rc=$?
kept="$(printf '%s\n' "$out" | sed -n 's/^== kept run folder: //p')"
if [ "$rc" -eq 0 ] && [ -d "$kept" ] && [ "$(dirname "$kept")" = "$given" ] && [ "$(find "$kept" -maxdepth 1 -name 'soa-test.*' | wc -l | tr -d ' ')" -ge 1 ]; then t_ok; else t_bad "rc $rc kept [$kept]"; fi
t_case '--keep: without it nothing is printed about a kept folder'
case "$(fx_run)" in *'kept run folder'*) t_bad 'printed' ;; *) t_ok ;; esac
case "$kept" in "$given"/soa-run.*) rm -rf -- "$kept" ;; esac
assert_eq "$(left)" 0

# ---- --shard ----------------------------------------------------------------
all_tests="$(find "$SOA_ROOT/tests" -maxdepth 1 -name 'test_*.sh' | LC_ALL=C sort)"
union=''
for n in 1 2 3 4; do
    part="$(bash "$SOA_ROOT/tests/run.sh" --list --shard "$n/4")"
    t_case "shard $n/4 is not empty"
    [ -n "$part" ] && t_ok || t_bad 'empty'
    union="$union$part"$'\n'
done
t_case 'shards: every test file is in exactly one of the 4 shards'
assert_eq "$(printf '%s' "$union" | grep -v '^$' | LC_ALL=C sort)" "$all_tests"
t_case 'shards: no file appears twice'
assert_eq "$(printf '%s' "$union" | grep -v '^$' | LC_ALL=C sort | uniq -d | wc -l | tr -d ' ')" 0
t_case 'shards: the split is the same every time'
assert_eq "$(bash "$SOA_ROOT/tests/run.sh" --list --shard 3/4)" "$(bash "$SOA_ROOT/tests/run.sh" --list --shard 3/4)"
t_case 'shards: 1/1 is the whole suite'
assert_eq "$(bash "$SOA_ROOT/tests/run.sh" --list --shard 1/1)" "$all_tests"
t_case 'shards: with no --shard the list is the whole suite'
assert_eq "$(bash "$SOA_ROOT/tests/run.sh" --list)" "$all_tests"
for bad in 0/4 5/4 x 1/0 4; do
    t_case "shards: a bad value [$bad] is refused with status 2"
    bash "$SOA_ROOT/tests/run.sh" --list --shard "$bad" >/dev/null 2>&1; assert_rc $? 2
done
t_case 'shards: the syntax and shellcheck steps run in shard 1 only'
out1="$(cd "$fx" && TMPDIR="$given" bash tests/run.sh --shard 1/4 no-such-test 2>&1 </dev/null)"
out2="$(cd "$fx" && TMPDIR="$given" bash tests/run.sh --shard 2/4 no-such-test 2>&1 </dev/null)"
[[ "$out1" == *'== syntax'* ]] && [[ "$out2" != *'== syntax'* ]] && [[ "$out2" == *'== tests'* ]] && t_ok || t_bad "$out2"
t_case 'shards: --no-static skips them everywhere'
case "$(cd "$fx" && TMPDIR="$given" bash tests/run.sh --no-static no-such-test 2>&1 </dev/null)" in *'== syntax'*) t_bad 'ran' ;; *) t_ok ;; esac


# ---- more of what the guard sees ------------------------------------------------
printf 'aaaa\n' >"$decoy_co/untracked.txt"
t_case 'guard: an untracked file overwritten with the same length is caught (contents are hashed)'
fx_reset; fx_test untracked_same 'printf "bbbb\n" >"$DECOY_CO/untracked.txt"'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_untracked_same.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
printf 'aaaa\n' >"$decoy_co/untracked.txt"
t_case 'guard: more untracked files than the limit fails the run before any test, saying how many and how to raise it'
fx_reset; fx_test untracked_big 'echo should-not-run >>"$T_TMP/ran"'
out="$(SOA_GUARD_UNTRACKED_MAX=0 fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'1 untracked files, more than the limit of 0'* ]] && [[ "$out" == *'SOA_GUARD_UNTRACKED_MAX'* ]] && [[ "$out" != *'fixture'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: raising the limit hashes them all and the same-second overwrite is caught without any sleep'
fx_reset; fx_test untracked_raised 'printf "cccc\n" >"$DECOY_CO/untracked.txt"'
out="$(SOA_GUARD_UNTRACKED_MAX=5 fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_untracked_raised.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
printf 'aaaa\n' >"$decoy_co/untracked.txt"
rm -f "$decoy_co/untracked.txt"

# a git config that is a link, written through
real_gc="$T_TMP/real-gitconfig"; printf '[user]\n\tname = real\n' >"$real_gc"; link_gc="$T_TMP/link-gitconfig"; ln -s "$real_gc" "$link_gc"
export DECOY_GITLINK="$link_gc"
t_case 'guard: a global git config that is a link and is written through is caught'
fx_reset; fx_test gitlink 'echo "[core]" >>"$DECOY_GITLINK"'
out="$(FX_GIT="$link_gc" fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_gitlink.sh changed the real global git config'* ]] && t_ok || t_bad "rc $rc: $out"
# a launcher folder that is a link, with a file changed beneath it
real_cfg="$T_TMP/real-cfg"; mkdir -p "$real_cfg" "$decoy_home/.config"; printf 'one\n' >"$real_cfg/f"; ln -s "$real_cfg" "$decoy_home/.config/son-of-anton"
export DECOY_REALCFG="$real_cfg"
t_case 'guard: a launcher folder that is a link, with a file changed beneath it, is caught'
fx_reset; fx_test cfglink 'echo two >"$DECOY_REALCFG/f"'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *"FAIL guard: test_cfglink.sh changed the launcher's folders in the real home"* ]] && t_ok || t_bad "rc $rc: $out"
rm -rf "$decoy_home/.config"

# the runner's own git calls ignore the caller's git environment
other="$T_TMP/othergit"; mkdir -p "$other"; git -C "$other" init -q; printf 'x\n' >"$other/o.txt"; git -C "$other" add -A; git -C "$other" commit -q -m other
t_case 'guard: GIT_DIR set by the caller does not move the guard to another repository'
fx_reset; fx_test gitenv 'echo more >>"$DECOY_CO/file.txt"'
out="$(GIT_DIR="$other/.git" GIT_WORK_TREE="$other" fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_gitenv.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
git -C "$decoy_co" checkout -q -- file.txt
t_case 'guard: a git that fails makes the run fail with a plain line (the guard could not look)'
printf '#!/bin/sh\nexit 1\n' | t_stub git
fx_reset; fx_test gitfail ':'
out="$(fx_run)"; rc=$?
rm -f "$T_TMP/bin/git"
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: could not look'* ]] && t_ok || t_bad "rc $rc: $out"

t_case 'guard: a test file that exports SOA_GUARD_* cannot blind the guard for itself or the files after it'
fx_reset; fx_test blind1 'export SOA_GUARD_HOME=/nonexistent SOA_GUARD_CHECKOUT=/nonexistent SOA_GUARD_STUBS=/nonexistent SOA_GUARD_GITCONFIG=/nonexistent; echo x >"$DECOY_HOME/.local/bin/blinded"'
fx_test blind2 'echo y >"$DECOY_HOME/.local/bin/blinded2"'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_blind1.sh changed the real ~/.local/bin folder'* ]] && [[ "$out" == *'FAIL guard: test_blind2.sh changed the real ~/.local/bin folder'* ]] && t_ok || t_bad "rc $rc: $out"
rm -f "$decoy_home/.local/bin/blinded" "$decoy_home/.local/bin/blinded2"

# ---- the run folder itself cannot be steered ----------------------------------
t_case 'clean-up: a run folder swapped for a link to a decoy: the decoy is entirely unchanged and the runner says so'
decoy_run="$T_TMP/decoy-run"; rm -rf "$decoy_run"; mkdir -p "$decoy_run/keep"; printf 'precious\n' >"$decoy_run/keep/f"
decoy_before="$(cd "$decoy_run" && find . -printf '%p %y %s %m %T@\n' | sort; find . -type f -exec cksum {} +)"
slow_run
name="$(find "$given" -mindepth 1 -maxdepth 1 -name 'soa-run.*' -printf '%f\n' | head -1)"
mv "$given/$name" "$given/$name.real" && ln -s "$decoy_run" "$given/$name"
wait "$run_pid"; rc=$?
decoy_after="$(cd "$decoy_run" && find . -printf '%p %y %s %m %T@\n' | sort; find . -type f -exec cksum {} +)"
if [ "$decoy_after" = "$decoy_before" ] && [ "$rc" -ne 0 ] && [[ "$(cat "$T_TMP/slow.out")" == *'run folder was replaced'* ]]; then t_ok; else t_bad "rc $rc: $(cat "$T_TMP/slow.out")"; fi
rm -rf "$given/${name:?}" "$given/${name:?}.real"
t_case 'clean-up: an ancestor of the run folder retargeted to a decoy holding a same-named folder: the decoy survives'
mkdir -p "$T_TMP/slowbase"; decoy_anc="$T_TMP/decoy-anc"; rm -rf "$decoy_anc"
SLOW_TMPDIR="$T_TMP/slowbase" slow_run
name="$(find "$T_TMP/slowbase" -mindepth 1 -maxdepth 1 -name 'soa-run.*' -printf '%f\n' | head -1)"
mkdir -p "$decoy_anc/$name/keep"
mv "$T_TMP/slowbase" "$T_TMP/slowbase.real" && ln -s "$decoy_anc" "$T_TMP/slowbase"
wait "$run_pid"
if [ -d "$decoy_anc/$name/keep" ] && [[ "$(cat "$T_TMP/slow.out")" == *'run folder not removed'* ]]; then t_ok; else t_bad "$(cat "$T_TMP/slow.out")"; fi
rm -rf "$T_TMP/slowbase" "$T_TMP/slowbase.real"

# ---- links: mode and content of what they point at ---------------------------------
real_tool="$T_TMP/real-tool"; printf '#!/bin/sh\nexit 0\n' >"$real_tool"; chmod 755 "$real_tool"
export DECOY_REALTOOL="$real_tool"
ln -s "$real_tool" "$decoy_home/.local/bin/soa"
t_case 'guard: a linked tool that loses its executable bit is caught'
fx_reset; fx_test linkmode 'chmod 644 "$DECOY_REALTOOL"'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_linkmode.sh changed the soa program in the real ~/.local/bin'* ]] && t_ok || t_bad "rc $rc: $out"
chmod 755 "$real_tool"
t_case 'guard: a linked file overwritten with the same size within the same second is caught'
fx_reset; fx_test linksame 'printf "#!/bin/sh\nexit 1\n" >"$DECOY_REALTOOL"'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_linksame.sh changed the soa program in the real ~/.local/bin'* ]] && t_ok || t_bad "rc $rc: $out"
printf '#!/bin/sh\nexit 0\n' >"$real_tool"
t_case 'guard: a linked file rewritten with the same size and the same time stamp is caught by its content'
fx_reset; fx_test linkcontent 'touch -r "$DECOY_REALTOOL" "$T_TMP/stamp"; printf "#!/bin/sh\nexit 2\n" >"$DECOY_REALTOOL"; touch -r "$T_TMP/stamp" "$DECOY_REALTOOL"'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_linkcontent.sh changed the soa program in the real ~/.local/bin'* ]] && t_ok || t_bad "rc $rc: $out"
printf '#!/bin/sh\nexit 0\n' >"$real_tool"
rm -f "$decoy_home/.local/bin/soa"

# ---- a place that cannot be inspected fails the run ---------------------------------
t_case 'guard: an unreadable guarded folder fails the run before any test, naming the place'
if [ "$(id -u)" = 0 ]; then echo 'note: running as root, so the unreadable folder case is skipped'; t_ok; else
    mkdir -p "$decoy_home/.config/son-of-anton"; chmod 000 "$decoy_home/.config/son-of-anton"
    fx_reset; fx_test unreadable 'echo ran >>"$T_TMP/ran"'
    out="$(fx_run)"; rc=$?
    chmod 755 "$decoy_home/.config/son-of-anton"; rm -rf "$decoy_home/.config"
    [ "$rc" -ne 0 ] && [[ "$out" == *'could not look before the first test (could not inspect '*'.config/son-of-anton)'* ]] && [[ "$out" != *'fixture'* ]] && t_ok || t_bad "rc $rc: $out"
fi
t_case 'guard: a failing find fails the run before any test'
printf '#!/bin/sh\ncase "$*" in *son-of-anton*) exit 1 ;; esac\nexec /usr/bin/find "$@"\n' | t_stub find
mkdir -p "$decoy_home/.config/son-of-anton"
fx_reset; fx_test findfail ':'
out="$(fx_run)"; rc=$?
rm -f "$T_TMP/bin/find"; rm -rf "$decoy_home/.config"
[ "$rc" -ne 0 ] && [[ "$out" == *'could not look before the first test (could not inspect '*'son-of-anton)'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: a place that does not exist is fine (recorded as absent)'
fx_reset; fx_test absent_ok ':'
out="$(fx_run)"; rc=$?
assert_rc "$rc" 0

# ---- the guard writes no files ----------------------------------------------------
t_case 'guard: the guard functions write no files (no redirect to a file, rm, mv, mkdir, cp, tee, touch)'
guard_src="$(awk '/^guard_[a-z_]*\(\) *\{/ { on = 1 } on { print } /^\}/ { on = 0 }' "$SOA_ROOT/tests/run.sh" | grep -av '^[[:space:]]*#')"
stripped="$(printf '%s\n' "$guard_src" | sed -e 's#2>/dev/null##g' -e 's#>/dev/null##g' -e 's#2>&1##g')"
bad_lines="$(printf '%s\n' "$stripped" | grep -anE '>|(^|[^[:alnum:]_-])(rm|mv|mkdir|cp|tee|touch|ln)([^[:alnum:]_-]|$)' | grep -av "printf '" || true)"
[ -n "$guard_src" ] && [ -z "$bad_lines" ] && t_ok || t_bad "found: $bad_lines"
t_case 'guard: there is no .guard folder in the run folder'
fx_reset; fx_test noguarddir 'test ! -e "$TMPDIR/.guard" || echo "FAIL guard folder exists"'
out="$(fx_run)"; rc=$?
assert_rc "$rc" 0

t_case 'clean-up: TMPDIR reached through a link that is retargeted mid-run: nothing is written to the new target and the old folder is cleaned'
mkdir -p "$T_TMP/lnreal" "$T_TMP/lndecoy"; ln -s "$T_TMP/lnreal" "$T_TMP/lnk"
SLOW_BODY='echo ready >"$READY"; sleep 2; mkdir -p "$TMPDIR/late-write"' SLOW_TMPDIR="$T_TMP/lnk" slow_run
rm -f "$T_TMP/lnk" && ln -s "$T_TMP/lndecoy" "$T_TMP/lnk"
wait "$run_pid"; rc=$?
if [ "$rc" -eq 0 ] && [ "$(find "$T_TMP/lndecoy" -mindepth 1 | wc -l | tr -d ' ')" = 0 ] && [ "$(find "$T_TMP/lnreal" -mindepth 1 | wc -l | tr -d ' ')" = 0 ]; then t_ok; else t_bad "rc $rc decoy: $(find "$T_TMP/lndecoy" -mindepth 1) real: $(find "$T_TMP/lnreal" -mindepth 1) $(cat "$T_TMP/slow.out")"; fi
rm -rf "$T_TMP/lnk" "$T_TMP/lnreal" "$T_TMP/lndecoy"

# ---- absent is decided by listing the parent ---------------------------------------
t_case 'guard: a place under an unreadable parent fails the run, naming the place'
if [ "$(id -u)" = 0 ]; then echo 'note: running as root, so the unreadable parent case is skipped'; t_ok; else
    mkdir -p "$decoy_home/.local/state"; chmod 000 "$decoy_home/.local/state"
    fx_reset; fx_test unreadparent 'echo ran >>"$T_TMP/ran"'
    out="$(fx_run)"; rc=$?
    chmod 755 "$decoy_home/.local/state"; rm -rf "$decoy_home/.local/state"
    [ "$rc" -ne 0 ] && [[ "$out" == *'could not look before the first test (could not inspect '*'.local/state/son-of-anton)'* ]] && t_ok || t_bad "rc $rc: $out"
fi
t_case 'guard: a link whose target sits under an unreadable folder fails the run, naming the link'
if [ "$(id -u)" = 0 ]; then echo 'note: running as root, so the unreadable target case is skipped'; t_ok; else
    mkdir -p "$T_TMP/locked/inner"; chmod 000 "$T_TMP/locked"
    ln -s "$T_TMP/locked/inner/tool" "$decoy_home/.local/bin/soa"
    fx_reset; fx_test unreadtarget ':'
    out="$(fx_run)"; rc=$?
    chmod 755 "$T_TMP/locked"; rm -rf "$T_TMP/locked" "$decoy_home/.local/bin/soa"
    [ "$rc" -ne 0 ] && [[ "$out" == *'could not look before the first test (could not inspect '*'.local/bin/soa)'* ]] && t_ok || t_bad "rc $rc: $out"
fi
t_case 'guard: a genuinely dangling link is fine'
ln -s "$T_TMP/no-such-folder/tool" "$decoy_home/.local/bin/soa"
fx_reset; fx_test dangling ':'
out="$(fx_run)"; rc=$?
rm -f "$decoy_home/.local/bin/soa"
assert_rc "$rc" 0

# ---- a guarded folder made unreadable partway through stops the run ----------------
t_case 'guard: a folder made unreadable by a test file stops the run: later files do not run, the place is named'
if [ "$(id -u)" = 0 ]; then echo 'note: running as root, so the unreadable-midway case is skipped'; t_ok; else
    mkdir -p "$decoy_home/.config/son-of-anton"; rm -f "$T_TMP/ranlater"; export RANLATER="$T_TMP/ranlater"
    fx_reset; fx_test a_breaks 'chmod 000 "$DECOY_HOME/.config/son-of-anton"'
    fx_test b_later 'echo ran >"$RANLATER"'
    out="$(fx_run)"; rc=$?
    chmod 755 "$decoy_home/.config/son-of-anton"; rm -rf "$decoy_home/.config"
    [ "$rc" -ne 0 ] && [ ! -e "$RANLATER" ] && [[ "$out" == *'FAIL guard: could not look after test_a_breaks.sh (could not inspect '*'.config/son-of-anton)'* ]] && t_ok || t_bad "rc $rc ran: $(ls "$RANLATER" 2>&1): $out"
fi

# ---- the guard cannot be pointed at the wrong place by accident ---------------------
run_plain() { (cd "$fx" && TMPDIR="$given" "$@" bash tests/run.sh --no-static no-such-test 2>&1 </dev/null); }
t_case 'guard: an empty HOME is refused before anything runs'
fx_reset; fx_test homeless ':'
out="$(run_plain env HOME= )"; rc=$?
[ "$rc" -eq 2 ] && [[ "$out" == *'HOME is empty or not an existing folder'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: a HOME that is not a folder is refused'
out="$(run_plain env HOME="$T_TMP/no-such-home")"; rc=$?
[ "$rc" -eq 2 ] && [[ "$out" == *'HOME is empty or not an existing folder'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: an inherited SOA_GUARD_HOME is refused without SOA_GUARD_OVERRIDE_OK=1, and nothing runs'
out="$(run_plain env SOA_GUARD_HOME=/nonexistent)"; rc=$?
[ "$rc" -eq 2 ] && [[ "$out" == *'SOA_GUARD_HOME is set'* ]] && [[ "$out" != *'== tests'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: with SOA_GUARD_OVERRIDE_OK=1 it runs and prints one line per watched place'
out="$(run_plain env SOA_GUARD_HOME="$decoy_home" SOA_GUARD_OVERRIDE_OK=1)"; rc=$?
n="$(printf '%s\n' "$out" | grep -c '^guard watches ')"
[ "$rc" -eq 0 ] && [ "$n" -eq 4 ] && [[ "$out" == *"guard watches the real home: $decoy_home"* ]] && t_ok || t_bad "rc $rc lines $n: $out"
t_case 'guard: with no override nothing extra is printed'
out="$(run_plain env)"; rc=$?
case "$out" in *'guard watches'*) t_bad "$out" ;; *) t_ok ;; esac

# ---- what is in the checkout's .git ---------------------------------------------------
t_case 'guard: a repo config value set by a test file fails the run'
fx_reset; fx_test gitcfg 'git -C "$DECOY_CO" config user.name accident'
out="$(fx_run)"; rc=$?
git -C "$decoy_co" config --unset user.name
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_gitcfg.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: a hook written by a test file fails the run'
fx_reset; fx_test githook 'printf "#!/bin/sh\nexit 0\n" >"$DECOY_CO/.git/hooks/pre-commit"; chmod 755 "$DECOY_CO/.git/hooks/pre-commit"'
out="$(fx_run)"; rc=$?
rm -f "$decoy_co/.git/hooks/pre-commit"
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_githook.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: a branch made by a test file fails the run'
fx_reset; fx_test gitbranch 'git -C "$DECOY_CO" branch stray'
out="$(fx_run)"; rc=$?
git -C "$decoy_co" branch -q -D stray
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_gitbranch.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: a stash made by a test file fails the run'
fx_reset; fx_test gitstash 'echo more >>"$DECOY_CO/file.txt"; git -C "$DECOY_CO" stash -q'
out="$(fx_run)"; rc=$?
git -C "$decoy_co" stash drop -q 2>/dev/null; git -C "$decoy_co" checkout -q -- file.txt
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_gitstash.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"

t_case 'guard: another worktree committing on its own branch during the run does not fail it'
git -C "$decoy_co" worktree add -q -b other-lane "$T_TMP/other-wt" 2>/dev/null
export DECOY_WT="$T_TMP/other-wt"
fx_reset; fx_test othercommit 'git -C "$DECOY_WT" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m elsewhere'
out="$(fx_run)"; rc=$?
[ "$rc" -eq 0 ] && t_ok || t_bad "rc $rc: $out"
git -C "$decoy_co" worktree remove --force "$T_TMP/other-wt" 2>/dev/null; git -C "$decoy_co" branch -q -D other-lane 2>/dev/null
t_case 'guard: a worktree added by a test file fails the run'
fx_reset; fx_test addwt 'git -C "$DECOY_CO" worktree add -q "$T_TMP/added-wt" -b added-lane'
out="$(fx_run)"; rc=$?
git -C "$decoy_co" worktree prune; git -C "$decoy_co" branch -q -D added-lane 2>/dev/null
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_addwt.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: a branch deleted by a test file fails the run'
git -C "$decoy_co" branch spare
fx_reset; fx_test delbranch 'git -C "$DECOY_CO" branch -q -D spare'
out="$(fx_run)"; rc=$?
git -C "$decoy_co" branch -q -D spare 2>/dev/null
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_delbranch.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: the current branch moved by a test file fails the run'
fx_reset; fx_test movebranch 'git -C "$DECOY_CO" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m moved'
out="$(fx_run)"; rc=$?
git -C "$decoy_co" reset -q --hard HEAD~1
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_movebranch.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"

t_case 'runner: a test file started by the runner has INT at its default (a child sent INT dies of it), even when the runner itself starts with INT ignored'
fx_reset; fx_test sigdefault 'bash -c "kill -INT \$\$; sleep 1; echo survived" >"$T_TMP/sig.out" 2>&1; if grep -q survived "$T_TMP/sig.out"; then echo "FAIL signals were ignored"; fi'
out="$( trap '' INT; fx_run )"; rc=$?
[ "$rc" -eq 0 ] && [[ "$out" != *'signals were ignored'* ]] && t_ok || t_bad "rc $rc: $out"

# ---- what a test file leaves running --------------------------------------------------
t_case 'guard: a process left running by a killed test file fails that file, names the process and is stopped'
fx_reset; fx_test leaker '( setsid sleep 47 </dev/null >/dev/null 2>&1 & ); kill -KILL $$'
out="$(fx_run)"; rc=$?
leak_pid="$(printf '%s\n' "$out" | sed -n 's/.*test_leaker.sh left a process running in its sandbox: \([0-9]*\) sleep 47.*/\1/p' | head -1)"
if [ "$rc" -ne 0 ] && [ -n "$leak_pid" ] && ! kill -0 "$leak_pid" 2>/dev/null; then t_ok; else t_bad "rc $rc pid [$leak_pid]: $out"; fi
t_case 'helpers: a detached process of a file that ends normally is stopped by the file clean-up, by its token'
fx_reset; fx_test detached '( setsid sleep 46 </dev/null >/dev/null 2>&1 & )'
out="$(fx_run)"; rc=$?
[ "$rc" -eq 0 ] && [[ "$out" != *'left a process'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: a forked writer loop left by a killed test file is named and stopped, and its folder does not come back'
fx_reset; fx_test forkloop "$FORKLOOP"' & kill -KILL $$'
out="$(fx_run)"; rc=$?
# The loop is the entry "PID bash .../test_forkloop.sh" (a "sleep 0.2" child may be listed first).
loop_pid="$(grep -ao '[0-9][0-9]* bash [^ ;]*test_forkloop.sh' <<<"$out" | head -1 | cut -d' ' -f1)"
sleep 2
if [ -n "$loop_pid" ] && ! kill -0 "$loop_pid" 2>/dev/null && [ "$(left)" = 0 ]; then t_ok; else t_bad "pid [$loop_pid] left: $(find "$given" -mindepth 1 | head -3): $out"; fi
t_case 'helpers: a forked subshell of a test file ending does not stop the test file own background job or remove its sandbox'
fx_reset; fx_test forkedsub 'sleep 30 & bg=$!; ( _t_cleanup_all; t_cleanup ); if ! kill -0 "$bg" 2>/dev/null; then t_bad "background job was stopped by a forked subshell"; fi; [ -d "$T_TMP" ] || t_bad "sandbox removed by a forked subshell"; kill "$bg" 2>/dev/null; wait "$bg" 2>/dev/null'
out="$(fx_run)"; rc=$?
[ "$rc" -eq 0 ] && [[ "$out" != *'FAIL'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: the fork loop of a killed run ends by itself within seconds (round count bound), with no clean-up running'
# 10 rounds (2 s). The runner and then the fixture's own shell are killed with SIGKILL, so no
# clean-up can stop the loop; only its own bound can.
fx_reset; fx_raw killedloop "t_sandbox; $FORKLOOP & echo \$\$ >\"\$READY\"; wait"
rm -f "$T_TMP/ready2"
env -C "$fx" LOOP_ROUNDS=10 READY="$T_TMP/ready2" SOA_GUARD_OVERRIDE_OK=1 TMPDIR="$given" SOA_GUARD_HOME="$decoy_home" SOA_GUARD_GITCONFIG="$decoy_git" \
    SOA_GUARD_CHECKOUT="$decoy_co" SOA_GUARD_STUBS="$fx/tests/stubs" bash tests/run.sh --no-static >"$T_TMP/kl.out" 2>&1 </dev/null &
kl_pid=$!
t_wait_for test -s "$T_TMP/ready2"
kill -KILL "$kl_pid" 2>/dev/null; wait "$kl_pid" 2>/dev/null
kill -KILL "$(cat "$T_TMP/ready2")" 2>/dev/null
sleep 0.5
kl_alive="$(pgrep -f "$fx/tests/test_killedloop.sh" | tr '\n' ' ')"
sleep 5
kl_left="$(pgrep -f "$fx/tests/test_killedloop.sh" | tr '\n' ' ')"
# Whatever survived is stopped by pid, so this test leaks nothing itself.
for p in $kl_left; do kill -KILL "$p" 2>/dev/null; done
[ -n "$kl_alive" ] && [ -z "$kl_left" ] && t_ok || t_bad "alive just after: [$kl_alive], still running 5 s later: [$kl_left]"
t_case 'guard: a leftover that holds the test output open does not hang the runner'
fx_reset; fx_test holdout 'setsid sleep 40 & kill -KILL $$'
hold_start=$SECONDS
out="$(fx_run)"; rc=$?
hold_secs=$((SECONDS - hold_start))
[ "$hold_secs" -lt 25 ] && [[ "$out" == *'left a process running'* ]] && t_ok || t_bad "took ${hold_secs}s: $out"
t_case 'helpers: a nested test shell ending does not stop the test file that started it (it carries the same token)'
fx_reset; fx_test nested 'bash -c "source \"$TESTS_DIR/helpers.sh\"; t_sandbox; t_finish" >/dev/null 2>&1; echo after >"$T_TMP/after"'
out="$(fx_run)"; rc=$?
[ "$rc" -eq 0 ] && [[ "$out" != *'exited with'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'helpers: a detached nested test shell ending does not stop the test file that started it'
fx_reset; fx_test detnested '( setsid bash -c "source \"$TESTS_DIR/helpers.sh\"; t_sandbox; sleep 1; t_finish" </dev/null >/dev/null 2>&1 & ); sleep 3; : >"$T_TMP/after"'
out="$(fx_run)"; rc=$?
[ "$rc" -eq 0 ] && [[ "$out" != *'exited with'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: a child that is only still exiting is not blamed (bounded wait)'
fx_reset; fx_test slowexit '( setsid sleep 2 </dev/null >/dev/null 2>&1 & ); kill -KILL $$'
out="$(fx_run)"; rc=$?
[[ "$out" != *'left a process running'* ]] && t_ok || t_bad "$out"
t_case 'runner: a test file with no exit status coming back is a failure'
fx_reset; fx_test nostatus 'kill -KILL $PPID'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'no exit status came back'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'runner: its own stderr is empty for a passing file, even with a process whose environment cannot be read'
if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import ctypes, time; ctypes.CDLL(None).prctl(4, 0, 0, 0, 0); time.sleep(40)' & nodump_pid=$!
    sleep 0.5
    fx_reset; fx_test quiet ':'
    errout="$(cd "$fx" && TMPDIR="$given" SOA_GUARD_OVERRIDE_OK=1 SOA_GUARD_HOME="$decoy_home" SOA_GUARD_GITCONFIG="$decoy_git" SOA_GUARD_CHECKOUT="$decoy_co" SOA_GUARD_STUBS="$fx/tests/stubs" bash tests/run.sh --no-static 2>&1 >/dev/null </dev/null)"
    kill "$nodump_pid" 2>/dev/null; wait "$nodump_pid" 2>/dev/null
    [ -z "$errout" ] && t_ok || t_bad "stderr: $errout"
else
    echo 'note: python3 is not installed, so the stderr case is skipped'; t_ok
fi

# ---- a test file must say how it ended --------------------------------------------------
t_case 'runner: a test file that prints a FAIL line and exits 0 is reported as failed'
fx_reset; fx_raw failprint 'echo "FAIL something broke"; echo "test_failprint.sh: 0 passed, 1 failed"; exit 0'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL something broke'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'runner: a test file that never calls t_finish is reported as failed, naming the file'
fx_reset; fx_raw nofinish 't_sandbox; t_case x; t_ok; t_cleanup'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'test_nofinish.sh printed no summary line'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'runner: a test file that prints a not ok line is reported as failed'
fx_reset; fx_raw notok 'echo "not ok 1 - broken"; echo "test_notok.sh: 1 passed, 0 failed"'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'test_notok.sh printed 1 "not ok"'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'runner: a foreign summary line from another file does not stand in for the file own summary'
fx_reset; fx_raw foreign 'echo "test_other.sh: 3 passed, 0 failed"; exit 0'
out="$(fx_run)"; rc=$?
[ "$rc" -ne 0 ] && [[ "$out" == *'test_foreign.sh printed no summary line of its own'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'runner: a test file that calls t_finish and passes is not blamed'
fx_reset; fx_raw fine 't_sandbox; t_case x; t_ok; t_finish'
out="$(fx_run)"; rc=$?
[ "$rc" -eq 0 ] && t_ok || t_bad "rc $rc: $out"

# ---- a merge or rebase a test file leaves in progress ------------------------------------
t_case 'guard: a merge left in progress by a test file fails the run'
git -C "$decoy_co" branch side && git -C "$decoy_co" checkout -q side && git -C "$decoy_co" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m side-only && git -C "$decoy_co" checkout -q -
fx_reset; fx_test midmerge 'git -C "$DECOY_CO" -c user.name=t -c user.email=t@example.invalid merge -q --no-commit --no-ff side'
out="$(fx_run)"; rc=$?
git -C "$decoy_co" merge --abort 2>/dev/null; git -C "$decoy_co" branch -q -D side
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_midmerge.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: a rebase left in progress by a test file fails the run'
fx_reset; fx_test midrebase 'mkdir "$DECOY_CO/.git/rebase-merge"'  # a stopped rebase that has not moved HEAD yet
out="$(fx_run)"; rc=$?
rmdir "$decoy_co/.git/rebase-merge" 2>/dev/null
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_midrebase.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"

# ---- the checkout as a linked worktree, with neighbours doing ordinary git work ----------
lw_main="$T_TMP/lw-main"; lw="$T_TMP/lw-co"; nb="$T_TMP/lw-nb"
git init -q "$lw_main" && printf 'one\n' >"$lw_main/file.txt" && git -C "$lw_main" add -A && git -C "$lw_main" -c user.name=t -c user.email=t@example.invalid commit -q -m first
git -C "$lw_main" branch -M other && git -C "$lw_main" branch main
git -C "$lw_main" worktree add -q "$lw" -b lw-branch && git -C "$lw_main" worktree add -q "$nb" -b nb-branch
export DECOY_LW="$lw" DECOY_NB="$nb" DECOY_LWMAIN="$lw_main"
t_case 'guard: with the checkout a linked worktree, a neighbour making a branch, tag, worktree, upstream, stash and gc does not fail the run, and one line says so'
fx_reset; fx_test neighbour 'g() { git -C "$DECOY_NB" -c user.name=t -c user.email=t@example.invalid "$@"; }; g branch nbb; g tag t9; g worktree add -q "$T_TMP/lw-extra" -b extra; g config branch.nbb.remote origin; echo two >>"$DECOY_NB/file.txt"; g stash -q; git -C "$DECOY_LWMAIN" gc -q'
out="$(FX_CO="$lw" fx_run)"; rc=$?
git -C "$lw_main" worktree remove --force "$T_TMP/lw-extra" 2>/dev/null; git -C "$lw_main" branch -q -D extra nbb 2>/dev/null; git -C "$lw_main" tag -d t9 >/dev/null 2>&1; git -C "$lw_main" stash clear
[ "$rc" -eq 0 ] && [[ "$out" == *"other worktrees share this repository: only this worktree's own git state is checked"* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: with the checkout a linked worktree, its own HEAD moved by a test file fails the run'
fx_reset; fx_test ownhead 'git -C "$DECOY_LW" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m mine'
out="$(FX_CO="$lw" fx_run)"; rc=$?
git -C "$lw" reset -q --hard HEAD~1
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_ownhead.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: with the checkout a linked worktree, a hook written by a test file fails the run'
fx_reset; fx_test lwhook 'mkdir -p "$DECOY_LWMAIN/.git/hooks"; printf "#!/bin/sh\n" >"$DECOY_LWMAIN/.git/hooks/post-commit"'
out="$(FX_CO="$lw" fx_run)"; rc=$?
rm -f "$lw_main/.git/hooks/post-commit"
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_lwhook.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: with the checkout a linked worktree, core.hooksPath set by a test file fails the run'
fx_reset; fx_test hookspath 'git -C "$DECOY_LWMAIN" config core.hooksPath "$T_TMP/elsewhere"'
out="$(FX_CO="$lw" fx_run)"; rc=$?
git -C "$lw_main" config --unset core.hooksPath
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_hookspath.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: with the checkout a linked worktree, objects/info/alternates written by a test file fails the run'
fx_reset; fx_test alternates 'mkdir -p "$DECOY_LWMAIN/.git/objects/info"; echo /nowhere >"$DECOY_LWMAIN/.git/objects/info/alternates"'
out="$(FX_CO="$lw" fx_run)"; rc=$?
rm -f "$lw_main/.git/objects/info/alternates"
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_alternates.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
t_case 'guard: with the checkout a linked worktree, deleting the default branch (main) fails the run'
fx_reset; fx_test delmain 'git -C "$DECOY_LWMAIN" branch -q -D main'
out="$(FX_CO="$lw" fx_run)"; rc=$?
git -C "$lw_main" branch -q main 2>/dev/null
[ "$rc" -ne 0 ] && [[ "$out" == *'FAIL guard: test_delmain.sh changed the working checkout'* ]] && t_ok || t_bad "rc $rc: $out"
git -C "$lw_main" worktree remove --force "$lw" 2>/dev/null; git -C "$lw_main" worktree remove --force "$nb" 2>/dev/null

t_case 'helpers: a test file that is killed stops its own background writers, and nothing is recreated later'
cat >"$T_TMP/killed.sh" <<'EOS'
source "$1/helpers.sh"
t_sandbox
for i in 1 2 3; do ( n=0; while [ "$n" -lt 300 ]; do mkdir -p "$HOME/w"; : >"$HOME/w/f$i"; sleep 0.1; n=$((n + 1)); done ) & done
echo ready >"$2"
wait
EOS
rm -f "$T_TMP/killed.ready"; rm -rf "$given"; mkdir -p "$given"
TMPDIR="$given" bash "$T_TMP/killed.sh" "$TESTS_DIR" "$T_TMP/killed.ready" >/dev/null 2>&1 &
killed_pid=$!
t_wait_for test -e "$T_TMP/killed.ready"
kill -TERM "$killed_pid"; wait "$killed_pid" 2>/dev/null
sleep 3
if [ "$(left)" = 0 ]; then t_ok; else t_bad "recreated: $(find "$given" -mindepth 1 | head -5)"; fi
t_case 'runner: TERM is passed on to the running test file, so the run stops promptly'
fx_reset; fx_test hangs 'echo $$ >"$READY.pid"; sleep 25 & echo $! >"$READY.sleep"; echo ready >"$READY"; wait'
rm -f "$T_TMP/ready" "$T_TMP/ready.pid" "$T_TMP/ready.sleep"
env -C "$fx" READY="$T_TMP/ready" SOA_GUARD_OVERRIDE_OK=1 TMPDIR="$given" SOA_GUARD_HOME="$decoy_home" SOA_GUARD_GITCONFIG="$decoy_git" \
    SOA_GUARD_CHECKOUT="$decoy_co" SOA_GUARD_STUBS="$fx/tests/stubs" bash tests/run.sh --no-static >"$T_TMP/hang.out" 2>&1 </dev/null &
hang_pid=$!
t_wait_for test -s "$T_TMP/ready"
hang_start=$SECONDS
kill -TERM "$hang_pid"; wait "$hang_pid"; rc=$?
hang_secs=$((SECONDS - hang_start))
hang_alive=''
for hp in "$T_TMP/ready.pid" "$T_TMP/ready.sleep"; do kill -0 "$(cat "$hp" 2>/dev/null)" 2>/dev/null && hang_alive="$hang_alive $hp"; done
if [ "$rc" -eq 143 ] && [ "$hang_secs" -lt 12 ] && [ "$(left)" = 0 ] && [ -z "$hang_alive" ]; then t_ok; else t_bad "rc $rc after ${hang_secs}s, still alive:$hang_alive, left: $(find "$given" -mindepth 1 | head -3)"; fi
t_case 'runner: --list honours the name pattern'
assert_eq "$(bash "$SOA_ROOT/tests/run.sh" --list test_tidy)" "$SOA_ROOT/tests/test_tidy.sh"

# ---- the temp folder's name must not matter -----------------------------------
t_case 'a real test file passes when TMPDIR is a folder named with scratch, workspace and a space'
odd="$T_TMP/my scratch workspace dir"; mkdir -p "$odd"
out="$(cd "$SOA_ROOT" && TMPDIR="$odd" SOA_GUARD_OVERRIDE_OK=1 SOA_GUARD_HOME="$decoy_home" SOA_GUARD_GITCONFIG="$decoy_git" SOA_GUARD_CHECKOUT="$decoy_co" bash tests/run.sh --no-static test_tidy 2>&1 </dev/null)"; rc=$?
[ "$rc" -eq 0 ] && [[ "$out" == *'0 failed'* ]] && t_ok || t_bad "rc $rc: $out"
t_case '...and the odd folder is empty again afterwards'
assert_eq "$(find "$odd" -mindepth 1 | wc -l | tr -d ' ')" 0

t_finish
