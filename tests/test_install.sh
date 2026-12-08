#!/usr/bin/env bash
# install.sh: plain-words plan, asks first, safe to re-run, stub package
# managers, a throwaway HOME and a local repo standing in for GitHub.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"

INSTALL="$SOA_ROOT/install.sh"
# Found before the sandbox swaps HOME away (run.sh does not look at install.sh).
SC="$(command -v shellcheck || true)"
[ -z "$SC" ] && [ -x "$HOME/.local/bin/shellcheck" ] && SC="$HOME/.local/bin/shellcheck"
HIDE='apt-get apt-cache apt dnf pacman zypper brew sudo git curl jq gh node npm nodejs wget dpkg rpm'

# A PATH of stubs (T_TMP/bin) and every system tool except the hidden ones.
mk_world() {
    local dir f name hide t
    t_sandbox
    mkdir -p "$T_TMP/sys" "$T_TMP/real"
    # shellcheck disable=SC2086
    t_mirror_tools "$T_TMP/sys" $HIDE
    # curl never touches the network here: it logs and writes a dummy file.
    printf '#!/usr/bin/env bash\necho "curl $*" >>"$PM_LOG"\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && printf KEY >"$2"; shift; done\nexit 0\n' | t_stub_in "$T_TMP/real" curl
    # gh is always a stub: the real one writes its own state under HOME when run.
    printf '#!/bin/sh\necho "gh version 2.0.0"\n' | t_stub_in "$T_TMP/real" gh
    for hide in git jq; do
        f="$(command -v "$hide" 2>/dev/null)"
        [ "$hide" = jq ] && f="$T_JQ"
        if [ -n "$f" ]; then t_wrap_tool "$f" "$T_TMP/real" "$hide"
        else printf '#!/bin/sh\nexit 0\n' | t_stub_in "$T_TMP/real" "$hide"; fi
    done
    # wget stub: logs, and writes a dummy key to the file named by -O.
    printf '#!/usr/bin/env bash\necho "wget $*" >>"$PM_LOG"\nfor a in "$@"; do case "$a" in -O*) printf KEY >"${a#-O}" ;; esac; done\nexit 0\n' | t_stub_in "$T_TMP/real" wget
    for hide in node npm; do printf '#!/bin/sh\necho v20.0.0\n' | t_stub_in "$T_TMP/real" "$hide"; done
    rm -f "$T_TMP/bin/jq"
    export PM_LOG="$T_TMP/pm.log"
    # rpm is never needed; if anything probes it, the log shows it.
    printf '#!/bin/sh\necho "rpm $*" >>"$PM_LOG"\nexit 0\n' | t_stub rpm
    : >"$PM_LOG"
    # Like a stock Ubuntu: the login profile reads .bashrc.
    printf '[ -n "$BASH_VERSION" ] && [ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"\n' >"$HOME/.profile"
    git clone -q --bare "$SOA_ROOT" "$T_TMP/origin.git"
    T_ANS="$T_TMP/answers"
    : >"$T_ANS"
}

# A package-manager stub: logs its words; "installing" copies in the real tool's wrapper.
mk_pm() {
    local name="$1"
    t_stub "$name" <<EOF
#!/usr/bin/env bash
echo "$name \$*" >>"\$PM_LOG"
[ -n "\${STDIN_DUMP:-}" ] && cat >>"\$STDIN_DUMP"
[ "\$1" = --version ] && { echo "\${PM_VERSION:-}"; [ -n "\${PM_VERSION_MORE:-}" ] && { sleep 0.3; echo "\$PM_VERSION_MORE"; }; exit 0; }
case " \$* " in *" repolist "*|*" lr "*) echo "\${PM_REPOLIST:-}"; exit 0 ;; esac
[ "\$1" = --prefix ] && { echo "\$BREW_PREFIX"; exit 0; }
case " \$* " in *" install "*|*" -S "*)
    for p in "\$@"; do
        case "\$p" in
            nodejs|node) t=node ;; npm) t=npm ;; github-cli) t=gh ;; -*|install|bash) continue ;;
            *) t="\$p" ;;
        esac
        [ -e "$T_TMP/real/\$t" ] && { rm -f "$T_TMP/bin/\$t"; cp "$T_TMP/real/\$t" "$T_TMP/bin/\$t"; }
    done ;;
esac
exit 0
EOF
}

mk_sudo() {
    # Only the package-manager stubs run; anything else (mkdir, cp ...) is just logged.
    # "sudo tee FILE" keeps what it was given in captured/ (nothing real is written).
    printf '#!/usr/bin/env bash\necho "sudo $*" >>"$PM_LOG"\nif [ "$1" = tee ]; then mkdir -p "%s/captured"; cat >"%s/captured/${2##*/}"; exit 0; fi\n[ -x "%s/bin/$1" ] && exec "$@"\nexit 0\n' "$T_TMP" "$T_TMP" "$T_TMP" | t_stub sudo
}

mk_apt() {
    mk_pm apt-get
    mk_pm apt
    rm -f "$T_TMP/bin/wget"; cp "$T_TMP/real/wget" "$T_TMP/bin/wget"
    printf '#!/bin/sh\necho "dpkg $*" >>"$PM_LOG"\necho amd64\n' | t_stub dpkg
    # What "apt-cache policy gh" says; APT_POLICY_URL says where the candidate comes from.
    printf '#!/usr/bin/env bash\nprintf "gh:\\n  Installed: (none)\\n  Candidate: 2.40\\n  Version table:\\n     2.40 500\\n        500 %%s stable/main amd64 Packages\\n" "${APT_POLICY_URL:-https://cli.github.com/packages}"\n' | t_stub apt-cache
    mk_sudo
}

answers() { printf '%s\n' "$@" >"$T_ANS"; }

# Run install.sh with a clean, stubbed world. Output in IO, status in IRC.
run_install() {
    IO="$(cd "$HOME" && env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys${EXTRA_PATH:+:$EXTRA_PATH}" PM_LOG="$PM_LOG" \
        SOA_REPO_URL="$T_TMP/origin.git" SOA_TTY="$T_ANS" SOA_ETC="$T_TMP/etc" NO_COLOR=1 LC_ALL=C.UTF-8 TERM=xterm \
        SOA_FAST=1 SHELL=/bin/bash "${EXTRA_ENV[@]}" bash "$INSTALL" "$@" </dev/null 2>&1)"
    IRC=$?
}
EXTRA_ENV=(X_UNUSED=1)

# After a dry run: no probe or package-manager command ran. Every stub (apt,
# dnf, zypper, rpm, dpkg, wget, sudo ...) appends its call to the log.
dry_silent() {
    t_case "$1: nothing was probed or run (the stubs record every call)"
    assert_eq "$(cat "$PM_LOG")" ''
}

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
dry_silent 'dry run'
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
IO="$(cd "$HOME" && env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys${EXTRA_PATH:+:$EXTRA_PATH}" PM_LOG="$PM_LOG" SOA_REPO_URL="$T_TMP/origin.git" \
    SOA_TTY="$T_ANS" NO_COLOR=1 LC_ALL=C.UTF-8 SHELL=/bin/bash bash -s -- --no-start <"$INSTALL" 2>&1)"
IRC=$?
t_case 'works when the script itself arrives on standard input'
assert_rc "$IRC" 0
t_case 'answers came from the terminal file, not the script'
assert_file "$HOME/.local/share/son-of-anton/bin/soa"
t_cleanup

# ---------------------------------------------------------------- no terminal to ask on
mk_world; mk_apt
IO="$(cd "$HOME" && env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys${EXTRA_PATH:+:$EXTRA_PATH}" PM_LOG="$PM_LOG" SOA_REPO_URL="$T_TMP/origin.git" \
    SOA_TTY=/nonexistent/tty NO_COLOR=1 SHELL=/bin/bash bash "$INSTALL" --no-start </dev/null 2>&1)"
