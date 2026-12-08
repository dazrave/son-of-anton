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
        ui_say 'Your saved notes carry a name, so you can tell who wrote what.'
        ui_note 'This name is also used by any other code project on this computer that is saved with git.'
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

# Ask for a name and store it where WHERE says (a folder, or "" = everywhere).
_git_ask_name_for() {
    local where="$1" cur
    if [ -n "$where" ]; then cur="$(git -C "$where" config user.name 2>/dev/null)"
    else cur="$(git config --global user.name 2>/dev/null)"; fi
    ui_ask 'What name should go on your saved notes?' "${cur:-$(_git_guess_name)}" || return 1
    _git_text_ok "$UI_ANSWER" || { ui_warn 'Please type something.'; return 1; }
    if [ -n "$where" ]; then git -C "$where" config user.name "$UI_ANSWER"
    else git config --global user.name "$UI_ANSWER"; fi || { ui_warn 'I could not save that.'; return 1; }
    ui_tick "Saved notes will carry the name: $UI_ANSWER"
}

# Settings: change the name. Everywhere changes it for every code project on
# this computer, so "just this brain" is offered too.
setup_git_name_change() {
    local dir
    dir="$(brain_dir)"
    if ! _brain_is_repo "$dir"; then _git_ask_name_for ''; return $?; fi
    ui_menu 'Change my name' \
        '1|Just for this brain|other projects keep their name' \
        '2|Everywhere on this computer|every code project saved with git uses it' \
        '' '0|Back|' || return 1
    case "$UI_CHOICE" in
        1) _git_ask_name_for "$dir" ;;
        2) _git_ask_name_for '' ;;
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
    mkdir -- "$BRAIN_DEST" 2>/dev/null || { ui_warn "There is already something called $name."; return 1; }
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
        rmdir -- "$BRAIN_DEST" 2>/dev/null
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

# Make DIR a brain from the starter files and keep the first version. The
# folder is claimed with a plain mkdir (an existing entry, even a link, is
# refused) and everything happens under the brain lock.
_brain_make_in_locked() {
    local dir="$1" name="$2" prev="$3"
    mkdir -- "$dir" 2>/dev/null || { ui_warn "There is already something called ${dir##*/}."; return 1; }
    if ! _brain_init_repo "$dir"; then ui_warn 'I could not set the new folder up for saving.'; return 1; fi
    if ! config_set BRAIN_DIR "$dir" || ! config_set BRAIN_NAME "$(_brain_pretty_name "$name")" || ! brain_scaffold; then
        config_set BRAIN_DIR "$prev" >/dev/null 2>&1
        ui_warn 'I could not finish making your brain.'
        return 1
    fi
    ui_tick "Made your brain: $dir"
    [ "$BRAIN_SKIPPED" -gt 0 ] && ui_warn "$BRAIN_SKIPPED starter file(s) could not be added."
    if git -C "$dir" --literal-pathspecs add -- "${BRAIN_CREATED[@]}" >/dev/null 2>&1 \
        && git -C "$dir" --literal-pathspecs commit --only --quiet -m 'Start my brain' -- "${BRAIN_CREATED[@]}" >/dev/null 2>&1; then
        ui_tick 'Saved the first version on this computer.'
    else
        ui_warn 'I made the folders but could not save the first version. Check your name in Settings, GitHub sign-in.'
    fi
    return 0
}

_brain_make_in() {
    local dir="$1" name="$2" rc
    mkdir -p -- "$(dirname "$dir")" || { ui_warn "I could not make the folder for $name."; return 1; }
    soa_with_lock brain 30 _brain_make_in_locked "$dir" "$name" "$(config_get BRAIN_DIR)"
    rc=$?
    [ "$rc" -eq 75 ] && ui_warn 'Your brain is busy right now. Please try again in a moment.'
    return "$rc"
}

# Make a private copy on GitHub of the brain in DIR and send it the first
# saved version. Needs at least one save.
_brain_create_online() {
    local dir="$1" name="$2" sha branch
    sha="$(git -C "$dir" rev-parse --verify -q HEAD)" || {
        ui_warn 'Nothing is saved in your brain yet. Use Save my notes now first, then try again.'
        return 1
    }
    branch="$(git -C "$dir" symbolic-ref -q --short HEAD)" || { ui_warn 'Your brain is not on a normal branch, so I cannot do this.'; return 1; }
    if ! gh repo create "$name" --private --source "$dir" --remote origin >/dev/null 2>&1; then
        ui_warn 'GitHub would not make it (the name may be taken, or you may need to sign in again). Your brain is safe here.'
        ui_note 'You can try again later: Settings, Brain, Make a private copy on GitHub.'
        return 1
    fi
    ui_tick 'Made a private copy on GitHub.'
    if ! soa_with_lock brain 10 _brain_push_exact "$dir" origin "$branch" "$sha" "$branch"; then
        ui_note 'The copy exists but is still empty. Use Settings, Save my notes now to send your notes to it.'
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
    _brain_create_online "$dir" "$name"
    return 0
}

