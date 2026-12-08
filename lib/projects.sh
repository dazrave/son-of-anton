#!/usr/bin/env bash
# Menu item 4 (Work on a project) and adding a project.
#
# A project has a page in the brain, <PROJECTS_DIR>/<slug>/README.md (a small
# header, then free text) and notes.md next to it. The project's code is
# never copied into the brain; where it lives on THIS computer is recorded in
# projects.tsv (slug<TAB>absolute folder).
#
# README.md header, parsed line by line, never sourced:
#   name: My Site
#   repo: https://github.com/owner/my-site.git
#   summary: One line about it.
#   status: active
# (the header ends at the first blank line or heading)

PROJ_ROOT='' PROJ_SLUG='' PROJ_DIR='' PROJ_SLUGS=() PROJ_EXTRA='' PROJ_ADDR='' PROJ_DEFAULT_NAME=''
NAME='' SLUG='' PROJ_DEST='' PK_ITEMS=() PK_KINDS=()
PROJ_TSV_LINES=()
PB_PART='' PB_BRANCH='' PB_CHANGES='' PB_COMMITS=''

PH_NAME='' PH_REPO='' PH_SUMMARY='' PH_STATUS=''

# ---- text and path safety -------------------------------------------------

# One line of outside text, safe to print: no control characters at all.
_clean1() { printf '%s' "${1//[[:cntrl:]]/}"; }

# Outside text with line breaks and tabs kept, other control characters gone.
_clean_text() { printf '%s' "$1" | tr -d '\000-\010\013-\037\177'; }

# Status 0 if the brain's project folder SLUG is a real folder (not a link)
# that resolves inside the projects folder.
_proj_dir_ok() {
    local dir="$PROJ_ROOT/$1" root real
    [ -d "$dir" ] && [ ! -L "$dir" ] || return 1
    root="$(resolve_path "$PROJ_ROOT")" && real="$(resolve_path "$dir")" || return 1
    path_inside "$real" "$root" && [ "$real" != "$root" ]
}

# Same, for a folder that may not exist yet: only a missing name is fine.
_proj_dir_new_ok() {
    local dir="$PROJ_ROOT/$1"
    if [ ! -e "$dir" ] && [ ! -L "$dir" ]; then return 0; fi
    _proj_dir_ok "$1"
}

# A page file we may read: a plain file, not a link.
_proj_file_readable() { [ -f "$1" ] && [ ! -L "$1" ]; }

# A page file we may write: absent, or a plain file (never a link or a folder).
_proj_file_write_ok() {
    if [ ! -e "$1" ] && [ ! -L "$1" ]; then return 0; fi
    _proj_file_readable "$1"
}

# ---- the brain's project folder -----------------------------------------

# PROJ_ROOT = the brain's projects folder. Status 1 (with a plain message)
# when the brain has no safe place for it: nothing may be written there.
_projects_root() {
    if ! PROJ_ROOT="$(brain_conf_get PROJECTS_DIR)" || [ -z "$PROJ_ROOT" ]; then
        PROJ_ROOT=''
        ui_warn 'Your brain has no safe folder for projects, so I have left it alone.'
        return 1
    fi
}

# PROJ_SLUGS = projects that have a page in the brain.
_projects_list() {
    local dir slug
    PROJ_SLUGS=()
    for dir in "$PROJ_ROOT"/*/; do
        dir="${dir%/}"
        slug="${dir##*/}"
        slug_ok "$slug" || continue
        _proj_dir_ok "$slug" || continue
        _proj_file_readable "$dir/README.md" || continue
        PROJ_SLUGS+=("$slug")
    done
}

# PH_* = the header of a project page. Parsed with patterns, never sourced.
_proj_header() {
    local line key value n=0
    PH_NAME='' PH_REPO='' PH_SUMMARY='' PH_STATUS=''
    _proj_file_readable "$1" || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        n=$((n + 1))
        [ "$n" -le 30 ] || break
        line="${line%$'\r'}"
        [ "$line" = '---' ] && continue
        [ -n "$line" ] && [ "${line:0:1}" != '#' ] || break
        [[ "$line" =~ ^([a-z]+):[[:space:]]*(.*)$ ]] || continue
        key="${BASH_REMATCH[1]}"
        value="${BASH_REMATCH[2]%"${BASH_REMATCH[2]##*[![:space:]]}"}"
        value="${value//[[:cntrl:]]/}"
        case "$key" in
            name) PH_NAME="$value" ;;
            repo) PH_REPO="$value" ;;
            summary) PH_SUMMARY="$value" ;;
            status) PH_STATUS="$value" ;;
        esac
    done <"$1"
}

