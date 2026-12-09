#!/usr/bin/env bash
# Son of Anton installer for Linux, WSL (Ubuntu on Windows) and macOS.
#
#   curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/stable/install.sh | bash
#
# Safe to run again: it only does what is still missing, and says so when
# there is nothing to do. It works when piped from curl because it reads
# your answers from the terminal, not from the script.
#
# Options: --dry-run (show, change nothing), --yes (answer yes to the
# install question), --no-start (do not open Son of Anton at the end),
# --check (look only: helpers present, launcher healthy, not paused),
# --setup-only (open only the first-time setup, when this version of soa
# has it), --only node (just make sure Node and npm are installed; the
# launcher calls this when you add an AI that needs Node), --help.
#
# The very last line carries an end marker. If a download is cut short the
# marker is missing and nothing runs.
#
# Written for old bash (3.2 on a Mac) as well as new: no associative
# arrays, no mapfile, no "set -u".
#
# Test hooks (not for people): SOA_REPO_URL, SOA_TTY, SOA_BASH, SOA_UNAME,
# SOA_ETC (prefix for /etc), SOA_INSTALL_LOCK_WAIT, SOA_CHANNEL (stable or
# main: which line to follow; anything else means stable).

set -o pipefail

SOA_REPO_URL="${SOA_REPO_URL:-https://github.com/dazrave/son-of-anton}"
SOA_INSTALL_DIR="$HOME/.local/share/son-of-anton"
SOA_BIN_DIR="$HOME/.local/bin"
SOA_PATH_MARK='# added by Son of Anton'
STEP_TOTAL=5

DRY=0 ASSUME_YES=0 NO_START=0 SETUP_ONLY=0 CHECK=0 ONLY='' NODE_MIN='' CAN_HELP=0
END_MARK='--installer-complete'
GH_RPM_REPO='https://cli.github.com/packages/rpm/gh-cli.repo'
CHANGED=0 HAVE_TTY=0
PKG='' MISSING_REQUIRED=() NEED_GH=0 NEED_BASH=0 LINK_OK=1

# ---- looks ----------------------------------------------------------------

setup_look() {
    C_GREEN='' C_AMBER='' C_DIM='' C_OFF=''
    TICK='[ok]' WARN='[!]' FULL='#' EMPTY='.'
    if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
        C_GREEN=$'\033[38;2;0;255;65m' C_AMBER=$'\033[38;2;255;176;0m'
        C_DIM=$'\033[38;2;0;140;40m' C_OFF=$'\033[0m'
    fi
    case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
        *UTF-8*|*utf8*|*UTF8*|*utf-8*) TICK='✓' WARN='!' FULL='■' EMPTY='□' ;;
    esac
}

say() { printf '  %s\n' "$*"; }
tick() { printf '  %s%s%s %s\n' "$C_GREEN" "$TICK" "$C_OFF" "$*"; }
warn() { printf '  %s%s %s%s\n' "$C_AMBER" "$WARN" "$*" "$C_OFF"; }
note() { printf '  %s%s%s\n' "$C_DIM" "$*" "$C_OFF"; }
dry() { printf '  %sDRY RUN:%s %s\n' "$C_AMBER" "$C_OFF" "$*"; }

# "Step 2 of 5  ■■□□□  Label": the line fills up as steps finish.
progress() {
    local n="$1" label="$2" bar='' i
    for ((i = 1; i <= STEP_TOTAL; i++)); do
        if [ "$i" -le "$n" ]; then bar="$bar$FULL"; else bar="$bar$EMPTY"; fi
    done
    printf '\n  %sStep %s of %s  %s  %s%s\n' "$C_GREEN" "$n" "$STEP_TOTAL" "$bar" "$label" "$C_OFF"
}

usage() {
    cat <<'EOF'
Son of Anton installer

  --dry-run    show what would happen, change nothing
  --yes        say yes to "install these?" without asking
  --no-start   do not open Son of Anton when finished
  --setup-only open only the first-time setup, then stop (if supported)
  --only node  just install Node and npm (some AIs need them), then stop
  --check      check the install is healthy; exit 0 = healthy. The normal
               health check writes and removes a few temporary files; with
               --dry-run it only looks (files present, link right, version).
  --help       this text

Run it again any time: it only does what is still missing.
EOF
}

# ---- asking ---------------------------------------------------------------

# Answers come from the terminal (or SOA_TTY), never from standard input,
# because standard input may be this very script arriving from curl.
open_tty() {
    local src="${SOA_TTY:-/dev/tty}"
    { exec 3<"$src"; } 2>/dev/null && HAVE_TTY=1
    return 0
}

# ask_yes QUESTION DEFAULT(y|n): status 0 = yes. No terminal = the default
# only when it is "n" (never an unasked yes).
ask_yes() {
    local q="$1" def="$2" hint='[Y/n]' ans=''
    [ "$def" = n ] && hint='[y/N]'
    if [ "$HAVE_TTY" = 0 ]; then return 1; fi
    printf '  %s %s ' "$q" "$hint"
    IFS= read -r -u 3 ans || { printf '\n'; return 1; }
    ans="$(printf '%s' "$ans" | tr '[:upper:]' '[:lower:]')"
    case "$ans" in
        y|yes) return 0 ;;
        n|no) return 1 ;;
        '') [ "$def" = y ] ;;
        *) return 1 ;;
    esac
}

# Run a command, or only show it with --dry-run. Arguments stay separate.
run() {
    if [ "$DRY" = 1 ]; then dry "$*"; return 0; fi
    "$@"
}

# ---- looking around ---------------------------------------------------------

have() { command -v "$1" >/dev/null 2>&1; }

os_name() { printf '%s\n' "${SOA_UNAME:-$(uname -s 2>/dev/null)}"; }

detect_pkg() {
    local m
    if [ "$(os_name)" = Darwin ]; then
        have brew && PKG=brew
        return 0
    fi
    for m in apt-get dnf pacman zypper brew; do
        if have "$m"; then PKG="$m"; return 0; fi
    done
    return 0
}

# Status 0 when the bash that will run soa is 4.3 or newer.
bash_ok() {
    # shellcheck disable=SC2016  # the test runs inside the other bash
    "${1:-${SOA_BASH:-bash}}" -c '[ "${BASH_VERSINFO[0]}" -gt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -ge 3 ]; }' >/dev/null 2>&1
}

