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
PB_PART='' PB_BRANCH='' PB_CHANGES='' PB_COMMITS=''

PH_NAME='' PH_REPO='' PH_SUMMARY='' PH_STATUS=''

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
        [ -d "$dir" ] && [ ! -L "$dir" ] || continue
        [ -f "$dir/README.md" ] && [ ! -L "$dir/README.md" ] || continue
        PROJ_SLUGS+=("$slug")
    done
}

# PH_* = the header of a project page. Parsed with patterns, never sourced.
_proj_header() {
    local line key value n=0
    PH_NAME='' PH_REPO='' PH_SUMMARY='' PH_STATUS=''
    while IFS= read -r line || [ -n "$line" ]; do
        n=$((n + 1))
        [ "$n" -le 30 ] || break
        line="${line%$'\r'}"
        [ "$line" = '---' ] && continue
        [ -n "$line" ] && [ "${line:0:1}" != '#' ] || break
        [[ "$line" =~ ^([a-z]+):[[:space:]]*(.*)$ ]] || continue
        key="${BASH_REMATCH[1]}"
        value="${BASH_REMATCH[2]%"${BASH_REMATCH[2]##*[![:space:]]}"}"
        case "$key" in
            name) PH_NAME="$value" ;;
            repo) PH_REPO="$value" ;;
            summary) PH_SUMMARY="$value" ;;
            status) PH_STATUS="$value" ;;
        esac
    done <"$1"
}

# ---- where each project lives on this computer (projects.tsv) -----------

# project_path SLUG -> the absolute folder from projects.tsv; status 1 if unknown.
project_path() {
    local file line found=''
    slug_ok "$1" || return 1
    file="$(projects_tsv)"
    [ -f "$file" ] || return 1
    while IFS= read -r line || [ -n "$line" ]; do
        tsv_split "$line"
        [ "${#TSV_FIELDS[@]}" -eq 2 ] && [ "${TSV_FIELDS[0]}" = "$1" ] || continue
        if abs_path_ok "${TSV_FIELDS[1]}"; then found="${TSV_FIELDS[1]}"; fi
    done <"$file"
    [ -n "$found" ] || return 1
    printf '%s\n' "$found"
}

