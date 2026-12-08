#!/usr/bin/env bash
# The installers follow the release line: a fresh install tracks "stable"
# (when it exists), an existing copy on "main" is moved only when safe, and
# the one-line commands name "stable".
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
# shellcheck source=tests/release_world.sh
source "$(dirname "$0")/release_world.sh"
t_sandbox

origin="$T_TMP/origin.git"
seed="$T_TMP/seed"
installed="$HOME/.local/share/son-of-anton"
: >"$T_TMP/answers"
inst() { # ARGS: run the real installer in the sandbox (stub tools, local origin)
    IO="$(cd "$HOME" && SOA_REPO_URL="$origin" SOA_TTY="$T_TMP/answers" NO_COLOR=1 bash "$SOA_ROOT/install.sh" --yes --no-start "$@" </dev/null 2>&1)"
    IRC=$?
}
br() { git -C "$installed" symbolic-ref --short -q HEAD; }
up() { git -C "$installed" rev-parse --abbrev-ref '@{u}'; }
head_of() { git -C "$installed" rev-parse HEAD; }
new_origin() {
    rm -rf "$origin" "$seed" "$installed" "$installed".backup-* "$HOME/.local/state"
    rw_make_seed "$seed"
    git clone -q --bare "$seed" "$origin"
    git -C "$seed" remote add origin "$origin"
}

t_case 'the one-line commands in both installers name stable'
assert_contains "$(head -5 "$SOA_ROOT/install.sh")" 'son-of-anton/stable/install.sh'
assert_contains "$(grep -n 'RawBase' "$SOA_ROOT/install-windows.ps1" | head -3)" 'son-of-anton/stable'
assert_not_contains "$(head -5 "$SOA_ROOT/install.sh")" 'son-of-anton/main'

t_case 'a fresh install follows stable when the address has it'
new_origin
git -C "$seed" branch stable && git -C "$seed" push -q origin stable
rw_release "$seed" 0.2.0 '- on main only'
git -C "$seed" push -q origin main
inst
assert_rc "$IRC" 0
assert_eq "$(br)|$(up)|$(head_of)" "stable|origin/stable|$(git -C "$origin" rev-parse stable)"

t_case 'and the launcher there ignores newer work on main'
rw_launch "$installed"
assert_eq "$(head_of)" "$(git -C "$origin" rev-parse stable)"

t_case 'a fresh install with no stable behaves as it did: the default line'
new_origin
inst
assert_rc "$IRC" 0
assert_eq "$(br)|$(up)" 'main|origin/main'

t_case 'SOA_CHANNEL=main fresh install follows main even when stable exists'
new_origin
git -C "$seed" branch stable && git -C "$seed" push -q origin stable
SOA_CHANNEL=main inst
assert_eq "$(br)" 'main'

t_case 'SOA_CHANNEL with another word means stable'
new_origin
git -C "$seed" branch stable && git -C "$seed" push -q origin stable
SOA_CHANNEL='nonsense' inst
assert_eq "$(br)" 'stable'

# ---- an existing copy on main
new_origin
inst
t_case 'an existing copy on main, no stable on the origin: running again changes nothing'
before="$(head_of)"
inst
assert_eq "$(br)|$(head_of)" "main|$before"
assert_contains "$IO" 'already downloaded and healthy'

t_case 'dry run with stable available changes nothing and says what it would do'
git -C "$seed" branch stable && git -C "$seed" push -q origin stable
inst --dry-run
assert_eq "$(br)|$(head_of)" "main|$before"
assert_contains "$IO" 'move the installed copy onto the steady releases'

t_case 'a copy on main, level with stable, is moved by the installer'
inst
assert_eq "$(br)|$(up)|$(head_of)" "stable|origin/stable|$before"
assert_contains "$IO" 'now follows the steady releases'

t_case 'running the installer again is quiet about it'
inst
assert_not_contains "$IO" 'steady'

t_case 'a copy on main behind stable is brought forward and moved'
new_origin; inst
git -C "$seed" branch stable
rw_release "$seed" 0.2.0 '- two'
git -C "$seed" push -q origin main stable
inst
assert_eq "$(br)|$(head_of)" "stable|$(git -C "$origin" rev-parse stable)"

t_case 'a copy on main that is ahead of stable stays and says so'
new_origin; inst
git -C "$seed" branch stable && git -C "$seed" push -q origin stable
git -C "$installed" reset -q --hard HEAD
printf '# ahead\n' >>"$seed/lib/remote.sh"; git -C "$seed" add -A; git -C "$seed" commit -q -m ahead; git -C "$seed" push -q origin main
git -C "$installed" pull -q --ff-only
before="$(head_of)"
inst
assert_eq "$(br)|$(head_of)" "main|$before"
assert_contains "$IO" 'ahead of the steady version'

t_case 'a copy on main with hand edits is not moved and says so'
new_origin; inst
git -C "$seed" branch stable && git -C "$seed" push -q origin stable
rw_release "$seed" 0.2.0 '- two'; git -C "$seed" push -q origin main:stable
printf '# mine\n' >>"$installed/lib/remote.sh"
before="$(head_of)"
inst
assert_eq "$(br)|$(head_of)" "main|$before"
assert_contains "$IO" 'edited by hand'
assert_contains "$(tail -n1 "$installed/lib/remote.sh")" '# mine'

t_case 'a stable that fails its self-check is not switched to'
new_origin; inst
before="$(head_of)"
git -C "$seed" checkout -q -b stable
printf 'if then fi (\n' >>"$seed/lib/menu.sh"; git -C "$seed" add -A; git -C "$seed" commit -q -m broken
git -C "$seed" push -q origin stable
inst
assert_eq "$(br)|$(head_of)" "main|$before"
assert_contains "$IO" 'did not pass its self-check'

