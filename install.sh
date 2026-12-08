#!/usr/bin/env bash
# Son of Anton installer for Linux, WSL (Ubuntu on Windows) and macOS.
#
#   curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/main/install.sh | bash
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
# SOA_ETC (prefix for /etc), SOA_INSTALL_LOCK_WAIT.

set -o pipefail

SOA_REPO_URL="${SOA_REPO_URL:-https://github.com/dazrave/son-of-anton}"
SOA_INSTALL_DIR="$HOME/.local/share/son-of-anton"
SOA_BIN_DIR="$HOME/.local/bin"
SOA_PATH_MARK='# added by Son of Anton'
STEP_TOTAL=5

DRY=0 ASSUME_YES=0 NO_START=0 SETUP_ONLY=0 CHECK=0 ONLY=''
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
# On a system with no trace of it, this follows GitHub's own steps from
# https://github.com/cli/cli/blob/trunk/docs/install_linux.md (apt, dnf,
# zypper) and writes down which files it added. If there is ANY other trace
# of a set-up (enabled or not, commented or not) nothing is changed: the
# person is pointed to GitHub's own instructions instead. Arch (github-cli,
# a community-maintained package) and Homebrew (gh) are used as they are.

GH_TRACE_RE='cli\.github\.com|githubcli|gh-cli|github-cli'
GH_HELP_URL='https://github.com/cli/cli/blob/trunk/docs/install_linux.md'
GH_SKIPPED=0

etc_path() { printf '%s%s\n' "${SOA_ETC:-}" "$1"; }

gh_marker() { printf '%s\n' "$(state_dir)/github-helper-setup"; }

# Does this file mention the helper, by its name or inside? A file that
# cannot be read counts as a mention (never read as "nothing there").
gh_file_mentions() {
    local f="$1" rel="$2" rc
    printf '%s\n' "$rel" | grep -qiE "$GH_TRACE_RE" && return 0
    grep -IqiE "$GH_TRACE_RE" "$f" 2>/dev/null; rc=$?
    [ "$rc" -ne 1 ]
}

# Print every file (or folder that cannot be listed) that mentions it.
gh_trace_files() {
    local d f list
    f="$(etc_path /etc/apt/sources.list)"
    if [ -e "$f" ] || [ -L "$f" ]; then gh_file_mentions "$f" sources.list && printf '%s\n' "$f"; fi
    for d in /etc/apt/sources.list.d /etc/apt/keyrings /usr/share/keyrings /etc/yum.repos.d /etc/zypp/repos.d; do
        d="$(etc_path "$d")"
        { [ -e "$d" ] || [ -L "$d" ]; } || continue
        if ! list="$(find "$d" ! -type d 2>/dev/null)"; then printf '%s\n' "$d"; continue; fi
        while IFS= read -r f; do
            [ -n "$f" ] || continue
            gh_file_mentions "$f" "${f#"$d"/}" && printf '%s\n' "$f"
        done <<<"$list"
    done
    return 0
}

# The package manager's own list of sources (status 0 = it mentions the
# helper, or the list could not be read).
gh_trace_command() {
    local out
    case "$PKG" in
        dnf) out="$(dnf repolist --all 2>/dev/null)" || return 0 ;;
        zypper) out="$(zypper --non-interactive lr -u 2>/dev/null)" || return 0 ;;
        *) return 1 ;;
    esac
    printf '%s\n' "$out" | grep -qiE "$GH_TRACE_RE"
}

# Did this installer make exactly these files, and are they unchanged?
gh_marker_ours() {
    local files="$1" m crc size path now listed=''
    m="$(gh_marker)"
    [ -f "$m" ] || return 1
    while read -r crc size path; do
        [ -n "$path" ] || continue
        [ -f "$path" ] || return 1
        now="$(cksum 2>/dev/null <"$path")" || return 1
        [ "$now" = "$crc $size" ] || return 1
        listed="$listed$path"$'\n'
    done <"$m"
    [ -n "$listed" ] || return 1
    [ "$(printf '%s' "$listed" | sort)" = "$(printf '%s\n' "$files" | sort)" ]
}

