#!/usr/bin/env bash
# Integration: the installer and the launcher agree. Each check here runs the
# real install.sh against the real launcher files (no fake of either side),
# so renaming a flag, a folder or a marker file on one side breaks a test.
# Everything happens in the temporary home; nothing outside it is touched.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
INSTALL="$SOA_ROOT/install.sh"

# A PATH of stubs (T_TMP/bin) plus every system tool except the ones hidden.
HIDE='apt-get apt dnf pacman zypper brew sudo gh node npm nodejs'
mkdir -p "$T_TMP/sys"
for dir in /usr/bin /bin; do
    for f in "$dir"/*; do
        name="${f##*/}"
        case " $HIDE " in *" $name "*) continue ;; esac
        [ -e "$T_TMP/sys/$name" ] || [ -L "$T_TMP/sys/$name" ] || ln -s "$f" "$T_TMP/sys/$name"
    done
done
printf '#!/bin/sh\necho "gh version 2.0.0"\n' >"$T_TMP/bin/gh"; chmod +x "$T_TMP/bin/gh"
git clone -q --bare "$SOA_ROOT" "$T_TMP/origin.git"
: >"$T_TMP/answers"

# Run install.sh in a clean world (EXTRA_ENV adds settings). Output in IO, status in IRC.
EXTRA_ENV=(X_UNUSED=1)
run_install() {
    IO="$(cd "$HOME" && env -i HOME="$HOME" PATH="$T_TMP/bin:$T_TMP/sys" SOA_REPO_URL="$T_TMP/origin.git" \
        SOA_TTY="$T_TMP/answers" NO_COLOR=1 LC_ALL=C.UTF-8 TERM=xterm SOA_FAST=1 SHELL=/bin/bash "${EXTRA_ENV[@]}" \
        bash "$INSTALL" "$@" </dev/null 2>&1)"
    IRC=$?
}
# Every file under HOME (not git internals) with size and link target.
snapshot() { (cd "$HOME" && find . ! -path '*/.git/*' ! -name .git \( -type f -o -type l \) -printf '%p %T@ %s %l\n' | sort); }

DATA="$HOME/.local/share/son-of-anton"
LINK="$HOME/.local/bin/soa"

# ---- install once, for real, into the temporary home ----------------------
run_install --yes --no-start
t_case 'the installer finishes against the real launcher'
assert_rc "$IRC" 0
t_case 'the launcher is installed at ~/.local/share/son-of-anton (a git copy)'
if [ -f "$DATA/bin/soa" ] && [ -d "$DATA/.git" ]; then t_ok; else t_bad 'not there'; fi
t_case 'the soa command is a link to the installed launcher'
if [ -L "$LINK" ] && [ "$(readlink -f "$LINK")" = "$(readlink -f "$DATA/bin/soa")" ]; then t_ok; else t_bad 'not linked'; fi
t_case 'the installed copy passes its own self-check through the link'
out="$(env -i HOME="$HOME" PATH="$T_TMP/bin:$T_TMP/sys" "$LINK" --selftest 2>&1)"
assert_contains "$out" 'Self-check passed.'
t_case 'the launcher works out its root from the link as the installed folder'
root="$(env -i HOME="$HOME" PATH="$T_TMP/bin:$T_TMP/sys" bash -c 'SOA_ROOT="$(cd "$(dirname "$(readlink -f "$1")")/.." && pwd)"; echo "$SOA_ROOT"' _ "$LINK")"
assert_eq "$root" "$(readlink -f "$DATA")"
t_case 'the installed folder has the file the launcher offers to run for Node'
if [ -f "$DATA/install.sh" ]; then t_ok; else t_bad 'missing'; fi

# ---- config and state folders: installer and launcher use the same ones ---
t_case 'launcher config folder is ~/.config/son-of-anton when no override is set'
got="$(env -i HOME="$HOME" SOA_ROOT="$SOA_ROOT" bash -c 'source "$SOA_ROOT/lib/config.sh"; config_dir')"
assert_eq "$got" "$HOME/.config/son-of-anton"
t_case 'launcher state folder is ~/.local/state/son-of-anton when no override is set'
got="$(env -i HOME="$HOME" SOA_ROOT="$SOA_ROOT" bash -c 'source "$SOA_ROOT/lib/state.sh"; state_dir')"
assert_eq "$got" "$HOME/.local/state/son-of-anton"
# The installer reads the launcher's own marker files from the launcher's own
# state folder: the names and the place come from the launcher code.
paused="$(env -i HOME="$HOME" SOA_ROOT="$SOA_ROOT" bash -c 'source "$SOA_ROOT/lib/state.sh"; source "$SOA_ROOT/lib/self-update.sh"; _selfupdate_paused_file')"
bad="$(env -i HOME="$HOME" SOA_ROOT="$SOA_ROOT" bash -c 'source "$SOA_ROOT/lib/state.sh"; source "$SOA_ROOT/lib/self-update.sh"; _selfupdate_bad_file')"
t_case '--check sees the launcher paused-updates marker'
mkdir -p "$(dirname "$paused")"; : >"$paused"
run_install --check
assert_rc "$IRC" 1
assert_contains "$IO" 'Updates are paused.'
t_case 'running the installer again clears both of the launcher markers'
: >"$bad"
run_install --yes --no-start
if [ ! -e "$paused" ] && [ ! -e "$bad" ]; then t_ok; else t_bad 'a marker is left'; fi
t_case '--check is healthy again after that'
run_install --check
assert_rc "$IRC" 0
t_case 'the installer takes the launcher install lock by the launcher name and place'
lockdir="$(env -i HOME="$HOME" SOA_ROOT="$SOA_ROOT" bash -c 'source "$SOA_ROOT/lib/state.sh"; echo "$(state_dir)/locks"')"
grep -q 'locks' "$INSTALL" && grep -q 'install.lock' "$INSTALL" && grep -q 'soa_with_lock install' "$SOA_ROOT/lib/self-update.sh"; assert_rc $? 0
t_case 'both sides lock the same file (the installer waits on the launcher lock)'
( exec 8>>"$lockdir/install.lock"; flock 8; sleep 4 ) &
holder=$!
sleep 1
EXTRA_ENV=(SOA_INSTALL_LOCK_WAIT=1)
run_install --yes --no-start
EXTRA_ENV=(X_UNUSED=1)
wait "$holder" 2>/dev/null
t_case 'the installer gives up politely while the launcher holds the lock'
assert_contains "$IO" 'Another installer or update is running'
assert_rc "$IRC" 1

