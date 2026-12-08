#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2319,SC2088,SC2181  # expect script is meant literal; "check NAME $?" reads the status of the test just before it; ~ is in a label
# Runs INSIDE a bare distro container, as root (CI only: see
# .github/workflows/installers.yml). It makes a normal user, runs the real
# install.sh as that user against the checked-out code (SOA_REPO_URL points
# at a local copy; the repo is private so an unauthenticated download of
# GitHub cannot work), then checks the result from a fresh login shell.
#
# Usage: installer-container.sh MODE   (MODE: sudo | nosudo | unsupported)
# Needs: /src (the checkout, read-only) and /out (writable) mounted.
# Writes: /out/install-*.log (full installer output), /out/result.txt
#         (one "PASS|FAIL|INFO name" line per check).

MODE="${1:-sudo}"
USER_NAME=tester
USER_HOME="/home/$USER_NAME"
OUT=/out
RESULT="$OUT/result.txt"
FAILS=0
: >"$RESULT"

record() { printf '%s %s\n' "$1" "$2" | tee -a "$RESULT"; [ "$1" = FAIL ] && FAILS=$((FAILS + 1)); return 0; }
check() { # check NAME STATUS
    if [ "$2" = 0 ]; then record PASS "$1"; else record FAIL "$1"; fi
}
now() { date +%s; }

# Run a command line as the test user in a fresh login shell.
run_as() {
    local cmd="$1"
    if command -v runuser >/dev/null 2>&1; then runuser -l "$USER_NAME" -c "$cmd"
    else su -l "$USER_NAME" -c "$cmd"; fi
}

# Harness-only setup (not the installer's job): a user, and optionally sudo.
pm_setup() {
    local want_sudo="${1:-1}" pk=(expect)
    [ "$want_sudo" = 1 ] && pk+=(sudo)
    if command -v apt-get >/dev/null 2>&1; then
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -q || return 1
        apt-get install -y -q "${pk[@]}" || return 1
    elif command -v dnf >/dev/null 2>&1; then
        # Fedora images ship neither su/runuser nor script: harness tools only.
        dnf install -y -q util-linux "${pk[@]}" || return 1
    elif command -v zypper >/dev/null 2>&1; then
        zypper --non-interactive install util-linux "${pk[@]}" || return 1
    elif command -v pacman >/dev/null 2>&1; then
        pacman -Sy --noconfirm util-linux "${pk[@]}" || return 1
    fi
    return 0
}

make_user() {
    if command -v useradd >/dev/null 2>&1; then useradd -m -s /bin/bash "$USER_NAME"
    else adduser -D -s /bin/bash "$USER_NAME"; fi
    # Alpine and similar lock new accounts; su -l needs an unlocked one.
    passwd -u "$USER_NAME" >/dev/null 2>&1 || true
}

stage_source() {
    # A copy owned by the user (git refuses to clone a folder of another owner
    # in some setups, and /src is read-only).
    cp -a /src "$USER_HOME/src" && chown -R "$USER_NAME" "$USER_HOME/src"
    printf '#!/bin/bash\nexport SOA_REPO_URL=%s/src\nexec bash %s/src/install.sh --yes --no-start "$@"\n' "$USER_HOME" "$USER_HOME" >"$USER_HOME/run-install.sh"
    chown "$USER_NAME" "$USER_HOME/run-install.sh"
}

