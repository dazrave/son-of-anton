#!/usr/bin/env bash
# Wizard and Settings screens for git name, GitHub sign-in, and linking or
# making a brain. The brain's own rules (folders, update, save) are in
# brain.sh. Steps return 0 = done, SOA_BACK = back, 1 = skipped.
#
# A menu at the start of each step gives a clean "back" (0 or Esc). End of
# input counts as "skip", never "back", so a wizard fed no keys finishes.

# The send and review code lives in brain-send.sh; core's load order does not
# list it, so it is loaded from here (once).
if [ -z "${SOA_BRAIN_SEND_LOADED:-}" ]; then
    SOA_BRAIN_SEND_LOADED=1
    # shellcheck source=lib/brain-send.sh
    source "${BASH_SOURCE[0]%/*}/brain-send.sh"
fi

# ---- git name ---------------------------------------------------------------

_gh_have() { command -v gh >/dev/null 2>&1; }

_gh_signed_in() { _gh_have && run_limited 20 gh auth status >/dev/null 2>&1; }

_gh_user() {
    local who
    who="$(run_limited 20 gh api user --jq .login 2>/dev/null)" || who=''
    printf '%s\n' "${who%%$'\n'*}"
}

_git_guess_name() {
    local name
    name="$(git config user.name 2>/dev/null)"  # not-a-brain-git
    [ -z "$name" ] && name="$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f5 | cut -d, -f1)"
    [ -z "$name" ] && name="$(id -un 2>/dev/null)"
    printf '%s\n' "$name"
}

# Name text must be one non-empty line.
_git_text_ok() {
    case "$1" in *$'\n'*|*$'\r'*) return 1 ;; esac
    [ -n "${1//[[:space:]]/}" ]
}

_git_ask_global() {
    local key="$1" question="$2" def="$3"
    ui_ask "$question" "$def" || return 1
    _git_text_ok "$UI_ANSWER" || { ui_warn 'Please type something.'; return 1; }
    git config --global "$key" "$UI_ANSWER" || { ui_warn 'I could not save that.'; return 1; }  # not-a-brain-git
    return 0
}

_git_email_for() {
    local slug="${1,,}"
    slug="${slug//[^a-z0-9]/-}"
    printf '%s@users.noreply.github.com\n' "${slug:-me}"
}

# Sets the global git name (and email) only when missing.
setup_git_name_step() {
    local cur email
    cur="$(git config --global user.name 2>/dev/null)"  # not-a-brain-git
    if [ -z "$cur" ]; then
        ui_say 'Your saved notes carry a name, so you can tell who wrote what.'
        ui_note 'This name is also used by any other code project on this computer that is saved with git.'
        _git_ask_global user.name 'What name should go on your saved notes?' "$(_git_guess_name)" || {
            # End of input on the very first question stops the wizard (it must
            # never fall through to "All set."); anything else is a skip.
            [ "$UI_EOF" = 1 ] && return "$SOA_BACK"
            return 1
        }
        cur="$UI_ANSWER"
    fi
    ui_tick "Saved notes will carry the name: $cur"
    email="$(git config --global user.email 2>/dev/null)"  # not-a-brain-git
    if [ -z "$email" ]; then
        ui_note 'Saved notes also carry an email address. Any address will do; it is never checked.'
        _git_ask_global user.email 'Email address for your saved notes?' "$(_git_email_for "$cur")" || return 0
        ui_tick "Saved notes will carry the address: $UI_ANSWER"
    fi
    return 0
}

# Ask for a name and store it where WHERE says (a folder, or "" = everywhere).
_git_ask_name_for() {
    local where="$1" cur
    if [ -n "$where" ]; then cur="$(brain_git -C "$where" config user.name 2>/dev/null)"
    else
        cur="$(git config --global user.name 2>/dev/null)"  # not-a-brain-git
        ui_note 'This changes the name for every code project on this computer that is saved with git.'
    fi
    ui_ask 'What name should go on your saved notes?' "${cur:-$(_git_guess_name)}" || return 1
    _git_text_ok "$UI_ANSWER" || { ui_warn 'Please type something.'; return 1; }
    if [ -n "$where" ]; then brain_git -C "$where" config user.name "$UI_ANSWER"
    else git config --global user.name "$UI_ANSWER"; fi || { ui_warn 'I could not save that.'; return 1; }  # not-a-brain-git
    ui_tick "Saved notes will carry the name: $UI_ANSWER"
}

# After an everywhere change: a name set only for this brain still wins.
_git_offer_drop_brain_name() {
    local dir="$1" own
    own="$(brain_git -C "$dir" config --local user.name 2>/dev/null)"
    [ -n "$own" ] || return 0
    ui_warn "This brain has its own name ($own), so your saved notes still carry that one."
    if ui_confirm 'Remove the brain-only name so it uses the new one?' y; then
        brain_git -C "$dir" config --local --unset user.name \
            && ui_tick "This brain now uses the name: $(git config --global user.name)"  # not-a-brain-git
    else
        ui_note 'The brain keeps its own name.'
    fi
}

