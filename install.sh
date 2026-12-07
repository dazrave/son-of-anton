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
# install question), --with-node (also install Node, which some AIs need),
# --no-start (do not open Son of Anton at the end), --help.
#
# Written for old bash (3.2 on a Mac) as well as new: no associative
# arrays, no mapfile, no "set -u".
#
# Test hooks (not for people): SOA_REPO_URL, SOA_TTY, SOA_BASH, SOA_UNAME.

set -o pipefail

SOA_REPO_URL="${SOA_REPO_URL:-https://github.com/dazrave/son-of-anton}"
SOA_INSTALL_DIR="$HOME/.local/share/son-of-anton"
SOA_BIN_DIR="$HOME/.local/bin"
SOA_PATH_MARK='# added by Son of Anton'
STEP_TOTAL=5

DRY=0 ASSUME_YES=0 WITH_NODE=0 NO_START=0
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
  --with-node  also install Node (some AIs, such as Codex, need it)
  --no-start   do not open Son of Anton when finished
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

# Fill MISSING_REQUIRED (names), NEED_GH and NEED_BASH.
find_missing() {
    local t
    MISSING_REQUIRED=()
    for t in git curl jq; do have "$t" || MISSING_REQUIRED+=("$t"); done
    have gh || NEED_GH=1
    if [ "$WITH_NODE" = 1 ]; then
        have node && have npm || MISSING_REQUIRED+=(node)
    fi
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

# GitHub's own apt repository, set up exactly as their install guide says
# (https://github.com/cli/cli/blob/trunk/docs/install_linux.md), with curl
# in place of wget. Only used when apt has no "gh" of its own.
gh_apt_repo() {
    local key=/etc/apt/keyrings/githubcli-archive-keyring.gpg tmp arch
    local url=https://cli.github.com/packages/githubcli-archive-keyring.gpg
    tmp="$(mktemp)" || return 1
    arch="$(dpkg --print-architecture 2>/dev/null || echo amd64)"
    as_root mkdir -p -m 755 /etc/apt/keyrings || return 1
    curl -fsSL -o "$tmp" "$url" || return 1
    as_root cp "$tmp" "$key" && as_root chmod go+r "$key" || return 1
    as_root mkdir -p -m 755 /etc/apt/sources.list.d || return 1
    printf 'deb [arch=%s signed-by=%s] https://cli.github.com/packages stable main\n' "$arch" "$key" >"$tmp"
    as_root cp "$tmp" /etc/apt/sources.list.d/github-cli.list || return 1
    rm -f "$tmp"
    as_root apt-get update
}

install_gh() {
    local names
    if [ "$PKG" = apt-get ] && have apt-cache && ! apt-cache policy gh 2>/dev/null | grep -q 'Candidate: [0-9]'; then
        gh_apt_repo || return 1
    fi
    names="$(pkg_names gh)"
    # shellcheck disable=SC2086  # one or two plain package names
    pkg_install $names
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
        if install_gh; then CHANGED=1; else warn 'The GitHub tool could not be installed. You can add it later; Son of Anton still works.'; fi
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

dir_is_empty() { [ -z "$(ls -A "$1" 2>/dev/null)" ]; }

step_download() {
    progress 3 'Downloading Son of Anton'
    if [ -d "$SOA_INSTALL_DIR/.git" ]; then
        tick 'Son of Anton is already downloaded. It updates itself each time it starts.'
        return 0
    fi
    if [ -e "$SOA_INSTALL_DIR" ] && ! dir_is_empty "$SOA_INSTALL_DIR"; then
        warn "The folder $SOA_INSTALL_DIR already exists and is not a Son of Anton copy."
        say 'I will not touch it. Please move or rename it and run this again.'
        return 1
    fi
    run mkdir -p "$(dirname "$SOA_INSTALL_DIR")" || return 1
    if ! run git clone --quiet "$SOA_REPO_URL" "$SOA_INSTALL_DIR"; then
        warn 'The download did not work. Please check your internet and run this again.'
        return 1
    fi
    CHANGED=1
    tick 'Downloaded.'
}

link_target() { printf '%s\n' "$SOA_INSTALL_DIR/bin/soa"; }

# Replace a different file only after asking; keep it as soa.old.
step_link() {
    local link="$SOA_BIN_DIR/soa" target
    progress 4 'Linking the soa command'
    target="$(link_target)"
    if [ -L "$link" ] && [ "$(readlink "$link")" = "$target" ]; then
        tick 'The soa command is already linked.'
        return 0
    fi
    if [ -e "$link" ] || [ -L "$link" ]; then
        warn "There is already a different file at $link."
        if ! ask_yes 'Replace it? (your old one is kept as soa.old)' n; then
            say "OK, I left it as it is. Start Son of Anton with: $target"
            LINK_OK=0
            return 0
        fi
        run mv "$link" "$link.old" || return 1
    fi
    run mkdir -p "$SOA_BIN_DIR" || return 1
    run ln -s "$target" "$link" || return 1
    CHANGED=1
    tick 'The soa command is ready.'
}

path_has_bin() { case ":$PATH:" in *":$SOA_BIN_DIR:"*) return 0 ;; esac; return 1; }

# One rc file: add the PATH line if our mark is not there yet.
add_path_line() {
    local rc="$1"
    [ -f "$rc" ] && grep -qF "$SOA_PATH_MARK" "$rc" && return 0
    if [ "$DRY" = 1 ]; then dry "add ~/.local/bin to PATH in $rc"; return 0; fi
    # shellcheck disable=SC2016  # written as text, expanded later by the shell
    printf '\nexport PATH="$HOME/.local/bin:$PATH"  %s\n' "$SOA_PATH_MARK" >>"$rc" || return 1
    CHANGED=1
}

rc_has_mark() { [ -f "$1" ] && grep -qF "$SOA_PATH_MARK" "$1"; }

step_path() {
    progress 5 'Making soa easy to find'
    if rc_has_mark "$HOME/.bashrc" || path_has_bin; then
        tick 'The soa command is already easy to find.'
    else
        add_path_line "$HOME/.bashrc" || return 1
        case "${SHELL:-}" in *zsh) add_path_line "$HOME/.zshrc" ;; esac
        tick 'soa will work in every new terminal window.'
    fi
    export PATH="$SOA_BIN_DIR:$PATH"
}

