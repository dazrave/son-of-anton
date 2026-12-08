#!/usr/bin/env bash
# install.sh: plain-words plan, asks first, safe to re-run, stub package
# managers, a throwaway HOME and a local repo standing in for GitHub.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"

INSTALL="$SOA_ROOT/install.sh"
# Found before the sandbox swaps HOME away (run.sh does not look at install.sh).
SC="$(command -v shellcheck || true)"
[ -z "$SC" ] && [ -x "$HOME/.local/bin/shellcheck" ] && SC="$HOME/.local/bin/shellcheck"
HIDE='apt-get apt-cache apt dnf pacman zypper brew sudo git curl jq gh node npm nodejs'

# A PATH of stubs (T_TMP/bin) and every system tool except the hidden ones.
mk_world() {
    local dir f name hide t
    t_sandbox
    mkdir -p "$T_TMP/sys" "$T_TMP/real"
    for dir in /usr/bin /bin; do
        for f in "$dir"/*; do
            name="${f##*/}"
            case " $HIDE " in *" $name "*) continue ;; esac
            [ -e "$T_TMP/sys/$name" ] || [ -L "$T_TMP/sys/$name" ] || ln -s "$f" "$T_TMP/sys/$name"
        done
    done
    for hide in git curl jq gh; do
        f="$(command -v "$hide" 2>/dev/null)"
        [ "$hide" = jq ] && f="$T_JQ"
        if [ -n "$f" ]; then ln -s "$f" "$T_TMP/real/$hide"
        else printf '#!/bin/sh\nexit 0\n' >"$T_TMP/real/$hide"; chmod +x "$T_TMP/real/$hide"; fi
    done
    for hide in node npm; do printf '#!/bin/sh\necho v20.0.0\n' >"$T_TMP/real/$hide"; chmod +x "$T_TMP/real/$hide"; done
    rm -f "$T_TMP/bin/jq"
    export PM_LOG="$T_TMP/pm.log"
    : >"$PM_LOG"
    git clone -q --bare "$SOA_ROOT" "$T_TMP/origin.git"
    T_ANS="$T_TMP/answers"
    : >"$T_ANS"
}

# A package-manager stub: logs its words; "installing" links the real tool.
mk_pm() {
    local name="$1"
    cat >"$T_TMP/bin/$name" <<EOF
#!/usr/bin/env bash
echo "$name \$*" >>"\$PM_LOG"
[ "\$1" = --prefix ] && { echo "\$BREW_PREFIX"; exit 0; }
case " \$* " in *" install "*|*" -S "*)
    for p in "\$@"; do
        case "\$p" in
            nodejs|node) t=node ;; npm) t=npm ;; github-cli) t=gh ;; -*|install|bash) continue ;;
            *) t="\$p" ;;
        esac
        [ -e "$T_TMP/real/\$t" ] && ln -sf "$T_TMP/real/\$t" "$T_TMP/bin/\$t"
    done ;;
esac
exit 0
EOF
    chmod +x "$T_TMP/bin/$name"
}

mk_sudo() {
    printf '#!/usr/bin/env bash\necho "sudo $*" >>"$PM_LOG"\nexec "$@"\n' >"$T_TMP/bin/sudo"
    chmod +x "$T_TMP/bin/sudo"
}

mk_apt() {
    mk_pm apt-get
    printf '#!/usr/bin/env bash\necho "  Candidate: 2.40"\n' >"$T_TMP/bin/apt-cache"
    chmod +x "$T_TMP/bin/apt-cache"
    mk_sudo
}

answers() { printf '%s\n' "$@" >"$T_ANS"; }

# Run install.sh with a clean, stubbed world. Output in IO, status in IRC.
run_install() {
    IO="$(cd "$HOME" && env -i HOME="$HOME" PATH="$T_TMP/bin:$T_TMP/sys" PM_LOG="$PM_LOG" \
        SOA_REPO_URL="$T_TMP/origin.git" SOA_TTY="$T_ANS" NO_COLOR=1 LC_ALL=C.UTF-8 TERM=xterm \
        SOA_FAST=1 SHELL=/bin/bash "${EXTRA_ENV[@]}" bash "$INSTALL" "$@" </dev/null 2>&1)"
    IRC=$?
}
EXTRA_ENV=(X_UNUSED=1)