# Settings: change the name. Everywhere changes it for every code project on
# this computer, so "just this brain" is offered too.
setup_git_name_change() {
    local dir
    dir="$(brain_root)" || { brain_gone_say; return 0; }
    if ! _brain_is_repo "$dir"; then _git_ask_name_for ''; return $?; fi
    ui_menu 'Change my name' \
        '1|Just for this brain|other projects keep their name' \
        '2|Everywhere on this computer|every code project saved with git uses it' \
        '' '0|Back|' || return 1
    case "$UI_CHOICE" in
        1) _git_ask_name_for "$dir" ;;
        2) _git_ask_name_for '' && _git_offer_drop_brain_name "$dir" ;;
        *) return 1 ;;
    esac
}

# ---- GitHub sign-in ---------------------------------------------------------

_gh_sign_in() {
    if ! _gh_have; then
        ui_warn 'GitHub is not set up on this computer yet (its helper, called gh, is missing). Run the Son of Anton installer again, then try here.'
        return 1
    fi
    ui_say 'Your web browser will open GitHub. You will see a short code here;'
    ui_say 'type it into the page, then come back.'
    if ! gh auth login --hostname github.com --git-protocol https --web; then
        ui_warn 'Signing in did not finish. You can try again later in Settings.'
        return 1
    fi
    if ! gh auth setup-git --hostname github.com >/dev/null 2>&1; then
        ui_warn 'You are signed in, but I could not connect GitHub to your notes. Try again from Settings.'
        return 1
    fi
    ui_tick 'Signed in to GitHub.'
    return 0
}

_gh_already() {
    local who
    who="$(_gh_user)"
    ui_tick "Signed in to GitHub${who:+ as $who}."
    gh auth setup-git --hostname github.com >/dev/null 2>&1 \
        || ui_warn 'I could not connect GitHub to your notes. Try Sign in again from Settings.'
    return 0
}

setup_github_step() {
    if _gh_signed_in; then _gh_already; return 0; fi
    ui_say 'GitHub keeps a safe copy of your notes online, so nothing is lost.'
    ui_note 'It is free. You can skip this and add it later in Settings.'
    while :; do
        printf '\n'
        ui_menu 'GitHub' \
            '1|Sign in now|opens your web browser' \
            '2|Not now|keep notes on this computer only' \
            '' '0|Back|' || return 1
        case "$UI_CHOICE" in
            1) _gh_sign_in && return 0 ;;
            2) return 1 ;;
            0) return "$SOA_BACK" ;;
        esac
    done
}

setup_github_settings() {
    local who
    while :; do
        printf '\n'
        if _gh_signed_in; then
            who="$(_gh_user)"
            ui_tick "Signed in to GitHub${who:+ as $who}."
        else
            ui_note 'You are not signed in to GitHub.'
        fi
        ui_menu 'GitHub sign-in' \
            '1|Sign in|opens your web browser' \
            '2|Change my name|the name on saved notes' \
            '' '0|Back|' || return 0
        case "$UI_CHOICE" in
            1) _gh_sign_in ;;
            2) setup_git_name_change ;;
            0) return 0 ;;
        esac
    done
}

# ---- linking or making a brain ----------------------------------------------

# A folder name that is safe to make: letters, digits, dot, dash, underscore.
_brain_clean_name() {
    local n="${1,,}"
    n="${n// /-}"
    n="${n//[^a-z0-9._-]/}"
    while [ "${n:0:1}" = . ] || [ "${n:0:1}" = - ]; do n="${n:1}"; done
    printf '%s\n' "$n"
}

# Folder name from a repository address or owner/name.
_brain_name_from() {
    local s="${1%/}"
    s="${s%.git}"
    s="${s##*/}"
    s="${s##*:}"
    _brain_clean_name "$s"
}

_brain_pretty_name() {
    local n="${1//[-_]/ }"
    printf '%s\n' "${n:-my brain}"
}