IRC=$?
t_case 'no terminal and no --yes: explains instead of guessing'
assert_contains "$IO" '--yes'
t_case 'no terminal: nothing installed'
assert_eq "$(cat "$PM_LOG")" ''
IO="$(cd "$HOME" && env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys${EXTRA_PATH:+:$EXTRA_PATH}" PM_LOG="$PM_LOG" SOA_REPO_URL="$T_TMP/origin.git" \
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
run_install --only node
t_case 'only node: apt gets nodejs and npm'
assert_contains "$(cat "$PM_LOG")" 'nodejs'
t_case 'only node: says why'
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
printf '#!/bin/sh\nexit 1\n' | t_stub old-bash
EXTRA_ENV=(SOA_BASH=old-bash)
answers y
run_install --no-start
t_case 'an old bash on Linux is explained and stops'
assert_contains "$IO" 'newer bash'
t_cleanup

mk_world; mk_pm brew
mkdir -p "$T_TMP/brewprefix/bin"
printf '#!/bin/sh\nexit 1\n' | t_stub old-bash
printf '#!/bin/sh\nexit 0\n' | t_stub_in "$T_TMP/brewprefix/bin" bash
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

# ---------------------------------------------------------------- cut-off downloads (item 5)
mk_world; mk_apt
last_line="$(tail -1 "$INSTALL")"
cut_ok=1
for ((n = 0; n < ${#last_line}; n++)); do
    : >"$PM_LOG"
    body="$(head -n -1 "$INSTALL"; printf '%s' "${last_line:0:n}")"
    out="$(cd "$HOME" && env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys${EXTRA_PATH:+:$EXTRA_PATH}" PM_LOG="$PM_LOG" SOA_TTY="$T_ANS" SOA_REPO_URL="$T_TMP/origin.git" \
        bash -s -- --yes <<<"$body" 2>&1)"
    if [ -s "$PM_LOG" ] || [ -e "$HOME/.local" ] || [[ "$out" == *'Step 1 of'* ]]; then cut_ok=0; printf 'ran when cut at %s: %s\n' "$n" "$out" | head -3; fi
done
t_case 'a download cut off anywhere in the last line runs nothing'
assert_eq "$cut_ok" 1
cut_ok=1
for lines in 12 40 120 200; do
    : >"$PM_LOG"
    out="$(cd "$HOME" && env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys${EXTRA_PATH:+:$EXTRA_PATH}" PM_LOG="$PM_LOG" SOA_TTY="$T_ANS" bash -s -- --yes <<<"$(head -n "$lines" "$INSTALL")" 2>&1)"
    if [ -s "$PM_LOG" ] || [[ "$out" == *'Step 1 of'* ]]; then cut_ok=0; fi
done
t_case 'a download cut off at a line boundary runs nothing'
assert_eq "$cut_ok" 1
t_case 'the last line ends with the end marker as its last argument'
assert_contains "$last_line" '"$END_MARK"'
t_cleanup

# ---------------------------------------------------------------- backups never overwrite (item 6)
mk_world; mk_apt
mkdir -p "$HOME/.local/bin"
printf 'mine\n' >"$HOME/.local/bin/soa"; printf 'older\n' >"$HOME/.local/bin/soa.old"
answers y y
run_install --no-start
t_case 'an existing soa.old is never overwritten'
assert_eq "$(cat "$HOME/.local/bin/soa.old")" 'older'
t_case 'the replaced file is kept under another free name'
assert_eq "$(cat "$HOME/.local/bin/soa.old.1")" 'mine'
t_cleanup

# ---------------------------------------------------------------- repair (item 9)
mk_world; mk_apt
answers y
run_install --no-start
SD="$HOME/.local/state/son-of-anton"
INST="$HOME/.local/share/son-of-anton"
mkdir -p "$SD"; : >"$SD/updates-paused"; : >"$SD/bad-update"
answers
run_install --no-start
t_case 'a healthy copy with the paused flag: the flag is cleared and it says so'
assert_contains "$IO" 'paused-updates flag was cleared'
t_case 'the paused marker is gone'
[ ! -e "$SD/updates-paused" ] && [ ! -e "$SD/bad-update" ] && t_ok || t_bad 'still there'

# D2: the person's own AI tools being broken never makes a healthy copy look damaged.
mkdir -p "$T_TMP/brokenai"
for ai in claude codex gemini grok agy antigravity; do
    printf '#!/usr/bin/env bash\nexit 1\n' | t_stub_in "$T_TMP/brokenai" "$ai"
done
EXTRA_PATH="$T_TMP/brokenai"
run_install --no-start
t_case 'every AI tool broken: a healthy copy is still called healthy'
assert_contains "$IO" 'already downloaded and healthy'
t_case 'every AI tool broken: nothing is moved aside'
assert_eq "$(find "$HOME/.local/share" -maxdepth 1 -name 'son-of-anton.backup-*' | wc -l | tr -d ' ')" 0
EXTRA_PATH=''

rm -f "$INST/bin/soa"
: >"$SD/updates-paused"
run_install --no-start
t_case 'missing launcher files: a fresh copy is fetched'
assert_file "$INST/bin/soa"
t_case 'the old copy is moved aside, not deleted'
bk="$(find "$HOME/.local/share" -maxdepth 1 -name "son-of-anton.backup-*" | head -1)"
[ -n "$bk" ] && [ -d "$bk/.git" ] && t_ok || t_bad 'no backup folder'
t_case 'repair clears the updater paused state'
[ ! -e "$SD/updates-paused" ] && t_ok || t_bad 'still paused'
t_case 'repaired copy passes its own self-check'
bash "$INST/bin/soa" --selftest >/dev/null 2>&1 && t_ok || t_bad 'selftest fails'

echo 'this is ( not valid bash' >>"$INST/lib/ui.sh"
run_install --no-start
t_case 'a copy that fails its self-check is replaced (second backup, nothing deleted)'
assert_eq "$(find "$HOME/.local/share" -maxdepth 1 -name 'son-of-anton.backup-*' | wc -l | tr -d ' ')" 2
t_case 'and the new copy is good'
bash "$INST/bin/soa" --selftest >/dev/null 2>&1 && t_ok || t_bad 'selftest fails'

git -C "$INST" remote set-url origin https://example.invalid/other.git
answers
run_install --no-start
t_case 'a folder from another project is NOT moved without a yes (--install path)'
assert_eq "$(git -C "$INST" remote get-url origin)" 'https://example.invalid/other.git'
t_case 'and the refusal explains what to do'
assert_contains "$IO" 'I left it as it is'
t_case 'refusal is a failure exit'
[ "$IRC" -ne 0 ] && t_ok || t_bad 'exit 0'
answers
run_install --no-start --yes
t_case '--yes alone does not approve moving it (only a typed yes does)'
assert_eq "$(git -C "$INST" remote get-url origin)" 'https://example.invalid/other.git'
answers y
run_install --no-start
t_case 'with an explicit yes it is moved aside and a fresh copy is made'
assert_eq "$(git -C "$INST" remote get-url origin)" "$T_TMP/origin.git"
t_case 'the foreign folder was kept in a backup, not deleted'
assert_eq "$(git -C "$(find "$HOME/.local/share" -maxdepth 1 -name 'son-of-anton.backup-*' | sort | tail -1)" remote get-url origin)" 'https://example.invalid/other.git'
t_cleanup

mk_world; mk_apt
answers y
run_install --no-start
INST="$HOME/.local/share/son-of-anton"
mv "$INST" "$HOME/real-copy"; ln -s "$HOME/real-copy" "$INST"
answers
run_install --no-start
t_case 'a symlink at the install path is refused without a yes'
[ -L "$INST" ] && [ "$IRC" -ne 0 ] && t_ok || t_bad "rc=$IRC"
t_case 'what the link points to is untouched'
assert_file "$HOME/real-copy/bin/soa"
answers y
run_install --no-start
t_case 'the symlink is only moved after an explicit yes (the target is never touched)'
[ ! -L "$INST" ] && [ -f "$INST/bin/soa" ] && [ -f "$HOME/real-copy/bin/soa" ] && t_ok || t_bad 'wrong'
t_cleanup

mk_world; mk_apt
answers y
run_install --no-start
mkdir -p "$HOME/.local/state/son-of-anton/locks"
( exec 8>>"$HOME/.local/state/son-of-anton/locks/install.lock"; flock 8; sleep 6 ) &
holder=$!
sleep 1
EXTRA_ENV=(SOA_INSTALL_LOCK_WAIT=1)
run_install --no-start
t_case 'the install lock is respected: busy means a plain message and a stop'
assert_contains "$IO" 'Another installer or update is running'
EXTRA_ENV=(X_UNUSED=1)
wait "$holder"
t_cleanup

# ---------------------------------------------------------------- GitHub tool: the guide's commands, exactly (round 5)
DOC=https://github.com/cli/cli/blob/trunk/docs/install_linux.md
KEYURL=https://cli.github.com/packages/githubcli-archive-keyring.gpg
RPMURL=https://cli.github.com/packages/rpm/gh-cli.repo
# What the log says from the first line matching PATTERN to the end, temp file name hidden.
log_from() { sed -n "/$1/,\$p" "$PM_LOG" | sed 's|-O/[^ ]*|-OTMP|'; }

mk_world; mk_apt
answers y
run_install --no-start
E="$T_TMP/etc/etc"
t_case 'apt: exactly the guide'"'"'s commands, in order, nothing else'
assert_eq "$(log_from 'sudo mkdir -p -m 755')" "sudo mkdir -p -m 755 $E/apt/keyrings
wget -nv -OTMP $KEYURL
sudo tee $E/apt/keyrings/githubcli-archive-keyring.gpg
sudo chmod go+r $E/apt/keyrings/githubcli-archive-keyring.gpg
sudo mkdir -p -m 755 $E/apt/sources.list.d
dpkg --print-architecture
sudo tee $E/apt/sources.list.d/github-cli.list
sudo apt update
apt update
sudo apt install gh -y
apt install gh -y"
t_case 'apt: the key is written from the downloaded file'
assert_eq "$(cat "$T_TMP/captured/githubcli-archive-keyring.gpg")" 'KEY'
t_case 'apt: the source line is the guide'"'"'s, with the real architecture'
assert_eq "$(cat "$T_TMP/captured/github-cli.list")" 'deb [arch=amd64 signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main'
t_case 'apt: the temporary key file is removed'
tmpkey="$(sed -n 's/^wget -nv -O\([^ ]*\) .*/\1/p' "$PM_LOG")"
[ -n "$tmpkey" ] && [ ! -e "$tmpkey" ] && t_ok || t_bad "left: $tmpkey"
t_case 'apt: no curl and no apt-get for the gh steps'
assert_not_contains "$(log_from 'sudo mkdir -p -m 755')" 'curl'
assert_not_contains "$(log_from 'sudo mkdir -p -m 755')" 'apt-get'
t_cleanup

mk_world; mk_apt
rm -f "$T_TMP/bin/wget"
answers y
run_install --no-start
t_case 'apt: without wget, the guide installs it first (apt update, apt install wget -y)'
assert_eq "$(log_from 'sudo apt update' | head -4)" "sudo apt update
apt update
sudo apt install wget -y
apt install wget -y"
t_case 'apt: without wget, the rest of the guide still follows'
assert_contains "$(cat "$PM_LOG")" 'sudo apt install gh -y'
t_cleanup

mk_world; mk_apt
printf '#!/bin/sh\necho "dpkg $*" >>"$PM_LOG"\nexit 1\n' | t_stub dpkg
answers y
run_install --no-start
t_case 'apt: if the architecture cannot be found it STOPS (no amd64 fallback, no source written)'
assert_not_contains "$(cat "$PM_LOG")" 'github-cli.list'
assert_not_contains "$(cat "$PM_LOG")" 'apt install gh'
[ ! -e "$T_TMP/captured/github-cli.list" ] && t_ok || t_bad 'list written'
t_case 'apt: that stop is a plain message, and the rest of the install carries on (exit 0)'
assert_contains "$IO" 'could not be installed'
assert_rc "$IRC" 0
t_cleanup
mk_world; mk_apt
printf '#!/bin/sh\necho "dpkg $*" >>"$PM_LOG"\nexit 0\n' | t_stub dpkg
answers y
run_install --no-start
t_case 'apt: an empty architecture also stops'
assert_not_contains "$(cat "$PM_LOG")" 'github-cli.list'
t_cleanup

mk_world; mk_apt
answers y
run_install --dry-run --no-start
dry_silent 'apt dry run'
t_case 'dry run in the apt branch: prints the guide'"'"'s commands'
assert_contains "$IO" 'wget -nv'
assert_contains "$IO" 'apt install gh -y'
assert_contains "$IO" 'tee'
t_case 'dry run in the apt branch: runs none of them'
assert_eq "$(cat "$PM_LOG")" ''
t_case 'dry run in the apt branch: writes nothing under /etc'
[ ! -e "$T_TMP/etc" ] && [ ! -e "$T_TMP/captured" ] && t_ok || t_bad "$(find "$T_TMP/etc")"
t_cleanup

mk_world; mk_pm dnf; mk_sudo
EXTRA_ENV=(PM_VERSION='4.14.0')
answers y
run_install --no-start
t_case 'dnf4: exactly the guide'"'"'s commands, in order, nothing else'
assert_eq "$(log_from 'dnf --version')" "dnf --version
sudo dnf install dnf-command(config-manager)
dnf install dnf-command(config-manager)
sudo dnf config-manager --add-repo $RPMURL
dnf config-manager --add-repo $RPMURL
sudo dnf install gh
dnf install gh"
t_case 'dnf4: the person is told to expect the system'"'"'s own questions'
assert_contains "$IO" "Your system will ask you to confirm, and may ask you to accept GitHub's key. That is expected."
EXTRA_ENV=(X_UNUSED=1)
t_cleanup

mk_world; mk_pm zypper; mk_sudo
answers y
run_install --no-start
t_case 'zypper: exactly the guide'"'"'s commands, in order, nothing else'
assert_eq "$(log_from 'sudo zypper addrepo')" "sudo zypper addrepo $RPMURL
zypper addrepo $RPMURL
sudo zypper ref
zypper ref
sudo zypper install gh
zypper install gh"
t_case 'zypper: the person is told to expect the system'"'"'s own questions'
assert_contains "$IO" "Your system will ask you to confirm, and may ask you to accept GitHub's key. That is expected."
t_cleanup

# The questions need the person's terminal, not the script on standard input.
mk_world; mk_pm dnf; mk_sudo
EXTRA_ENV=(PM_VERSION='4.14.0' STDIN_DUMP="$T_TMP/stdin-seen")
answers y MARKER-FROM-TERMINAL
run_install --no-start
t_case 'dnf: the gh steps are attached to the terminal (they can ask their questions)'
assert_contains "$(cat "$T_TMP/stdin-seen")" 'MARKER-FROM-TERMINAL'
EXTRA_ENV=(X_UNUSED=1)
t_cleanup

mk_world; mk_pm dnf; mk_sudo
EXTRA_ENV=(PM_VERSION='4.14.0')
answers y
run_install --dry-run --no-start
dry_silent 'dnf dry run'
t_case 'dnf dry run: prints the commands, runs none'
assert_contains "$IO" 'config-manager --add-repo'
assert_eq "$(cat "$PM_LOG")" ''
EXTRA_ENV=(X_UNUSED=1)
t_cleanup

mk_world; mk_pm pacman; mk_sudo
answers y
run_install --no-start
t_case 'pacman: uses the github-cli package'
assert_contains "$(cat "$PM_LOG")" 'github-cli'
t_cleanup

# ---------------------------------------------------------------- --only node (item 8)
mk_world; mk_apt
answers y
run_install --only node
t_case 'only node: succeeds'
assert_rc "$IRC" 0
t_case 'only node: asked first, then installed nodejs and npm'
assert_contains "$(cat "$PM_LOG")" 'install -y nodejs npm'
t_case 'only node: does not download or link the launcher'
[ ! -e "$HOME/.local/share/son-of-anton" ] && [ ! -e "$HOME/.local/bin/soa" ] && t_ok || t_bad 'did launcher steps'
t_case 'only node: the user bin folder exists and is on PATH for new shells'
[ -d "$HOME/.local/bin" ] && grep -q 'added by Son of Anton' "$HOME/.bashrc" && t_ok || t_bad 'no PATH setup'
t_case 'only node: git, curl and jq are not touched'
assert_not_contains "$(cat "$PM_LOG")" 'install -y git'
log_before="$(cat "$PM_LOG")"
answers
run_install --only node
t_case 'only node again: idempotent, nothing installed, nothing asked'
assert_eq "$(cat "$PM_LOG")" "$log_before"
t_case 'only node again: says it is already there'
assert_contains "$IO" 'already installed'
t_cleanup

# D8: --min N: an older Node does not count, what the package manager would
# install is asked first (no password), and what gets installed is checked.
mk_world; mk_apt
printf '#!/bin/sh\ncat "%s/cand" 2>/dev/null\n' "$T_TMP" | t_stub apt-cache
cand() { printf 'nodejs:\n  Installed: (none)\n  Candidate: %s\n  Version table:\n' "$1" >"$T_TMP/cand"; }
printf '#!/bin/sh\necho v18.19.0\n' | t_stub node; printf '#!/bin/sh\necho v18.19.0\n' | t_stub_in "$T_TMP/real" node; printf '#!/bin/sh\nexit 0\n' | t_stub npm
cand '18.19.1+dfsg-6ubuntu5'
answers y
run_install --only node --min 20
t_case 'only node --min 20, package manager has Node 18: no password, nothing installed'
assert_not_contains "$(cat "$PM_LOG")" 'install'
assert_not_contains "$(cat "$PM_LOG")" 'sudo'
t_case 'only node --min 20, package manager has Node 18: plain words and the way forward, fails'
[ "$IRC" -ne 0 ] && [[ "$IO" == *'only has Node 18, and this AI needs Node 20 or newer'* ]] && [[ "$IO" == *'https://nodejs.org'* ]] && [[ "$IO" != *'Node is installed.'* ]] && t_ok || t_bad "rc=$IRC $IO"
t_case 'only node --min 20, package manager has Node 18: it never asked "Go ahead"'
assert_not_contains "$IO" 'Go ahead'
run_install --only node --min 20 --can-help
t_case '--can-help: Node 18 on offer is "no" with the same plain words, nothing run'
[ "$IRC" -eq 1 ] && [[ "$IO" == *'only has Node 18'* ]] && [ ! -s "$PM_LOG" ] && t_ok || t_bad "rc=$IRC $IO"
cand '2:22.3.0-1'
run_install --only node --min 20 --can-help
t_case '--can-help: Node 22 on offer (with an epoch) is "yes"'
[ "$IRC" -eq 0 ] && t_ok || t_bad "rc=$IRC $IO"
cand '20.0.0-1'
run_install --only node --min 20 --can-help
t_case '--can-help: exactly Node 20 on offer is "yes"'
[ "$IRC" -eq 0 ] && t_ok || t_bad "rc=$IRC $IO"
cand '(none)'
run_install --only node --min 20 --can-help
t_case '--can-help: nothing known about the offer rules nothing out'
[ "$IRC" -eq 0 ] && t_ok || t_bad "rc=$IRC $IO"
# N6: --can-help reads the CANDIDATE, from what is on disk, never the network.
# Each stub answers the way the real tool does: the INSTALLED copy comes first.
probe_pm() { # probe_pm NAME INSTALLED AVAILABLE: only that package manager exists
    local name="$1" inst="$2" avail="$3" body="$T_TMP/probe.body"
    mk_world
    printf '#!/bin/sh\necho v%s.0.0\n' "${inst%%.*}" | t_stub node
    printf '#!/bin/sh\necho "%s $*" >>"%s/pm.log"\ncase "$*" in\n' "$name" "$T_TMP" >"$body"
    case "$name" in
        dnf) printf '%s\n' "*--available*) printf 'Name : nodejs\\nVersion      : $avail\\nRelease : 1\\n' ;;" \
                "*) printf 'Installed Packages\\nName : nodejs\\nVersion      : $inst\\nRelease : 1\\n\\nAvailable Packages\\nName : nodejs\\nVersion      : $avail\\n' ;;" >>"$body" ;;
        zypper) printf '%s\n' "*--no-refresh*) printf 'Name        : nodejs\\nVersion     : $avail-150500.1\\nInstalled   : No\\n' ;;" \
                "*) printf 'Name        : nodejs\\nVersion     : $inst-1\\nInstalled   : Yes\\n' ;;" >>"$body" ;;
        pacman) printf '%s\n' "*-Si*) printf 'Name            : nodejs\\nVersion         : $avail-1\\n' ;;" \
                "*) printf 'Name            : nodejs\\nVersion         : $inst-1\\n' ;;" >>"$body" ;;
        apt-get) printf '%s\n' "*) printf 'nodejs:\\n  Installed: $inst\\n  Candidate: $avail\\n  Version table:\\n' ;;" >>"$body" ;;
    esac
    printf 'esac\nexit 0\n' >>"$body"
    if [ "$name" = apt-get ]; then
        t_stub apt-cache <"$body"; printf '#!/bin/sh\nexit 0\n' | t_stub apt-get
    else t_stub "$name" <"$body"; fi
}
for pm in apt-get dnf zypper pacman; do
    probe_pm "$pm" 18.19.1 22.1.0
    run_install --only node --min 20 --can-help
    t_case "N6 $pm: Node 18 installed, Node 22 available: the candidate counts, so it can help"
    [ "$IRC" -eq 0 ] && t_ok || t_bad "rc=$IRC $IO"
    probe_pm "$pm" 22.1.0 18.19.1
    run_install --only node --min 20 --can-help
    t_case "N6 $pm: Node 22 installed, only Node 18 available: the candidate counts, so it cannot help"
    [ "$IRC" -eq 1 ] && [[ "$IO" == *'only has Node 18'* ]] && t_ok || t_bad "rc=$IRC $IO"
    t_case "N6 $pm: no installer banner on a can-help question"
    assert_not_contains "$IO" 'Son of Anton: installer'