# ---- where each project lives on this computer (projects.tsv) -----------

# PROJ_TSV_LINES = every line of projects.tsv. Status 0 when read completely
# (a missing file is just empty); status 1 when the file cannot be opened,
# is not a plain file, or a read fails part-way. Never a partial answer.
_proj_tsv_read() {
    local file fd line rc
    PROJ_TSV_LINES=()
    file="$(projects_tsv)"
    if [ ! -e "$file" ] && [ ! -L "$file" ]; then return 0; fi
    [ -f "$file" ] && [ -r "$file" ] || return 1
    exec {fd}<"$file" || return 1
    while :; do
        IFS= read -r -u "$fd" line
        rc=$?
        if [ "$rc" -eq 0 ]; then PROJ_TSV_LINES+=("$line"); continue; fi
        [ "$rc" -ne 1 ] || [ -z "$line" ] || PROJ_TSV_LINES+=("$line")
        break
    done
    exec {fd}<&-
    [ "$rc" -eq 1 ]
}

# project_path SLUG -> the absolute folder from projects.tsv; status 1 if unknown.
project_path() {
    local line found=''
    slug_ok "$1" || return 1
    _proj_tsv_read || return 1
    for line in "${PROJ_TSV_LINES[@]}"; do
        tsv_split "$line"
        [ "${#TSV_FIELDS[@]}" -eq 2 ] && [ "${TSV_FIELDS[0]}" = "$1" ] || continue
        if abs_path_ok "${TSV_FIELDS[1]}"; then found="${TSV_FIELDS[1]}"; fi
    done
    [ -n "$found" ] || return 1
    printf '%s\n' "$found"
}

# Print projects.tsv with SLUG pointing at DIR. Any failure is a failure.
_proj_tsv_build() {
    local slug="$1" dir="$2" line
    _proj_tsv_read || return 1
    for line in "${PROJ_TSV_LINES[@]}"; do
        [ "${line%%$'\t'*}" = "$slug" ] && continue
        printf '%s\n' "$line" || return 1
    done
    printf '%s\t%s\n' "$slug" "$dir"
}

# Rewrite projects.tsv (under the config lock): the new file is built whole
# and only then moved over the old one; the old one stays on any failure.
_proj_tsv_write() {
    local file tmp
    file="$(projects_tsv)"
    mkdir -p "$(dirname "$file")" || return 1
    tmp="$(mktemp "$file.XXXXXX")" || return 1
    _proj_tsv_build "$1" "$2" >"$tmp" || { rm -f "$tmp"; return 1; }
    mv -f "$tmp" "$file" || { rm -f "$tmp"; return 1; }
}

# _project_record SLUG DIR: remember where a project lives.
_project_record() {
    if ! slug_ok "$1" || ! tsv_field_ok "$2" || ! abs_path_ok "$2"; then
        ui_warn 'That folder name cannot be saved.'
        return 1
    fi
    soa_with_lock config 10 _proj_tsv_write "$1" "$2" || { ui_warn 'Could not save where the project is. Nothing was changed.'; return 1; }
}

# ---- addresses and folders ----------------------------------------------

# Small letters, digits and dashes from any text.
_proj_slugify() {
    local s
    s="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9' '-' | tr -s '-')"
    s="${s#-}"
    printf '%s\n' "${s%-}"
}

# Print an address without a git "helper::" prefix (https::https://..., ext::...).
_proj_addr_unhelper() {
    if [[ "$1" =~ ^[A-Za-z][A-Za-z0-9+.-]*::(.*)$ ]]; then printf '%s\n' "${BASH_REMATCH[1]}"; else printf '%s\n' "$1"; fi
}

