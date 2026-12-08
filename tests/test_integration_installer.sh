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
# The "internet": a bare repository made from the working tree as it is now
# (committed or not), so these tests judge the files being changed.
work="$T_TMP/origin-work"
git clone -q "$SOA_ROOT" "$work" 2>/dev/null
find "$work" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
(cd "$SOA_ROOT" && tar --exclude=.git -cf - .) | tar -xf - -C "$work"
git -C "$work" add -A >/dev/null 2>&1
git -C "$work" -c user.name=t -c user.email=t@example.invalid commit -qm 'working tree' >/dev/null 2>&1
git clone -q --bare "$work" "$T_TMP/origin.git"
: >"$T_TMP/answers"

# A recording mktemp, first on PATH for every subprocess below: it makes the
# real one do the work and logs the path that came back. Created here, in the
# test's own bin folder, and only if nothing is there.
REAL_MKTEMP="$(command -v mktemp)"
MKTEMP_LOG="$T_TMP/mktemp.log"
: >"$MKTEMP_LOG"
if [ ! -e "$T_TMP/bin/mktemp" ] && [ ! -L "$T_TMP/bin/mktemp" ]; then
    printf '#!/bin/sh\nout="$("%s" "$@")" || exit $?\nprintf "%%s\\n" "$out" >>"%s"\nprintf "%%s\\n" "$out"\n' "$REAL_MKTEMP" "$MKTEMP_LOG" >"$T_TMP/bin/mktemp"
    chmod +x "$T_TMP/bin/mktemp"
fi

# What this project's temporary files are called in the SYSTEM temp folder
# (mktemp default names and the chat-build file). Nothing of ours may appear
# there: every subprocess below gets TMPDIR inside the sandbox.
sys_temp_list() { find /tmp -maxdepth 1 \( -name 'tmp.*' -o -name 'soa-build.*' \) 2>/dev/null | sort; }
TEMP_BEFORE="$(sys_temp_list)"

# Run install.sh in a clean world (EXTRA_ENV adds settings). Output in IO, status in IRC.
EXTRA_ENV=(X_UNUSED=1)
run_install() {
    IO="$(cd "$HOME" && env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys" SOA_REPO_URL="$T_TMP/origin.git" \
        SOA_TTY="$T_TMP/answers" NO_COLOR=1 LC_ALL=C.UTF-8 TERM=xterm SOA_FAST=1 SHELL=/bin/bash "${EXTRA_ENV[@]}" \
        bash "$INSTALL" "$@" </dev/null 2>&1)"
    IRC=$?
}
# Everything under HOME, folders included: type, permissions, size, time and
# link target of every entry (git internals too), plus, for a git checkout,
# HEAD, every ref and a checksum of the index.
snapshot() {
    (cd "$HOME" && find . -printf '%p %y %m %s %T@ %l\n' | sort)
    local g="$HOME/.local/share/son-of-anton"
    if [ -d "$g/.git" ]; then
        git -C "$g" rev-parse HEAD 2>/dev/null
        git -C "$g" for-each-ref 2>/dev/null
        cksum <"$g/.git/index" 2>/dev/null
    fi
}

DATA="$HOME/.local/share/son-of-anton"
LINK="$HOME/.local/bin/soa"

# ---- nothing installed yet: --check and --dry-run change nothing ----------
before="$(snapshot)"
run_install --check
t_case '--check on a home with nothing installed says so and fails'
assert_rc "$IRC" 1
t_case '--check on a home with nothing installed changes nothing (folders, modes, links)'
assert_eq "$(snapshot)" "$before"
run_install --dry-run
t_case '--dry-run on a home with nothing installed changes nothing (folders, modes, links)'
assert_eq "$(snapshot)" "$before"
t_case '--dry-run on a home with nothing installed creates no soa command or launcher'
if [ ! -e "$HOME/.local" ]; then t_ok; else t_bad 'a .local folder appeared'; fi