# Only plain addresses: no sign-in details, no helper syntax. Checked before
# anything is shown back, downloaded or stored.
_brain_address_ok() {
    local a="$1" seg='[A-Za-z0-9._-]+' host='[A-Za-z0-9.-]+'
    case "$a" in ''|-*|*[[:space:]]*|*[[:cntrl:]]*|*::*|*%*|*\\*) return 1 ;; esac
    case "/$a/" in */./*|*/../*) return 1 ;; esac
    [[ "$a" =~ ^https://$host(:[0-9]+)?/$seg(/$seg)+$ ]] && return 0
    [[ "$a" =~ ^ssh://git@$host(:[0-9]+)?/$seg(/$seg)+$ ]] && return 0
    [[ "$a" =~ ^git@$host:$seg(/$seg)+$ ]] && return 0
    [[ "$a" =~ ^$seg/$seg$ ]]
}

# Make the new brain the active one.
_brain_adopt() {
    local dir="$1" name="$2"
    brains_adopt "$dir" "$(_brain_pretty_name "$name")" || return 1
    brains_mark_linked
    ui_tick "Your brain is linked: $dir"
    brain_check_folders
    return 0
}

# Where a new folder goes; says why and fails if it is taken.
_brain_new_dest() {
    local name="$1" home
    [ -n "$name" ] || { ui_warn 'That name has no usable letters.'; return 1; }
    home="$(config_get PROJECTS_HOME)"
    BRAIN_DEST="$home/$name"
    if [ -e "$BRAIN_DEST" ] || [ -L "$BRAIN_DEST" ]; then
        ui_warn "There is already something called $name in $home."
        return 1
    fi
    mkdir -p -- "$home" || { ui_warn "I could not make $home."; return 1; }
    return 0
}

# ---- attempts in a gone brain's folder -----------------------------------------
# An attempt is made in a NEW sibling folder it owns (FOLDER.soa-new.XXXXXX, same
# parent so the last step is one rename). That folder holds a marker file
# (soa-attempt, the attempt's random token) and the brain being built in the
# subfolder "brain". When the build has fully worked the token is also written
# inside the brain's git folder (.git/soa-attempt) and the SUBFOLDER is renamed
# to the real path. Nothing at the real path is ever removed or trusted without
# that token: it is the proof that the folder is ours, never the person's.

# A test can drive the moment just before the rename.
_brain_before_rename() { :; }

# Never taken from the person's environment: probed here, once.
_BRAIN_MV_T=

# Does mv here take -T (never treat the target as a folder to move into)?
_brain_mv_has_T() {
    [ -n "${_BRAIN_MV_T:-}" ] || { case "$(mv --help 2>&1)" in *' -T,'*) _BRAIN_MV_T=1 ;; *) _BRAIN_MV_T=0 ;; esac; }
    [ "$_BRAIN_MV_T" = 1 ]
}

# The token held in DIR/.git/soa-attempt (nothing when none).
_brain_token_in() {
    local t=''
    [ -d "$1/.git" ] && [ ! -L "$1/.git" ] && [ ! -L "$1/.git/soa-attempt" ] || return 1
    IFS= read -r t <"$1/.git/soa-attempt" 2>/dev/null || [ -n "$t" ] || return 1
    printf '%s\n' "$t"
}

# Remove the attempt's own folder (only when its marker holds this attempt's token).
_brain_drop_attempt() {
    local root="${1:-${BRAIN_ATTEMPT:-}}" t=''
    case "$root" in *.soa-new.*) ;; *) return 0 ;; esac
    [ -d "$root" ] && [ ! -L "$root" ] && [ ! -L "$root/soa-attempt" ] || return 0
    IFS= read -r t <"$root/soa-attempt" 2>/dev/null || [ -n "$t" ] || return 0
    [ -n "${BRAIN_ATTEMPT_TOKEN:-}" ] && [ "$t" = "$BRAIN_ATTEMPT_TOKEN" ] || return 0
    rm -rf -- "$root"
}

# A leftover attempt from a hard kill: only this brain's exact attempt shape
# (FOLDER.soa-new. and the six characters mktemp makes, nothing after), holding
# the marker file, a plain folder, ours, older than a minute. Never a link.
_brain_clean_leftovers() {
    local d t
    for d in "$1".soa-new.*; do
        [[ "$d" =~ ^"$1"\.soa-new\.[A-Za-z0-9]{6}$ ]] || continue
        [ -d "$d" ] && [ ! -L "$d" ] && [ -O "$d" ] || continue
        [ -f "$d/soa-attempt" ] && [ ! -L "$d/soa-attempt" ] || continue
        t=''
        IFS= read -r t <"$d/soa-attempt" 2>/dev/null || [ -n "$t" ] || continue
        [[ "$t" =~ ^[0-9a-f]{24}$ ]] || continue
        [ -n "$(find "$d" -maxdepth 0 -mmin +1 2>/dev/null)" ] && rm -rf -- "$d"
    done
    return 0
}

# New attempt for DEST: BRAIN_ATTEMPT (the folder), BRAIN_ATTEMPT_DIR (where the
# brain is built), BRAIN_ATTEMPT_TOKEN. Fails (plain line) when the real path is
# not absent.
_brain_attempt_new() {
    local dest="$1" tok
    BRAIN_ATTEMPT='' BRAIN_ATTEMPT_DIR='' BRAIN_ATTEMPT_TOKEN=''
    if [ -e "$dest" ] || [ -L "$dest" ]; then ui_warn "Something is in the way at that folder: $dest"; return 1; fi
    mkdir -p -- "$(dirname "$dest")" || { ui_warn 'I could not make the folder for it.'; return 1; }
    _brain_clean_leftovers "$dest"
    tok="$(od -An -N12 -tx1 /dev/urandom 2>/dev/null)"
    tok="${tok//[[:space:]]/}"
    [ -n "$tok" ] || tok="$RANDOM$RANDOM$RANDOM$$"
    BRAIN_ATTEMPT="$(mktemp -d "$dest.soa-new.XXXXXX")" || { BRAIN_ATTEMPT=''; ui_warn 'I could not make the folder for it.'; return 1; }
    BRAIN_ATTEMPT_TOKEN="$tok"
    if ! printf '%s\n' "$tok" >"$BRAIN_ATTEMPT/soa-attempt" || ! mkdir -- "$BRAIN_ATTEMPT/brain"; then
        _brain_drop_attempt
        ui_warn 'I could not make the folder for it.'
        return 1
    fi
    BRAIN_ATTEMPT_DIR="$BRAIN_ATTEMPT/brain"
}

# Put the finished brain in place without ever moving into or replacing
# anything. Success only when the built folder is gone AND the real path holds
# this attempt's token.
_brain_attempt_commit() {
    local dest="$1" b="$BRAIN_ATTEMPT_DIR" tok="$BRAIN_ATTEMPT_TOKEN" inner
    if [ ! -d "$b/.git" ] || [ -L "$b/.git" ] || ! printf '%s\n' "$tok" >"$b/.git/soa-attempt"; then
        _brain_drop_attempt
        ui_warn 'I could not finish making your brain.'
        return 1
    fi
    _brain_before_rename "$dest"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        ui_warn "Something is in the way at that folder: $dest"
        _brain_drop_attempt
        return 1
    fi
    # The attempt folder is private (mktemp); a brain folder follows the usual umask.
    chmod "$(printf '%03o' $((0777 & ~0$(umask))))" "$b" 2>/dev/null
    if _brain_mv_has_T; then mv -nT -- "$b" "$dest" 2>/dev/null; else mv -- "$b" "$dest" 2>/dev/null; fi
    if [ ! -e "$b" ] && [ "$(_brain_token_in "$dest")" = "$tok" ]; then
        _brain_drop_attempt
        return 0
    fi
    if [ ! -e "$b" ]; then
        # It landed INSIDE a folder that appeared: take away exactly ours.
        inner="$dest/brain"
        if [ ! -L "$inner" ] && [ "$(_brain_token_in "$inner")" = "$tok" ]; then rm -rf -- "$inner"; fi
    fi
    ui_warn "Something is in the way at that folder: $dest"
    _brain_drop_attempt
    return 1
}

# The list refused the brain after it was placed: remove the real path ONLY when
# it holds this attempt's token. Otherwise remove nothing and say so.
_brain_drop_attempt_placed() {
    local dest="$1"
    if [ ! -L "$dest" ] && [ -n "${BRAIN_ATTEMPT_TOKEN:-}" ] && [ "$(_brain_token_in "$dest")" = "$BRAIN_ATTEMPT_TOKEN" ]; then
        rm -rf -- "$dest"
    else
        ui_note "I did not remove the folder at $dest, because it is not the one I made."
    fi
}

# The list accepted the brain: the proof is no longer needed.
_brain_attempt_done() {
    local dest="$1"
    if [ -n "${BRAIN_ATTEMPT_TOKEN:-}" ] && [ "$(_brain_token_in "$dest")" = "$BRAIN_ATTEMPT_TOKEN" ]; then rm -f -- "$dest/.git/soa-attempt"; fi
    BRAIN_ATTEMPT='' BRAIN_ATTEMPT_DIR='' BRAIN_ATTEMPT_TOKEN=''
}

# Make a fresh brain at DEST (gone) for this window's listed brain. Nothing is
# at DEST and the list is not touched until the new folder is complete.
_brain_remake_fresh_locked() {
    local dest="$1" name="$2" b
    _brain_attempt_new "$dest" || return 1
    b="$BRAIN_ATTEMPT_DIR"
    if ! _brain_init_repo "$b" || ! brain_scaffold "$b"; then
        _brain_drop_attempt
        ui_warn 'I could not finish making your brain.'
        return 1
    fi
    _brain_save_first "$b"
    _brain_attempt_commit "$dest" || return 1
    if ! brains_adopt "$dest" "$(_brain_pretty_name "$name")"; then
        _brain_drop_attempt_placed "$dest"
        return 1
    fi
    _brain_attempt_done "$dest"
    brains_mark_linked
    ui_tick "Made your brain: $dest"
    return 0
}

_brain_remake_fresh() {
    local rc
    soa_with_lock brain 30 _brain_remake_fresh_locked "$1" "$2"
    rc=$?
    [ "$rc" -eq 75 ] && ui_warn 'Your brain is busy right now. Please try again in a moment.'
    return "$rc"
}

# Download SRC (owner/name or an address) into the projects folder. With
# BRAIN_CLONE_DEST (a gone brain's own folder) it downloads into an attempt
# folder and moves it into place only when it worked.
_brain_clone() {
    local src="$1" name rc target attempt=''
    name="$(_brain_name_from "$src")"
    if [ -n "${BRAIN_CLONE_DEST:-}" ]; then
        BRAIN_DEST="$BRAIN_CLONE_DEST"
        _brain_attempt_new "$BRAIN_DEST" || return 1
        attempt=1 target="$BRAIN_ATTEMPT_DIR"
    else
        _brain_new_dest "$name" || return 1
        mkdir -- "$BRAIN_DEST" 2>/dev/null || { ui_warn "There is already something called $name."; return 1; }
        target="$BRAIN_DEST"
    fi
    ui_say 'Downloading your brain...'
    if [[ "$src" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] && _gh_have && _gh_signed_in; then
        run_limited 300 env GIT_TERMINAL_PROMPT=0 gh repo clone "$src" "$target" -- --quiet >/dev/null 2>&1
    elif [[ "$src" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then
        run_limited 300 brain_git clone --quiet -- "https://github.com/$src.git" "$target" >/dev/null 2>&1
    else
        run_limited 300 brain_git clone --quiet -- "$src" "$target" >/dev/null 2>&1
    fi
    rc=$?
    if [ "$rc" -ne 0 ]; then
        if [ -n "$attempt" ]; then _brain_drop_attempt; else rmdir -- "$BRAIN_DEST" 2>/dev/null; fi
        ui_warn 'I could not download it. Check the address, your internet, and that you are signed in to GitHub.'
        return 1
    fi
    if [ -n "$attempt" ]; then _brain_attempt_commit "$BRAIN_DEST" || return 1; fi
    ui_tick 'Downloaded.'
    if ! _brain_adopt "$BRAIN_DEST" "$name"; then
        [ -z "$attempt" ] || _brain_drop_attempt_placed "$BRAIN_DEST"
        return 1
    fi
    [ -z "$attempt" ] || _brain_attempt_done "$BRAIN_DEST"
}

_brain_pick_github() {
    local json line i=0 pick
    local -a repos=() items=()
    _gh_signed_in || { ui_warn 'You are not signed in to GitHub yet. Use Settings, GitHub sign-in first.'; return 1; }
    json="$(run_limited 60 gh repo list --limit 50 --json nameWithOwner,isPrivate 2>/dev/null)" || json=''
    while IFS= read -r line; do
        [[ "$line" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+\|(private|public)$ ]] || continue
        repos+=("${line%%|*}")
        items+=("${line%%|*}|${line##*|}")
        i=$((i + 1))
    done < <(printf '%s' "$json" | jq -r '.[] | .nameWithOwner + "|" + (if .isPrivate then "private" else "public" end)' 2>/dev/null)
    [ "$i" -gt 0 ] || { ui_warn 'I could not find any of your brain folders on GitHub.'; return 1; }
    ui_pick 'Which one is your brain?' 1 "${items[@]}" || return 1
    pick="$UI_CHOICE"
    [ "$pick" -ge 1 ] 2>/dev/null || return 1
    _brain_clone "${repos[pick - 1]}"
}

_brain_paste_address() {
    ui_ask 'Paste the GitHub address of your brain' '' || return 1
    if ! _brain_address_ok "$UI_ANSWER"; then
        ui_warn 'That does not look like an address I can use. Try something like https://github.com/you/your-brain'
        return 1
    fi
    _brain_clone "$UI_ANSWER"
}

# Start a git history in a folder that has none.
_brain_init_repo() {
    brain_git init -q -- "$1" >/dev/null 2>&1 && brain_git -C "$1" symbolic-ref HEAD refs/heads/main >/dev/null 2>&1
}

_brain_use_folder() {
    local dir name
    ui_ask 'Which folder on this computer is your brain? Type its full path' '' || return 1
    dir="${UI_ANSWER/#\~/$HOME}"
    case "$dir" in /*) ;; *) ui_warn 'Please give the full path, starting with /'; return 1 ;; esac
    [ -d "$dir" ] || { ui_warn 'I cannot find that folder.'; return 1; }
    dir="${dir%/}"
    if ! _brain_is_repo "$dir"; then
        ui_note 'This folder is not set up for saving notes yet.'
        if ui_confirm 'Set it up so your notes can be saved?' y; then
            _brain_init_repo "$dir" || { ui_warn 'I could not set that folder up.'; return 1; }
        fi
    fi
    name="${dir##*/}"
    _brain_adopt "$dir" "$name"
}