# none (a clean slate), ours (an interrupted set-up of this installer) or
# foreign (anything else: leave it alone).
gh_setup_state() {
    local files
    files="$(gh_trace_files)"
    if [ -z "$files" ]; then
        if gh_trace_command; then echo foreign; else echo none; fi
        return 0
    fi
    if gh_marker_ours "$files"; then echo ours; else echo foreign; fi
}

# gh_write_marker DEST SOURCE ...: note which files were added (DEST), taking
# the checksum from SOURCE (the same content, readable now).
gh_write_marker() {
    local m tmp dest src crc
    m="$(gh_marker)"
    if [ "$DRY" = 1 ]; then dry "note in $m which files were added"; return 0; fi
    mkdir -p "$(dirname "$m")" || return 1
    tmp="$m.new.$$"
    : >"$tmp" || return 1
    while [ "$#" -ge 2 ]; do
        dest="$1" src="$2"; shift 2
        if crc="$(cksum 2>/dev/null <"$src")"; then printf '%s %s\n' "$crc" "$dest" >>"$tmp"
        else printf 'missing 0 %s\n' "$dest" >>"$tmp"; fi
    done
    mv -f "$tmp" "$m"
}

gh_left_alone() {
    warn "This computer already has some set-up for GitHub's helper that I did not make, so I have left it alone."
    say "Install it with GitHub's own instructions, then run this again:"
    say "$GH_HELP_URL"
}

gh_apt_repo() {
    local dir key list tmp tmp2 arch url=https://cli.github.com/packages/githubcli-archive-keyring.gpg
    dir="$(etc_path /etc/apt/keyrings)"
    key="$dir/githubcli-archive-keyring.gpg"
    list="$(etc_path /etc/apt/sources.list.d)/github-cli.list"
    if [ "$DRY" = 1 ]; then
        dry "download GitHub's package key ($url) to $key"
        dry "add GitHub's apt source in $list"
        gh_write_marker
        return 0
    fi
    tmp="$(mktemp)" || return 1
    tmp2="$(mktemp)" || { rm -f "$tmp"; return 1; }
    arch="$(dpkg --print-architecture 2>/dev/null || echo amd64)"
    curl -fsSL -o "$tmp" "$url" || { rm -f "$tmp" "$tmp2"; return 1; }
    printf 'deb [arch=%s signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main\n' "$arch" >"$tmp2"
    gh_write_marker "$key" "$tmp" "$list" "$tmp2" || { rm -f "$tmp" "$tmp2"; return 1; }
    as_root mkdir -p -m 755 "$dir" "$(dirname "$list")" || { rm -f "$tmp" "$tmp2"; return 1; }
    if ! as_root cp "$tmp" "$key" || ! as_root chmod go+r "$key" || ! as_root cp "$tmp2" "$list"; then rm -f "$tmp" "$tmp2"; return 1; fi
    rm -f "$tmp" "$tmp2"
}

gh_apt() {
    [ "$1" = ours ] || gh_apt_repo || return 1
    as_root apt-get update || return 1
    pkg_install gh
}

gh_dnf() {
    local dnf5=0 repo
    repo="$(etc_path /etc/yum.repos.d/gh-cli.repo)"
    dnf --version 2>/dev/null | head -1 | grep -qi dnf5 && dnf5=1
    if [ "$1" != ours ]; then
        if [ "$dnf5" = 1 ]; then
            as_root dnf install -y dnf5-plugins || return 1
            as_root dnf config-manager addrepo "--from-repofile=$GH_RPM_REPO" || return 1
        else
            as_root dnf install -y 'dnf-command(config-manager)' || return 1
            as_root dnf config-manager --add-repo "$GH_RPM_REPO" || return 1
        fi
        gh_write_marker "$repo" "$repo" || return 1
    fi
    # "--repo" makes sure the package comes from GitHub's source and no other.
    as_root dnf install -y --repo gh-cli gh
}