# ---- install once, for real, into the temporary home ----------------------
run_install --yes --no-start
t_case 'the installer finishes against the real launcher'
assert_rc "$IRC" 0
t_case 'the launcher is installed at ~/.local/share/son-of-anton (a git copy)'
if [ -f "$DATA/bin/soa" ] && [ -d "$DATA/.git" ]; then t_ok; else t_bad 'not there'; fi
t_case 'the soa command is a link to the installed launcher'
if [ -L "$LINK" ] && [ "$(readlink -f "$LINK")" = "$(readlink -f "$DATA/bin/soa")" ]; then t_ok; else t_bad 'not linked'; fi
t_case 'the installed copy passes its own self-check through the link'
out="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys" "$LINK" --selftest 2>&1)"
assert_contains "$out" 'Self-check passed.'
t_case 'the launcher works out its root from the link as the installed folder'
root="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys" bash -c 'SOA_ROOT="$(cd "$(dirname "$(readlink -f "$1")")/.." && pwd)"; echo "$SOA_ROOT"' _ "$LINK")"
assert_eq "$root" "$(readlink -f "$DATA")"
t_case 'the installed folder has the file the launcher offers to run for Node'
if [ -f "$DATA/install.sh" ]; then t_ok; else t_bad 'missing'; fi

t_case 'soa msg is reachable through the installed ~/.local/bin/soa link (it answers, not "unknown option")'
out2="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys" SOA_INPUT=pipe "$LINK" msg check </dev/null 2>&1)"
assert_contains "$out2" 'Messages need your brain'
assert_not_contains "$out2" 'Unknown option'

# ---- config and state folders: installer and launcher use the same ones ---
t_case 'launcher config folder is ~/.config/son-of-anton when no override is set'
got="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" SOA_ROOT="$SOA_ROOT" bash -c 'source "$SOA_ROOT/lib/config.sh"; config_dir')"
assert_eq "$got" "$HOME/.config/son-of-anton"
t_case 'launcher state folder is ~/.local/state/son-of-anton when no override is set'
got="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" SOA_ROOT="$SOA_ROOT" bash -c 'source "$SOA_ROOT/lib/state.sh"; state_dir')"
assert_eq "$got" "$HOME/.local/state/son-of-anton"
# The installer reads the launcher's own marker files from the launcher's own
# state folder: the names and the place come from the launcher code.
paused="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" SOA_ROOT="$SOA_ROOT" bash -c 'source "$SOA_ROOT/lib/state.sh"; source "$SOA_ROOT/lib/self-update.sh"; _selfupdate_paused_file')"
bad="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" SOA_ROOT="$SOA_ROOT" bash -c 'source "$SOA_ROOT/lib/state.sh"; source "$SOA_ROOT/lib/self-update.sh"; _selfupdate_bad_file')"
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
lockdir="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" SOA_ROOT="$SOA_ROOT" bash -c 'source "$SOA_ROOT/lib/state.sh"; echo "$(state_dir)/locks"')"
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

# ---- --check and --dry-run change nothing (installed home) -------------------
before="$(snapshot)"
run_install --check
t_case '--check on an installed home is healthy'
assert_rc "$IRC" 0
t_case '--check changes nothing under the home folder (folders, modes, links, git HEAD, refs, index)'
assert_eq "$(snapshot)" "$before"
run_install --dry-run
t_case '--dry-run finishes and says nothing was changed'
assert_contains "$IO" 'Nothing was changed.'
t_case '--dry-run changes nothing under the home folder (folders, modes, links, git HEAD, refs, index)'
assert_eq "$(snapshot)" "$before"