# ---- main -------------------------------------------------------------------

parse_args() {
    local a
    for a in "$@"; do
        case "$a" in
            --dry-run) DRY=1 ;;
            --yes) ASSUME_YES=1 ;;
            --with-node) WITH_NODE=1 ;;
            --no-start) NO_START=1 ;;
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

# Step 1: look around, say what will happen, and ask.
step_look() {
    progress 1 'Looking around'
    detect_pkg
    find_missing || return 1
    if nothing_to_install; then tick 'git, curl, jq and the GitHub tool are in place.'; return 0; fi
    if [ -z "$PKG" ]; then no_pkg_message; return 1; fi
    print_plan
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

start_soa() {
    local bin
    bin="$SOA_BIN_DIR/soa"
    [ "$LINK_OK" = 1 ] || bin="$(link_target)"
    if [ "$HAVE_TTY" = 1 ]; then
        printf '\n'
        say 'Opening Son of Anton...'
        exec "$bin" <&3 3<&-
    fi
    say 'Now open a terminal window and type: soa'
}

finish() {
    printf '\n'
    if [ "$DRY" = 1 ]; then say 'That was a dry run. Nothing was changed.'
    elif [ "$CHANGED" = 0 ]; then tick 'Everything was already in place. Nothing needed changing.'
    else tick 'Son of Anton is installed.'; fi
    if [ "$DRY" = 1 ] || [ "$NO_START" = 1 ]; then return 0; fi
    start_soa
}

main() {
    parse_args "$@"
    setup_look
    open_tty
    printf '\n  %sSon of Anton: installer%s\n' "$C_GREEN" "$C_OFF"
    step_look || exit 1
    step_helpers || exit 1
    step_download || exit 1
    step_link || exit 1
    step_path || exit 1
    finish
}

main "$@"