done
t_case 'N6 dnf: several versions on offer, the oldest listed first: the highest counts'
probe_pm dnf 16.0.0 18.19.1
printf '#!/bin/sh\nprintf "Available Packages\\nName : nodejs\\nVersion : 18.19.1\\nRelease : 1\\n\\nName : nodejs\\nVersion : 22.1.0\\nRelease : 1\\n"\n' | t_stub dnf
run_install --only node --min 20 --can-help
[ "$IRC" -eq 0 ] && t_ok || t_bad "rc=$IRC $IO"
t_case 'N6 dnf: asked from the cache only (-C), never the network'
probe_pm dnf 18.19.1 22.1.0; run_install --only node --min 20 --can-help
assert_contains "$(cat "$T_TMP/pm.log")" 'dnf -C'
t_case 'N6 zypper: asked without refreshing (--no-refresh)'
probe_pm zypper 18.19.1 22.1.0; run_install --only node --min 20 --can-help
assert_contains "$(cat "$T_TMP/pm.log")" '--no-refresh'
mk_world; mk_apt
printf '#!/bin/sh\ncat "%s/cand" 2>/dev/null\n' "$T_TMP" | t_stub apt-cache
cand() { printf 'nodejs:\n  Installed: (none)\n  Candidate: %s\n  Version table:\n' "$1" >"$T_TMP/cand"; }
printf '#!/bin/sh\necho v18.19.0\n' | t_stub node; printf '#!/bin/sh\necho v18.19.0\n' | t_stub_in "$T_TMP/real" node; printf '#!/bin/sh\nexit 0\n' | t_stub npm
cand '22.1.0-1'
answers y
run_install --only node --min 20
t_case 'only node --min 20, package manager has Node 22 but Node 18 stays: the package manager is tried'
assert_contains "$(cat "$PM_LOG")" 'install -y nodejs npm'
t_case 'only node --min 20 with Node 18 that stays old: plain words, fails, no "Node is installed"'
[ "$IRC" -ne 0 ] && [[ "$IO" == *'older Node than this AI needs'* ]] && [[ "$IO" != *'Node is installed.'* ]] && t_ok || t_bad "rc=$IRC $IO"
printf '#!/bin/sh\necho v20.0.0\n' | t_stub node
: >"$PM_LOG"
run_install --only node --min 20
t_case 'only node --min 20 with exactly Node 20: nothing installed, succeeds'
[ "$IRC" -eq 0 ] && [ ! -s "$PM_LOG" ] && t_ok || t_bad "rc=$IRC"
printf '#!/bin/sh\necho nonsense\n' | t_stub node
run_install --only node --min 20
t_case 'only node --min 20 with a garbage Node answer: counts as too old'
[ -s "$PM_LOG" ] && t_ok || t_bad 'nothing tried'
run_install --only node --min x
t_case '--min needs a number'
assert_rc "$IRC" 2
t_cleanup