# Settings, Brain: put an existing local brain on GitHub (private).
brain_make_online_copy() {
    local dir name
    dir="$(brain_dir)"
    if [ ! -d "$dir" ] || ! _brain_is_repo "$dir"; then
        ui_warn 'Your brain is not ready for saving yet. Link or make one first.'
        return 1
    fi
    if [ -n "$(git -C "$dir" remote 2>/dev/null)" ]; then ui_tick 'Your brain already has a copy on GitHub.'; return 0; fi
    if ! _gh_signed_in; then
        ui_confirm 'You need to sign in to GitHub first. Sign in now?' y || return 1
        _gh_sign_in || return 1
    fi
    ui_ask 'What should the private copy be called on GitHub?' "$(_brain_clean_name "${dir##*/}")" || return 1
    name="$(_brain_clean_name "$UI_ANSWER")"
    [ -n "$name" ] || { ui_warn 'That name has no usable letters.'; return 1; }
    _brain_create_online "$dir" "$name"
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
            '3|Make a private copy on GitHub|keeps your notes safe online' \
            '' '0|Back|' || return 0
        case "$UI_CHOICE" in
            1) brain_link_step ;;
            2) if [ -d "$dir" ]; then brain_check_folders; else ui_warn 'I cannot find your brain folder.'; fi ;;
            3) brain_make_online_copy ;;
            0) return 0 ;;
        esac
    done
}

# ---- sending saved notes to GitHub -------------------------------------------
# What is shown is what is done: the destination is worked out once, shown,
# and then used for one explicit, non-forcing send of one reviewed save.

# Address with any sign-in details removed, for showing.
_brain_plain_url() {
    local url="$1" rest auth
    case "$url" in
        *://*)
            rest="${url#*://}"
            auth="${rest%%/*}"
            [ "${auth#*@}" != "$auth" ] && url="${url%%://*}://${rest#*@}" ;;
    esac
    printf '%s\n' "$url"
}

# Sets BRAIN_DEST_LOCAL, _REMOTE, _BRANCH, _URL. Status 1 = nowhere to send
# (BRAIN_DEST_WHY says whether there is no branch or no GitHub link).
_brain_dest_resolve() {
    local dir="$1" merge i
    local -a remotes=()
    BRAIN_DEST_WHY='link'
    BRAIN_DEST_LOCAL="$(git -C "$dir" symbolic-ref -q --short HEAD 2>/dev/null)" || { BRAIN_DEST_WHY=branch; return 1; }
    BRAIN_DEST_REMOTE="$(git -C "$dir" config "branch.$BRAIN_DEST_LOCAL.remote" 2>/dev/null)"
    merge="$(git -C "$dir" config "branch.$BRAIN_DEST_LOCAL.merge" 2>/dev/null)"
    if [ -n "$BRAIN_DEST_REMOTE" ] && [ "$BRAIN_DEST_REMOTE" != . ] && [ -n "$merge" ]; then
        BRAIN_DEST_BRANCH="${merge#refs/heads/}"
    else
        mapfile -t remotes < <(git -C "$dir" remote 2>/dev/null)
        [ "${#remotes[@]}" -gt 0 ] || return 1
        BRAIN_DEST_REMOTE="${remotes[0]}"
        if [ "${#remotes[@]}" -gt 1 ]; then
            ui_pick 'Which GitHub copy should the notes go to?' 1 "${remotes[@]}" || return 1
            [ "$UI_CHOICE" -ge 1 ] 2>/dev/null || return 1
            i=$((UI_CHOICE - 1))
            BRAIN_DEST_REMOTE="${remotes[i]}"
        fi
        BRAIN_DEST_BRANCH="$BRAIN_DEST_LOCAL"
    fi
    case "$BRAIN_DEST_REMOTE" in -*) return 1 ;; esac
    git check-ref-format "refs/heads/$BRAIN_DEST_BRANCH" 2>/dev/null || return 1
    BRAIN_DEST_URL="$(git -C "$dir" remote get-url --push "$BRAIN_DEST_REMOTE" 2>/dev/null)" || return 1
    BRAIN_DEST_URL="$(_brain_plain_url "$BRAIN_DEST_URL")"
    return 0
}