# Does gh run? (A dry run only looks for it: running gh can write its own
# small state file.)
gh_runs() {
    have gh || return 1
    [ "$DRY" = 1 ] && return 0
    gh --version >/dev/null 2>&1
}

# Fill MISSING_REQUIRED (names), NEED_GH and NEED_BASH.
find_missing() {
    local t
    MISSING_REQUIRED=()
    for t in git curl jq; do have "$t" || MISSING_REQUIRED+=("$t"); done
    gh_runs || NEED_GH=1
    if ! bash_ok; then
        if [ "$(os_name)" = Darwin ]; then NEED_BASH=1; MISSING_REQUIRED+=(bash)
        else
            warn 'Your system has an old bash. Son of Anton needs a newer bash (4.3 or later).'
            say 'Please update your system (for example "sudo apt upgrade") and run this again.'
            return 1
        fi
    fi
    return 0
}

describe() {
    case "$1" in
        git) say '- git: keeps your notes and downloads Son of Anton' ;;
        curl) say '- curl: downloads things from the internet' ;;
        jq) say '- jq: a tiny helper that reads the AIs'"'"' replies' ;;
        gh) say '- GitHub CLI (gh): signs you in to GitHub (optional)' ;;
        node) say '- Node: needed by some AIs, such as Codex' ;;
        bash) say '- a newer bash: your Mac comes with a very old one (3.2), and'
              say '  Son of Anton needs 4.3 or later. It is installed next to the old'
              say '  one through Homebrew; nothing is replaced.' ;;
    esac
}

print_plan() {
    local t
    printf '\n'
    say 'Son of Anton will install these small helpers (only what is missing):'
    for t in "${MISSING_REQUIRED[@]}"; do describe "$t"; done
    [ "$NEED_GH" = 1 ] && describe gh
    note "It uses your system's package manager ($PKG)."
    note 'It then downloads Son of Anton into ~/.local/share/son-of-anton.'
}

nothing_to_install() { [ "${#MISSING_REQUIRED[@]}" -eq 0 ] && [ "$NEED_GH" = 0 ]; }

# ---- installing helpers -----------------------------------------------------

# Run a command as the administrator when it is not already one.
as_root() {
    if [ "$(id -u)" -eq 0 ] || [ "$PKG" = brew ]; then run "$@"
    elif have sudo; then run sudo "$@"
    else
        warn 'This needs administrator rights, but "sudo" is not available here.'
        return 1
    fi
}

pkg_names() {
    local t="$1"
    case "$t" in
        node) if [ "$PKG" = brew ]; then echo node; else echo nodejs npm; fi ;;
        gh) if [ "$PKG" = pacman ]; then echo github-cli; else echo gh; fi ;;
        *) echo "$t" ;;
    esac
}

# pkg_install NAME... : one request to the package manager.
pkg_install() {
    case "$PKG" in
        apt-get) as_root apt-get install -y "$@" ;;
        dnf) as_root dnf install -y "$@" ;;
        pacman) as_root pacman -S --noconfirm --needed "$@" ;;
        zypper) as_root zypper --non-interactive install "$@" ;;
        brew) run brew install "$@" ;;
        *) return 1 ;;
    esac
}

# ---- GitHub's tool ----------------------------------------------------------
# Three cases only:
#   1. gh already runs: nothing to do.
#   2. No trace at all of a set-up for it: GitHub's own documented commands
#      (https://github.com/cli/cli/blob/trunk/docs/install_linux.md), then gh.
#   3. ANY trace, even one an interrupted earlier run left behind: change
#      nothing, say so plainly, point to GitHub's own instructions, carry on.
# Looking for a trace only reads files (never a package manager, which writes
# logs and caches) and fails closed: whatever cannot be read counts as a trace.
# Arch (github-cli, a community-supported package) and Homebrew (gh) are used
# as they are.

GH_TRACE_RE='cli\.github\.com|githubcli|gh-cli|github-cli'
GH_HELP_URL='https://github.com/cli/cli/blob/trunk/docs/install_linux.md'
GH_SKIPPED=0

etc_path() { printf '%s%s\n' "${SOA_ETC:-}" "$1"; }

# Status 0 only when PATH provably does not exist: it is not there, and the
# folder above it was listed without it (or that folder is itself provably
# absent). A folder that cannot be listed proves nothing.
gh_absent() {
    local p="$1" parent base list
    if [ -e "$p" ] || [ -L "$p" ]; then return 1; fi
    parent="$(dirname "$p")"
    [ "$parent" != "$p" ] || return 1
    base="${p##*/}"
    if list="$(ls -A "$parent" 2>/dev/null)"; then
        case $'\n'"$list"$'\n' in *$'\n'"$base"$'\n'*) return 1 ;; esac
        return 0
    fi
    gh_absent "$parent"
}

# Status 0 only when this file was read and neither its name nor its
# contents mention the helper. (grep reads the file itself: no pipe, so a big
# file cannot turn into a false "nothing found". Only 1 = "not found" counts.)
gh_clean_file() {
    local f="$1" lc rc
    lc="$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')" || return 1
    if [[ $lc =~ $GH_TRACE_RE ]]; then return 1; fi
    [ "${3:-}" = name-only ] && return 0
    grep -aqiE "$GH_TRACE_RE" "$f" 2>/dev/null; rc=$?
    [ "$rc" -eq 1 ]
}

# Status 0 only when every entry under the folder was listed and read clean.
# No here-strings or temp files (bash makes a temp file for a big one, and a
# failure to make it would silently inspect nothing): the folder is first
# listed once to prove listing works, then walked with globs.
gh_clean_dir() {
    local d="$1" rel="${2:-}" f name
    [ -d "$d" ] || return 1
    # A folder that can be listed but not entered shows names that cannot be
    # looked at: it must be both readable and searchable.
    [ -r "$d" ] && [ -x "$d" ] || return 1
    ls -A "$d" >/dev/null 2>&1 || return 1
    for f in "$d"/* "$d"/.[!.]* "$d"/..?*; do
        if [ ! -e "$f" ] && [ ! -L "$f" ]; then
            # Only a pattern that matched nothing (left as written) may be skipped;
            # a listed name that cannot be seen is a trace.
            case "$f" in "$d/*"|"$d/.[!.]*"|"$d/..?*") continue ;; esac
            return 1
        fi
        name="${f##*/}"
        if [ -d "$f" ] && [ ! -L "$f" ]; then
            gh_clean_file "$f" "$rel$name" "name-only" || return 1
            gh_clean_dir "$f" "$rel$name/" || return 1
        else
            gh_clean_file "$f" "$rel$name" || return 1
        fi
    done
    return 0
}