mk_world; mk_apt
answers n
run_install --only node
t_case 'only node: saying no installs nothing and fails'
[ "$IRC" -ne 0 ] && [ ! -s "$PM_LOG" ] && t_ok || t_bad "rc=$IRC"
run_install --only coffee
t_case '--only with an unknown value is refused'
[ "$IRC" -ne 0 ] && t_ok || t_bad 'exit 0'
t_cleanup

# ---------------------------------------------------------------- PATH (item 11)
mk_world; mk_apt
answers y
run_install --no-start
t_case 'a fresh login shell finds soa after install'
fresh="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys" bash -lic 'command -v soa' 2>/dev/null | tail -1)"
assert_eq "$fresh" "$HOME/.local/bin/soa"
t_cleanup

mk_world; mk_apt
answers y
IO="$(cd "$HOME" && env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$HOME/.local/bin:$T_TMP/bin:$T_TMP/sys" PM_LOG="$PM_LOG" SOA_REPO_URL="$T_TMP/origin.git" \
    SOA_TTY="$T_ANS" SOA_ETC="$T_TMP/etc" NO_COLOR=1 SHELL=/bin/bash bash "$INSTALL" --no-start </dev/null 2>&1)"
t_case 'a PATH that already has the folder does not stop the start-up file being set'
assert_contains "$(cat "$HOME/.bashrc" 2>/dev/null)" 'added by Son of Anton'
t_cleanup

