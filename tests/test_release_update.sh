#!/usr/bin/env bash
# The release line: a copy follows "stable" and ignores newer work on "main";
# a copy on "main" moves to "stable" only when that is safe; no "stable" on the
# origin means nothing changes. Also what an update says and what "Update now" says.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
# shellcheck source=tests/release_world.sh
source "$(dirname "$0")/release_world.sh"
t_sandbox

origin="$T_TMP/origin.git"
seed="$T_TMP/seed"
installed="$HOME/.local/share/son-of-anton"
br() { git -C "$installed" symbolic-ref --short -q HEAD; }
up() { git -C "$installed" rev-parse --abbrev-ref '@{u}'; }
head_of() { git -C "$installed" rev-parse HEAD; }
fresh_install() { # LINE: a copy following the named line
    rm -rf "$installed"
    git clone -q --branch "$1" "$origin" "$installed"
}

rw_make_seed "$seed"
git clone -q --bare "$seed" "$origin"
git -C "$seed" remote add origin "$origin"

# ---- no stable on the origin: exactly as before
t_case 'no stable on the origin: a copy on main updates from main as before'
git clone -q "$origin" "$installed"
rw_release "$seed" 0.1.1 '- a small fix'
git -C "$seed" push -q origin main
rw_launch "$installed"
assert_eq "$(head_of)|$(br)|$(up)" "$(git -C "$seed" rev-parse HEAD)|main|origin/main"

t_case 'a version number change is announced with what is new'
assert_contains "$T_OUT" 'Updated to 0.1.1.'
assert_contains "$T_OUT" "What's new:"
assert_contains "$T_OUT" '- a small fix'

t_case 'no stable: no message about the steady version'
assert_not_contains "$T_OUT" 'steady'

t_case 'a change that keeps the version number says what it says today'
printf '# tweak\n' >>"$seed/lib/remote.sh"
git -C "$seed" add -A && git -C "$seed" commit -q -m tweak && git -C "$seed" push -q origin main
rw_launch "$installed"
assert_contains "$T_OUT" "Updated to the newest version (now on $(git -C "$seed" rev-parse --short HEAD))."
assert_not_contains "$T_OUT" "What's new"

# ---- stable appears on the origin, level with the copy
t_case 'a copy on main, level with stable, moves onto stable without any file change'
git -C "$seed" branch stable && git -C "$seed" push -q origin stable
before="$(head_of)"
rw_launch "$installed"
assert_eq "$(head_of)|$(br)|$(up)" "$before|stable|origin/stable"

t_case 'and a plain launch afterwards is quiet'
assert_not_contains "$T_OUT" 'Updated'

# ---- following stable
t_case 'a copy on stable ignores newer commits on main'
rw_release "$seed" 0.2.0 '- the new thing'
git -C "$seed" push -q origin main
before="$(head_of)"
rw_launch "$installed"
assert_eq "$(head_of)" "$before"
assert_not_contains "$T_OUT" 'Updated'

t_case 'and follows stable when stable moves (fast-forward)'
git -C "$seed" push -q origin main:stable
rw_launch "$installed"
assert_eq "$(head_of)|$(br)" "$(git -C "$seed" rev-parse HEAD)|stable"
assert_contains "$T_OUT" 'Updated to 0.2.0.'

# ---- a copy on main behind stable
t_case 'a copy on main behind stable is brought up to stable and moved onto it'
rw_release "$seed" 0.3.0 '- third thing'
git -C "$seed" push -q origin main:stable
git -C "$seed" push -q origin main
fresh_install main
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD~1)"
rw_launch "$installed"
assert_eq "$(head_of)|$(br)|$(up)" "$(git -C "$seed" rev-parse HEAD)|stable|origin/stable"
assert_contains "$T_OUT" 'Updated to 0.3.0.'

# ---- a copy on main ahead of stable
t_case 'a copy on main that is ahead of stable does not switch and says so'
rw_release "$seed" 0.4.0 '- only on main'
git -C "$seed" push -q origin main
fresh_install main
before="$(head_of)"
rw_launch "$installed"
assert_eq "$(head_of)|$(br)|$(up)" "$before|main|origin/main"
assert_contains "$T_OUT" 'ahead of the steady version'

t_case 'the ahead line is shown once a day, not at every start'
rw_launch "$installed"
assert_not_contains "$T_OUT" 'ahead of the steady version'
t_case 'and again after a day'
touch -d '2 days ago' "$HOME/.local/state/son-of-anton/ahead-notice"
rw_launch "$installed"
assert_contains "$T_OUT" 'ahead of the steady version'

t_case 'it keeps following main instead, as it did before'
rw_release "$seed" 0.4.1 '- more on main'
git -C "$seed" push -q origin main
rw_launch "$installed"
assert_eq "$(head_of)|$(br)" "$(git -C "$seed" rev-parse HEAD)|main"