# Status 0 = there is a trace or we cannot tell; 1 = proven clean.
gh_has_trace() {
    local p d
    p="$(etc_path /etc/apt/sources.list)"
    gh_absent "$p" || gh_clean_file "$p" sources.list || return 0
    for d in /etc/apt/sources.list.d /etc/apt/keyrings /usr/share/keyrings /etc/yum.repos.d /etc/zypp/repos.d; do
        d="$(etc_path "$d")"
        gh_absent "$d" || gh_clean_dir "$d" || return 0
    done
    return 1
}

gh_left_alone() {
    warn "I found an existing set-up for GitHub's helper on this computer, or could not check for one, so I have left it alone."
    say "Install it with GitHub's own instructions, then run this again:"
    say "$GH_HELP_URL"
}

# The guide's steps (https://github.com/cli/cli/blob/trunk/docs/install_linux.md),
# each one its own command, stopping at the first that fails. They are run
# attached to the person's terminal so the system can ask its own questions.
gh_step() {
    if [ "$HAVE_TTY" = 1 ]; then as_root "$@" <&3; else as_root "$@" </dev/null; fi
}

# apt (Debian, Ubuntu): the guide's sequence, with sudo tee for the two files.
gh_apt() {
    local keyd keyf listd listf arch rc=0 url=https://cli.github.com/packages/githubcli-archive-keyring.gpg
    keyd="$(etc_path /etc/apt/keyrings)"
    keyf="$keyd/githubcli-archive-keyring.gpg"
    listd="$(etc_path /etc/apt/sources.list.d)"
    listf="$listd/github-cli.list"
    if ! have wget; then
        gh_step apt update || return 1
        gh_step apt install wget -y || return 1
    fi
    gh_step mkdir -p -m 755 "$keyd" || return 1
    if [ "$DRY" = 1 ]; then
        dry "wget -nv -O<temp file> $url"
        dry "sudo tee $keyf   (writes the downloaded key)"
    else
        # In its own subshell, so the temporary file is removed however it ends
        # (done, failed, Ctrl+C or terminated) without touching any other trap.
        (
            out="$(mktemp)" || exit 1
            trap 'rm -f "$out"' EXIT
            trap 'exit 130' INT
            trap 'exit 143' TERM
            run wget -nv "-O$out" "$url" && as_root tee "$keyf" <"$out" >/dev/null
        ) || rc=1
        [ "$rc" = 0 ] || return 1
    fi
    gh_step chmod go+r "$keyf" || return 1
    gh_step mkdir -p -m 755 "$listd" || return 1
    if [ "$DRY" = 1 ]; then
        dry "sudo tee $listf   (writes: deb [arch=\$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main)"
    else
        arch="$(dpkg --print-architecture 2>/dev/null)" && [ -n "$arch" ] || { warn 'I could not find out this computer'"'"'s architecture, so I stopped.'; return 1; }
        printf 'deb [arch=%s signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main\n' "$arch" | as_root tee "$listf" >/dev/null || return 1
    fi
    gh_step apt update || return 1
    gh_step apt install gh -y
}

# dnf, as in the guide (DNF5 and DNF4 differ in how the repo is added). No -y:
# the system asks the person itself.
gh_dnf() {
    local dnf5=0 ver
    say "Your system will ask you to confirm, and may ask you to accept GitHub's key. That is expected."
    if [ "$DRY" = 1 ]; then
        # Nothing is run in a dry run, not even asking dnf which version it is.
        dry "if this is DNF5: sudo dnf install dnf5-plugins"
        dry "                 sudo dnf config-manager addrepo --from-repofile=$GH_RPM_REPO"
        dry "if this is DNF4: sudo dnf install 'dnf-command(config-manager)'"
        dry "                 sudo dnf config-manager --add-repo $GH_RPM_REPO"
        dry "then:            sudo dnf install gh"
        return 0
    fi
    # Read the whole answer first: "dnf --version | head -1" under pipefail can
    # come out as a broken pipe (dnf5 prints several lines), which read as "not dnf5".
    ver="$(dnf --version 2>/dev/null)"
    case "${ver%%$'\n'*}" in *[Dd][Nn][Ff]5*) dnf5=1 ;; esac
    if [ "$dnf5" = 1 ]; then
        gh_step dnf install dnf5-plugins || return 1
        gh_step dnf config-manager addrepo "--from-repofile=$GH_RPM_REPO" || return 1
    else
        gh_step dnf install 'dnf-command(config-manager)' || return 1
        gh_step dnf config-manager --add-repo "$GH_RPM_REPO" || return 1
    fi
    gh_step dnf install gh
}

# zypper, as in the guide: no silent mode, no automatic key import.
gh_zypper() {
    say "Your system will ask you to confirm, and may ask you to accept GitHub's key. That is expected."
    gh_step zypper addrepo "$GH_RPM_REPO" || return 1
    gh_step zypper ref || return 1
    gh_step zypper install gh
}

# Status 0 = installed, 3 = left alone (a trace was found), else failed.
install_gh() {
    case "$PKG" in
        apt-get|dnf|zypper)
            if gh_has_trace; then gh_left_alone; return 3; fi ;;
    esac
    case "$PKG" in
        apt-get) gh_apt ;;
        dnf) gh_dnf ;;
        zypper) gh_zypper ;;
        pacman) say 'On Arch the GitHub tool comes from the Arch community-supported package "github-cli".'; pkg_install github-cli ;;
        *) pkg_install "$(pkg_names gh)" ;;
    esac
}

install_required() {
    local t names=()
    for t in "${MISSING_REQUIRED[@]}"; do
        # shellcheck disable=SC2207  # names never contain spaces
        names+=($(pkg_names "$t"))
    done
    [ "$PKG" = apt-get ] && { as_root apt-get update || return 1; }
    pkg_install "${names[@]}"
}