_brain_link_existing() {
    while :; do
        printf '\n'
        ui_menu 'Use a brain you already have' \
            '1|One of mine on GitHub|pick from a list' \
            '2|Paste an address|from GitHub' \
            '3|A folder on this computer|already here' \
            '' '0|Back|' || return 1
        case "$UI_CHOICE" in
            1) _brain_pick_github && return 0 ;;
            2) _brain_paste_address && return 0 ;;
            3) _brain_use_folder && return 0 ;;
            0) return 1 ;;
        esac
    done
}

# Make DIR a brain from the starter files and keep the first version. The
# folder is claimed with a plain mkdir (an existing entry, even a link, is
# refused) and everything happens under the brain lock.
_brain_make_in_locked() {
    local dir="$1" name="$2" prev="$3" prev_name="$4"
    mkdir -- "$dir" 2>/dev/null || { ui_warn "There is already something called ${dir##*/}."; return 1; }
    if ! _brain_init_repo "$dir"; then ui_warn 'I could not set the new folder up for saving.'; return 1; fi
    if ! brains_adopt "$dir" "$(_brain_pretty_name "$name")" || ! brain_scaffold; then
        BRAINS_CHOSEN_NAME='' brains_adopt "$prev" "$prev_name" >/dev/null 2>&1
        ui_warn 'I could not finish making your brain.'
        return 1
    fi
    brains_mark_linked
    ui_tick "Made your brain: $dir"
    _brain_save_first "$dir"
    return 0
}