gh_zypper() {
    local repo
    repo="$(etc_path /etc/zypp/repos.d/gh-cli.repo)"
    if [ "$1" != ours ]; then
        as_root zypper --non-interactive addrepo "$GH_RPM_REPO" || return 1
        gh_write_marker "$repo" "$repo" || return 1
    fi
    as_root zypper --non-interactive --gpg-auto-import-keys ref || return 1
    as_root zypper --non-interactive install --repo gh-cli gh
}

# Status 0 = installed, 3 = left alone (someone else's set-up), else failed.
install_gh() {
    local state=none
    case "$PKG" in
        apt-get|dnf|zypper)
            state="$(gh_setup_state)"
            if [ "$state" = foreign ]; then gh_left_alone; return 3; fi ;;
    esac
    case "$PKG" in
        apt-get) gh_apt "$state" ;;
        dnf) gh_dnf "$state" ;;
        zypper) gh_zypper "$state" ;;
        pacman) say 'On Arch the GitHub tool comes from the Arch community-maintained package "github-cli".'; pkg_install github-cli ;;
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

# Hold the same "install" lock the launcher's updater uses (flock, or a
# lock folder where flock is missing). Dry runs take no lock.
with_install_lock() {
    local dir wait="${SOA_INSTALL_LOCK_WAIT:-30}" rc tries
    if [ "$DRY" = 1 ]; then "$@"; return $?; fi
    dir="$(state_dir)/locks"
    mkdir -p "$dir" || return 1
    if have flock; then
        exec 9>>"$dir/install.lock" || return 1
        if ! flock -w "$wait" 9; then exec 9>&-; return 75; fi
        "$@"; rc=$?
        exec 9>&-
        return "$rc"
    fi
    tries=$((wait * 10))
    until mkdir "$dir/install.lock.d" 2>/dev/null; do
        [ "$tries" -le 0 ] && return 75
        tries=$((tries - 1)); sleep 0.1
    done
    "$@"; rc=$?
    rmdir "$dir/install.lock.d" 2>/dev/null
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

# Download a fresh copy next to the old one, then swap (old one is moved
# aside to a backup folder, never deleted).
fresh_copy() {
    local d="$SOA_INSTALL_DIR" tmp backup
    tmp="$(free_name "$d" "new")"
    run mkdir -p "$(dirname "$d")" || return 1
    if ! run git clone --quiet "$SOA_REPO_URL" "$tmp"; then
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
    local d="$SOA_INSTALL_DIR"
    if launcher_healthy; then
        if clear_paused; then CHANGED=1; tick 'The launcher is healthy. Its paused-updates flag was cleared.'
        else tick 'Son of Anton is already downloaded and healthy. It updates itself each time it starts.'; fi
        return 0
    fi
    if { [ -e "$d" ] || [ -L "$d" ]; } && ! { [ ! -L "$d" ] && dir_is_empty "$d"; }; then
        if launcher_is_ours; then warn 'The installed copy is damaged. Fetching a fresh one.'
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
only_node() {
    STEP_TOTAL=2
    progress 1 'Looking around'
    detect_pkg
    if have node && have npm; then
        tick 'Node and npm are already installed.'
        ensure_path || return 1
        return 0
    fi
    [ -n "$PKG" ] || { MISSING_REQUIRED=(node); no_pkg_message; return 1; }
    MISSING_REQUIRED=(node)
    printf '\n'
    say 'Some AIs need Node (a program that runs them). It will be installed with'
    say "your system's package manager ($PKG). Your computer may ask for your password."
    confirm_install || return 1
    progress 2 'Installing Node'
    install_required || { warn 'Installing Node did not work.'; return 1; }
    [ "$DRY" = 1 ] || { have node && have npm; } || { warn 'Node is still missing after installing.'; return 1; }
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
    local bin
    bin="$SOA_BIN_DIR/soa"
    [ "$LINK_OK" = 1 ] || bin="$(link_target)"
    if [ "$HAVE_TTY" = 1 ]; then
        printf '\n'
        say 'Opening Son of Anton...'
        if [ "$SETUP_ONLY" = 1 ] && "$bin" --help 2>/dev/null | grep -q -- '--setup-only'; then
            exec "$bin" --setup-only <&3 3<&-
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