step_helpers() {
    progress 2 'Installing helpers'
    if nothing_to_install; then
        tick 'git, curl, jq and the GitHub tool are already here.'
        return 0
    fi
    say 'Installing... (your computer may ask for your password)'
    if [ "${#MISSING_REQUIRED[@]}" -gt 0 ]; then
        install_required || { warn 'Installing the helpers did not work. Nothing else was changed.'; return 1; }
        CHANGED=1
    fi
    if [ "$NEED_GH" = 1 ]; then
        install_gh
        case $? in
            0) CHANGED=1 ;;
            3) GH_SKIPPED=1 ;;
            *) GH_SKIPPED=1; warn 'The GitHub tool could not be installed. You can add it later; Son of Anton still works.' ;;
        esac
    fi
    [ "$DRY" = 1 ] || verify_helpers || return 1
    tick 'Helpers are installed.'
    [ "$NEED_BASH" = 1 ] && [ "$DRY" = 0 ] && check_new_bash
    return 0
}

# On a Mac the newer bash lives in Homebrew's folder, not /bin.
check_new_bash() {
    local nb
    nb="$(brew --prefix 2>/dev/null)/bin/bash"
    if bash_ok "$nb"; then
        LAUNCH_BASH="$nb"
        tick 'A newer bash is installed.'
        note 'Open a new Terminal window after this so it is picked up first.'
    else
        warn 'The newer bash did not install properly. Please run this again.'
    fi
}

verify_helpers() {
    local t
    for t in git curl jq; do
        have "$t" || { warn "$t is still missing after installing. Please run this again."; return 1; }
    done
    return 0
}

# ---- the launcher itself ----------------------------------------------------

# Empty only when the listing worked AND showed nothing. A folder that cannot
# be listed is not "empty": it is treated as someone else's.
dir_is_empty() {
    local out
    out="$(ls -A "$1" 2>/dev/null)" || return 1
    [ -z "$out" ]
}

state_dir() { printf '%s\n' "${SOA_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/son-of-anton}"; }

# _soa_proc_start PID: when that process started, as one line, or nothing.
# Field 22 of /proc/PID/stat where /proc exists (read after the last ")"),
# else ps -o lstart= with runs of spaces squeezed to one and the ends trimmed.
# keep identical to _soa_proc_start in lib/state.sh
_soa_proc_start() {
    local out stat IFS=' '
    local -a parts
    case "$1" in '' | *[!0-9]*) return 0 ;; esac
    if { read -r stat <"/proc/$1/stat"; } 2>/dev/null; then
        read -r -a parts <<<"${stat##*) }"
        if [ -n "${parts[19]:-}" ]; then printf '%s' "${parts[19]}"; return 0; fi
    fi
    out="$(ps -o lstart= -p "$1" 2>/dev/null)" || out=''
    read -r -a parts <<<"$out"
    printf '%s' "${parts[*]}"
    return 0
}

# Is the holder named by $1 ("PID START") certainly gone? Unclear = alive.
install_lock_gone() {
    local pid="${1%% *}" start now
    start="${1#"$pid"}"
    start="${start# }"
    case "$pid" in '' | *[!0-9]*) return 1 ;; esac
    if [ -n "$start" ]; then
        now="$(_soa_proc_start "$pid")"
        if [ -n "$now" ]; then [ "$now" != "$start" ]; return; fi
    fi
    ! kill -0 "$pid" 2>/dev/null
}

# Take LOCK ($1) over from the gone holder $2: one waiter at a time per holder
# (a folder made with one mkdir), and the link is removed only if it still
# names that holder. 0 = try to take it again.
install_lock_take_over() {
    local lock="$1" owner="$2" mark
    install_lock_gone "$owner" || return 1
    mark="$lock.gone-$(printf '%s' "$owner" | cksum | cut -d' ' -f1)"
    if ! mkdir "$mark" 2>/dev/null; then
        # A waiter killed half way leaves its folder behind: after a minute it is cleared.
        [ -n "$(find "$mark" -maxdepth 0 -mmin +1 2>/dev/null)" ] && rmdir "$mark" 2>/dev/null && return 0
        return 1
    fi
    [ "$(readlink "$lock" 2>/dev/null)" = "$owner" ] && rm -f "$lock"
    rmdir "$mark" 2>/dev/null
    return 0
}

# Hold the same "install" lock the launcher's updater uses (flock, or a link
# naming its holder where flock is missing: the design of lib/state.sh, which
# cannot be loaded here). Dry runs take no lock. Runs on bash 3.2.
with_install_lock() {
    local dir wait_s="${SOA_INSTALL_LOCK_WAIT:-30}" rc tries me owner lock takeovers=0 self="${BASHPID:-$$}"
    if [ "$DRY" = 1 ]; then "$@"; return $?; fi
    case "$wait_s" in '' | *[!0-9]*) wait_s=30 ;; esac
    [ "${#wait_s}" -le 6 ] || wait_s=30
    wait_s=$((10#$wait_s))
    dir="$(state_dir)/locks"
    mkdir -p "$dir" || return 1
    if have flock; then
        exec 9>>"$dir/install.lock" || return 1
        if [ "$wait_s" = 0 ]; then flock -n 9; else flock -w "$wait_s" 9; fi || { exec 9>&-; return 75; }
        "$@" 9>&-
        rc=$?
        exec 9>&-
        return "$rc"
    fi
    lock="$dir/install.lock.d"
    me="$self $(_soa_proc_start "$self")"
    tries=$((wait_s * 10))
    # A real folder here is a lock left by an older version: wait for it as before.
    until { [ ! -d "$lock" ] || [ -L "$lock" ]; } && ln -sn "$me" "$lock" 2>/dev/null; do
        if [ -L "$lock" ] && [ "$takeovers" -lt 5 ] && owner="$(readlink "$lock")" \
            && install_lock_take_over "$lock" "$owner"; then
            takeovers=$((takeovers + 1))
            continue
        fi
        [ "$tries" -le 0 ] && return 75
        tries=$((tries - 1))
        sleep 0.1
    done
    "$@"
    rc=$?
    [ "$(readlink "$lock" 2>/dev/null)" = "$me" ] && rm -f "$lock"
    return "$rc"
}

# A name next to BASE that does not exist yet: BASE.SUFFIX, BASE.SUFFIX.1, ...
free_name() {
    local base="$1" suffix="$2" n=0 cand
    cand="$base.$suffix"
    while [ -e "$cand" ] || [ -L "$cand" ]; do n=$((n + 1)); cand="$base.$suffix.$n"; done
    printf '%s\n' "$cand"
}

same_url() {
    local a="${1%/}" b="${2%/}"
    [ "${a%.git}" = "${b%.git}" ]
}

# Is this folder a copy of the launcher from the expected address? (This is
# "ours", which is separate from "healthy".)
launcher_is_ours() {
    local d="$SOA_INSTALL_DIR" origin
    [ ! -L "$d" ] && [ -d "$d/.git" ] || return 1
    origin="$(git -C "$d" remote get-url origin 2>/dev/null)" || return 1
    same_url "$origin" "$SOA_REPO_URL"
}

# Healthy = the real files are there and it passes its own self-check (which
# writes and removes temporary files). A dry run only asks for its version.
launcher_healthy() {
    local d="$SOA_INSTALL_DIR"
    launcher_is_ours && [ -f "$d/bin/soa" ] || return 1
    # A dry run only looks: the real self-check writes and removes temporary
    # files, so here the launcher is just asked for its version.
    if [ "$DRY" = 1 ]; then "${LAUNCH_BASH:-bash}" "$d/bin/soa" --version >/dev/null 2>&1; return $?; fi
    "${LAUNCH_BASH:-bash}" "$d/bin/soa" --selftest >/dev/null 2>&1
}

# The updater's "paused" and "bad update" markers; true if any was removed.
clear_paused() {
    local f removed=1
    for f in updates-paused bad-update; do
        [ -e "$(state_dir)/$f" ] || continue
        run rm -f "$(state_dir)/$f" && removed=0
    done
    return "$removed"
}

# Which line to follow: only "stable" or "main"; anything else is "stable".
channel_name() { case "${SOA_CHANNEL:-stable}" in main) printf 'main\n' ;; *) printf 'stable\n' ;; esac; }