# Keep the first version of a brain just scaffolded (BRAIN_CREATED lists its files).
_brain_save_first() {
    local dir="$1"
    [ "$BRAIN_SKIPPED" -gt 0 ] && ui_warn "$BRAIN_SKIPPED starter file(s) could not be added."
    if brain_git -C "$dir" --literal-pathspecs add -- "${BRAIN_CREATED[@]}" >/dev/null 2>&1 \
        && brain_git -C "$dir" -c core.hooksPath=/dev/null --literal-pathspecs commit --only --no-verify --quiet -m 'Start my brain' -- "${BRAIN_CREATED[@]}" >/dev/null 2>&1; then
        ui_tick 'Saved the first version on this computer.'
    else
        ui_warn 'I made the folders but could not save the first version. Check your name in Settings, GitHub sign-in.'
    fi
}

_brain_make_in() {
    local dir="$1" name="$2" rc prev prev_name
    prev="$(brain_root)" || { brain_gone_say; return 1; }
    prev_name="$(brain_name)" || { brain_gone_say; return 1; }
    mkdir -p -- "$(dirname "$dir")" || { ui_warn "I could not make the folder for $name."; return 1; }
    soa_with_lock brain 30 _brain_make_in_locked "$dir" "$name" "$prev" "$prev_name"
    rc=$?
    [ "$rc" -eq 75 ] && ui_warn 'Your brain is busy right now. Please try again in a moment.'
    return "$rc"
}