t_case 'a copy on main with hand edits stays put and says so'
git -C "$seed" push -q origin main:stable
fresh_install main
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD~1)"
before="$(head_of)"
printf '# mine\n' >>"$installed/lib/remote.sh"
rw_launch "$installed"
assert_eq "$(head_of)|$(br)" "$before|main"
assert_contains "$T_OUT" 'Not moved to the steady version: the installed copy has been edited by hand.'
assert_contains "$(tail -n1 "$installed/lib/remote.sh")" '# mine'
git -C "$installed" checkout -q -- lib/remote.sh

t_case 'a stable that fails its self-check never touches the installed copy, not even for a moment'
fresh_install main
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD~1)"
mkdir -p "$T_TMP/trace-hooks"
for h in post-checkout post-merge post-rewrite reference-transaction; do
    t_stub_in "$T_TMP/trace-hooks" "$h" <<EOS
#!/bin/sh
echo "$h \$*" >>"$T_TMP/trace"
exit 0
EOS
done
git -C "$installed" config core.hooksPath "$T_TMP/trace-hooks"
# Prove the tripwire works first: a plain checkout in this same repository
# leaves a hook line, so "no hook lines" below cannot pass for nothing.
: >"$T_TMP/trace"
git -C "$installed" checkout -q -b tripwire-probe
git -C "$installed" checkout -q main
t_case 'the tripwire sees an ordinary checkout in the installed copy'
[ "$(grep -c '^post-checkout' "$T_TMP/trace")" -ge 2 ] && t_ok || t_bad 'the hook did not fire (the next check would prove nothing)'
git -C "$installed" branch -q -D tripwire-probe
t_case 'a stable that fails its self-check never touches the installed copy, not even for a moment'
: >"$T_TMP/trace"
before_files="$(git -C "$installed" ls-files -s | md5sum)"
git -C "$seed" checkout -q -b stable-trace
rw_release "$seed" 0.5.5 '- trace'
printf 'TRACE\n' >"$seed/lib/trace-marker.txt"
printf 'if then fi (\n' >>"$seed/lib/menu.sh"
git -C "$seed" add -A && git -C "$seed" commit -q -m 'broken with a trace file'
git -C "$seed" push -q origin stable-trace:stable --force
rw_launch "$installed"
assert_contains "$T_OUT" 'Update skipped'
t_case 'no checkout, merge or reset happened in it and the new file never appeared'
assert_eq "$(grep -vc '^reference-transaction' "$T_TMP/trace")|$([ -e "$installed/lib/trace-marker.txt" ] && echo seen)|$(git -C "$installed" ls-files -s | md5sum)" "0||$before_files"
git -C "$installed" config --unset core.hooksPath
git -C "$seed" checkout -q main
git -C "$seed" push -q origin main:stable --force

t_case 'a stable that fails its self-check is not switched to and is not retried'
fresh_install main
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD~1)"
before="$(head_of)"
git -C "$seed" checkout -q -b stable-bad
rw_release "$seed" 0.5.0 '- broken'
printf 'if then fi (\n' >>"$seed/lib/menu.sh"
git -C "$seed" add -A && git -C "$seed" commit -q -m broken
git -C "$seed" push -q origin stable-bad:stable --force
git -C "$seed" push -q origin stable-bad:main --force
rw_launch "$installed"
assert_eq "$(head_of)|$(br)" "$before|main"
assert_contains "$T_OUT" 'Update skipped'
rw_launch "$installed"
assert_not_contains "$T_OUT" 'Update skipped'

# ---- override word
t_case 'SOA_CHANNEL=main: a copy on main is left on main'
git -C "$seed" checkout -q main && git -C "$seed" reset -q --hard "$(git -C "$origin" rev-parse main~1)"
git -C "$seed" push -q origin main:stable --force
git -C "$seed" push -q origin main --force
fresh_install main
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD~1)"
SOA_CHANNEL=main rw_launch "$installed"
assert_eq "$(br)" 'main'

t_case 'SOA_CHANNEL with any other word means stable'
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD~1)"
SOA_CHANNEL='bogus; touch pwned' rw_launch "$installed"
assert_eq "$(br)|$([ -e pwned ] && echo pwned)" 'stable|'