# Run a network command with a time limit where the system has one.
net() { if have timeout; then timeout 30 "$@"; else "$@"; fi; }

# A fresh copy follows "stable" when the address has it, else the default
# line, as before. It is a full clone (not single-branch): the launcher's
# updater then needs nothing special, because its upstream is just origin/stable.
fresh_branch_args() {
    BRANCH_ARGS=()
    if [ "$(channel_name)" = main ]; then BRANCH_ARGS=(--branch main)
    elif net git ls-remote --exit-code --heads "$SOA_REPO_URL" stable >/dev/null 2>&1; then BRANCH_ARGS=(--branch stable); fi
}

# A copy that follows "main" is moved to "stable" when that exists, but only
# when it is safe: no hand edits, a fast-forward, the new version passes its
# self-check first, and it is rolled back if the switched copy fails.
follow_stable() {
    local d="$SOA_INSTALL_DIR" stable old oldbranch tmp ok=1
    [ "$(channel_name)" = stable ] || return 0
    [ "$(git -C "$d" rev-parse --abbrev-ref '@{u}' 2>/dev/null)" = origin/main ] || return 0
    if [ "$DRY" = 1 ]; then
        # A dry run only looks: nothing is fetched or changed.
        net git -C "$d" ls-remote --exit-code --heads origin stable >/dev/null 2>&1 && dry "move the installed copy onto the steady releases"
        return 0
    fi
    net git -C "$d" fetch --quiet origin '+refs/heads/stable:refs/remotes/origin/stable' >/dev/null 2>&1 || return 0
    stable="$(git -C "$d" rev-parse --verify --quiet 'refs/remotes/origin/stable^{commit}')" || return 0
    if [ -n "$(git -C "$d" status --porcelain --untracked-files=no)" ]; then
        warn 'Not moved to the steady version: the installed copy has been edited by hand.'; return 0
    fi
    if ! git -C "$d" merge-base --is-ancestor HEAD "$stable" 2>/dev/null; then
        warn 'This copy is ahead of the steady version, so it keeps following the newest changes instead.'; return 0
    fi
    old="$(git -C "$d" rev-parse HEAD)"
    oldbranch="$(git -C "$d" symbolic-ref --short -q HEAD)" || oldbranch=''
    if [ "$old" != "$stable" ]; then
        tmp="$(mktemp -d)" || return 0
        if git -C "$d" archive "$stable" | tar -x -C "$tmp" 2>/dev/null &&
            env -u SOA_PROVIDERS_DIR -u SOA_EXTRA_LIB "${LAUNCH_BASH:-bash}" "$tmp/bin/soa" --selftest >/dev/null 2>&1; then ok=0; fi
        rm -rf "$tmp"
        if [ "$ok" -ne 0 ]; then warn 'The steady version did not pass its self-check, so nothing was changed.'; return 0; fi
    fi
    # Files and branch change in one step that never overwrites a file of yours.
    if ! git -C "$d" checkout --quiet --no-overwrite-ignore -B stable --track origin/stable >/dev/null 2>&1; then
        warn 'Some files in the installed copy are in the way, so nothing was changed.'; return 0
    fi
    if [ "$old" != "$stable" ] && ! env -u SOA_PROVIDERS_DIR -u SOA_EXTRA_LIB "${LAUNCH_BASH:-bash}" "$d/bin/soa" --selftest >/dev/null 2>&1; then
        [ -z "$oldbranch" ] || git -C "$d" checkout --quiet "$oldbranch" >/dev/null 2>&1
        git -C "$d" reset --quiet --keep "$old" >/dev/null 2>&1
        warn 'The steady version did not work here, so I went back. Nothing was changed.'; return 0
    fi
    CHANGED=1
    tick 'Son of Anton now follows the steady releases.'
}