# Refresh what we know of the destination (offline is fine), then set
# BRAIN_DEST_ONLINE = 1 when the branch exists there, and BRAIN_OUT_ARGS.
_brain_dest_refresh() {
    local dir="$1" sha="$2" ref
    run_limited "${SOA_NET_TIMEOUT:-20}" env GIT_TERMINAL_PROMPT=0 git -C "$dir" fetch --quiet -- "$BRAIN_DEST_REMOTE" >/dev/null 2>&1
    ref="refs/remotes/$BRAIN_DEST_REMOTE/$BRAIN_DEST_BRANCH"
    if git -C "$dir" rev-parse -q --verify "$ref" >/dev/null 2>&1; then
        BRAIN_DEST_ONLINE=1
        BRAIN_OUT_ARGS=("$ref..$sha")
    else
        BRAIN_DEST_ONLINE=0
        BRAIN_OUT_ARGS=("$sha" --not "--remotes=$BRAIN_DEST_REMOTE")
    fi
}

# Review every outgoing save (BRAIN_OUT_COMMITS): the files each one touches,
# and anything private-looking in any of them, even if deleted later.
# Sets BRAIN_OUT_OUTSIDE (1 = more than today's notes) and BRAIN_OUT_PRIVATE.
_brain_review_commit() {
    local dir="$1" c="$2" meta path new
    while IFS= read -r -d '' meta && IFS= read -r -d '' path; do
        read -r _ _ _ new _ <<<"$meta"
        _brain_in_notes "$path" || BRAIN_OUT_OUTSIDE=1
        if _brain_secret_name "$path"; then BRAIN_OUT_PRIVATE+=("$path"); continue; fi
        [ "${new//0/}" = "" ] && continue
        if [ "$(git -C "$dir" cat-file -s "$new" 2>/dev/null || echo 0)" -gt "$_BRAIN_MAX_CHECK" ] \
            || git -C "$dir" cat-file -p "$new" 2>/dev/null | _brain_stream_secret; then
            BRAIN_OUT_PRIVATE+=("$path")
        fi
    done < <(git -C "$dir" diff-tree --no-commit-id --raw -r -z --no-renames --root "$c" 2>/dev/null)
    return 0
}

_brain_list_commit() {
    local dir="$1" c="$2" path n=0
    ui_note "  $(_brain_show "$(git -C "$dir" log -1 --format='%ad  %s' --date=short "$c")")"
    while IFS= read -r -d '' path; do
        n=$((n + 1))
        [ "$n" -le 8 ] && ui_note "      $(_brain_show "$path")"
    done < <(git -C "$dir" diff-tree --no-commit-id --name-only -r -z --no-renames --root "$c" 2>/dev/null)
    [ "$n" -gt 8 ] && ui_note "      ...and $((n - 8)) more"
    return 0
}