mk_world; mk_apt
printf '# mine\n' >"$HOME/.zshrc"
printf '\nexport PATH="$HOME/.local/bin:$PATH"  # added by Son of Anton\n' >"$HOME/.bashrc"
answers y
IO="$(cd "$HOME" && env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys${EXTRA_PATH:+:$EXTRA_PATH}" PM_LOG="$PM_LOG" SOA_REPO_URL="$T_TMP/origin.git" \
    SOA_TTY="$T_ANS" SOA_ETC="$T_TMP/etc" NO_COLOR=1 SHELL=/usr/bin/zsh bash "$INSTALL" --no-start </dev/null 2>&1)"
t_case 'a bash mark does not stop zsh being set up (checked per file)'
assert_contains "$(cat "$HOME/.zshrc")" 'added by Son of Anton'
t_case 'the zsh file keeps what was there'
assert_contains "$(cat "$HOME/.zshrc")" '# mine'
t_case 'bash file not duplicated'
assert_eq "$(grep -c 'added by Son of Anton' "$HOME/.bashrc")" 1
t_cleanup

# ---------------------------------------------------------------- --setup-only
mk_world; mk_apt
# An older soa: this checkout's soa with the option taken out of its help.
work="$T_TMP/older"
git clone -q "$SOA_ROOT" "$work"
python3 - "$work/bin/soa" <<'PY'
import sys
p = sys.argv[1]
t = open(p).read()
t = "\n".join(l for l in t.split("\n") if "--setup-only" not in l or "setup_only" in l) + "\n"
open(p, "w").write(t)
PY
git -C "$work" -c user.name=t -c user.email=t commit -qam 'older soa' && rm -rf "$T_TMP/origin.git" && git clone -q --bare "$work" "$T_TMP/origin.git"
answers y
run_install --setup-only
t_case 'setup-only with a soa that lacks the option: opens the normal menu and says to choose 0'
assert_contains "$IO" 'choose 0 (Close)'
t_cleanup

mk_world; mk_apt
work="$T_TMP/patched"
git clone -q "$SOA_ROOT" "$work"
python3 - "$work/bin/soa" <<'PY'
import sys
p = sys.argv[1]
t = open(p).read()
t = t.replace("  --version        show which version this is\n", "  --version        show which version this is\n  --setup-only     first-time setup only\n")
t = t.replace("if [ \"${1:-}\" = second-opinion ]; then", "if [ \"${1:-}\" = --setup-only ]; then echo SETUP-ONLY-RAN; exit 0; fi\nif [ \"${1:-}\" = second-opinion ]; then", 1)
open(p, "w").write(t)
PY
git -C "$work" -c user.name=t -c user.email=t commit -qam 'setup-only' && rm -rf "$T_TMP/origin.git" && git clone -q --bare "$work" "$T_TMP/origin.git"
answers y
run_install --setup-only
t_case 'setup-only with a soa that has the option: calls it'
assert_contains "$IO" 'SETUP-ONLY-RAN'
t_cleanup

# ---------------------------------------------------------------- GitHub helper: trace or no trace (round 3, item 3)

# Checksums of every file under the fake /etc, to prove nothing was touched.
etc_sums() { (cd "$T_TMP/etc" 2>/dev/null && find . -type f -exec cksum {} + 2>/dev/null | sort); }

# foreign_case LABEL: run the installer over a trace it will not touch.
foreign_case() {
    local label="$1" before
    before="$(etc_sums)"
    answers y
    run_install --no-start
    t_case "$label: every file is left untouched"
    assert_eq "$(etc_sums)" "$before"
    t_case "$label: says plainly it was left alone"
    assert_contains "$IO" "I found an existing set-up for GitHub's helper on this computer, or could not check for one, so I have left it alone."
    assert_not_contains "$IO" 'that I did not make'
    t_case "$label: points to GitHub's own instructions"
    assert_contains "$IO" 'docs/install_linux.md'
    t_case "$label: carries on and exits 0"
    assert_rc "$IRC" 0
    t_case "$label: nothing is added, enabled or installed through it"
    assert_not_contains "$(cat "$PM_LOG")" 'wget'
    assert_not_contains "$(cat "$PM_LOG")" 'sudo tee'
    assert_not_contains "$(cat "$PM_LOG")" 'github-cli.list'
    assert_not_contains "$(cat "$PM_LOG")" 'config-manager'
    assert_not_contains "$(cat "$PM_LOG")" 'addrepo'
    assert_not_contains "$(cat "$PM_LOG")" 'modifyrepo'
    assert_not_contains "$(cat "$PM_LOG")" 'apt install gh'
    assert_not_contains "$(cat "$PM_LOG")" 'dnf install gh'
    assert_not_contains "$(cat "$PM_LOG")" 'zypper install gh'
    t_case "$label: the scan asked no package manager anything"
    assert_not_contains "$(cat "$PM_LOG")" 'repolist'
    assert_not_contains "$(cat "$PM_LOG")" ' lr '
    assert_not_contains "$(cat "$PM_LOG")" 'policy'
    assert_not_contains "$(cat "$PM_LOG")" 'apt-cache'
    t_case "$label: the rest of the install still happens"
    assert_file "$HOME/.local/share/son-of-anton/bin/soa"
    t_case "$label: ends with a clear note that linking GitHub will not work yet"
    assert_contains "$IO" 'Linking GitHub will not work until its helper (gh) is installed'
    chmod -R u+rwx "$T_TMP/etc" 2>/dev/null
    t_cleanup
}