# The same question for a dry run, which must change nothing in the copy:
# both histories are fetched into a throwaway folder and compared there. A
# fetch that fails is never read as "cannot update".
copy_cannot_update_dry() {
    local d="$SOA_INSTALL_DIR" url up tmp pid rc=1
    url="$(git -C "$d" remote get-url origin 2>/dev/null)" || return 1
    up="$(git -C "$d" rev-parse --abbrev-ref '@{u}' 2>/dev/null)"
    up="${up#origin/}"
    tmp="$(mktemp -d)" || return 1
    pid=''
    # The throwaway folder goes on Ctrl-C, hang-up and terminate too.
    trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null; rm -rf "$tmp"; exit 130' INT
    trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null; rm -rf "$tmp"; exit 143' TERM
    trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null; rm -rf "$tmp"; exit 129' HUP
    if git init -q --bare "$tmp/r" >/dev/null 2>&1 &&
        git --git-dir="$tmp/r" fetch -q "$d" 'HEAD:refs/heads/mine' >/dev/null 2>&1; then
        # In the background and waited for, so a signal is acted on at once.
        net git --git-dir="$tmp/r" fetch -q "$url" "refs/heads/$up:refs/heads/theirs" >/dev/null 2>&1 &
        pid=$!
        if wait "$pid"; then
            pid=''
            git --git-dir="$tmp/r" merge-base --is-ancestor mine theirs >/dev/null 2>&1 || rc=0
        fi
    fi
    trap - INT TERM HUP
    rm -rf "$tmp"
    return "$rc"
}

# True when the installed copy cannot be brought up to date in place: the
# online copy no longer contains this version (its history was rewritten),
# or this copy has saves of its own that the online one lacks. Offline or
# unknown counts as "no".
copy_cannot_update() {
    local d="$SOA_INSTALL_DIR"
    git -C "$d" rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1 || return 1
    if [ "$DRY" = 1 ]; then copy_cannot_update_dry; return $?; fi
    net git -C "$d" fetch --quiet >/dev/null 2>&1 || return 1
    ! git -C "$d" merge-base --is-ancestor HEAD '@{u}' 2>/dev/null
}

# Download a fresh copy next to the old one, then swap (old one is moved
# aside to a backup folder, never deleted).
fresh_copy() {
    local d="$SOA_INSTALL_DIR" tmp backup
    tmp="$(free_name "$d" "new")"
    run mkdir -p "$(dirname "$d")" || return 1
    fresh_branch_args
    if ! run git clone --quiet "${BRANCH_ARGS[@]}" "$SOA_REPO_URL" "$tmp"; then
        warn 'The download did not work. Please check your internet and run this again.'
        return 1
    fi
    if [ -e "$d" ] || [ -L "$d" ]; then
        backup="$(free_name "$d" "backup-$(date +%Y%m%d-%H%M%S)")"
        run mv "$d" "$backup" || return 1
        say "Your old copy was moved aside to $backup (nothing was deleted)."
    fi
    run mv "$tmp" "$d" || return 1
    CHANGED=1
}

# A folder at the install path that is not ours: never moved without a yes
# (and --yes does not count: it only covers installing helpers).
approve_move() {
    local d="$SOA_INSTALL_DIR"
    warn "There is already something at $d, and it is not a Son of Anton copy from the expected address."
    say 'It may be something of yours, so I will not move it unless you agree.'
    if ask_yes 'Move it aside (kept, not deleted) and download a fresh copy?' n; then return 0; fi
    say 'OK, I left it as it is. Move or rename it and run this again.'
    return 1
}

launcher_locked() {
    local d="$SOA_INSTALL_DIR" healthy=0
    STALE_COPY=0
    if launcher_healthy; then
        healthy=1
        if copy_cannot_update; then STALE_COPY=1; healthy=0; fi
    fi
    if [ "$healthy" = 1 ]; then
        follow_stable
        if clear_paused; then CHANGED=1; tick 'The launcher is healthy. Its paused-updates flag was cleared.'
        else tick 'Son of Anton is already downloaded and healthy. It updates itself each time it starts.'; fi
        return 0
    fi
    if { [ -e "$d" ] || [ -L "$d" ]; } && ! { [ ! -L "$d" ] && dir_is_empty "$d"; }; then
        if [ "$STALE_COPY" = 1 ]; then warn 'The installed copy cannot be updated in place. Fetching a fresh one (your old one is kept, and so are your settings).'
        elif launcher_is_ours; then warn 'The installed copy is damaged. Fetching a fresh one.'
        else approve_move || return 1; fi
    fi
    fresh_copy || return 1
    clear_paused
    [ "$DRY" = 1 ] || launcher_healthy || { warn 'The fresh copy did not pass its self-check. Please run this again.'; return 1; }
    tick 'Downloaded and checked.'
}

step_download() {
    local rc
    progress 3 'Downloading Son of Anton'
    with_install_lock launcher_locked
    rc=$?
    if [ "$rc" -eq 75 ]; then
        warn 'Another installer or update is running. Please wait a minute and run this again.'
    fi
    return "$rc"
}

link_target() { printf '%s\n' "$SOA_INSTALL_DIR/bin/soa"; }

# Replace a different file only after asking; keep it under a free name.
step_link() {
    local link="$SOA_BIN_DIR/soa" target backup
    progress 4 'Linking the soa command'
    target="$(link_target)"
    if [ -L "$link" ] && [ "$(readlink "$link")" = "$target" ]; then
        tick 'The soa command is already linked.'
        return 0
    fi
    if [ -e "$link" ] || [ -L "$link" ]; then
        warn "There is already a different file at $link."
        if ! ask_yes 'Replace it? (your old one is kept next to it, named soa.old)' n; then
            say "OK, I left it as it is. Start Son of Anton with: $target"
            LINK_OK=0
            return 0
        fi
        backup="$(free_name "$link" old)"
        run mv "$link" "$backup" || return 1
        say "Your old file is kept as $backup"
    fi
    run mkdir -p "$SOA_BIN_DIR" || return 1
    run ln -s "$target" "$link" || return 1
    CHANGED=1
    tick 'The soa command is ready.'
}

rc_has_mark() { [ -f "$1" ] && grep -qF "$SOA_PATH_MARK" "$1"; }

# The login file bash reads first (it may not read .bashrc at all).
bash_login_file() {
    local f
    for f in "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
        [ -f "$f" ] && { printf '%s\n' "$f"; return 0; }
    done
    return 1
}

# Start-up files to keep: .bashrc, the login file bash really reads (it may
# not read .bashrc at all; .profile is made if there is none), and .zshrc when
# zsh is used or present.
path_rc_files() {
    local login
    printf '%s\n' "$HOME/.bashrc"
    login="$(bash_login_file)" || login="$HOME/.profile"
    printf '%s\n' "$login"
    case "${SHELL:-}" in *zsh) printf '%s\n' "$HOME/.zshrc"; return 0 ;; esac
    [ -f "$HOME/.zshrc" ] && printf '%s\n' "$HOME/.zshrc"
    return 0
}

