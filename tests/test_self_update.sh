#!/usr/bin/env bash
# Self-update: a change on the remote is picked up on the next launch; a
# broken new version is rolled back; offline and local edits are safe.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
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
( flock 9; : >"$T_TMP/held"; exec sleep 60 ) 9>>"$lockdir/install.lock" &
holder=$!
t_wait_for test -e "$T_TMP/held"
launch
# The lock is still held (for 60 s) when the launch is over: it did not wait.
kill -0 "$holder" 2>/dev/null && t_ok || t_bad 'waited for the lock'
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null

t_case 'a broken version is never switched to, even briefly'
push_change lib/menu.sh 'if then fi (' 'broken again'
git -C "$installed" config core.hooksPath "$T_TMP/hooks"
mkdir -p "$T_TMP/hooks"
printf '#!/bin/sh\necho switched >>"%s"\n' "$T_TMP/switched" >"$T_TMP/hooks/post-merge"
chmod +x "$T_TMP/hooks/post-merge"
launch
[ ! -e "$T_TMP/switched" ] && t_ok || t_bad 'it switched before checking'
git -C "$seed" revert --no-edit HEAD >/dev/null && git -C "$seed" push -q origin main
launch
git -C "$installed" config --unset core.hooksPath

t_case 'an ignored file that the update would overwrite stops the update'
printf 'local.txt\n' >"$seed/.gitignore"
git -C "$seed" add .gitignore && git -C "$seed" commit -q -m 'ignore' && git -C "$seed" push -q origin main
launch
printf 'mine, keep me\n' >"$installed/local.txt"
before="$(git -C "$installed" rev-parse HEAD)"
git -C "$seed" rm -q .gitignore
printf 'from the update\n' >"$seed/local.txt"
git -C "$seed" add local.txt && git -C "$seed" commit -q -m 'track it' && git -C "$seed" push -q origin main
launch
assert_eq "$(cat "$installed/local.txt")|$(git -C "$installed" rev-parse HEAD)" "mine, keep me|$before"
t_case 'and says why plainly'
assert_contains "$T_OUT" 'some files in the installed copy are in the way'
rm -f "$installed/local.txt"
launch

t_case 'a failed roll-back pauses updates and says so'
good="$(git -C "$installed" rev-parse HEAD)"
# Passes its check in a plain folder, fails once installed (a .git exists).
printf 'if [ -e "$SOA_ROOT/.git" ]; then _selftest_config() { return 1; }; fi\n' >>"$seed/lib/selftest.sh"
git -C "$seed" add -A && git -C "$seed" commit -q -m 'fails only installed' && git -C "$seed" push -q origin main
mkdir -p "$T_TMP/badgit"
printf '#!/bin/sh\nfor a in "$@"; do [ "$a" = reset ] && exit 1; done\nexec /usr/bin/git "$@"\n' | t_stub_in "$T_TMP/badgit" git
PATH="$T_TMP/badgit:$PATH" launch
assert_contains "$T_OUT" 'Updates are paused'
t_case 'the paused state is recorded'
assert_file "$HOME/.local/state/son-of-anton/updates-paused"
t_case 'it does not pretend to be on the old version'
[ "$(git -C "$installed" rev-parse HEAD)" != "$good" ] && t_ok || t_bad 'HEAD moved back'
t_case 'later launches do not try to update again'
git -C "$installed" reset -q --keep "$good"
launch
assert_eq "$(git -C "$installed" rev-parse HEAD)" "$good"
t_case 'and keep saying updates are paused'
assert_contains "$T_OUT" 'Updates are paused'

t_case 'a working roll-back keeps the old version'
rm -f "$HOME/.local/state/son-of-anton/updates-paused"
launch
assert_eq "$(git -C "$installed" rev-parse HEAD)|$(cat "$HOME/.local/state/son-of-anton/bad-update")" "$good|$(git -C "$seed" rev-parse HEAD)"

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
# The AI update is held until released, so returning at all means it did not wait.
STUB_UPDATE_HOLD="$T_TMP/release" tools_update_background
[ ! -e "$T_TMP/release" ] && t_ok || t_bad 'released too early'
: >"$T_TMP/release"
t_case 'and the background update then finishes on its own'
t_wait_for grep -q 'is up to date' "$(state_dir)/tools-update.log" && t_ok || t_bad 'never finished'
# The detached update may still be on its second AI: wait for all of it before the file ends.
t_wait_background 30

# The fetch always has a limit: 0, empty or hostile text means the default.
: >"$T_TMP/to"
for v in 0 '' 'a[$(touch '"$T_TMP"'/pwned)]' 99999999; do
    ( SOA_ROOT="$installed" SOA_NET_TIMEOUT="$v"
      timeout() { printf '%s\n' "$1" >>"$T_TMP/to"; return 1; }
      _selfupdate_locked >/dev/null 2>&1 )
done
t_case 'the update check never runs without a time limit (0, empty, text, too big: 20 s)'
assert_eq "$(tr '\n' ' ' <"$T_TMP/to")" '20 20 20 20 '
t_case 'and a hostile value runs nothing'
assert_eq "$(test -e "$T_TMP/pwned" && echo ran)" ''

t_finish