# Everything in HOME except git internals, with times and link targets.
snapshot() { (cd "$HOME" && find . ! -path '*/.git/*' ! -name .git -printf '%p %T@ %s %l\n' | sort); }

# ---------------------------------------------------------------- first run
mk_world; mk_apt
answers y
run_install --no-start
t_case 'first run succeeds'
assert_rc "$IRC" 0

t_case 'says what it will install before installing it'
plan_line="$(printf '%s\n' "$IO" | grep -n 'will install' | head -1 | cut -d: -f1)"
done_line="$(printf '%s\n' "$IO" | grep -n 'Installing' | head -1 | cut -d: -f1)"
[ -n "$plan_line" ] && [ -n "$done_line" ] && [ "$plan_line" -lt "$done_line" ] && t_ok || t_bad "plan line [$plan_line] install line [$done_line]"

t_case 'plan names git, curl, jq and the GitHub tool in plain words'
assert_contains "$IO" 'git'
t_case 'plan explains jq'
assert_contains "$IO" 'jq'
t_case 'plan names the GitHub helper'
assert_contains "$IO" 'GitHub'

t_case 'uses the system package manager (apt) with sudo'
assert_contains "$(cat "$PM_LOG")" 'apt-get install'
t_case 'jq is installed (case 10)'
assert_contains "$(grep 'install' "$PM_LOG" | tr '\n' ' ')" 'jq'
t_case 'the launcher is cloned to the standard place'
assert_file "$HOME/.local/share/son-of-anton/bin/soa"
t_case 'the clone is a plain git clone'
assert_file "$HOME/.local/share/son-of-anton/.git"
t_case 'soa is linked into ~/.local/bin'
assert_eq "$(readlink "$HOME/.local/bin/soa")" "$HOME/.local/share/son-of-anton/bin/soa"
t_case 'PATH line is added to .bashrc once'
assert_eq "$(grep -c 'added by Son of Anton' "$HOME/.bashrc")" 1
t_case 'ticks are shown as steps finish'
assert_contains "$IO" 'Step 5 of 5'
t_case 'a green tick line per step'
assert_contains "$IO" '✓'
t_case 'node is not installed unless asked'
assert_not_contains "$(cat "$PM_LOG")" 'nodejs'

# ---------------------------------------------------------------- re-run
before="$(snapshot)"; log_before="$(cat "$PM_LOG")"; bashrc_before="$(cat "$HOME/.bashrc")"
answers
run_install --no-start
t_case 'second run succeeds'
assert_rc "$IRC" 0
t_case 'second run says nothing needed changing'
assert_contains "$IO" 'Nothing needed changing'
t_case 'second run changes no files'
assert_eq "$(snapshot)" "$before"
t_case 'second run runs no package manager'
assert_eq "$(cat "$PM_LOG")" "$log_before"
t_case 'second run leaves .bashrc alone'
assert_eq "$(cat "$HOME/.bashrc")" "$bashrc_before"
t_case 'second run asks nothing'
assert_not_contains "$IO" '[Y/n]'
t_case 'second run checks jq is present'
assert_contains "$IO" 'jq'
t_cleanup

# ---------------------------------------------------------------- declining
mk_world; mk_apt
answers n
run_install --no-start
t_case 'saying no installs nothing'
assert_eq "$(cat "$PM_LOG")" ''
t_case 'saying no clones nothing'
[ ! -e "$HOME/.local/share/son-of-anton" ] && t_ok || t_bad 'cloned anyway'
t_case 'saying no explains and stops'
assert_contains "$IO" 'Nothing was installed'
t_case 'saying no is not a success'
[ "$IRC" -ne 0 ] && t_ok || t_bad 'exit 0'
t_cleanup