# ---- --check and --dry-run change nothing ---------------------------------
before="$(snapshot)"
run_install --check
t_case '--check changes nothing under the home folder'
assert_eq "$(snapshot)" "$before"
run_install --dry-run
t_case '--dry-run finishes and says nothing was changed'
assert_contains "$IO" 'Nothing was changed.'
t_case '--dry-run changes nothing under the home folder'
assert_eq "$(snapshot)" "$before"

# ---- --setup-only ends by running "soa --setup-only" ----------------------
t_case 'the installed soa offers --setup-only (the installer asks it with --help)'
"$LINK" --help 2>/dev/null | grep -q -- '--setup-only'; assert_rc $? 0
t_case 'install.sh --setup-only opens the first-time setup, not the menu'
: >"$T_TMP/answers"
run_install --setup-only
assert_contains "$IO" 'Step 1 of 5'
assert_not_contains "$IO" 'What would you like to do?'
assert_not_contains "$IO" 'choose 0 (Close)'
t_case 'this checkout of soa also has --setup-only and it opens the first-time setup'
out="$(env -i HOME="$HOME" PATH="$T_TMP/bin:$T_TMP/sys" SOA_FAST=1 NO_COLOR=1 LC_ALL=C.UTF-8 SOA_INPUT=pipe bash "$SOA_ROOT/bin/soa" --setup-only </dev/null 2>&1)"
assert_contains "$out" 'Step 1 of 5'
t_case 'this checkout lists --setup-only in its help (the installer looks for it there)'
bash "$SOA_ROOT/bin/soa" --help 2>/dev/null | grep -q -- '--setup-only'; assert_rc $? 0
t_case 'the installer script itself calls soa with exactly --setup-only'
grep -q 'exec "\$bin" --setup-only' "$INSTALL"; assert_rc $? 0

# ---- --only node --yes: what the launcher calls ---------------------------
# The launcher's own soa_need_node runs here with node and npm hidden. The
# file it runs is a thin wrapper that records the words it was given and then
# hands them, unchanged, to the REAL install.sh with --dry-run added.
export SOA_ROOT_REAL="$SOA_ROOT"
mkdir -p "$T_TMP/fakeroot"
cat >"$T_TMP/fakeroot/install.sh" <<WRAP
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$T_TMP/node-args"
exec bash "$INSTALL" "\$@" --dry-run
WRAP
printf '#!/bin/sh\nexit 0\n' >"$T_TMP/bin/apt-get"; chmod +x "$T_TMP/bin/apt-get"
printf '#!/bin/sh\nexit 0\n' >"$T_TMP/bin/sudo"; chmod +x "$T_TMP/bin/sudo"
t_load
ui_init
SOA_ROOT="$T_TMP/fakeroot" PATH="$T_TMP/bin:$T_TMP/sys" soa_need_node >"$T_TMP/node-out" 2>&1 <<<y
rc=$?
SOA_ROOT="$SOA_ROOT_REAL"
t_case 'soa_need_node calls the installer with exactly: --only node --yes'
assert_eq "$(cat "$T_TMP/node-args")" '--only node --yes'
t_case 'the real installer accepts those words and finishes'
assert_rc "$rc" 0
t_case 'it does only the Node step (two steps, no download, no link, no PATH edit)'
out="$(cat "$T_TMP/node-out")"
assert_contains "$out" 'Installing Node'
assert_not_contains "$out" 'Downloading Son of Anton'
assert_not_contains "$out" 'Linking the soa command'
assert_not_contains "$out" 'Making soa easy to find'
assert_not_contains "$out" 'Opening Son of Anton'
t_case '--only with anything but node is refused'
run_install --only banana
assert_rc "$IRC" 2

t_finish
