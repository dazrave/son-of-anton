#!/usr/bin/env bash
# Self-update: a change on the remote is picked up on the next launch; a
# broken new version is rolled back; offline and local edits are safe.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox

origin="$T_TMP/origin.git"
seed="$T_TMP/seed"
installed="$HOME/.local/share/son-of-anton"

mkdir -p "$seed"
cp -r "$SOA_ROOT/bin" "$SOA_ROOT/lib" "$SOA_ROOT/providers" "$SOA_ROOT/briefs" "$seed/"
git -C "$seed" init -q -b main
git -C "$seed" add -A && git -C "$seed" commit -q -m 'first'
git clone -q --bare "$seed" "$origin"
git clone -q "$origin" "$installed"
git -C "$seed" remote add origin "$origin"

push_change() {
    printf '%s\n' "$2" >>"$seed/$1"
    git -C "$seed" add -A && git -C "$seed" commit -q -m "$3" && git -C "$seed" push -q origin main
}

launch() { T_OUT="$(printf '0' | timeout 30 "$installed/bin/soa" "$@" 2>&1)"; T_RC=$?; }

t_case 'nothing new: launches without an update message'
launch
assert_not_contains "$T_OUT" 'Updated'

t_case 'a change on the remote is picked up on the next launch'
push_change lib/remote.sh '# remote tweak' 'tweak'
launch
assert_eq "$(git -C "$installed" rev-parse HEAD)" "$(git -C "$seed" rev-parse HEAD)"

t_case 'the user is told it updated'
assert_contains "$T_OUT" 'Updated'

t_case 'the launcher restarted into the new version'
assert_contains "$T_OUT" "now on $(git -C "$seed" rev-parse --short HEAD)"

t_case 'a new version that fails its self-check is rolled back'
good="$(git -C "$installed" rev-parse HEAD)"
push_change lib/menu.sh 'if then fi (' 'broken'
launch
assert_eq "$(git -C "$installed" rev-parse HEAD)" "$good"

t_case 'and the user is told the update was skipped'
assert_contains "$T_OUT" 'Update skipped'

t_case 'the same broken version is not tried again'
launch
assert_not_contains "$T_OUT" 'Update skipped'

t_case 'local edits in the installed copy are never overwritten'
git -C "$seed" revert --no-edit HEAD >/dev/null && git -C "$seed" push -q origin main
printf '# my edit\n' >>"$installed/lib/remote.sh"
launch
assert_contains "$(tail -n1 "$installed/lib/remote.sh")" '# my edit'
git -C "$installed" checkout -q -- lib/remote.sh

t_case 'offline: carries on silently'
mv "$origin" "$origin.away"
launch
assert_not_contains "$T_OUT" 'Update'
mv "$origin.away" "$origin"

t_case '--no-update skips the check'
push_change lib/remote.sh '# second tweak' 'tweak 2'
before="$(git -C "$installed" rev-parse HEAD)"
launch --no-update
assert_eq "$(git -C "$installed" rev-parse HEAD)" "$before"

t_case 'a busy update lock means skip, not wait'
mkdir -p "$(dirname "$installed")"
lockdir="$HOME/.local/state/son-of-anton/locks"
mkdir -p "$lockdir"
( flock 9; sleep 6 ) 9>>"$lockdir/install.lock" &
holder=$!
sleep 0.3
start=$(date +%s)
launch
[ $(( $(date +%s) - start )) -lt 5 ] && t_ok || t_bad 'waited for the lock'
wait "$holder"

# ---- AI tools
# shellcheck source=lib/load.sh
source "$SOA_ROOT/lib/load.sh"
soa_load_libs
ui_init

t_case 'tools update is due when never run'
rm -f "$(state_dir)/tools-updated"
tools_update_due; assert_rc $? 0

t_case 'tools update runs each installed AI update'
tools_update_now >"$T_TMP/o" 2>&1
assert_contains "$(cat "$T_TMP/o")" 'Claude is up to date'

t_case 'and is not due again the same day'
tools_update_due; assert_rc $? 1

t_case 'a failing AI update is reported, not fatal'
STUB_UPDATE_RC=1 tools_update_now >"$T_TMP/o" 2>&1
assert_rc $? 0

t_case 'the failure is explained plainly'
assert_contains "$(STUB_UPDATE_RC=1 tools_update_now 2>&1)" 'could not update'

t_case 'background update returns at once'
rm -f "$(state_dir)/tools-updated"
start=$(date +%s%N)
tools_update_background
[ $(( ($(date +%s%N) - start) / 1000000 )) -lt 500 ] && t_ok || t_bad 'blocked'
sleep 1

t_finish