# The installer runs on a real terminal (a pty driven by expect), like a
# person at a keyboard: dnf and zypper only ask their own questions on a
# terminal. expect answers ONLY the package manager's questions, matched narrowly:
# y for dnf's "Is this ok [y/N]" (also its key import) and zypper's "Continue? [y/n",
# a ("trust always") for zypper's [r/t/a/?] question about GitHub's key.
# pacman prints ":: Proceed with installation? [Y/n]" (and ":: Import PGP key", ":: Replace ...")
# even when --noconfirm answers it itself, so a line starting with "::" is only echoed, not
# answered: if pacman did wait for input (no --noconfirm) the 180 s timeout fails the job.
# apt: the installer passes -y, so "Do you want to continue? [Y/n]" must never appear, and
# if it does it is unexpected and fails the job. zypper's licence question ("Do you agree
# with the terms of the license? [yes/no]") does not occur for these packages.
# Any other [y/N] or [Y/n] question is the installer's own ("Move it aside...?", "Replace it?"),
# which --yes deliberately does not cover: it is NOT answered, the job fails, and
# the question is written to the log and the summary.
# Exit status is the installer's own (125 for an unexpected question).
EXPECT_SCRIPT='
set timeout 180
log_user 1
# No colour codes: zypper puts them inside its own "[r/t/a/?]" prompt.
set env(TERM) dumb
set env(NO_COLOR) 1
spawn {*}$argv
expect {
    -re {(^|\n):: [^\r\n]*\[Y/n\]} { exp_continue }
    -re {Is this ok \[y/N\]} { send "y\r"; exp_continue }
    -re {Continue\? \[y/n} { send "y\r"; exp_continue }
    -re {\[r/t/a/\?\]} { send "a\r"; exp_continue }
    -re {[^\r\n]*\[[yY]/[nN]\][^\r\n]*} { puts "\nUNEXPECTED-QUESTION: $expect_out(0,string)"; exec kill -9 [exp_pid]; exit 125 }
    timeout { puts "\nEXPECT-TIMEOUT: nothing happened for 180s (a question the driver does not know?)"; exec kill -9 [exp_pid]; exit 124 }
    eof
}
catch wait result
exit [lindex $result 3]
'

install_run() { # install_run LOGNAME [extra args]
    local log="$OUT/install-$1.log" cmd
    shift
    # --pty: plain "runuser -l" drops the controlling terminal, so the
    # installer would find no /dev/tty (a real login always has one).
    cmd="runuser -l --pty $USER_NAME -c 'bash $USER_HOME/run-install.sh $*'"
    command -v runuser >/dev/null 2>&1 || cmd="su -l $USER_NAME -c 'bash $USER_HOME/run-install.sh $*'"
    if command -v expect >/dev/null 2>&1; then
        printf '%s\n' "$EXPECT_SCRIPT" >/root/drive.exp
        expect -f /root/drive.exp sh -c "$cmd" >"$log" 2>&1
    else
        echo "(no expect: running without a terminal)" >"$log"
        sh -c "$cmd" </dev/null >>"$log" 2>&1
    fi
    local rc=$? q
    q="$(tr -d '\r' <"$log" | grep -a -m1 'UNEXPECTED-QUESTION' | cut -c1-200)"
    [ -z "$q" ] || record FAIL "the installer asked its own question, which the CI never answers: ${q#*UNEXPECTED-QUESTION: }"
    return "$rc"
}

# What a second run (or a refused run) must leave exactly as it was. Compared: every name under
# the home with its type, mode and owner, a content hash of every regular file, the installed copy's
# commit and whether it is clean, and the package repo folders. Left out, each for a stated reason:
#   ~/src, ~/run-install.sh        the harness's own staged copy and wrapper
#   ~/.local/share/son-of-anton/.git/   git rewrites its own bookkeeping (FETCH_HEAD, index, logs)
#                                  whenever soa starts; instead HEAD and "git status" are compared
#   contents of ~/.local/state/son-of-anton/ and ~/.cache/   the launcher's own state (update stamps):
#                                  written by soa runs, not by the installer; names, types and modes
#                                  ARE still compared, so a new or removed file there is a difference
# A throwaway login runs first, so files a first login creates (history, caches) exist in both snapshots.
state_snapshot() {
    run_as true >/dev/null 2>&1
    (
        cd "$USER_HOME" || exit 1
        find . -mindepth 1 \( -path ./src -o -path ./run-install.sh -o -path ./.local/share/son-of-anton/.git \) -prune -o -exec stat -c '%F %a %U %n' {} + | sort -k4
        find . \( -path ./src -o -path ./.local/share/son-of-anton/.git -o -path ./.local/state/son-of-anton -o -path ./.cache \) -prune -o -type f -exec sha256sum {} + | sort -k2
    )
    run_as 'git -C ~/.local/share/son-of-anton rev-parse HEAD; git -C ~/.local/share/son-of-anton status --porcelain' 2>&1
    ls -A /etc/apt/sources.list.d /etc/apt/keyrings /etc/yum.repos.d /etc/zypp/repos.d 2>/dev/null
}

# snapshots_same NAME BEFORE AFTER: status 0 when identical; otherwise the first 80 lines of the
# unified diff go into the summary (one INFO line each) and into $OUT/state-diff-NAME.txt.
snapshots_same() {
    diff -u "$2" "$3" >"$OUT/state-diff-$1.txt" && return 0
    head -80 "$OUT/state-diff-$1.txt" | while IFS= read -r l; do record INFO "diff($1): $l"; done
    return 1
}

mode_sudo() {
    pm_setup 1 || { record FAIL "harness: could not install sudo"; return; }
    make_user
    printf '%s ALL=(ALL) NOPASSWD:ALL\nDefaults:%s env_keep += "DEBIAN_FRONTEND"\n' "$USER_NAME" "$USER_NAME" >/etc/sudoers.d/tester
    chmod 440 /etc/sudoers.d/tester
    stage_source

    local t0 t1 pre=''
    for t in git curl jq gh wget; do command -v "$t" >/dev/null 2>&1 && pre="$pre $t"; done
    record INFO "tools present before the installer:${pre:- none}"
    t0="$(now)"
    install_run first
    check "first install exits 0" $?
    t1="$(now)"
    record INFO "install_seconds=$((t1 - t0))"
    grep -q 'Son of Anton is installed' "$OUT/install-first.log"; check "first run says installed" $?

    for t in git curl jq gh; do
        run_as "command -v $t" >/dev/null 2>&1; check "fresh login shell finds $t" $?
    done
    run_as 'soa --version' >"$OUT/soa-version.log" 2>&1; check "soa --version (fresh login shell)" $?
    run_as 'soa --selftest' >"$OUT/soa-selftest.log" 2>&1; check "soa --selftest (fresh login shell)" $?

    [ -f "$USER_HOME/.local/share/son-of-anton/bin/soa" ]; check "installed copy at ~/.local/share/son-of-anton" $?
    [ "$(readlink "$USER_HOME/.local/bin/soa")" = "$USER_HOME/.local/share/son-of-anton/bin/soa" ]; check "~/.local/bin/soa links to the copy" $?
    ls -A "$USER_HOME" >"$OUT/home-listing.txt"

    state_snapshot >"$OUT/state-before-second.txt" 2>&1
    install_run second
    check "second run exits 0" $?
    grep -q 'Nothing needed changing' "$OUT/install-second.log"; check "second run says nothing needed changing" $?
    state_snapshot >"$OUT/state-after-second.txt" 2>&1
    snapshots_same second "$OUT/state-before-second.txt" "$OUT/state-after-second.txt"; check "second run left the home, start-up files, installed copy and repo folders identical" $?
    install_run check --check; check "install.sh --check healthy" $?

    # Without a terminal soa only says it is ready (documented); SOA_INPUT=pipe
    # is the documented way to feed it input, so end-of-input reaches the wizard.
    run_as 'timeout 90 soa --setup-only </dev/null' >"$OUT/setup-noterminal.log" 2>&1
    grep -q 'is ready. Open it in a terminal window' "$OUT/setup-noterminal.log"; check "soa --setup-only with no terminal says ready, no menu" $?
    run_as 'SOA_INPUT=pipe timeout 90 soa --setup-only </dev/null' >"$OUT/setup-only.log" 2>&1
    local rc=$?
    [ "$rc" != 124 ]; check "soa --setup-only on end-of-input does not hang (exit $rc)" $?
    grep -q 'Setup was stopped before it finished.' "$OUT/setup-only.log"; check "setup-only on end-of-input says it was stopped" $?
    [ "$rc" != 0 ]; check "setup-only on end-of-input exits non-zero (exit $rc)" $?
    run_as 'grep -q "^SETUP_DONE=yes" ~/.config/son-of-anton/* 2>/dev/null'; [ $? != 0 ]; check "setup-only on end-of-input does not mark setup done" $?
}

mode_nosudo() {
    # No sudo installed at all; the user is not root.
    pm_setup 0 || { record FAIL "harness: pm setup"; return; }
    # Some images (Fedora) ship sudo: take it out, to be the "no sudo" case.
    if command -v sudo >/dev/null 2>&1; then
        { rpm -e --nodeps sudo || apt-get remove -y sudo || pacman -Rdd --noconfirm sudo; } >/dev/null 2>&1
    fi
    ! command -v sudo >/dev/null 2>&1; check "harness: sudo is absent" $?
    make_user
    stage_source
    state_snapshot >"$OUT/state-before-nosudo.txt" 2>&1
    install_run nosudo
    local rc=$?
    [ "$rc" != 0 ]; check "install without sudo refuses (exit $rc)" $?
    grep -q 'needs administrator rights, but "sudo" is not available' "$OUT/install-nosudo.log"; check "plain administrator message shown" $?
    state_snapshot >"$OUT/state-after-nosudo.txt" 2>&1
    snapshots_same nosudo "$OUT/state-before-nosudo.txt" "$OUT/state-after-nosudo.txt"; check "nothing changed in the home folder (whole listing and start-up files)" $?
    grep -q 'Nothing else was changed' "$OUT/install-nosudo.log"; check "says nothing else was changed" $?
}

mode_unsupported() {
    # Alpine has no apt, dnf, pacman, zypper or brew. Only bash is added so the
    # installer can start at all.
    apk add --no-cache bash expect >/dev/null 2>&1 || apk add --no-cache bash >/dev/null 2>&1 || true
    make_user
    stage_source
    state_snapshot >"$OUT/home-before.txt" 2>&1
    install_run unsupported
    local rc=$?
    [ "$rc" != 0 ]; check "unsupported system refuses (exit $rc)" $?
    grep -q 'I could not find a package manager' "$OUT/install-unsupported.log"; check "plain no-package-manager message" $?
    state_snapshot >"$OUT/home-after.txt" 2>&1
    snapshots_same unsupported "$OUT/home-before.txt" "$OUT/home-after.txt"; check "home folder unchanged" $?
}

t_start="$(now)"
. /etc/os-release 2>/dev/null
record INFO "system=${PRETTY_NAME:-unknown}"
record INFO "mode=$MODE"
case "$MODE" in
    sudo) mode_sudo ;;
    nosudo) mode_nosudo ;;
    unsupported) mode_unsupported ;;
    *) record FAIL "unknown mode $MODE" ;;
esac
record INFO "total_seconds=$(( $(now) - t_start ))"
[ "$FAILS" = 0 ]