# apt, no trace anywhere: no marker or other state file is written.
mk_world; mk_apt
answers y
run_install --no-start
t_case 'gh no trace: no marker or other state file is written for it'
[ -z "$(find "$HOME/.local/state" -name 'github*' 2>/dev/null)" ] && t_ok || t_bad "$(find "$HOME/.local/state")"
t_case 'gh no trace: the scan asked no package manager anything'
assert_not_contains "$(cat "$PM_LOG")" 'apt-cache'
assert_not_contains "$(cat "$PM_LOG")" 'policy'
t_cleanup

# An interrupted earlier run of this installer left its own files: still a trace.
mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt/keyrings" "$T_TMP/etc/etc/apt/sources.list.d"
printf 'KEY' >"$T_TMP/etc/etc/apt/keyrings/githubcli-archive-keyring.gpg"
printf 'deb [arch=amd64 signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main\n' >"$T_TMP/etc/etc/apt/sources.list.d/github-cli.list"
foreign_case 'gh interrupted earlier run: our own key and source left behind'

# An old marker file in the state folder is ignored (no trace: normal install).
mk_world; mk_apt
mkdir -p "$HOME/.local/state/son-of-anton"; printf '1 1 /nowhere\n' >"$HOME/.local/state/son-of-anton/github-helper-setup"
answers y
run_install --no-start
t_case 'gh old marker file: ignored, and the official steps run when there is no trace'
assert_contains "$(cat "$PM_LOG")" 'apt install gh -y'
t_cleanup
mk_world; mk_apt
mkdir -p "$HOME/.local/state/son-of-anton" "$T_TMP/etc/etc/apt/sources.list.d"
printf '1 1 /nowhere\n' >"$HOME/.local/state/son-of-anton/github-helper-setup"
printf 'deb https://cli.github.com/packages stable main\n' >"$T_TMP/etc/etc/apt/sources.list.d/github-cli.list"
foreign_case 'gh old marker file: ignored, a trace is still a trace'

mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt/sources.list.d"
printf '# deb https://cli.github.com/packages stable main\n' >"$T_TMP/etc/etc/apt/sources.list.d/github-cli.list"
foreign_case 'apt: a commented-out line'

mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt/sources.list.d"
printf 'deb https://cli.github.com/packages stable main\n' >"$T_TMP/etc/etc/apt/sources.list.d/github-cli.list.bak"
foreign_case 'apt: a .bak file'

mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt"
printf 'deb https://cli.github.com/packages stable main\n' >"$T_TMP/etc/etc/apt/sources.list"
foreign_case 'apt: a line in the main sources.list'

mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt/sources.list.d"
printf 'Types: deb\nURIs: https://cli.github.com/packages\nSuites: stable\nEnabled: no\n' >"$T_TMP/etc/etc/apt/sources.list.d/anything.sources"
foreign_case 'apt: a switched-off .sources file'

mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt/sources.list.d"
printf 'Types: deb\nURIs: https://cli.github.com/packages\nSuites: stable\n' >"$T_TMP/etc/etc/apt/sources.list.d/anything.sources"
foreign_case 'apt: an enabled .sources file'

mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt/keyrings"
printf 'KEY' >"$T_TMP/etc/etc/apt/keyrings/githubcli-archive-keyring.gpg"
foreign_case 'apt: only the key file is there'

mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt/sources.list.d"
printf 'deb https://example.invalid/gh-cli stable main\n' >"$T_TMP/etc/etc/apt/sources.list.d/mine.list"
foreign_case 'apt: a gh-cli source at a different address'

# dnf (4 and 5) and zypper: a disabled or foreign-address gh-cli repo.
mk_world; mk_pm dnf; mk_sudo
mkdir -p "$T_TMP/etc/etc/yum.repos.d"; printf '[gh-cli]\nenabled=0\nbaseurl=https://example.invalid/rpm\n' >"$T_TMP/etc/etc/yum.repos.d/gh-cli.repo"
EXTRA_ENV=(PM_VERSION='4.14.0')
foreign_case 'dnf4: a disabled or foreign gh-cli repo'

mk_world; mk_pm dnf; mk_sudo
mkdir -p "$T_TMP/etc/etc/yum.repos.d"; printf '[gh-cli]\nenabled=0\nbaseurl=https://example.invalid/rpm\n' >"$T_TMP/etc/etc/yum.repos.d/gh-cli.repo"
EXTRA_ENV=(PM_VERSION='dnf5 version 5.2.1')
foreign_case 'dnf5: a disabled or foreign gh-cli repo'

mk_world; mk_pm zypper; mk_sudo
mkdir -p "$T_TMP/etc/etc/zypp/repos.d"; printf '[gh-cli]\nenabled=0\nbaseurl=https://example.invalid/rpm\n' >"$T_TMP/etc/etc/zypp/repos.d/gh-cli.repo"
foreign_case 'zypper: a disabled or foreign gh-cli repo'
EXTRA_ENV=(X_UNUSED=1)


# The scan must fail closed (round 4, item B).
if [ "$(id -u)" -ne 0 ]; then
    mk_world; mk_apt
    mkdir -p "$T_TMP/etc/etc/apt/sources.list.d"; chmod 000 "$T_TMP/etc/etc/apt"
    foreign_case 'scan: an inaccessible parent folder counts as a trace'

    mk_world; mk_apt
    mkdir -p "$T_TMP/etc/etc/apt/sources.list.d"
    printf 'nothing to see\n' >"$T_TMP/etc/etc/apt/sources.list.d/other.list"; chmod 000 "$T_TMP/etc/etc/apt/sources.list.d/other.list"
    foreign_case 'scan: an unreadable file counts as a trace'

    mk_world; mk_pm dnf; mk_sudo
    mkdir -p "$T_TMP/etc/etc/yum.repos.d"; chmod 000 "$T_TMP/etc/etc/yum.repos.d"
    foreign_case 'scan: an unreadable repo folder counts as a trace'
fi

mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt/sources.list.d"
{ printf 'deb https://cli.github.com/packages stable main\n'; head -c 6000000 /dev/zero | tr '\0' 'x'; } >"$T_TMP/etc/etc/apt/sources.list.d/big.list"
foreign_case 'scan: a very large repo file mentioning gh-cli near the top'

mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt/sources.list.d"
printf '#!/bin/sh\nexit 2\n' | t_stub ls
foreign_case 'scan: a listing command that errors counts as a trace'

mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt/sources.list.d"; printf 'harmless\n' >"$T_TMP/etc/etc/apt/sources.list.d/x.list"
printf '#!/bin/sh\ncase "$*" in *-aqiE*) exit 2 ;; esac\nexec /usr/bin/grep "$@"\n' | t_stub grep
foreign_case 'scan: a reading command that errors counts as a trace'

# A large folder, with the system's temporary folder unusable (no temp files can
# be made, so nothing may depend on them).
big_repo_dir() {  # fills $T_TMP/etc/etc/yum.repos.d with 5000 harmless entries
    local d="$T_TMP/etc/etc/yum.repos.d" i
    mkdir -p "$d"
    for i in $(seq 1 5000); do : >"$d/an-ordinary-repository-file-with-a-rather-long-name-number-$i.repo"; done
}
# The scan functions on their own, run with the temporary folder unusable.
scan_status() {  # prints 0 (trace) or 1 (clean), as gh_has_trace says
    sed -n '/^GH_TRACE_RE=/,/^gh_left_alone/p' "$INSTALL" | sed '$d' >"$T_TMP/scan.sh"
    (cd "$HOME" && env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH="$T_TMP/bin:$T_TMP/sys" TMPDIR="$T_TMP/ro" SOA_ETC="$T_TMP/etc" bash -c '. "$1"; etc_path() { printf "%s%s\n" "$SOA_ETC" "$1"; }; gh_has_trace; echo "scan=$?"' _ "$T_TMP/scan.sh" 2>&1 | tail -1)
}
if [ "$(id -u)" -ne 0 ]; then
    mk_world; mk_pm dnf; mk_sudo
    big_repo_dir
    printf '[x]\nbaseurl=https://cli.github.com/packages/rpm\n' >"$T_TMP/etc/etc/yum.repos.d/zzz-the-very-last-entry.repo"
    mkdir "$T_TMP/ro"; chmod 500 "$T_TMP/ro"
    t_case 'scan: 5000 entries, no temp files possible, a trace in the last entry: found'
    assert_eq "$(scan_status)" 'scan=0'
    t_cleanup

    mk_world; mk_pm dnf; mk_sudo
    big_repo_dir
    mkdir "$T_TMP/ro"; chmod 500 "$T_TMP/ro"
    t_case 'scan: 5000 entries, no temp files possible, no trace: clean'
    assert_eq "$(scan_status)" 'scan=1'
    EXTRA_ENV=(TMPDIR="$T_TMP/ro" PM_VERSION='4.14.0')
    answers y
    run_install --no-start
    t_case 'scan: 5000 entries, no temp files possible, no trace: the guide steps run'
    assert_contains "$(cat "$PM_LOG")" 'sudo dnf install gh'
    EXTRA_ENV=(X_UNUSED=1)
    t_cleanup

    mk_world; mk_pm dnf; mk_sudo
    mkdir -p "$T_TMP/etc/etc/yum.repos.d/sub"; : >"$T_TMP/etc/etc/yum.repos.d/sub/a.repo"; chmod 000 "$T_TMP/etc/etc/yum.repos.d/sub"
    foreign_case 'scan: a folder inside the listing that cannot be read counts as a trace'