# ---------------------------------------------------------------- dry run
mk_world; mk_apt
before="$(snapshot)"
run_install --dry-run --no-start
t_case 'dry run succeeds'
assert_rc "$IRC" 0
t_case 'dry run says it is a dry run'
assert_contains "$IO" 'DRY RUN'
t_case 'dry run changes nothing'
assert_eq "$(snapshot)" "$before"
t_case 'dry run runs no package manager'
assert_eq "$(cat "$PM_LOG")" ''
t_case 'dry run shows the install it would do'
assert_contains "$IO" 'apt-get install'
t_cleanup

# ---------------------------------------------------------------- piped from curl
mk_world; mk_apt
answers y
IO="$(cd "$HOME" && env -i HOME="$HOME" PATH="$T_TMP/bin:$T_TMP/sys" PM_LOG="$PM_LOG" SOA_REPO_URL="$T_TMP/origin.git" \
    SOA_TTY="$T_ANS" NO_COLOR=1 LC_ALL=C.UTF-8 SHELL=/bin/bash bash -s -- --no-start <"$INSTALL" 2>&1)"
IRC=$?
t_case 'works when the script itself arrives on standard input'
assert_rc "$IRC" 0
t_case 'answers came from the terminal file, not the script'
assert_file "$HOME/.local/share/son-of-anton/bin/soa"
t_cleanup

# ---------------------------------------------------------------- no terminal to ask on
mk_world; mk_apt
IO="$(cd "$HOME" && env -i HOME="$HOME" PATH="$T_TMP/bin:$T_TMP/sys" PM_LOG="$PM_LOG" SOA_REPO_URL="$T_TMP/origin.git" \
    SOA_TTY=/nonexistent/tty NO_COLOR=1 SHELL=/bin/bash bash "$INSTALL" --no-start </dev/null 2>&1)"
IRC=$?
t_case 'no terminal and no --yes: explains instead of guessing'
assert_contains "$IO" '--yes'
t_case 'no terminal: nothing installed'
assert_eq "$(cat "$PM_LOG")" ''
IO="$(cd "$HOME" && env -i HOME="$HOME" PATH="$T_TMP/bin:$T_TMP/sys" PM_LOG="$PM_LOG" SOA_REPO_URL="$T_TMP/origin.git" \
    SOA_TTY=/nonexistent/tty NO_COLOR=1 SHELL=/bin/bash bash "$INSTALL" --yes --no-start </dev/null 2>&1)"
t_case '--yes works with no terminal'
assert_file "$HOME/.local/bin/soa"
t_cleanup

# ---------------------------------------------------------------- existing soa link
mk_world; mk_apt
mkdir -p "$HOME/.local/bin"
printf 'my own script\n' >"$HOME/.local/bin/soa"
answers y n
run_install --no-start
t_case 'a different file at ~/.local/bin/soa is not overwritten when you say no'
assert_eq "$(cat "$HOME/.local/bin/soa")" 'my own script'
t_case 'the install says it left that file alone'
assert_contains "$IO" 'left it as it is'
t_cleanup

mk_world; mk_apt
mkdir -p "$HOME/.local/bin"
printf 'my own script\n' >"$HOME/.local/bin/soa"
answers y y
run_install --no-start
t_case 'saying yes replaces it with the link'
assert_eq "$(readlink "$HOME/.local/bin/soa")" "$HOME/.local/share/son-of-anton/bin/soa"
t_case 'the old file is kept as a backup'
assert_eq "$(cat "$HOME/.local/bin/soa.old" 2>/dev/null)" 'my own script'
t_cleanup

# ---------------------------------------------------------------- install dir in the way
mk_world; mk_apt
mkdir -p "$HOME/.local/share/son-of-anton"
printf 'precious\n' >"$HOME/.local/share/son-of-anton/notes.txt"
answers y
run_install --no-start
t_case 'a non-empty folder that is not a clone is refused'
[ "$IRC" -ne 0 ] && t_ok || t_bad 'exit 0'
t_case 'that folder is left untouched'
assert_eq "$(cat "$HOME/.local/share/son-of-anton/notes.txt")" 'precious'
t_cleanup