# Say what was made, and call it private only if GitHub says so.
_brain_say_made_copy() {
    local priv
    priv="$(cd "$1" && run_limited 30 gh repo view --json isPrivate --jq .isPrivate 2>/dev/null)"
    if [ "$priv" = true ]; then ui_tick 'Made an empty private copy on GitHub.'
    else ui_tick 'Made an empty copy on GitHub. I could not confirm it is private, so please check on github.com.'; fi
}

# Make an EMPTY private copy on GitHub, then send the brain to it through the
# same review-and-approve flow as Save my notes. Private is not approved.
_brain_create_online() {
    local dir="$1" name="$2" trusted="${3:-}"
    brain_git -C "$dir" rev-parse --verify -q HEAD >/dev/null 2>&1 || {
        ui_warn 'Nothing is saved in your brain yet. Use Save my notes now first, then try again.'
        return 1
    }
    if ai_active_in "$dir"; then
        ui_warn 'An AI is working in your brain right now. Please try again when it has finished.'
        return 1
    fi
    if ! gh repo create "$name" --private --source "$dir" --remote origin >/dev/null 2>&1; then
        ui_warn 'GitHub would not make it (the name may be taken, or you may need to sign in again). Your brain is safe here.'
        ui_note 'You can try again later: Settings, Brain, Make a private copy on GitHub.'
        return 1
    fi
    _brain_say_made_copy "$dir"
    ui_note 'Nothing has been sent to it yet. Here is what would go:'
    _brain_offer_send "$dir" '' "$trusted"
    if [ "$BRAIN_SENT" -ne 1 ]; then
        ui_note 'The copy is still empty. Use Settings, Save my notes now to send your notes to it.'
        return 1
    fi
    return 0
}