# One start-up file: add the PATH line if our mark is not in it yet.
add_path_line() {
    local rc="$1"
    rc_has_mark "$rc" && return 0
    if [ -e "$rc" ] && [ ! -r "$rc" ]; then
        warn "I could not read $rc, so I left it alone."
        return 0
    fi
    if [ "$DRY" = 1 ]; then dry "add ~/.local/bin to PATH in $rc"; return 0; fi
    if [ -s "$rc" ]; then printf '\n' >>"$rc" || return 1; fi
    # shellcheck disable=SC2016  # written as text, expanded later by the shell
    printf 'export PATH="$HOME/.local/bin:$PATH"  %s\n' "$SOA_PATH_MARK" >>"$rc" || return 1
    CHANGED=1
    ADDED=1
}

# Does a brand-new login shell find soa?
fresh_shell_finds_soa() {
    local sh
    sh="$(command -v bash)"
    case "${SHELL:-}" in *zsh) have zsh && sh="$(command -v zsh)" ;; esac
    # A clean baseline PATH, so the answer does not depend on this shell's.
    env -i HOME="$HOME" PATH=/usr/local/bin:/usr/bin:/bin "$sh" -lic 'command -v soa' >/dev/null 2>&1
}

# Make the folder, and make every start-up file mention it; each file is
# checked on its own, whatever PATH this shell happens to have.
ensure_path() {
    local rc ADDED=0
    run mkdir -p "$SOA_BIN_DIR" || return 1
    while IFS= read -r rc; do add_path_line "$rc" || return 1; done < <(path_rc_files)
    export PATH="$SOA_BIN_DIR:$PATH"
    if [ "$ADDED" = 1 ]; then tick 'soa will work in every new terminal window.'
    else tick 'The soa command is already easy to find.'; fi
}

step_path() {
    progress 5 'Making soa easy to find'
    ensure_path || return 1
    [ "$DRY" = 1 ] || [ "$LINK_OK" = 0 ] && return 0
    fresh_shell_finds_soa && return 0
    warn 'A new terminal window may not find soa yet.'
    # shellcheck disable=SC2016  # shown as text for the person to type
    note 'If it says "command not found", type: export PATH="$HOME/.local/bin:$PATH"'
}

# ---- --check: look, change nothing ------------------------------------------

health_check() {
    local bad=0 t link target
    printf '\n'
    for t in git curl jq; do have "$t" || { warn "$t is missing."; bad=1; }; done
    if ! launcher_healthy; then warn 'Son of Anton is not installed here, or its copy is damaged.'; bad=1; fi
    link="$SOA_BIN_DIR/soa"
    target="$(link_target)"
    if ! { [ -L "$link" ] && [ "$(readlink "$link")" = "$target" ]; }; then warn 'The soa command is not linked.'; bad=1; fi
    if [ -e "$(state_dir)/updates-paused" ]; then warn 'Updates are paused.'; bad=1; fi
    if [ "$bad" = 0 ]; then tick 'Everything is healthy.'; else say 'Run the installer again to repair it.'; fi
    return "$bad"
}

# ---- only Node ---------------------------------------------------------------

# For the launcher: "install.sh --only node". Asks first, safe to repeat.
# With "--min N" an older Node does not count: it is installed or updated the
# same way, and then checked, so "Node is installed" is never said for a Node
# that is too old for the AI that asked.
node_fits_min() {
    local v
    [ -n "${NODE_MIN:-}" ] || return 0
    v="$(node --version 2>/dev/null)" || return 1
    [[ "$v" =~ ^v?([0-9]+)\.[0-9]+ ]] && [ "${BASH_REMATCH[1]}" -ge "$NODE_MIN" ]
}

# The main version of Node the package manager would install (no password, no
# installing: only its own "what is on offer" question). Empty when it cannot
# be told (an unknown manager, no answer): then nothing is ruled out.
node_candidate_major() {
    local raw='' pat='' best='' l v
    case "${PKG:-}" in
        # Every question is answered from what is already on disk (no network),
        # asks for the CANDIDATE (not the installed copy), and is time limited.
        # The whole answer is read first and then looked at here, so no reader
        # closes a pipe early (this runs under pipefail).
        apt-get) raw="$(node_probe apt-cache policy nodejs)" || true; pat='^ *Candidate: *' ;;
        dnf) raw="$(node_probe dnf -C -q info --available nodejs)" || true; pat='^Version *: *' ;;
        zypper) raw="$(node_probe zypper --non-interactive --no-refresh info nodejs)" || true; pat='^Version *: *' ;;
        pacman) raw="$(node_probe pacman -Si nodejs)" || true; pat='^Version *: *' ;;
        *) return 0 ;;
    esac
    # dnf may list several versions on offer (not newest first): the HIGHEST
    # major counts, because the question is whether the package manager can
    # give a Node new enough. A leading epoch ("2:18.19") is not the version.
    while IFS= read -r l; do
        [[ "$l" =~ $pat ]] || continue
        l="${l#"${BASH_REMATCH[0]}"}"
        [[ "$l" =~ ^[0-9]+:(.*)$ ]] && l="${BASH_REMATCH[1]}"
        [[ "$l" =~ ^([0-9]+)\. ]] || continue
        v="${BASH_REMATCH[1]}"
        if [ -z "$best" ] || [ "$v" -gt "$best" ]; then best="$v"; fi
    done <<<"$raw"
    [ -n "$best" ] || return 0
    printf '%s\n' "$best"
}

# node_probe COMMAND...: one package-manager question, 20 seconds at most (when
# `timeout` exists; a Mac may not have it). Its errors are not shown.
node_probe() {
    if have timeout; then timeout 20 "$@" 2>/dev/null </dev/null; else "$@" 2>/dev/null </dev/null; fi
}

# With --min: is the package manager's Node new enough to be worth a password?
# Says so plainly and returns 1 when it is known to be too old.
node_route_can_help() {
    local cand
    [ -n "${NODE_MIN:-}" ] || return 0
    cand="$(node_candidate_major)"
    [ -n "$cand" ] && [ "$cand" -lt "$NODE_MIN" ] || return 0
    warn "Your package manager only has Node $cand, and this AI needs Node $NODE_MIN or newer."
    say 'Get a newer Node from https://nodejs.org (or with a tool such as nvm), open a new window, then try again.'
    return 1
}