# ---- --setup-only ends by running "soa --setup-only" ----------------------
t_case 'the installed soa offers --setup-only (the installer asks it with --help)'
"$LINK" --help 2>/dev/null | grep -q -- '--setup-only'; assert_rc $? 0
t_case 'install.sh --setup-only starts the first-time setup, not the menu'
: >"$T_TMP/answers"
EXTRA_ENV=(SOA_INPUT=pipe)
run_install --setup-only
EXTRA_ENV=(X_UNUSED=1)
# The installer prints its own "Step 1 of 5", so the proof is the wizard's own
# first line, and the absence of the "open it in a terminal" refusal.
assert_contains "$IO" 'Welcome. A few quick steps and you are ready.'
assert_not_contains "$IO" 'Open it in a terminal window'
assert_not_contains "$IO" 'What would you like to do?'
assert_not_contains "$IO" 'choose 0 (Close)'
t_case 'a copy of this checkout (never the checkout itself) also has --setup-only and opens the first-time setup'
mkdir -p "$T_TMP/copy"
cp -r "$SOA_ROOT/bin" "$SOA_ROOT/lib" "$SOA_ROOT/providers" "$SOA_ROOT/briefs" "$SOA_ROOT/template" "$T_TMP/copy/" 2>/dev/null
mkdir -p "$T_TMP/home2"
out="$(env -i HOME="$T_TMP/home2" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys" SOA_FAST=1 NO_COLOR=1 LC_ALL=C.UTF-8 SOA_INPUT=pipe bash "$T_TMP/copy/bin/soa" --no-update --setup-only </dev/null 2>&1)"
assert_contains "$out" 'Welcome. A few quick steps and you are ready.'
t_case 'that copy lists --setup-only in its help (the installer looks for it there)'
bash "$T_TMP/copy/bin/soa" --help 2>/dev/null | grep -q -- '--setup-only'; assert_rc $? 0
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

# ---- a missing launcher file: refused, self-check fails, installer check flags it
# (and a re-run repairs it). Done on the installed copy, inside the temp home.
# lib/setup-shortcut.sh is a lane file, lib/brain-send.sh is loaded indirectly
# (by setup-github.sh), lib/load.sh is the loader itself, providers/gemini.sh
# is an AI file the launcher expects.
WANT='Part of Son of Anton is missing. Please run the Son of Anton installer again.'
for rel in lib/setup-shortcut.sh lib/brain-send.sh lib/msg-store.sh lib/helpers-menu.sh lib/load.sh lib/selftest.sh providers/gemini.sh; do
    rm -f "$DATA/$rel"
    t_case "missing $rel: the launcher refuses to start with exactly one plain line"
    out="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys" SOA_INPUT=pipe "$LINK" --no-update </dev/null 2>&1)"
    rc=$?
    assert_eq "$out" "$WANT"
    assert_rc "$rc" 1
    t_case "missing $rel: soa msg check prints only the plain line and fails"
    out="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys" SOA_INPUT=pipe "$LINK" msg check </dev/null 2>&1)"
    rc=$?
    assert_eq "$out" "$WANT"
    assert_rc "$rc" 1
    t_case "missing $rel: soa --selftest fails"
    env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys" "$LINK" --selftest >/dev/null 2>&1
    assert_rc $? 1
    t_case "missing $rel: install.sh --check reports a damaged copy"
    run_install --check
    assert_rc "$IRC" 1
    assert_contains "$IO" 'Son of Anton is not installed here, or its copy is damaged.'
    assert_contains "$IO" 'Run the installer again to repair it.'
    t_case "missing $rel: running the installer again repairs it"
    run_install --yes --no-start
    assert_rc "$IRC" 0
    if [ -f "$DATA/$rel" ]; then t_ok; else t_bad 'the file did not come back'; fi
    run_install --check
    assert_rc "$IRC" 0
done

# ---- temporary files stay in the sandbox -----------------------------------
t_case 'the self-check really uses TMPDIR (it cannot run when that folder is missing)'
env -i HOME="$HOME" TMPDIR="$T_TMP/no-such-folder" PATH="$T_TMP/bin:$T_TMP/sys" "$LINK" --selftest >/dev/null 2>&1
assert_rc $? 1
t_case 'every temporary file or folder the installer and launcher asked for was made inside the sandbox'
logged="$(wc -l <"$MKTEMP_LOG" | tr -d ' ')"
[ "$logged" -ge 3 ] && t_ok || t_bad "only $logged were recorded (the shim is not on the path?)"
outside="$(grep -vc "^$T_TMP/" "$MKTEMP_LOG")"
assert_eq "$outside" 0
t_case 'nothing of this project was left in the system temp folder during this test'
assert_eq "$(sys_temp_list)" "$TEMP_BEFORE"

t_finish