_brain_offer_github() {
    local dir="$1" name="$2"
    if ! _gh_signed_in; then
        ui_note 'To keep a copy on GitHub later: Settings, Brain, Make a private copy on GitHub.'
        return 0
    fi
    ui_confirm 'Keep a private copy of this brain on GitHub?' y || return 0
    _brain_create_online "$dir" "$name" "$(brain_git -C "$dir" rev-parse --verify -q HEAD)"
    return 0
}

# A GitHub address is already set up: say whether the notes are really there.
_brain_copy_status() {
    local dir="$1" trusted="${2:-}" sha
    sha="$(brain_git -C "$dir" rev-parse --verify -q HEAD)" || { ui_note 'A GitHub address is set up, but nothing is saved in your brain yet.'; return 1; }
    if ! _brain_dest_resolve "$dir"; then _brain_explain_no_dest; return 1; fi
    _brain_dest_state "$dir" "$sha"
    if [ "$BRAIN_DEST_STATE" = same ]; then ui_tick "Everything is already at $BRAIN_DEST_URL"; return 0; fi
    ui_warn "Set to send to: $BRAIN_DEST_URL, but your notes are not all there yet."
    ui_confirm 'Review and send them now?' y || return 1
    _brain_offer_send "$dir" '' "$trusted"
    [ "$BRAIN_SENT" -eq 1 ]
}

# Settings, Brain: put an existing local brain on GitHub (private).
brain_make_online_copy() {
    local dir name
    dir="$(brain_root)" || { brain_gone_say; return 1; }
    if [ ! -d "$dir" ] || ! _brain_is_repo "$dir"; then
        ui_warn 'Your brain is not ready for saving yet. Link or make one first.'
        return 1
    fi
    if [ -n "$(brain_git -C "$dir" remote 2>/dev/null)" ]; then _brain_copy_status "$dir"; return $?; fi
    if ! _gh_signed_in; then
        ui_confirm 'You need to sign in to GitHub first. Sign in now?' y || return 1
        _gh_sign_in || return 1
    fi
    ui_ask 'What should the private copy be called on GitHub?' "$(_brain_clean_name "${dir##*/}")" || return 1
    name="$(_brain_clean_name "$UI_ANSWER")"
    [ -n "$name" ] || { ui_warn 'That name has no usable letters.'; return 1; }
    _brain_create_online "$dir" "$name"
}

# ---- a listed brain whose folder is gone --------------------------------------

# Is something at DEST that is not a plain folder (a file, or any link)?
_brain_in_the_way() { [ -L "$1" ] || { [ -e "$1" ] && [ ! -d "$1" ]; }; }

# Does any brain on the list still have its folder?
_brain_any_folder_left() {
    local i
    brains_read
    for ((i = 0; i < ${#BRAINS_DIR[@]}; i++)); do [ -d "${BRAINS_DIR[i]}" ] && return 0; done
    return 1
}

# Run the make (fresh) or the link as listed brain ID itself: its own entry is
# the one that changes, and no pending add is in the way. Nothing else moves.
_brain_remake_run() {
    local id="$1" name="$2" dest="$3" how="$4"
    if [ "$how" = fresh ]; then
        SOA_WIN_ID="$id" SOA_PENDING_ID='' SOA_PENDING_DIR='' SOA_PENDING_NAME='' \
            BRAINS_CHOSEN_NAME="$name" _brain_remake_fresh "$dest" "$name"
    else
        SOA_WIN_ID="$id" SOA_PENDING_ID='' SOA_PENDING_DIR='' SOA_PENDING_NAME='' \
            BRAINS_CHOSEN_NAME="$name" BRAIN_CLONE_DEST="$dest" _brain_link_into
    fi
}

# "I already have one" for a gone folder: download it into that same folder.
_brain_link_into() {
    while :; do
        printf '\n'
        ui_menu 'Use a brain you already have' \
            '1|One of mine on GitHub|pick from a list' \
            '2|Paste an address|from GitHub' \
            '' '0|Back|' || return 1
        case "$UI_CHOICE" in
            1) _brain_pick_github && return 0 ;;
            2) _brain_paste_address && return 0 ;;
            0) return 1 ;;
        esac
    done
}

# A listed brain whose folder is gone. The person chooses; NOTHING changes
# (the list, the window, the usual brain) until the fresh brain or the download
# has fully worked. Back, Escape, end of input and any failure leave it all as
# it was. Status 0 = done (the window is now in it), 1 = nothing was changed.
_brain_remake_listed() {
    local id="$1" name="$2" dest="$3" def=-
    ui_warn "That brain's folder is gone: $dest."
    _brain_any_folder_left || def=1
    while :; do
        printf '\n'
        UI_MENU_DEFAULT="$def" ui_menu 'That brain' \
            '1|Make a fresh one there|an empty brain with the starter folders' \
            '2|I already have one|download it from GitHub into that folder' \
            '' '0|Back|' || break
        case "$UI_CHOICE" in
            1)
                _brain_remake_run "$id" "$name" "$dest" fresh || break
                ui_note "I made a fresh one there. Notes that were only in the old folder are not in it. If you have an online copy, choose 'I already have one' instead."
                brains_switch "$id" || { ui_warn 'I could not switch brain.'; return 1; }
                return 0 ;;
            2)
                _brain_remake_run "$id" "$name" "$dest" link || continue
                brains_switch "$id" || { ui_warn 'I could not switch brain.'; return 1; }
                return 0 ;;
            0) break ;;
        esac
    done
    ui_note 'Nothing was changed.'
    return 1
}