# ---- what's new
t_case "what's new lists every version between old and new, newest first"
git -C "$seed" checkout -q main
rw_release "$seed" 0.6.0 '- six a' '- six b'
rw_release "$seed" 0.7.0 '- seven a' '- seven b'
git -C "$seed" push -q origin main:stable --force
git -C "$seed" push -q origin main --force
fresh_install stable
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD~2)"
rw_launch "$installed"
lines="$(printf '%s\n' "$T_OUT" | grep -E '^ *(✓ Updated|What|- )' | sed 's/^ *//')"
assert_eq "$(printf '%s\n' "$lines" | head -n1)" '✓ Updated to 0.7.0.'
assert_contains "$lines" '- seven a'
assert_contains "$lines" '- six b'
assert_not_contains "$lines" 'only on main'

t_case "a heading that is not a version ends a section, so its bullets are not listed under the one above"
rw_release "$seed" 0.7.5 '- item a'
{ sed -n '1,/^- item a/p' "$seed/CHANGELOG.md"; printf '\n## Notes\n- NOTES-BULLET\n\n## 0.7.4 (beta)\n- BETA-BULLET\n'; sed -n '/^- item a/,$p' "$seed/CHANGELOG.md" | sed 1d; } >"$seed/CHANGELOG.tmp"
mv "$seed/CHANGELOG.tmp" "$seed/CHANGELOG.md"
git -C "$seed" add -A && git -C "$seed" commit -q -m 'odd headings'
git -C "$seed" push -q origin main:stable --force
git -C "$seed" push -q origin main --force
rw_launch "$installed"
assert_contains "$T_OUT" '- item a'
assert_not_contains "$T_OUT" 'NOTES-BULLET'
assert_not_contains "$T_OUT" 'BETA-BULLET'

t_case "what's new is capped at 12 lines with 'and more'"
many=(); for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do many+=("- item $i"); done
rw_release "$seed" 0.8.0 "${many[@]}"
git -C "$seed" push -q origin main:stable --force
git -C "$seed" push -q origin main --force
rw_launch "$installed"
n="$(printf '%s\n' "$T_OUT" | grep -c '^ *- ')"
assert_eq "$n" '12'
assert_contains "$T_OUT" '- and more'
assert_contains "$T_OUT" '- item 1'
assert_not_contains "$T_OUT" '- item 12'

t_case "what's new for one version older than the old one is not shown"
assert_not_contains "$T_OUT" 'first public version'

# ---- hostile changelog text
t_case 'hostile changelog text is shown harmlessly'
esc="$(printf '\033')"
rw_release "$seed" 0.9.0 "- red ${esc}[31mtext${esc}[0m bell $(printf '\007')" '- %s %n %x %d' '- $(touch pwned-by-changelog)' '- `touch pwned-by-tick`' \
    "- $(head -c 300 /dev/zero | tr '\0' 'L')" '- -e not an option' '- --' '-e a line that is not a bullet' '--help' '- -n'
git -C "$seed" push -q origin main:stable --force
git -C "$seed" push -q origin main --force
rw_launch "$installed"
assert_not_contains "$T_OUT" "${esc}[31m"
assert_not_contains "$T_OUT" "$(printf '\007')"
assert_contains "$T_OUT" '- %s %n %x %d'
assert_contains "$T_OUT" '- -e not an option'
assert_contains "$T_OUT" '- --'
assert_not_contains "$T_OUT" 'a line that is not a bullet'
[ ! -e pwned-by-changelog ] && [ ! -e pwned-by-tick ] && [ ! -e "$installed/pwned-by-changelog" ] && t_ok || t_bad 'text ran as a command'
t_case 'very long lines are cut'
longest="$(printf '%s\n' "$T_OUT" | awk '{ if (length($0) > m) m = length($0) } END { print m }')"
[ "$longest" -le 90 ] && t_ok || t_bad "a line was $longest characters"

# ---- Update now
launch_settings() { # prints what Settings, Update now says
    T_OUT="$(SOA_ROOT="$installed" bash -c '
        source "$SOA_ROOT/lib/load.sh"; soa_load_libs; ui_init; settings_update_now' 2>&1 </dev/null)"
}
t_case 'Update now: nothing newer says the version and that it is the newest'
fresh_install stable
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD)"
launch_settings
assert_contains "$T_OUT" "You have version $(cat "$seed/VERSION")."
assert_contains "$T_OUT" 'That is the newest version.'
assert_not_contains "$T_OUT" 'Launcher check finished'

t_case 'Update now: offline keeps today'"'"'s wording and does not claim it is the newest'
mv "$origin" "$origin.away"
launch_settings
mv "$origin.away" "$origin"
assert_contains "$T_OUT" 'Launcher check finished.'
assert_not_contains "$T_OUT" 'That is the newest version'

t_case 'Update now: a newer version is described, then it restarts into the new code'
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD~1)"
T_OUT="$(SOA_ROOT="$installed" bash -c '
    SOA_ORIGINAL_ARGS=(); source "$SOA_ROOT/lib/load.sh"; soa_load_libs; ui_init; settings_update_now' 2>&1 </dev/null)"