only_node() {
    STEP_TOTAL=2
    progress 1 'Looking around'
    detect_pkg
    if have node && have npm && node_fits_min; then
        tick 'Node and npm are already installed.'
        ensure_path || return 1
        return 0
    fi
    [ -n "$PKG" ] || { MISSING_REQUIRED=(node); no_pkg_message; return 1; }
    node_route_can_help || return 1
    MISSING_REQUIRED=(node)
    printf '\n'
    say 'Some AIs need Node (a program that runs them). It will be installed with'
    say "your system's package manager ($PKG). Your computer may ask for your password."
    confirm_install || return 1
    progress 2 'Installing Node'
    install_required || { warn 'Installing Node did not work.'; return 1; }
    [ "$DRY" = 1 ] || { have node && have npm; } || { warn 'Node is still missing after installing.'; return 1; }
    [ "$DRY" = 1 ] || node_fits_min || {
        warn "Your package manager only has an older Node than this AI needs (Node $NODE_MIN or newer)."
        say 'Get a newer Node from https://nodejs.org (or with a tool such as nvm), open a new window, then try again.'
        return 1
    }
    tick 'Node is installed.'
    ensure_path
}

# ---- main -------------------------------------------------------------------

parse_args() {
    local a
    while [ "$#" -gt 0 ]; do
        a="$1"; shift
        case "$a" in
            --dry-run) DRY=1 ;;
            --yes) ASSUME_YES=1 ;;
            --no-start) NO_START=1 ;;
            --setup-only) SETUP_ONLY=1 ;;
            --check) CHECK=1 ;;
            --can-help) CAN_HELP=1 ;;
            --min)
                [[ "${1:-}" =~ ^[0-9]+$ ]] || { printf '%s\n' '--min needs a whole number, such as 20.' >&2; exit 2; }
                NODE_MIN="$1"; shift ;;
            --only)
                [ "${1:-}" = node ] || { printf 'Unknown value for --only (only "node" is known).\n' >&2; exit 2; }
                ONLY=node; shift ;;
            -h|--help) usage; exit 0 ;;
            *) printf 'Unknown option: %s\n\n' "$a" >&2; usage >&2; exit 2 ;;
        esac
    done
}

no_pkg_message() {
    if [ "$(os_name)" = Darwin ]; then
        warn 'Homebrew (the Mac app installer) is needed first. Get it from https://brew.sh then run this again.'
    else
        warn 'I could not find a package manager (apt, dnf, pacman, zypper or brew) to install the helpers.'
        say "Please install these by hand, then run this again: ${MISSING_REQUIRED[*]}"
    fi
}

# Ask "Go ahead?"; refuses cleanly when there is nobody to ask.
confirm_install() {
    [ "$DRY" = 1 ] && return 0
    [ "$ASSUME_YES" = 1 ] && return 0
    if [ "$HAVE_TTY" = 0 ]; then
        say 'I need to ask you first, but there is no terminal to ask on.'
        say 'Run this again in a terminal window, or add --yes to say yes in advance.'
        return 1
    fi
    printf '\n'
    ask_yes 'Go ahead?' y && return 0
    say 'Nothing was installed. Run this again whenever you like.'
    return 1
}

# Step 1: look around, say what will happen, and ask.
step_look() {
    progress 1 'Looking around'
    detect_pkg
    find_missing || return 1
    if nothing_to_install; then tick 'git, curl, jq and the GitHub tool are in place.'; return 0; fi
    if [ -z "$PKG" ]; then no_pkg_message; return 1; fi
    print_plan
    confirm_install
}

start_soa() {
    local bin help
    bin="$SOA_BIN_DIR/soa"
    [ "$LINK_OK" = 1 ] || bin="$(link_target)"
    if [ "$HAVE_TTY" = 1 ]; then
        printf '\n'
        say 'Opening Son of Anton...'
        if [ "$SETUP_ONLY" = 1 ]; then
            # The whole help is read first: "| grep -q" under pipefail can read as a broken pipe.
            help="$("$bin" --help 2>/dev/null)"
            [[ $help == *--setup-only* ]] && exec "$bin" --setup-only <&3 3<&-
        fi
        [ "$SETUP_ONLY" = 1 ] && note 'When the menu appears, choose 0 (Close) to finish.'
        exec "$bin" <&3 3<&-
    fi
    say 'Now open a terminal window and type: soa'
}

finish() {
    printf '\n'
    if [ "$DRY" = 1 ]; then say 'That was a dry run. Nothing was changed.'
    elif [ "$CHANGED" = 0 ] && [ "$GH_SKIPPED" = 1 ]; then tick 'Everything else was already in place.'
    elif [ "$CHANGED" = 0 ]; then tick 'Everything was already in place. Nothing needed changing.'
    else tick 'Son of Anton is installed.'; fi
    if [ "$GH_SKIPPED" = 1 ]; then warn 'Linking GitHub will not work until its helper (gh) is installed.'; fi
    if [ "$DRY" = 1 ] || [ "$NO_START" = 1 ]; then return 0; fi
    start_soa
}

# The last argument must be the end marker (see the bottom of this file).
check_complete() {
    local last='' a
    for a in "$@"; do last="$a"; done
    if [ "$last" != "$END_MARK" ]; then
        printf '\n  This installer looks cut off (the download was not complete). Nothing was done.\n  Please download it again.\n' >&2
        exit 1
    fi
}

main() {
    check_complete "$@"
    set -- "${@:1:$(($# - 1))}"
    parse_args "$@"
    setup_look
    open_tty
    # A question, not an install: no banner, nothing but the plain answer.
    if [ "$ONLY" = node ] && [ "$CAN_HELP" = 1 ]; then detect_pkg; node_route_can_help; exit $?; fi
    printf '\n  %sSon of Anton: installer%s\n' "$C_GREEN" "$C_OFF"
    if [ "$CHECK" = 1 ]; then health_check; exit $?; fi
    if [ "$ONLY" = node ]; then only_node || exit 1; exit 0; fi
    step_look || exit 1
    step_helpers || exit 1
    step_download || exit 1
    step_link || exit 1
    step_path || exit 1
    finish
}

main "$@" "$END_MARK"