fi
mk_world; mk_pm dnf; mk_sudo
mkdir -p "$T_TMP/etc/etc/yum.repos.d"; printf 'harmless\n' >"$T_TMP/etc/etc/yum.repos.d/a.repo"
printf '#!/bin/sh\ncase "$*" in *yum.repos.d*) echo a.repo; exit 1 ;; esac\nexec /usr/bin/ls "$@"\n' | t_stub ls
foreign_case 'scan: a listing that fails part-way counts as a trace'

# A folder that can be listed but not entered (0400): its entries cannot be seen, so it is a trace.
if [ "$(id -u)" -ne 0 ]; then
    mk_world; mk_pm dnf; mk_sudo
    mkdir -p "$T_TMP/etc/etc/yum.repos.d"; printf 'harmless\n' >"$T_TMP/etc/etc/yum.repos.d/a.repo"; chmod 400 "$T_TMP/etc/etc/yum.repos.d"
    foreign_case 'scan: a folder that can be listed but not entered (0400) counts as a trace'

    mk_world; mk_pm dnf; mk_sudo
    mkdir -p "$T_TMP/etc/etc/yum.repos.d/sub"; printf 'harmless\n' >"$T_TMP/etc/etc/yum.repos.d/sub/a.repo"; chmod 400 "$T_TMP/etc/etc/yum.repos.d/sub"
    foreign_case 'scan: a nested folder that can be listed but not entered (0400) counts as a trace'
fi

# The temporary key file does not outlive an interrupted install (round 6).
mk_world; mk_apt
printf '#!/usr/bin/env bash\necho "wget $*" >>"$PM_LOG"\nfor a in "$@"; do case "$a" in -O*) printf KEY >"${a#-O}" ;; esac; done\nkill -TERM "$PPID"\nsleep 1\nexit 0\n' | t_stub wget
answers y
run_install --no-start
t_case 'interrupted during the key download (TERM): the temporary key file is gone'
tmpkey="$(sed -n 's/^wget -nv -O\([^ ]*\) .*/\1/p' "$PM_LOG")"
[ -n "$tmpkey" ] && [ ! -e "$tmpkey" ] && t_ok || t_bad "left behind: [$tmpkey]"
t_case 'interrupted during the key download: nothing further was written'
assert_not_contains "$(cat "$PM_LOG")" 'github-cli.list'
assert_not_contains "$(cat "$PM_LOG")" 'apt install gh'
t_case 'interrupted during the key download: the installer itself carries on, plainly (exit 0)'
assert_rc "$IRC" 0
assert_contains "$IO" 'could not be installed'
t_cleanup

# A parent that is simply missing is proof of absence: a normal install.
mk_world; mk_apt
answers y
run_install --no-start
t_case 'scan: folders that provably do not exist are not a trace'
assert_contains "$(cat "$PM_LOG")" 'apt install gh -y'
t_cleanup

# The scan runs no package manager and writes nothing, in a normal and a dry run.
mk_world; mk_pm dnf; mk_sudo
mkdir -p "$T_TMP/etc/etc/yum.repos.d"; printf '[gh-cli]\nenabled=0\n' >"$T_TMP/etc/etc/yum.repos.d/gh-cli.repo"
before="$(snapshot)"; sums="$(etc_sums)"
answers y
run_install --dry-run --no-start
dry_silent 'scan dry run'
t_case 'scan in a dry run: no package-manager command at all, nothing written under HOME or the fake root'
[ ! -s "$PM_LOG" ] && [ "$(snapshot)" = "$before" ] && [ "$(etc_sums)" = "$sums" ] && t_ok || t_bad "log=[$(cat "$PM_LOG")]"
t_case 'scan in a dry run: still says the set-up is left alone'
assert_contains "$IO" 'so I have left it alone'
t_cleanup

mk_world; mk_pm dnf; mk_sudo
EXTRA_ENV=(PM_REPOLIST='gh-cli  GitHub CLI')
answers y
run_install --no-start
t_case 'scan: the package manager list is never consulted (files only), so no files means no trace'
assert_not_contains "$(cat "$PM_LOG")" 'repolist'
assert_contains "$(cat "$PM_LOG")" 'sudo dnf install gh'
EXTRA_ENV=(X_UNUSED=1)
t_cleanup

# dnf and zypper with nothing there: GitHub's documented commands.
mk_world; mk_pm dnf; mk_sudo
EXTRA_ENV=(PM_VERSION='dnf5 version 5.2.1')
answers y
run_install --no-start
t_case 'dnf5: exactly the guide'"'"'s commands, in order, nothing else'
assert_eq "$(log_from 'dnf --version')" "dnf --version
sudo dnf install dnf5-plugins
dnf install dnf5-plugins
sudo dnf config-manager addrepo --from-repofile=$RPMURL
dnf config-manager addrepo --from-repofile=$RPMURL
sudo dnf install gh
dnf install gh"
EXTRA_ENV=(X_UNUSED=1)
t_cleanup

# dnf5 prints several lines for --version, and the installer looks only at the
# first. A reader that stops after one line must not make it answer "not dnf5"
# (found on Fedora 45: the installer set up the dnf4 plugins and then
# "config-manager --add-repo" did not exist). The stub writes its second line
# late, so a reader that has already left it gets a broken pipe.
mk_world; mk_pm dnf; mk_sudo
EXTRA_ENV=(PM_VERSION='dnf5 version 5.4.6' PM_VERSION_MORE='dnf5 plugin API version 2.0')
answers y
run_install --no-start
t_case 'dnf5 with a multi-line --version: still treated as dnf5 (addrepo, not --add-repo)'
assert_contains "$(cat "$PM_LOG")" "sudo dnf config-manager addrepo --from-repofile=$RPMURL"
assert_not_contains "$(cat "$PM_LOG")" '--add-repo'
EXTRA_ENV=(X_UNUSED=1)
t_cleanup

# --dry-run writes nothing, and still reports a foreign set-up.
mk_world; mk_apt
before="$(snapshot)"
answers y
run_install --dry-run --no-start
dry_silent 'gh dry run'
t_case 'gh dry run: writes nothing in /etc or HOME'
[ ! -e "$T_TMP/etc" ] && [ "$(snapshot)" = "$before" ] && t_ok || t_bad 'something was written'
t_cleanup

mk_world; mk_apt
mkdir -p "$T_TMP/etc/etc/apt"; printf 'deb https://cli.github.com/packages stable main\n' >"$T_TMP/etc/etc/apt/sources.list"
before="$(snapshot)"; sums="$(etc_sums)"
answers y
run_install --dry-run --no-start
dry_silent 'gh dry run over a foreign set-up'
t_case 'gh dry run over a foreign set-up: says it is left alone and changes nothing'
assert_contains "$IO" 'so I have left it alone'
assert_eq "$(snapshot)" "$before"
assert_eq "$(etc_sums)" "$sums"
t_cleanup