# A folder name that is already a brain on the list is never a dead end. Status
# 0 = used (or remade) it; 1 = not on the list, or the person said no; 2 = it
# could not be used and nothing was changed (the caller asks again). Inside
# "Add another brain" (a pending brain) it ENDS the add with nothing added:
# BRAINS_ADD_USED names the brain the window is in now.
_brain_use_listed() {
    local dest i id name
    [ -n "$1" ] || return 1
    dest="$(config_get PROJECTS_HOME)/$1"
    brains_read
    for ((i = 0; i < ${#BRAINS_ID[@]}; i++)); do
        _brains_same_dir "${BRAINS_DIR[i]}" "$dest" || continue
        id="${BRAINS_ID[i]}" name="${BRAINS_NAME[i]}"
        if _brain_in_the_way "$dest"; then
            ui_warn "Something is in the way at that folder, so I did not use it: $dest"
            ui_note 'Nothing was changed.'
            return 2
        elif [ ! -d "$dest" ]; then
            _brain_remake_listed "$id" "$name" "$dest" || return 2
        elif ! _brains_looks_like_brain "$dest"; then
            ui_warn "That folder is there, but it is not a working brain, so I did not use it: $dest"
            ui_note 'Nothing was changed.'
            return 2
        else
            ui_say "That is a brain you already have: $name"
            ui_confirm 'Use it?' y || return 1
            brains_switch "$id" || { ui_warn 'I could not switch brain. Nothing was changed.'; return 1; }
        fi
        BRAINS_ADD_USED="$name"
        return 0
    done
    return 1
}

_brain_make_new() {
    local name
    while :; do
        ui_ask 'What should the brain folder be called?' "${BRAINS_SUGGEST:-my-brain}" || return 1
        name="$(_brain_clean_name "$UI_ANSWER")"
        _brain_use_listed "$name"
        case $? in 0) return 0 ;; 2) continue ;; esac
        _brain_new_dest "$name" && break
    done
    _brain_make_in "$BRAIN_DEST" "$name" || return 1
    _brain_offer_github "$BRAIN_DEST" "$name"
    return 0
}

# "Not now": a brain on this computer only.
_brain_local_only() {
    local dest
    dest="${BRAINS_ADD_DIR:-$(config_get PROJECTS_HOME)/brain}"
    if [ -d "$dest" ]; then
        ui_note 'There is already a folder called brain here, so I will use it.'
        _brain_is_repo "$dest" || _brain_init_repo "$dest" || return 1
        _brain_adopt "$dest" brain
        return $?
    fi
    _brain_make_in "$dest" brain || return 1
    ui_note 'Kept on this computer only. You can add GitHub later: Settings, Brain, Make a private copy on GitHub.'
    return 0
}

# Suggest "make me a new one" unless a brain-like repository is on GitHub.
_brain_suggest() {
    local json
    _gh_signed_in || { printf '2\n'; return 0; }
    json="$(run_limited 30 gh repo list --limit 50 --json nameWithOwner 2>/dev/null)" || json=''
    if printf '%s' "$json" | jq -e 'map(select(.nameWithOwner | test("brain|notes"; "i"))) | length > 0' >/dev/null 2>&1; then
        printf '1\n'
    else
        printf '2\n'
    fi
}

brain_link_step() {
    local def
    ui_say 'Your brain is a folder of notes that your AIs read and add to.'
    ui_note 'It is kept safe with GitHub if you like, so it follows you between computers.'
    def="$(_brain_suggest)"
    while :; do
        printf '\n'
        UI_MENU_DEFAULT="$def" ui_menu 'Your brain' \
            '1|Use one I already have|on GitHub or on this computer' \
            '2|Make me a new one|starter folders, ready to use' \
            '3|Not now|notes stay on this computer' \
            '' '0|Back|' || return 1
        case "$UI_CHOICE" in
            1) _brain_link_existing && return 0 ;;
            2) _brain_make_new && return 0 ;;
            3) _brain_local_only && return 0 ;;
            0) return "$SOA_BACK" ;;
        esac
    done
}