# Status 0 if an address carries sign-in details: any user part on a web
# address, a password on any other kind of URL, or "user:password@host:path".
_proj_addr_has_login() {
    local a scheme userinfo
    a="$(_proj_addr_unhelper "$1")"
    if [[ "$a" =~ ^([A-Za-z][A-Za-z0-9+.-]*)://([^/]*)@ ]]; then
        scheme="${BASH_REMATCH[1],,}" userinfo="${BASH_REMATCH[2]}"
        case "$scheme" in http|https|ftp|ftps) return 0 ;; esac
        [[ "$userinfo" == *:* ]]
        return
    fi
    [[ "$a" =~ ^[^/@:]+:[^/@]+@[^/:]+: ]]
}

# Print an address found on disk, normalised and without sign-in details.
# Anything whose password cannot be removed safely prints nothing.
_proj_addr_clean() {
    local a
    a="$(_proj_addr_unhelper "$1")"
    if _proj_addr_has_login "$a"; then
        if [[ "$a" =~ ^([A-Za-z][A-Za-z0-9+.-]*://)[^/]*@(.*)$ ]]; then a="${BASH_REMATCH[1]}${BASH_REMATCH[2]}"; else a=''; fi
    fi
    printf '%s\n' "$a"
}

# PROJ_ADDR = a usable repo address, only in the plain forms supported:
#   owner/name, github.com/owner/name, https://host/path, git@host:path,
#   ssh://git@host/path, or a full path to a folder on this computer.
# Anything else is refused: helper syntax (word::...), file:// and other
# schemes, user:password forms, spaces, control characters, a leading dash.
_proj_addr_ok() {
    local a="$1" host='[A-Za-z0-9.-]+(:[0-9]+)?' path='[A-Za-z0-9._~][A-Za-z0-9._~/%+-]*'
    PROJ_ADDR=''
    [ -n "$a" ] && [ "${a:0:1}" != '-' ] || return 1
    if [[ "$a" =~ [[:space:]] ]] || [[ "$a" =~ [[:cntrl:]] ]] || [[ "$a" == *'::'* ]]; then return 1; fi
    ! _proj_addr_has_login "$a" || return 1
    if [[ "$a" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] && [ ! -e "$a" ]; then
        a="https://github.com/${a%.git}.git"
    elif [[ "$a" == github.com/* ]]; then
        a="https://$a"
    fi
    if [[ "$a" =~ ^https://$host/$path$ ]] || [[ "$a" =~ ^ssh://git@$host/$path$ ]] ||
        [[ "$a" =~ ^git@[A-Za-z0-9.-]+:$path$ ]] || [[ "$a" =~ ^/[^[:cntrl:][:space:]]*$ ]]; then
        PROJ_ADDR="$a"
        return 0
    fi
    return 1
}

# One plain sentence for a failed download. Never raw git text.
_clone_reason() {
    case "$1" in
        *'could not read Username'*|*'Authentication failed'*|*'Permission denied'*|*'terminal prompts disabled'*|*'403'*)
            printf 'GitHub would not let me in. Check that you are signed in (Settings, then GitHub sign-in).\n' ;;
        *'not found'*|*'does not exist'*|*'not a git repository'*)
            printf 'I could not find a project at that address. Check it for typing mistakes.\n' ;;
        *'Could not resolve host'*|*'unable to access'*|*'timed out'*|*'Connection'*|*'unreachable'*)
            printf 'I could not reach the internet or GitHub. Check your connection and try again.\n' ;;
        *'already exists and is not an empty'*)
            printf 'There is already something in that folder.\n' ;;
        *) printf 'Something went wrong while downloading.\n' ;;
    esac
}

# _proj_clone ADDRESS DEST: download with git; the address follows `--`.
_proj_clone() {
    local err
    mkdir -p "$(dirname "$2")" || return 1
    if err="$(GIT_TERMINAL_PROMPT=0 git -c protocol.ext.allow=never clone --quiet -- "$1" "$2" 2>&1)"; then
        return 0
    fi
    ui_warn 'That did not download.'
    ui_note "$(_clone_reason "$err")"
    if [ "${SOA_SHOW_DETAILS:-0}" = 1 ]; then
        ui_note "Details: $(_clean1 "$(printf '%s\n' "$err" | tail -n 1 | sed -E 's#://[^/@ ]*@#://#g')")"
    fi
    return 1
}

# Status 0 if DIR may hold a project's code: a real folder that is not the
# brain and not inside it. Says why when not.
_code_dir_ok() {
    local real brain
    if ! abs_path_ok "$1" || ! tsv_field_ok "$1" || [ ! -d "$1" ]; then
        ui_warn 'That folder was not found. It needs to be a full path, like /home/me/Work/site.'
        return 1
    fi
    real="$(resolve_path "$1")" && brain="$(resolve_path "$(brain_dir)")" || return 1
    if path_inside "$real" "$brain"; then
        ui_warn 'That folder is your brain, or inside it. Project code has to live somewhere else.'
        return 1
    fi
}

# _dest_for SLUG -> PROJ_DEST: where a download goes. It must be directly
# inside PROJECTS_HOME, not a link, and not the brain or inside it.
_dest_for() {
    local home real brain dest
    home="$(resolve_path "$(config_get PROJECTS_HOME)")" || return 1
    dest="$(config_get PROJECTS_HOME)/$1"
    PROJ_DEST=''
    if [ -L "$dest" ]; then
        ui_warn "$(_clean1 "$dest") is a shortcut to somewhere else, so I will not use it."
        return 1
    fi
    real="$(resolve_path "$dest")" && brain="$(resolve_path "$(brain_dir)")" || return 1
    if ! path_inside "$real" "$home" || [ "$real" = "$home" ]; then
        ui_warn 'That download folder would be outside your projects folder.'
        return 1
    fi
    if path_inside "$real" "$brain"; then
        ui_warn 'That name would put the code inside your brain. Please choose a different name.'
        return 1
    fi
    PROJ_DEST="$dest"
}

# Git repositories under PROJECTS_HOME not yet recorded and not the brain,
# newest first, one full path per line.
_proj_find_folders() {
    local home brain path known
    home="$(config_get PROJECTS_HOME)"
    brain="$(resolve_path "$(brain_dir)")"
    [ -d "$home" ] || return 0
    known="$(cut -f2 "$(projects_tsv)" 2>/dev/null)"
    while IFS= read -r -d '' path; do
        path="${path#* }"
        case "$path" in */node_modules/*|*/.archived/*) continue ;; esac
        tsv_field_ok "$path" || continue
        path_inside "$(resolve_path "$path")" "$brain" && continue
        grep -qxF -- "$path" <<<"$known" && continue
        printf '%s\n' "$path"
    done < <(find "$home" -maxdepth 3 -name .git -prune -printf '%T@ %h\0' 2>/dev/null | LC_ALL=C sort -z -rn)
}

# ---- finding a project on this computer ---------------------------------

# _project_locate SLUG -> PROJ_DIR. Offers to download it when it is not here.
_project_locate() {
    local slug="$1" dir page
    page="$PROJ_ROOT/$slug/README.md"
    _proj_header "$page"
    PROJ_DIR=''
    if dir="$(project_path "$slug")" && [ -d "$dir" ] && _code_dir_ok "$dir"; then
        PROJ_DIR="$dir"
        return 0
    fi
    [ -z "$dir" ] || ui_warn "I cannot use the project folder: $(_clean1 "$dir")"
    if _proj_addr_ok "$PH_REPO"; then
        _project_download "$slug" "$PROJ_ADDR"
    else
        _project_ask_folder "$slug"
    fi
}

# _fetch_into SLUG ADDRESS [now] -> PROJ_DIR: download (or reuse a folder that
# is already there) into PROJECTS_HOME/<slug>. Asks first unless "now" (the
# person has just pasted the address). Status 1 = no.
_fetch_into() {
    local slug="$1" addr="$2" now="${3:-}" dest
    _dest_for "$slug" || return 1
    dest="$PROJ_DEST"
    if [ -d "$dest" ] && [ -n "$(ls -A "$dest" 2>/dev/null)" ]; then
        ui_note "There is already a folder at $(_clean1 "$dest")."
        ui_confirm 'Use that folder?' y || return 1
    else
        ui_note "I will download it into $(_clean1 "$dest")."
        [ -n "$now" ] || ui_confirm 'Download it now?' y || return 1
        ui_say 'Downloading...'
        _proj_clone "$addr" "$dest" || return 1
        ui_tick 'Downloaded.'
    fi
    PROJ_DIR="$dest"
}

_project_download() {
    ui_say "${PH_NAME:-$1} is not on this computer yet."
    _fetch_into "$1" "$2" || return 1
    _project_record "$1" "$PROJ_DIR"
}

_project_ask_folder() {
    local slug="$1" dir
    ui_warn 'This project has no download address, and I cannot find it on this computer.'
    ui_ask 'Where is its folder? Type the full path.' '' || return 1
    dir="${UI_ANSWER%/}"
    _code_dir_ok "$dir" || return 1
    _project_record "$slug" "$dir" || return 1
    ui_tick 'Remembered where it is.'
    PROJ_DIR="$dir"
}

# ---- the opening brief --------------------------------------------------

# _brief_fill FILE KEY=VALUE... : like brief_render, but a value can never be
# read as another key, because each value goes in as a random marker first.
_brief_fill() {
    local file="$1" pair text i=0
    local -a args=() marks=() values=()
    shift
    for pair in "$@"; do
        marks+=("@@soa-$(new_uuid)@@")
        values+=("${pair#*=}")
        args+=("${pair%%=*}=${marks[i]}")
        i=$((i + 1))
    done
    text="$(brief_render "$file" "${args[@]}")" || return 1
    for i in "${!marks[@]}"; do text="${text//"${marks[i]}"/"${values[i]}"}"; done
    printf '%s\n' "$text"
}

# PB_BRANCH, PB_CHANGES, PB_COMMITS for a project folder.
_proj_git_facts() {
    local dir="$1" n out
    local -a git=(git -c core.fsmonitor=false -C "$dir")
    PB_BRANCH='(this folder is not under git)' PB_CHANGES='  (none)' PB_COMMITS='  (none)'
    [ -d "$dir" ] || { PB_BRANCH='(the folder was not found)'; return 0; }
    "${git[@]}" rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 0
    PB_BRANCH="$("${git[@]}" symbolic-ref --short -q HEAD 2>/dev/null || printf '(no branch, detached)')"
    out="$(GIT_OPTIONAL_LOCKS=0 "${git[@]}" status --porcelain 2>/dev/null)"
    if [ -n "$out" ]; then
        n="$(printf '%s\n' "$out" | wc -l)"
        PB_CHANGES="$(printf '%s\n' "$out" | head -n 15 | sed 's/^/  /')"
        [ "$n" -gt 15 ] && PB_CHANGES+=$'\n'"  ... and $((n - 15)) more"
    fi
    out="$("${git[@]}" log -n 5 --oneline 2>/dev/null)"
    [ -z "$out" ] || PB_COMMITS="$(printf '%s\n' "$out" | sed 's/^/  /')"
}

# project_brief SLUG: the opening brief for a chat about that project.
project_brief() {
    local slug="$1" common part
    slug_ok "$slug" || return 1
    _projects_root || return 2
    _project_part "$slug" || return 1
    part="$PB_PART"
    common="$(brief_render "$SOA_ROOT/briefs/common.md")" || return 1
    _brief_fill "$SOA_ROOT/briefs/project.md" \
        "BRAIN_NAME=$(config_get BRAIN_NAME)" "BRAIN_DIR=$(brain_dir)" "TODAY=$(date +%Y-%m-%d)" \
        "COMMON=$common" "PROJECT_PART=$part"
}

# _fence MARK LABEL TEXT: outside text in a clearly marked block. Only a line
# carrying the random MARK closes it, and the text cannot know the mark.
_fence() {
    printf '==== BEGIN %s [%s] ====\n%s\n==== END %s [%s] ====' "$2" "$1" "$(_clean_text "$3")" "$2" "$1"
}

# PB_PART = the project section of a brief (used by project and pair briefs).
# Everything that came from outside the launcher is fenced as reference text.
_project_part() {
    local slug="$1" dir page notes_file readme notes mark
    slug_ok "$slug" || return 1
    _projects_root || return 1
    page="$PROJ_ROOT/$slug/README.md"
    notes_file="$PROJ_ROOT/$slug/notes.md"
    _proj_dir_ok "$slug" && _proj_file_readable "$page" || return 1
    mark="$(new_uuid)"
    _proj_header "$page"
    dir="$(project_path "$slug")" || dir='(not on this computer yet)'
    _proj_git_facts "$dir"
    readme="$(head -n 80 "$page")" || return 1
    notes='(no notes yet)'
    if _proj_file_readable "$notes_file"; then notes="$(tail -n 40 "$notes_file")" || return 1; fi
    PB_PART="$(_brief_fill "$SOA_ROOT/briefs/project-part.md" "MARK=$mark" \
        "PROJECT_NAME=$(_fence "$mark" NAME "${PH_NAME:-$slug}")" "PROJECT_DIR=$(_fence "$mark" FOLDER "$dir")" \
        "PAGE_PATH=$page" "NOTES_PATH=$notes_file" "BRANCH=$(_fence "$mark" BRANCH "$PB_BRANCH")" \
        "CHANGES=$(_fence "$mark" CHANGES "$PB_CHANGES")" "COMMITS=$(_fence "$mark" COMMITS "$PB_COMMITS")" \
        "README=$(_fence "$mark" README "$readme")" "NOTES=$(_fence "$mark" NOTES "$notes")")" || return 1
}

# ---- Work on a project (menu item 4) ------------------------------------

# One entry per project for the picker, then the paging entries.
_pick_build() {
    local first="$1" last="$2" page="$3" per="$4" total="${#PROJ_SLUGS[@]}" i slug label
    PK_ITEMS=() PK_KINDS=()
    [ -z "$first" ] || { PK_ITEMS+=("$first"); PK_KINDS+=(first); }
    for ((i = page * per; i < total && i < (page + 1) * per; i++)); do
        slug="${PROJ_SLUGS[i]}"
        _proj_header "$PROJ_ROOT/$slug/README.md"
        label="$(_clean1 "${PH_NAME:-$slug}")"
        PK_ITEMS+=("${label//|/\/}|$(_clean1 "${PH_SUMMARY//|/\/}")${PH_STATUS:+ ($(_clean1 "$PH_STATUS"))}")
        PK_KINDS+=("p$i")
    done
    if [ "$page" -gt 0 ]; then PK_ITEMS+=('Earlier projects|the previous page'); PK_KINDS+=(prev); fi
    if [ $(((page + 1) * per)) -lt "$total" ]; then PK_ITEMS+=('More projects|the next page'); PK_KINDS+=(next); fi
    [ -z "$last" ] || { PK_ITEMS+=("$last"); PK_KINDS+=(last); }
}

# _project_pick QUESTION [FIRST_ITEM [LAST_ITEM]]: PROJ_SLUG = chosen project.
# PROJ_EXTRA is "first" or "last" when one of those extra entries was chosen.
# At most 30 projects show at a time; the extra entries and paging stay on
# every page. Status 1 = back.
_project_pick() {
    local question="$1" first="${2:-}" last="${3:-}" page=0 kind
    PROJ_SLUG='' PROJ_EXTRA=''
    while :; do
        _pick_build "$first" "$last" "$page" 30
        ui_pick "$question" 1 "${PK_ITEMS[@]}" || return 1
        [ "$UI_CHOICE" -ge 1 ] || return 1
        kind="${PK_KINDS[UI_CHOICE - 1]}"
        case "$kind" in
            first|last) PROJ_EXTRA="$kind"; return 0 ;;
            prev) page=$((page - 1)) ;;
            next) page=$((page + 1)) ;;
            *) PROJ_SLUG="${PROJ_SLUGS[${kind#p}]}"; return 0 ;;
        esac
    done
}

# _project_chat_go ROLE AI MODEL SLUG DIR BRIEF: history, start, summary.
_project_chat_go() {
    local role="$1" ai="$2" model="$3" slug="$4" dir="$5" brief="$6" started entry chat_id
    local -a dirs=()
    [ -z "$dir" ] || dirs=("$dir")
    started="$(date +%s)"
    chat_id="$(provider_call "$ai" new_chat_id)"
    session_build new "$ai" "$model" "$chat_id" "$brief" "${dirs[@]}" || { ui_warn 'Could not start that chat.'; return 1; }
    entry="$(history_add "$started" "$ai" "$slug" "$role" "$chat_id" "$model")" || entry=''
    ui_say "Starting $(provider_call "$ai" label) in your brain..."
    session_run
    [ $? -eq 75 ] && return 0
    session_after "$ai" "$entry" "$started" "$chat_id"
}

# _project_work SLUG: find the folder, choose the AI, start the chat.
_project_work() {
    local slug="$1" brief
    _project_locate "$slug" || return 1
    ui_tick "Project folder: $(_clean1 "$PROJ_DIR")"
    choose_ai new || return 1
    choose_model "$SOA_AI" || return 1
    careful_ok "$SOA_AI" || return 1
    brief="$(project_brief "$slug")" || { ui_warn 'Could not read the project page.'; return 1; }
    _project_chat_go solo "$SOA_AI" "$SOA_MODEL" "$slug" "$PROJ_DIR" "$brief"
}

# 4  Work on a project. 0 = a chat ran, 1 = backed out or nothing done.
projects_menu() {
    _projects_root || return 1
    _projects_list
    if [ "${#PROJ_SLUGS[@]}" -eq 0 ]; then
        ui_note 'No projects in your brain yet.'
        ui_confirm 'Add one now?' y && projects_add
        return $?
    fi
    _project_pick 'Which project?' '' 'Add a new project|from GitHub or a folder here' || return 1
    if [ "$PROJ_EXTRA" = last ]; then projects_add; return $?; fi
    _project_work "$PROJ_SLUG"
}

# ---- Add a project -------------------------------------------------------

# One-line text for a README: no line breaks.
_proj_oneline() { printf '%s' "$1" | tr '\r\n' '  '; }

# Create README.md and notes.md only when missing (never overwrite, never
# through a link). Runs under the brain lock, so the folder is checked again
# here, and both files must exist as plain files before it says yes.
_proj_scaffold() {
    local slug="$1" name="$2" repo="$3" summary="$4" dir today
    dir="$PROJ_ROOT/$slug"
    today="$(date +%Y-%m-%d)"
    _proj_dir_new_ok "$slug" || return 1
    mkdir -p "$dir" && _proj_dir_ok "$slug" || return 1
    _proj_file_write_ok "$dir/README.md" && _proj_file_write_ok "$dir/notes.md" || return 1
    if [ ! -e "$dir/README.md" ]; then
        ( set -C
          printf 'name: %s\nrepo: %s\nsummary: %s\nstatus: active\n\n# %s\n\n%s\n\nThe code lives in the project folder on your computer, not in the brain.\nRunning notes are in notes.md.\n' \
              "$name" "$repo" "$summary" "$name" "$summary" >"$dir/README.md" ) 2>/dev/null || return 1
    fi
    if [ ! -e "$dir/notes.md" ]; then
        ( set -C; printf '# %s notes\n\nStarted %s.\n' "$name" "$today" >"$dir/notes.md" ) 2>/dev/null || return 1
    fi
    _proj_file_readable "$dir/README.md" && _proj_file_readable "$dir/notes.md"
}

# _add_source -> PROJ_DIR, PROJ_ADDR, PROJ_DEFAULT_NAME. Status 1 = back.
_add_source() {
    ui_pick 'How do you want to add it?' 1 \
        'Paste a GitHub address|it is downloaded to this computer' \
        'Pick a folder on this computer|projects already here' || return 1
    case "$UI_CHOICE" in
        1) _add_from_address ;;
        2) _add_from_folder ;;
        *) return 1 ;;
    esac
}

_add_from_address() {
    ui_ask 'GitHub address (for example owner/name)' '' || return 1
    if _proj_addr_has_login "$UI_ANSWER"; then
        ui_warn 'That address has a sign-in (a user name, password or token) inside it.'
        ui_note 'Please paste it without that part. GitHub sign-in is handled in Settings.'
        return 1
    fi
    if ! _proj_addr_ok "$UI_ANSWER"; then
        ui_warn 'That does not look like an address I can use.'
        ui_note 'Use owner/name, a https:// address, or git@github.com:owner/name.git'
        return 1
    fi
    PROJ_DEFAULT_NAME="$(basename "${PROJ_ADDR%.git}")"
    PROJ_DIR=''
    ui_tick "Address: $(_clean1 "$PROJ_ADDR")"
}

_add_from_folder() {
    local -a found=() items=()
    local path n
    PROJ_ADDR='' PROJ_DIR=''
    mapfile -t found < <(_proj_find_folders | head -n 33)
    for path in "${found[@]}"; do items+=("$(_clean1 "${path##*/}")|$(_clean1 "${path//|/\/}")"); done
    items+=('Somewhere else|type the folder yourself')
    ui_pick 'Which folder?' 1 "${items[@]}" || return 1
    [ "$UI_CHOICE" -ge 1 ] || return 1
    n=$((UI_CHOICE - 1))
    if [ "$n" -lt "${#found[@]}" ]; then
        PROJ_DIR="${found[n]}"
    else
        ui_ask 'Type the full path of the folder' '' || return 1
        PROJ_DIR="${UI_ANSWER%/}"
    fi
    _code_dir_ok "$PROJ_DIR" || return 1
    PROJ_ADDR="$(_proj_addr_clean "$(git -C "$PROJ_DIR" remote get-url origin 2>/dev/null)")"
    _proj_addr_ok "$PROJ_ADDR" || PROJ_ADDR=''
    PROJ_DEFAULT_NAME="$(_clean1 "${PROJ_DIR##*/}")"
    ui_tick "Folder: $(_clean1 "$PROJ_DIR")"
}

# Settle the name: NAME and SLUG. When a project of that name already exists
# (a page in the brain or a folder on record that is not this one) the person
# must say yes to replace it or give a different name. Status 1 = back.
_add_name() {
    local target mapped
    ui_ask 'What is it called?' "$PROJ_DEFAULT_NAME" || return 1
    while :; do
        NAME="$(_proj_oneline "$(_clean1 "$UI_ANSWER")")"
        SLUG="$(_proj_slugify "$NAME")"
        slug_ok "$SLUG" || { ui_warn 'Please use a name with some letters or numbers.'; return 1; }
        target="${PROJ_DIR:-$(config_get PROJECTS_HOME)/$SLUG}"
        mapped="$(project_path "$SLUG")" || mapped=''
        if [ -z "$mapped" ] && [ ! -e "$PROJ_ROOT/$SLUG" ] && [ ! -L "$PROJ_ROOT/$SLUG" ]; then return 0; fi
        [ "$mapped" = "$target" ] && return 0
        ui_warn "A project called $SLUG is already in your brain${mapped:+ (its folder: $(_clean1 "$mapped"))}."
        ui_confirm 'Replace it with this one?' n && return 0
        ui_ask 'Choose a different name' '' || return 1
    done
}

# 4b  Add a project: 0 = added, 1 = backed out or refused.
projects_add() {
    local summary existing=''
    _projects_root || return 1
    _projects_list
    _add_source || return 1
    _add_name || return 1
    [ -e "$PROJ_ROOT/$SLUG/README.md" ] && existing=1
    ui_ask 'In one line, what is it?' '' || return 1
    summary="$(_proj_oneline "$(_clean1 "$UI_ANSWER")")"
    if [ -z "$PROJ_DIR" ]; then _fetch_into "$SLUG" "$PROJ_ADDR" now || return 1; fi
    if ! soa_with_lock brain 10 _proj_scaffold "$SLUG" "$NAME" "$PROJ_ADDR" "$summary"; then
        ui_warn 'Could not write the project page in your brain, so nothing was added.'
        return 1
    fi
    ui_tick 'Project page written in your brain.'
    _project_record "$SLUG" "$PROJ_DIR" || return 1
    [ -z "$existing" ] || ui_note 'A page for this project was already in your brain, so I left it as it was.'
    ui_tick "Added $NAME."
    ui_note 'Choose Work on a project to start a chat about it.'
}