t_case 'SOA_CHANNEL=main leaves a copy on main alone'
new_origin; inst
git -C "$seed" branch stable && git -C "$seed" push -q origin stable
SOA_CHANNEL=main inst
assert_eq "$(br)" 'main'

t_case 'a copy whose online history was rewritten is replaced by a fresh one, old one kept aside'
new_origin; inst
mkdir -p "$HOME/.config/son-of-anton"; printf 'BRAIN_NAME=keep me\n' >"$HOME/.config/son-of-anton/config"
git -C "$seed" commit -q --amend -m rewritten --allow-empty
git -C "$seed" push -q origin main --force
old_head="$(head_of)"
inst
assert_rc "$IRC" 0
assert_contains "$IO" 'cannot be updated in place'
assert_eq "$(head_of)" "$(git -C "$origin" rev-parse main)"
t_case 'the old copy is in a dated backup folder, not deleted'
bk="$(printf '%s\n' "$installed".backup-* | head -n1)"
assert_eq "$(git -C "$bk" rev-parse HEAD 2>/dev/null)" "$old_head"
t_case 'and the settings were not touched'
assert_eq "$(cat "$HOME/.config/son-of-anton/config")" 'BRAIN_NAME=keep me'
t_case 'running it again is then quiet'
inst
assert_contains "$IO" 'already downloaded and healthy'

t_case 'a copy with saves of its own that online lacks is also replaced, never reset'
new_origin; inst
printf '# my save\n' >>"$installed/lib/remote.sh"
git -C "$installed" -c user.name=t -c user.email=t@example.invalid commit -q -am 'my save'
mine="$(head_of)"
inst
bk="$(printf '%s\n' "$installed".backup-* | head -n1)"
assert_eq "$(git -C "$bk" rev-parse HEAD 2>/dev/null)" "$mine"

t_case 'moving from main to stable is not mistaken for a copy that cannot update'
new_origin; inst
git -C "$seed" checkout -q -b stable
printf '# only on stable\n' >>"$seed/lib/remote.sh"; git -C "$seed" add -A; git -C "$seed" commit -q -m 'stable only'
git -C "$seed" push -q origin stable
inst
assert_eq "$(br)|$(head_of)" "stable|$(git -C "$origin" rev-parse stable)"
inst
assert_contains "$IO" 'already downloaded and healthy'
assert_not_contains "$IO" 'cannot be updated'

t_case 'a fetch that fails (the address cannot be reached) is never read as "cannot update in place"'
new_origin; inst
before="$(head_of)"
mv "$origin" "$origin.away"
inst
mv "$origin.away" "$origin"
assert_contains "$IO" 'already downloaded and healthy'
assert_not_contains "$IO" 'cannot be updated in place'
assert_eq "$(head_of)|$(br)|$(printf '%s\n' "$installed".backup-* | grep -c 'backup-[0-9]')" "$before|main|0"

t_case 'a dry run says a copy that cannot update in place would be replaced, and changes nothing'
new_origin; inst
git -C "$seed" commit -q --amend -m rewritten --allow-empty
git -C "$seed" push -q origin main --force
old_head="$(head_of)"
refs_before="$(git -C "$installed" for-each-ref | md5sum)"
inst --dry-run
assert_contains "$IO" 'cannot be updated in place'
assert_not_contains "$IO" 'already downloaded and healthy'
assert_eq "$(head_of)|$(git -C "$installed" for-each-ref | md5sum)|$(printf '%s\n' "$installed".backup-* | grep -c 'backup-[0-9]')" "$old_head|$refs_before|0"

t_case 'a dry run on a healthy copy still says healthy'
new_origin; inst
inst --dry-run
assert_contains "$IO" 'already downloaded and healthy'

t_case 'a dry run whose fetch fails still says healthy (a failed fetch is not "cannot update")'
new_origin; inst
mv "$origin" "$origin.away"
inst --dry-run
mv "$origin.away" "$origin"
assert_contains "$IO" 'already downloaded and healthy'
assert_not_contains "$IO" 'cannot be updated in place'

t_case 'a dry run stopped with TERM removes its throwaway folder'
new_origin; inst
ls "$TMPDIR" >"$T_TMP/tmp-before"
real_git="$(command -v git)"
t_stub git <<EOS
#!/bin/sh
case "\$*" in *"fetch -q"*"theirs"*) : >"$T_TMP/fetch-started"; exec sleep 20 ;; esac
exec $real_git "\$@"
EOS
rm -f "$T_TMP/fetch-started"
( cd "$HOME" && SOA_REPO_URL="$origin" SOA_TTY="$T_TMP/answers" NO_COLOR=1 exec bash "$SOA_ROOT/install.sh" --yes --no-start --dry-run </dev/null >"$T_TMP/dry.out" 2>&1 ) &
dry_pid=$!
t_wait_for test -e "$T_TMP/fetch-started"
ls "$TMPDIR" >"$T_TMP/tmp-during"
kill -TERM "$dry_pid"
wait "$dry_pid" 2>/dev/null
ls "$TMPDIR" >"$T_TMP/tmp-after"
[ "$(wc -l <"$T_TMP/tmp-during")" -gt "$(wc -l <"$T_TMP/tmp-before")" ] && t_ok || t_bad 'the throwaway folder was never made (test is vacuous)'
t_case 'and nothing is left behind'
assert_eq "$(cat "$T_TMP/tmp-after")" "$(cat "$T_TMP/tmp-before")"
rm -f "$T_TMP/bin/git"

t_finish