mk_world; mk_pm pacman; mk_sudo
answers y
run_install --no-start
t_case 'pacman: still uses github-cli, and says it is community-supported'
assert_contains "$(cat "$PM_LOG")" 'github-cli'
assert_contains "$IO" 'community-supported'
t_cleanup

# ---------------------------------------------------------------- --check
mk_world; mk_apt
answers y
run_install --no-start
run_install --check
t_case '--check: a healthy install reports healthy and exits 0'
[ "$IRC" -eq 0 ] && [[ "$IO" == *'Everything is healthy'* ]] && t_ok || t_bad "rc=$IRC $IO"
mkdir -p "$HOME/.local/state/son-of-anton"; : >"$HOME/.local/state/son-of-anton/updates-paused"
run_install --check
t_case '--check: paused updates are not healthy (a launcher that merely answers --version is not enough)'
[ "$IRC" -ne 0 ] && [[ "$IO" == *'Updates are paused'* ]] && t_ok || t_bad "rc=$IRC"
rm -f "$HOME/.local/state/son-of-anton/updates-paused"
before="$(snapshot)"
run_install --check
t_case '--check changes nothing'
assert_eq "$(snapshot)" "$before"
rm -f "$T_TMP/bin/jq"
run_install --check
t_case '--check: a missing helper is not healthy'
[ "$IRC" -ne 0 ] && [[ "$IO" == *'jq is missing'* ]] && t_ok || t_bad "rc=$IRC"
rm -f "$T_TMP/bin/jq"; cp "$T_TMP/real/jq" "$T_TMP/bin/jq"
rm -f "$HOME/.local/share/son-of-anton/bin/soa"
run_install --check
t_case '--check: a damaged launcher is not healthy and says how to repair'
[ "$IRC" -ne 0 ] && [[ "$IO" == *'Run the installer again'* ]] && t_ok || t_bad "rc=$IRC"
t_cleanup

# ---------------------------------------------------------------- login file (round 3)
# The PATH block goes into the login file bash will really read, never by guessing from text.
for f in .bash_profile .bash_login .profile; do
    mk_world; mk_apt
    rm -f "$HOME/.profile"
    printf 'export FOO=1\n' >"$HOME/$f"
    answers y
    run_install --no-start
    t_case "login file: $f gets the PATH block"
    assert_contains "$(cat "$HOME/$f")" 'added by Son of Anton'
    t_case "login file: $f keeps what was there"
    assert_contains "$(cat "$HOME/$f")" 'export FOO=1'
    t_case "login file: $f, a clean login shell finds soa"
    fresh="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH=/usr/bin:/bin bash -lic 'command -v soa' 2>/dev/null | tail -1)"
    assert_eq "$fresh" "$HOME/.local/bin/soa"
    run_install --no-start
    t_case "login file: $f, a second run does not repeat the block"
    assert_eq "$(grep -c 'added by Son of Anton' "$HOME/$f")" 1
    t_cleanup
done

mk_world; mk_apt
printf 'export A=1\n' >"$HOME/.bash_profile"; printf 'export B=1\n' >"$HOME/.profile"
answers y
run_install --no-start
t_case 'login file: with .bash_profile and .profile, only the one bash reads is changed'
assert_contains "$(cat "$HOME/.bash_profile")" 'added by Son of Anton'
assert_not_contains "$(cat "$HOME/.profile")" 'added by Son of Anton'
t_cleanup

mk_world; mk_apt
rm -f "$HOME/.profile"
answers y
run_install --no-start
t_case 'login file: when there is none, .profile is made with just the block'
assert_eq "$(cat "$HOME/.profile")" 'export PATH="$HOME/.local/bin:$PATH"  # added by Son of Anton'
t_case 'login file: a clean login shell finds soa through the new .profile'
fresh="$(env -i HOME="$HOME" TMPDIR="$T_TMP/tmp" PATH=/usr/bin:/bin bash -lic 'command -v soa' 2>/dev/null | tail -1)"
assert_eq "$fresh" "$HOME/.local/bin/soa"
t_cleanup

# ---------------------------------------------------------------- unreadable start-up file (round 3)
if [ "$(id -u)" -ne 0 ]; then
    mk_world; mk_apt
    printf '# mine\n' >"$HOME/.bashrc"; chmod 000 "$HOME/.bashrc"
    answers y
    run_install --no-start
    t_case 'unreadable .bashrc: not read as "no PATH line yet", left alone, install still succeeds'
    chmod 600 "$HOME/.bashrc"
    [ "$IRC" -eq 0 ] && assert_contains "$IO" 'could not read' && assert_eq "$(cat "$HOME/.bashrc")" '# mine' || t_bad "rc=$IRC"
    t_cleanup
fi

# ---------------------------------------------------------------- unreadable folder at the install path (round 3)
if [ "$(id -u)" -ne 0 ]; then
    mk_world; mk_apt
    INST="$HOME/.local/share/son-of-anton"
    mkdir -p "$INST"; printf 'mine\n' >"$INST/notes.txt"; chmod 000 "$INST"
    answers
    run_install --yes --no-start
    t_case 'unreadable folder: not treated as empty, refused even with --yes'
    [ "$IRC" -ne 0 ] && assert_contains "$IO" 'not a Son of Anton copy' || t_bad "rc=$IRC"
    t_case 'unreadable folder: left exactly where it was'
    [ -d "$INST" ] && [ -z "$(find "$HOME/.local/share" -maxdepth 1 \( -name '*backup*' -o -name '*.new' \))" ] && t_ok || t_bad "$(ls "$HOME/.local/share")"
    answers y
    run_install --yes --no-start
    t_case 'unreadable folder: only a typed yes moves it aside (kept, not deleted)'
    [ "$IRC" -eq 0 ] && [ -n "$(find "$HOME/.local/share" -maxdepth 1 -name 'son-of-anton.backup*')" ] && t_ok || t_bad "rc=$IRC $IO"
    chmod -R u+rwx "$HOME/.local/share" 2>/dev/null
    t_cleanup
fi

# ---------------------------------------------------------------- dry runs never call the self-check (round 4, D)
mk_world; mk_apt
answers y
run_install --no-start
# A stand-in launcher that records every way it is asked something.
printf '#!/bin/sh\necho "$*" >>"%s/soa-calls"\ncase "$1" in --version) echo "son of anton test" ;; esac\nexit 0\n' "$T_TMP" >"$HOME/.local/share/son-of-anton/bin/soa"
: >"$T_TMP/soa-calls"
before="$(snapshot)"
: >"$PM_LOG"
run_install --dry-run --no-start
dry_silent 'dry run on an installed copy'
t_case 'dry run on an installed copy changes nothing'
assert_eq "$(snapshot)" "$before"
t_case 'dry run: the launcher was asked for its version (the stand-in is really connected)'
assert_contains "$(cat "$T_TMP/soa-calls")" '--version'
t_case 'dry run: the launcher was never asked to run --selftest'
assert_not_contains "$(cat "$T_TMP/soa-calls")" '--selftest'
: >"$T_TMP/soa-calls"
: >"$PM_LOG"
run_install --check --dry-run
dry_silent 'check --dry-run'
t_case '--check --dry-run: reports healthy'
assert_contains "$IO" 'Everything is healthy'
t_case '--check --dry-run: asked for the version, never --selftest'
assert_contains "$(cat "$T_TMP/soa-calls")" '--version'
assert_not_contains "$(cat "$T_TMP/soa-calls")" '--selftest'
: >"$T_TMP/soa-calls"
run_install --check
t_case 'control: the normal --check does call --selftest (so the recorder would have seen it)'
assert_contains "$(cat "$T_TMP/soa-calls")" '--selftest'
t_cleanup

t_case 'install.sh passes bash -n'
bash -n "$INSTALL" && t_ok || t_bad 'syntax error'
if [ -n "$SC" ]; then
    t_case 'install.sh is shellcheck clean'
    "$SC" -x -s bash "$INSTALL" >/dev/null 2>&1 && t_ok || t_bad 'shellcheck complains'
fi

t_finish
