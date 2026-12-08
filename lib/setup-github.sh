#!/usr/bin/env bash
# Wizard and Settings screens for git name, GitHub sign-in, and linking or
# making a brain. The brain's own rules (folders, update, save) are in
# brain.sh. Steps return 0 = done, SOA_BACK = back, 1 = skipped.
#
# A menu at the start of each step gives a clean "back" (0 or Esc). End of
# input counts as "skip", never "back", so a wizard fed no keys finishes.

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
    name="$(git config user.name 2>/dev/null)"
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
    git config --global "$key" "$UI_ANSWER" || { ui_warn 'I could not save that.'; return 1; }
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
    cur="$(git config --global user.name 2>/dev/null)"
    if [ -z "$cur" ]; then
        ui_say 'Your notes are saved with a name on them, so you can tell who wrote what.'
        _git_ask_global user.name 'What name should go on your saved notes?' "$(_git_guess_name)" || return 1
        cur="$UI_ANSWER"
    fi
    ui_tick "Saved notes will carry the name: $cur"
    email="$(git config --global user.email 2>/dev/null)"
    if [ -z "$email" ]; then
        ui_note 'Saved notes also carry an email address. Any address will do; it is never checked.'
        _git_ask_global user.email 'Email address for your saved notes?' "$(_git_email_for "$cur")" || return 0
        ui_tick "Saved notes will carry the address: $UI_ANSWER"
    fi
    return 0
}

# Settings: change the name whatever it is now (the current one is the default).
setup_git_name_change() {
    local cur
    cur="$(git config --global user.name 2>/dev/null)"
    _git_ask_global user.name 'What name should go on your saved notes?' "${cur:-$(_git_guess_name)}" || return 1
    ui_tick "Saved notes will carry the name: $UI_ANSWER"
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
    gh auth setup-git --hostname github.com >/dev/null 2>&1
    ui_tick "Signed in to GitHub${who:+ as $who}."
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

_brain_address_ok() {
    local a="$1"
    case "$a" in ''|-*|*[[:space:]]*|*[[:cntrl:]]*|*::*) return 1 ;; esac
    case "$a" in
        https://*|ssh://*|git@*:*|/*) return 0 ;;
    esac
    [[ "$a" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]
}

# Make the new brain the active one.
_brain_adopt() {
    local dir="$1" name="$2"
    config_set BRAIN_DIR "$dir" || { ui_warn 'I could not remember that folder.'; return 1; }
    config_set BRAIN_NAME "$(_brain_pretty_name "$name")" || return 1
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

# Download SRC (owner/name or an address) into the projects folder.
_brain_clone() {
    local src="$1" name rc
    name="$(_brain_name_from "$src")"
    _brain_new_dest "$name" || return 1
    ui_say 'Downloading your brain...'
    if [[ "$src" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] && _gh_have && _gh_signed_in; then
        run_limited 300 env GIT_TERMINAL_PROMPT=0 gh repo clone "$src" "$BRAIN_DEST" -- --quiet >/dev/null 2>&1
    elif [[ "$src" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then
        run_limited 300 env GIT_TERMINAL_PROMPT=0 git clone --quiet -- "https://github.com/$src.git" "$BRAIN_DEST" >/dev/null 2>&1
    else
        run_limited 300 env GIT_TERMINAL_PROMPT=0 git clone --quiet -- "$src" "$BRAIN_DEST" >/dev/null 2>&1
    fi
    rc=$?
    if [ "$rc" -ne 0 ]; then
        ui_warn 'I could not download it. Check the address, your internet, and that you are signed in to GitHub.'
        return 1
    fi
    ui_tick 'Downloaded.'
    _brain_adopt "$BRAIN_DEST" "$name"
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
    [ "$i" -gt 0 ] || { ui_warn 'I could not find any of your repositories on GitHub.'; return 1; }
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
    git init -q -- "$1" >/dev/null 2>&1 && git -C "$1" symbolic-ref HEAD refs/heads/main >/dev/null 2>&1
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

# Make DIR a brain from the starter folders and keep the first version.
_brain_make_in() {
    local dir="$1" name="$2"
    mkdir -p -- "$dir" || { ui_warn "I could not make $dir."; return 1; }
    _brain_init_repo "$dir" || { ui_warn 'I could not set the new folder up for saving.'; return 1; }
    config_set BRAIN_DIR "$dir" || return 1
    config_set BRAIN_NAME "$(_brain_pretty_name "$name")" || return 1
    brain_scaffold_locked || return 1
    ui_tick "Made your brain: $dir"
    if git -C "$dir" add -A -- . >/dev/null 2>&1 && git -C "$dir" commit --quiet -m 'Start my brain' >/dev/null 2>&1; then
        ui_tick 'Saved the first version.'
    else
        ui_warn 'I made the folders but could not save the first version. Check your name in Settings, GitHub sign-in.'
    fi
    return 0
}

_brain_offer_github() {
    local dir="$1" name="$2"
    if ! _gh_signed_in; then
        ui_note 'To keep a copy on GitHub later: Settings, GitHub sign-in, then Save my notes now.'
        return 0
    fi
    ui_confirm 'Keep a private copy of this brain on GitHub?' y || return 0
    if ! gh repo create "$name" --private --source "$dir" --remote origin >/dev/null 2>&1; then
        ui_warn 'GitHub would not make it (the name may be taken). Your brain is safe here; you can try again later.'
        return 0
    fi
    ui_tick 'Made a private copy on GitHub.'
    if run_limited 180 env GIT_TERMINAL_PROMPT=0 git -C "$dir" push --quiet -u -- origin main >/dev/null 2>&1; then
        ui_tick 'Sent your brain to GitHub.'
    else
        ui_warn 'The copy is made but I could not send to it yet. Use Save my notes now later.'
    fi
    return 0
}

_brain_make_new() {
    local name
    while :; do
        ui_ask 'What should the brain folder be called?' 'my-brain' || return 1
        name="$(_brain_clean_name "$UI_ANSWER")"
        _brain_new_dest "$name" && break
    done
    _brain_make_in "$BRAIN_DEST" "$name" || return 1
    _brain_offer_github "$BRAIN_DEST" "$name"
    return 0
}

# "Not now": a brain on this computer only.
_brain_local_only() {
    local dest
    dest="$(config_get PROJECTS_HOME)/brain"
    if [ -d "$dest" ]; then
        ui_note 'There is already a folder called brain here, so I will use it.'
        _brain_is_repo "$dest" || _brain_init_repo "$dest" || return 1
        _brain_adopt "$dest" brain
        return $?
    fi
    _brain_make_in "$dest" brain || return 1
    ui_note 'Kept on this computer only. You can add GitHub later in Settings.'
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

# Settings, Brain.
brain_settings() {
    local dir remote
    while :; do
        dir="$(brain_dir)"
        printf '\n'
        ui_note "Brain: $(config_get BRAIN_NAME)"
        ui_note "Folder: $dir"
        remote="$(git -C "$dir" remote get-url origin 2>/dev/null)"
        if [ -n "$remote" ]; then ui_note 'Kept on GitHub: yes'; else ui_note 'Kept on GitHub: no'; fi
        ui_menu 'Brain' \
            '1|Link or make a different brain|' \
            '2|Check my folders|adds any that are missing' \
            '' '0|Back|' || return 0
        case "$UI_CHOICE" in
            1) brain_link_step ;;
            2) if [ -d "$dir" ]; then brain_check_folders; else ui_warn 'I cannot find your brain folder.'; fi ;;
            0) return 0 ;;
        esac
    done
}