assert_contains "$T_OUT" 'Updated to 0.9.0.'
assert_contains "$T_OUT" "What's new:"
assert_contains "$T_OUT" 'Restarting into the new version'
t_case 'the restart is a fresh start of the new copy (the start-up path)'
assert_contains "${T_OUT#*Restarting}" 'son of anton'
assert_not_contains "$T_OUT" 'Close and open'

t_case 'Update now: with no way to restart it says so and stops (nothing more is offered)'
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD~1)"
T_OUT="$(SOA_ROOT="$installed" bash -c '
    source "$SOA_ROOT/lib/load.sh"; soa_load_libs; ui_init; settings_update_now; echo STILL-RUNNING' 2>&1 </dev/null)"
assert_contains "$T_OUT" 'Updated to 0.9.0.'
assert_contains "$T_OUT" 'to finish the update.'
assert_not_contains "$T_OUT" 'STILL-RUNNING'

# ---- no `timeout` command (a Mac)
NT="$T_TMP/notimeout"
mkdir -p "$NT"
t_mirror_tools "$NT" timeout
launch_nt() {
    T_OUT="$(printf '0' | PATH="$T_TMP/bin:$TESTS_DIR/stubs:$NT" "$installed/bin/soa" 2>&1)"
}
t_case 'with no timeout command on the system, the check shows the machine has none'
PATH="$T_TMP/bin:$TESTS_DIR/stubs:$NT" command -v timeout >/dev/null && t_bad 'timeout is still there' || t_ok

t_case 'with no timeout command, an update still goes through'
fresh_install stable
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD~1)"
launch_nt
assert_eq "$(head_of)" "$(git -C "$seed" rev-parse HEAD)"
assert_contains "$T_OUT" 'Updated to'

t_case 'with no timeout command, a hung fetch is still cut off'
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse HEAD~1)"
mkdir -p "$T_TMP/hang"
real_git="$(command -v git)"
t_stub_in "$T_TMP/hang" git <<EOS
#!/bin/sh
for a in "\$@"; do [ "\$a" = fetch ] && exec sleep 40; done
exec $real_git "\$@"
EOS
start=$SECONDS
T_OUT="$(printf '0' | SOA_NET_TIMEOUT=2 PATH="$T_TMP/hang:$T_TMP/bin:$TESTS_DIR/stubs:$NT" "$installed/bin/soa" 2>&1)"
[ $((SECONDS - start)) -lt 30 ] && t_ok || t_bad 'waited for the hung fetch'
t_case 'and nothing was changed'
assert_eq "$(head_of)" "$(git -C "$seed" rev-parse HEAD~1)"

# ---- the online history was rewritten, or the copy has saves of its own
t_case 'rewritten history online: says the copy cannot be updated in place, not "in the way"'
fresh_install main
git -C "$seed" checkout -q main
git -C "$seed" commit -q --amend -m 'rewritten' --allow-empty
git -C "$seed" push -q origin main --force
before="$(head_of)"
SOA_CHANNEL=main rw_launch "$installed"
assert_contains "$T_OUT" 'cannot be updated in place'
assert_contains "$T_OUT" 'installer again'
assert_not_contains "$T_OUT" 'in the way'
assert_eq "$(head_of)" "$before"

t_case 'a copy with saves of its own that online lacks says the same'
fresh_install main
printf '# my save\n' >>"$installed/lib/remote.sh"
git -C "$installed" -c user.name=t -c user.email=t@example.invalid commit -q -am 'my own save'
rw_launch "$installed"
assert_contains "$T_OUT" 'cannot be updated in place'

t_case 'local edits or stray files in the way still say what they said before'
fresh_install main
printf '# mine\n' >>"$installed/lib/remote.sh"
rw_release "$seed" 0.9.1 '- x'; git -C "$seed" push -q origin main
rw_launch "$installed"
assert_contains "$T_OUT" 'edited by hand'
assert_not_contains "$T_OUT" 'cannot be updated in place'

t_case 'the move from main to stable is not mistaken for a copy that cannot update'
git -C "$seed" push -q origin main:stable --force
git -C "$seed" checkout -q -b hotfix
printf '# only on stable\n' >>"$seed/lib/remote.sh"
git -C "$seed" add -A; git -C "$seed" commit -q -m 'stable only'
git -C "$seed" push -q origin hotfix:stable
fresh_install main
git -C "$installed" reset -q --hard "$(git -C "$seed" rev-parse main)"
rw_launch "$installed"
assert_eq "$(br)|$(up)|$(head_of)" "stable|origin/stable|$(git -C "$seed" rev-parse hotfix)"
rw_launch "$installed"
assert_not_contains "$T_OUT" 'cannot be updated in place'

t_finish