# Show the plan for a send. BRAIN_OUT_COMMITS must be set.
_brain_show_outgoing() {
    local dir="$1" saved="$2" c earlier=0 i
    for ((i = 0; i < ${#BRAIN_OUT_COMMITS[@]}; i++)); do
        c="${BRAIN_OUT_COMMITS[i]}"
        if [ "$c" = "$saved" ]; then ui_say 'Today'"'"'s save:'
        elif [ "$earlier" -eq 0 ]; then earlier=1; ui_say 'These earlier saves will be sent too:'; fi
        _brain_list_commit "$dir" "$c"
        [ "$c" = "$saved" ] || BRAIN_OUT_EARLIER=1
    done
}

_brain_review_all() {
    local dir="$1" saved="$2" i
    BRAIN_OUT_OUTSIDE=0
    BRAIN_OUT_EARLIER=0
    BRAIN_OUT_PRIVATE=()
    _brain_note_rels "$dir" || return 1
    for ((i = 0; i < ${#BRAIN_OUT_COMMITS[@]}; i++)); do
        _brain_review_commit "$dir" "${BRAIN_OUT_COMMITS[i]}"
    done
    _brain_show_outgoing "$dir" "$saved"
    if [ "${#BRAIN_OUT_PRIVATE[@]}" -gt 0 ]; then
        ui_warn 'Something waiting to be sent looks private (a password or key), so nothing was sent:'
        for ((i = 0; i < ${#BRAIN_OUT_PRIVATE[@]}; i++)); do ui_note "  $(_brain_show "${BRAIN_OUT_PRIVATE[i]}")"; done
        ui_note 'Your notes stay saved on this computer. Ask your AI to help take it out of the saved history first.'
        return 1
    fi
    return 0
}

# Send exactly SHA to REMOTE's BRANCH. Not forced; nothing else goes along.
# Meant to run under the brain lock. 0 = sent.
_brain_push_exact() {
    local dir="$1" remote="$2" branch="$3" sha="$4" local_branch="$5" out rc
    out="$(mktemp)" || return 1
    run_limited $((${SOA_NET_TIMEOUT:-20} * 3)) env GIT_TERMINAL_PROMPT=0 \
        git -C "$dir" -c "remote.$remote.mirror=false" -c push.followTags=false \
        push --quiet --no-follow-tags -- "$remote" "$sha:refs/heads/$branch" >"$out" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ]; then
        git -C "$dir" rev-parse -q --verify "refs/remotes/$remote/$branch" >/dev/null 2>&1 \
            && ! git -C "$dir" rev-parse -q --verify "$local_branch@{u}" >/dev/null 2>&1 \
            && git -C "$dir" branch --quiet --set-upstream-to="$remote/$branch" "$local_branch" >/dev/null 2>&1
        ui_tick 'Sent to GitHub.'
    elif grep -qaiE 'rejected|non-fast-forward|fetch first' "$out"; then
        ui_warn 'GitHub has newer notes than this computer, so nothing was sent. Close your AIs, open Son of Anton again to download them, then save again.'
    else
        ui_warn 'I could not reach GitHub just now (no internet, or you are not signed in). Your notes are safe on this computer.'
    fi
    rm -f "$out"
    return "$rc"
}

# Under the lock: send only if the destination is still the one that was shown.
_brain_push_checked() {
    local dir="$1" sha="$2" now
    now="$(git -C "$dir" remote get-url --push "$BRAIN_DEST_REMOTE" 2>/dev/null)"
    if [ "$(_brain_plain_url "$now")" != "$BRAIN_DEST_URL" ]; then
        ui_warn 'The GitHub address changed while you were deciding, so nothing was sent. Please try again.'
        return 1
    fi
    _brain_push_exact "$dir" "$BRAIN_DEST_REMOTE" "$BRAIN_DEST_BRANCH" "$sha" "$BRAIN_DEST_LOCAL"
}

# Work out where a send would go, show it with every save that would travel,
# and send only the reviewed save after a yes. SAVED = the save just made
# (empty when there was nothing new). 0 = sent or declined, 1 = stopped.
_brain_offer_send() {
    local dir="$1" saved="$2" sha def=y q rc
    sha="$(git -C "$dir" rev-parse --verify -q HEAD)" || { ui_note 'Nothing is saved yet, so there is nothing to send.'; return 0; }
    if ! _brain_dest_resolve "$dir"; then
        if [ "$BRAIN_DEST_WHY" = branch ]; then ui_note 'Your brain is not on a normal branch, so nothing can be sent.'
        else ui_note 'Your brain is not linked to GitHub, so these notes are kept on this computer only.'; fi
        return 0
    fi
    _brain_dest_refresh "$dir" "$sha"
    if [ "$BRAIN_DEST_ONLINE" = 1 ] && git -C "$dir" merge-base --is-ancestor "$sha" "refs/remotes/$BRAIN_DEST_REMOTE/$BRAIN_DEST_BRANCH" 2>/dev/null; then
        ui_tick 'Everything is already on GitHub.'
        return 0
    fi
    if [ "$BRAIN_DEST_ONLINE" = 1 ] && ! git -C "$dir" merge-base --is-ancestor "refs/remotes/$BRAIN_DEST_REMOTE/$BRAIN_DEST_BRANCH" "$sha" 2>/dev/null; then
        ui_warn 'GitHub has newer notes than this computer, so nothing was sent. Close your AIs, open Son of Anton again to download them, then save again.'
        return 1
    fi
    mapfile -t BRAIN_OUT_COMMITS < <(git -C "$dir" rev-list --reverse "${BRAIN_OUT_ARGS[@]}" 2>/dev/null)
    ui_say "Ready to send to: $BRAIN_DEST_URL (branch $BRAIN_DEST_BRANCH)"
    [ "$BRAIN_DEST_ONLINE" = 1 ] || ui_note "The branch $BRAIN_DEST_BRANCH does not exist on GitHub yet; it will be made."
    _brain_review_all "$dir" "$saved" || return 1
    q="Send ${#BRAIN_OUT_COMMITS[@]} save(s) to GitHub now?"
    if [ "$BRAIN_OUT_EARLIER" = 1 ] || [ "$BRAIN_OUT_OUTSIDE" = 1 ]; then
        def=n
        ui_warn 'This includes more than the notes you just saved. Check the list above.'
        q="Send everything listed above (${#BRAIN_OUT_COMMITS[@]} save(s))?"
    fi
    ui_confirm "$q" "$def" || { ui_note 'Not sent. Your notes stay saved here and can go next time.'; return 0; }
    soa_with_lock brain 10 _brain_push_checked "$dir" "$sha"
    rc=$?
    [ "$rc" -eq 75 ] && ui_warn 'Your brain is busy right now, so nothing was sent. Please try again.'
    [ "$rc" -eq 0 ] || return 1
    return 0
}