# Rewrite projects.tsv with SLUG pointing at DIR (under the config lock).
_proj_tsv_write() {
    local slug="$1" dir="$2" file tmp line
    file="$(projects_tsv)"
    mkdir -p "$(dirname "$file")" || return 1
    tmp="$(mktemp "$file.XXXXXX")" || return 1
    if [ -f "$file" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            [ "${line%%$'\t'*}" = "$slug" ] && continue
            printf '%s\n' "$line"
        done <"$file" >"$tmp"
    fi
    printf '%s\t%s\n' "$slug" "$dir" >>"$tmp"
    mv -f "$tmp" "$file"
}

# _project_record SLUG DIR: remember where a project lives.
_project_record() {
    if ! slug_ok "$1" || ! tsv_field_ok "$2" || ! abs_path_ok "$2"; then
        ui_warn 'That folder name cannot be saved.'
        return 1
    fi
    soa_with_lock config 10 _proj_tsv_write "$1" "$2" || { ui_warn 'Could not save where the project is.'; return 1; }
}

# ---- addresses and folders ----------------------------------------------

# Small letters, digits and dashes from any text.
_proj_slugify() {
    local s
    s="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9' '-' | tr -s '-')"
    s="${s#-}"
    printf '%s\n' "${s%-}"
}

# PROJ_ADDR = a usable repo address. "owner/name" and "github.com/owner/name"
# are completed. Nothing starting with a dash, nothing with spaces or control
# characters is accepted, so an address can never turn into an option.
_proj_addr_ok() {
    local a="$1"
    PROJ_ADDR=''
    [ -n "$a" ] && [ "${a:0:1}" != '-' ] || return 1
    [[ "$a" =~ [[:space:]] ]] || [[ "$a" =~ [[:cntrl:]] ]] && return 1
    if [[ "$a" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] && [ ! -e "$a" ]; then
        a="https://github.com/${a%.git}.git"
    elif [[ "$a" == github.com/* ]]; then
        a="https://$a"
    fi
    PROJ_ADDR="$a"
}

# _proj_clone ADDRESS DEST: download with git; the address follows `--`.
_proj_clone() {
    local err
    mkdir -p "$(dirname "$2")" || return 1
    if err="$(GIT_TERMINAL_PROMPT=0 git -c protocol.ext.allow=never clone --quiet -- "$1" "$2" 2>&1)"; then
        return 0
    fi
    ui_warn 'That did not download. Check the address, and that you are signed in to GitHub.'
    ui_note "$(printf '%s\n' "$err" | tail -n 1)"
    return 1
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
    if dir="$(project_path "$slug")" && [ -d "$dir" ]; then
        PROJ_DIR="$dir"
        return 0
    fi
    [ -n "$dir" ] && ui_warn "The project folder is not there any more: $dir"
    if _proj_addr_ok "$PH_REPO"; then
        _project_download "$slug" "$PROJ_ADDR"
    else
        _project_ask_folder "$slug"
    fi
}

_project_download() {
    local slug="$1" addr="$2" dest
    dest="$(config_get PROJECTS_HOME)/$slug"
    ui_say "${PH_NAME:-$slug} is not on this computer yet."
    if [ -d "$dest" ] && [ -n "$(ls -A "$dest" 2>/dev/null)" ]; then
        ui_note "There is already a folder at $dest."
        ui_confirm 'Use that folder?' y || return 1
    else
        ui_note "I can download it into $dest."
        ui_confirm 'Download it now?' y || return 1
        ui_say 'Downloading...'
        _proj_clone "$addr" "$dest" || return 1
        ui_tick 'Downloaded.'
    fi
    _project_record "$slug" "$dest" || return 1
    PROJ_DIR="$dest"
}

_project_ask_folder() {
    local slug="$1" dir
    ui_warn 'This project has no download address, and I cannot find it on this computer.'
    ui_ask 'Where is its folder? Type the full path.' '' || return 1
    dir="${UI_ANSWER%/}"
    if ! abs_path_ok "$dir" || ! tsv_field_ok "$dir" || [ ! -d "$dir" ]; then
        ui_warn 'That folder was not found. It needs to be a full path, like /home/me/Work/site.'
        return 1
    fi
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
    [ -f "$PROJ_ROOT/$slug/README.md" ] || return 1
    _project_part "$slug" || return 1
    part="$PB_PART"
    common="$(brief_render "$SOA_ROOT/briefs/common.md")" || return 1
    _brief_fill "$SOA_ROOT/briefs/project.md" \
        "BRAIN_NAME=$(config_get BRAIN_NAME)" "BRAIN_DIR=$(brain_dir)" "TODAY=$(date +%Y-%m-%d)" \
        "COMMON=$common" "PROJECT_PART=$part"
}

# PB_PART = the project section of a brief (used by project and pair briefs).
_project_part() {
    local slug="$1" dir page notes_file readme notes name
    page="$PROJ_ROOT/$slug/README.md"
    notes_file="$PROJ_ROOT/$slug/notes.md"
    _proj_header "$page"
    name="${PH_NAME:-$slug}"
    dir="$(project_path "$slug")" || dir='(not on this computer yet)'
    _proj_git_facts "$dir"
    readme="$(head -n 80 "$page")"
    notes='(no notes yet)'
    if [ -f "$notes_file" ] && [ ! -L "$notes_file" ]; then notes="$(tail -n 40 "$notes_file")"; fi
    PB_PART="$(_brief_fill "$SOA_ROOT/briefs/project-part.md" "PROJECT_NAME=$name" "PROJECT_DIR=$dir" \
        "PAGE_PATH=$page" "NOTES_PATH=$notes_file" "BRANCH=$PB_BRANCH" "CHANGES=$PB_CHANGES" \
        "COMMITS=$PB_COMMITS" "README=$readme" "NOTES=$notes")" || return 1
}

# ---- Work on a project (menu item 4) ------------------------------------

# _project_pick QUESTION [FIRST_ITEM [LAST_ITEM]]: PROJ_SLUG = chosen project.
# PROJ_EXTRA is "first" or "last" when one of those extra entries was chosen.
# Status 1 = back.
_project_pick() {
    local question="$1" first="${2:-}" last="${3:-}" slug i label
    local -a items=()
    PROJ_SLUG='' PROJ_EXTRA=''
    [ -z "$first" ] || items+=("$first")
    for slug in "${PROJ_SLUGS[@]}"; do
        _proj_header "$PROJ_ROOT/$slug/README.md"
        label="${PH_NAME:-$slug}"
        items+=("${label//|/\/}|${PH_SUMMARY//|/\/}${PH_STATUS:+ ($PH_STATUS)}")
    done
    [ -z "$last" ] || items+=("$last")
    ui_pick "$question" 1 "${items[@]}" || return 1
    [ "$UI_CHOICE" -ge 1 ] || return 1
    i=$((UI_CHOICE - 1))
    if [ -n "$first" ]; then
        [ "$i" -eq 0 ] && { PROJ_EXTRA=first; return 0; }
        i=$((i - 1))
    fi
    if [ "$i" -ge "${#PROJ_SLUGS[@]}" ]; then PROJ_EXTRA=last; return 0; fi
    PROJ_SLUG="${PROJ_SLUGS[i]}"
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
    ui_tick "Project folder: $PROJ_DIR"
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

# Create README.md and notes.md only when missing (never overwrite).
_proj_scaffold() {
    local slug="$1" name="$2" repo="$3" summary="$4" dir today
    dir="$PROJ_ROOT/$slug"
    today="$(date +%Y-%m-%d)"
    mkdir -p "$dir" || return 1
    if [ ! -e "$dir/README.md" ]; then
        ( set -C
          printf 'name: %s\nrepo: %s\nsummary: %s\nstatus: active\n\n# %s\n\n%s\n\nThe code lives in the project folder on your computer, not in the brain.\nRunning notes are in notes.md.\n' \
              "$name" "$repo" "$summary" "$name" "$summary" >"$dir/README.md" ) 2>/dev/null
    fi
    if [ ! -e "$dir/notes.md" ]; then
        ( set -C; printf '# %s notes\n\nStarted %s.\n' "$name" "$today" >"$dir/notes.md" ) 2>/dev/null
    fi
    return 0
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
    _proj_addr_ok "$UI_ANSWER" || { ui_warn 'That does not look like an address I can use.'; return 1; }
    PROJ_DEFAULT_NAME="$(basename "${PROJ_ADDR%.git}")"
    PROJ_DIR=''
    ui_tick "Address: $PROJ_ADDR"
}

_add_from_folder() {
    local -a found=() items=()
    local path n
    PROJ_ADDR='' PROJ_DIR=''
    mapfile -t found < <(_proj_find_folders | head -n 33)
    for path in "${found[@]}"; do items+=("${path##*/}|${path//|/\/}"); done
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
    if ! abs_path_ok "$PROJ_DIR" || ! tsv_field_ok "$PROJ_DIR" || [ ! -d "$PROJ_DIR" ]; then
        ui_warn 'That folder was not found. It needs to be a full path.'
        return 1
    fi
    PROJ_ADDR="$(git -C "$PROJ_DIR" remote get-url origin 2>/dev/null)" || PROJ_ADDR=''
    _proj_addr_ok "$PROJ_ADDR" || PROJ_ADDR=''
    PROJ_DEFAULT_NAME="${PROJ_DIR##*/}"
    ui_tick "Folder: $PROJ_DIR"
}

# 4b  Add a project: 0 = added, 1 = backed out or refused.
projects_add() {
    local name slug summary dest existing=''
    _projects_root || return 1
    _projects_list
    _add_source || return 1
    ui_ask 'What is it called?' "$PROJ_DEFAULT_NAME" || return 1
    name="$(_proj_oneline "$UI_ANSWER")"
    slug="$(_proj_slugify "$name")"
    slug_ok "$slug" || { ui_warn 'Please use a name with some letters or numbers.'; return 1; }
    [ -e "$PROJ_ROOT/$slug/README.md" ] && existing=1
    ui_ask 'In one line, what is it?' '' || return 1
    summary="$(_proj_oneline "$UI_ANSWER")"
    if [ -z "$PROJ_DIR" ]; then
        _add_download "$slug" || return 1
    fi
    soa_with_lock brain 10 _proj_scaffold "$slug" "$name" "$PROJ_ADDR" "$summary" || { ui_warn 'Could not write the project page.'; return 1; }
    _project_record "$slug" "$PROJ_DIR" || return 1
    [ -z "$existing" ] || ui_note 'A page for this project was already in your brain, so I left it as it was.'
    ui_tick "Added $name."
    ui_note 'Choose Work on a project to start a chat about it.'
}

# Download the pasted address into PROJECTS_HOME/<slug>; sets PROJ_DIR.
_add_download() {
    local slug="$1" dest
    dest="$(config_get PROJECTS_HOME)/$slug"
    if [ -d "$dest" ] && [ -n "$(ls -A "$dest" 2>/dev/null)" ]; then
        ui_note "There is already a folder at $dest."
        ui_confirm 'Use that folder?' y || return 1
    else
        ui_say "Downloading into $dest ..."
        _proj_clone "$PROJ_ADDR" "$dest" || return 1
        ui_tick 'Downloaded.'
    fi
    PROJ_DIR="$dest"
}