# ---------------------------------------------------------------- starts the launcher
mk_world; mk_apt
answers y
run_install
t_case 'then starts soa'
assert_contains "$IO" 'Son of Anton is ready'
t_cleanup

# ---------------------------------------------------------------- Node on request
mk_world; mk_apt
answers y
run_install --no-start --with-node
t_case 'with Node: apt gets nodejs and npm'
assert_contains "$(cat "$PM_LOG")" 'nodejs'
t_case 'with Node: plan says why'
assert_contains "$IO" 'Node'
t_cleanup

# ---------------------------------------------------------------- other package managers
for pm in dnf pacman zypper; do
    mk_world; mk_pm "$pm"; mk_sudo
    answers y
    run_install --no-start
    t_case "$pm: used with sudo"
    assert_contains "$(cat "$PM_LOG")" "sudo $pm"
    t_case "$pm: git, curl and jq go in one request"
    assert_contains "$(cat "$PM_LOG")" 'git curl jq'
    t_case "$pm: finishes"
    assert_rc "$IRC" 0
    t_cleanup
done

mk_world; mk_pm brew
answers y
run_install --no-start
t_case 'brew: no sudo, brew install'
assert_contains "$(cat "$PM_LOG")" 'brew install'
t_case 'brew: never uses sudo'
assert_not_contains "$(cat "$PM_LOG")" 'sudo'
t_cleanup

# ---------------------------------------------------------------- bash version
mk_world; mk_apt
printf '#!/bin/sh\nexit 1\n' >"$T_TMP/bin/old-bash"; chmod +x "$T_TMP/bin/old-bash"
EXTRA_ENV=(SOA_BASH=old-bash)
answers y
run_install --no-start
t_case 'an old bash on Linux is explained and stops'
assert_contains "$IO" 'newer bash'
t_cleanup

mk_world; mk_pm brew
mkdir -p "$T_TMP/brewprefix/bin"
printf '#!/bin/sh\nexit 1\n' >"$T_TMP/bin/old-bash"; chmod +x "$T_TMP/bin/old-bash"
printf '#!/bin/sh\nexit 0\n' >"$T_TMP/brewprefix/bin/bash"; chmod +x "$T_TMP/brewprefix/bin/bash"
EXTRA_ENV=(SOA_BASH=old-bash SOA_UNAME=Darwin BREW_PREFIX="$T_TMP/brewprefix")
answers y
run_install --no-start
t_case 'macOS with an old bash: plan adds a newer bash through Homebrew and says why'
assert_contains "$IO" 'newer bash'
t_case 'macOS: brew is asked to install bash'
assert_contains "$(cat "$PM_LOG")" 'jq bash'
t_case 'macOS: after installing, it checks the new bash and says to reopen Terminal'
assert_contains "$IO" 'new Terminal window'
EXTRA_ENV=(X_UNUSED=1)
t_cleanup

mk_world
EXTRA_ENV=(SOA_UNAME=Darwin)
answers y
run_install --no-start
t_case 'macOS without Homebrew: says where to get it'
assert_contains "$IO" 'brew.sh'
EXTRA_ENV=(X_UNUSED=1)
t_cleanup

# ---------------------------------------------------------------- no way to install
mk_world
answers y
run_install --no-start
t_case 'no package manager: says plainly which tools are missing'
assert_contains "$IO" 'package manager'
t_cleanup

# ---------------------------------------------------------------- help and unknown option
mk_world
run_install --help
t_case '--help lists the options'
assert_contains "$IO" '--dry-run'
run_install --bogus
t_case 'unknown option is refused'
[ "$IRC" -ne 0 ] && t_ok || t_bad 'exit 0'
t_cleanup

t_case 'install.sh passes bash -n'
bash -n "$INSTALL" && t_ok || t_bad 'syntax error'
if [ -n "$SC" ]; then
    t_case 'install.sh is shellcheck clean'
    "$SC" -x -s bash "$INSTALL" >/dev/null 2>&1 && t_ok || t_bad 'shellcheck complains'
fi

t_finish
