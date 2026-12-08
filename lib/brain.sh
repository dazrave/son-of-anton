#!/usr/bin/env bash
# The brain: brain.conf, starter folders, the launch-time update and
# "Save my notes now". Linking and making a brain is in setup-github.sh.
#
# Rules this file keeps:
#  - every change is made while holding the `brain` lock
#  - nothing here ever throws work away: no hard reset, no shelving of
#    changes, no deleting of untracked files, no forced send
#  - paths come only from brain_conf_get (checked), never from raw text
#  - git is always given paths as separate arguments after `--`, with
#    --literal-pathspecs, so spaces, quotes and backslashes are safe

SOA_BRAIN_KEYS=(NOTES_DIR TOPICS_DIR INCIDENTS_DIR DEVICES_DIR PROJECTS_DIR MEMORY_DIR)

_brain_default_rel() {
    case "$1" in
        NOTES_DIR) printf 'notes/daily\n' ;;
        TOPICS_DIR) printf 'notes/topics\n' ;;
        INCIDENTS_DIR) printf 'notes/incidents\n' ;;
        DEVICES_DIR) printf 'devices\n' ;;
        PROJECTS_DIR) printf 'projects\n' ;;
        MEMORY_DIR) printf 'memory\n' ;;
        MESSAGES_DIR) printf 'messages\n' ;;
        SKILLS_DIR) printf 'skills\n' ;;
        *) return 1 ;;
    esac
}

# Raw KEY=value from brain.conf (parsed, never sourced). First match wins.
_brain_conf_raw() {
    local key="$1" file line
    file="$(brain_dir)/brain.conf"
    [ -f "$file" ] || return 1
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        case "$line" in '#'*|'') continue ;; esac
        if [ "${line%%=*}" = "$key" ] && [[ "$line" == *=* ]]; then
            printf '%s\n' "${line#*=}"
            return 0
        fi
    done <"$file"
    return 1
}

# brain_conf_get KEY -> absolute folder. Status 1 = unknown key, 2 = no safe
# folder (the caller must then refuse to write).
brain_conf_get() {
    local key="$1" rel val
    # skills is a fixed folder, not a setting: brain.conf is never read for it.
    if [ "$key" = SKILLS_DIR ]; then brain_subdir_check skills; return $?; fi
    rel="$(_brain_default_rel "$key")" || return 1
    if val="$(_brain_conf_raw "$key")"; then
        val="${val%"${val##*[!/]}"}"
        if [ -n "$val" ] && brain_subdir_check "$val"; then return 0; fi
    fi
    brain_subdir_check "$rel"
}

# ---- starter files and folders ------------------------------------------

_brain_template_dir() { printf '%s\n' "${SOA_BRAIN_TEMPLATE:-$SOA_ROOT/template/brain}"; }

# May the launcher write brain/REL? Not if it leads outside the brain.
_brain_dest_safe() {
    local root target
    _normal_rel_ok "$1" || return 1
    root="$(resolve_path "$(brain_dir)")" || return 1
    target="$(resolve_path "$(brain_dir)/$1")" || return 1
    path_inside "$target" "$root" && [ "$target" != "$root" ]
}

# Copy SRC to DEST only if DEST does not exist (noclobber gives an atomic
# "create new" and refuses to follow a link).
_brain_copy_new() { ( set -o noclobber; cat -- "$1" >"$2" ) 2>/dev/null; }

# Adds the template files that are missing; never overwrites. Counts in
# BRAIN_ADDED and BRAIN_SKIPPED. Call under the brain lock.
brain_scaffold() {
    local tdir src rel dest
    tdir="$(_brain_template_dir)"
    BRAIN_ADDED=0
    BRAIN_SKIPPED=0
    BRAIN_CREATED=()
    [ -d "$tdir" ] || return 1
    while IFS= read -r -d '' src; do
        rel="${src#"$tdir"/}"
        dest="$(brain_dir)/$rel"
        if [ -e "$dest" ] || [ -L "$dest" ]; then continue; fi
        if ! _brain_dest_safe "$rel"; then BRAIN_SKIPPED=$((BRAIN_SKIPPED + 1)); continue; fi
        if mkdir -p -- "$(dirname "$dest")" && _brain_copy_new "$src" "$dest"; then
            BRAIN_ADDED=$((BRAIN_ADDED + 1))
            BRAIN_CREATED+=("$rel")
        else
            BRAIN_SKIPPED=$((BRAIN_SKIPPED + 1))
        fi
    done < <(find "$tdir" -type f -print0 | sort -z)
    return 0
}

brain_scaffold_locked() {
    soa_with_lock brain 10 brain_scaffold
    local rc=$?
    [ "$rc" -eq 75 ] && ui_warn 'Your brain is busy right now. Please try again in a moment.'
    return "$rc"
}

# BRAIN_MISSING = folders that do not exist yet, BRAIN_UNSAFE = keys whose
# folder is not safe to use.
_brain_find_missing() {
    local key dir rc
    BRAIN_MISSING=()
    BRAIN_UNSAFE=()
    for key in "${SOA_BRAIN_KEYS[@]}"; do
        dir="$(brain_conf_get "$key")"
        rc=$?
        if [ "$rc" -eq 2 ]; then BRAIN_UNSAFE+=("$key"); continue; fi
        [ -d "$dir" ] || BRAIN_MISSING+=("$dir")
    done
}

# Make the missing folders (with the starter README when it is a standard
# one). Under the brain lock.
_brain_make_folders() {
    local root dir rel tdir i
    root="$(resolve_path "$(brain_dir)")" || return 1
    tdir="$(_brain_template_dir)"
    _brain_find_missing
    BRAIN_ADDED=0
    BRAIN_FAILED=0
    for ((i = 0; i < ${#BRAIN_MISSING[@]}; i++)); do
        dir="${BRAIN_MISSING[i]}"
        rel="${dir#"$root"/}"
        mkdir -p -- "$dir" 2>/dev/null || { ui_warn "I could not make the folder $rel."; BRAIN_FAILED=$((BRAIN_FAILED + 1)); continue; }
        BRAIN_ADDED=$((BRAIN_ADDED + 1))
        [ -f "$tdir/$rel/README.md" ] && _brain_copy_new "$tdir/$rel/README.md" "$dir/README.md"
    done
    [ "$BRAIN_FAILED" -eq 0 ]
}

# Brings this brain up to date with the online copy before the offer, so a
# starter file another computer already sent is not made twice. Quiet when
# there is nothing to do or GitHub cannot be reached. Always returns 0.
_brain_sync_locked() {
    local dir="$1" branch
    git -C "$dir" rev-parse --verify -q HEAD >/dev/null 2>&1 || return 0
    branch="$(git -C "$dir" symbolic-ref -q --short HEAD 2>/dev/null)" || return 0
    git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1 || return 0
    _brain_fetch "$dir" "$branch"
    _brain_midway "$dir" && return 0
    _brain_try_pull "$dir" >/dev/null || true
    return 0
}
_brain_sync_for_offer() {
    local dir
    dir="$(brain_dir)"
    _brain_is_repo "$dir" || return 0
    soa_with_lock brain 3 _brain_sync_locked "$dir"
    return 0
}

# The only files the offer may add: the skill pages, the four wrappers and the
# top-level rule files. Never notes folders or their READMEs.
_brain_offer_listed() {
    case "$1" in
        skills/*|.claude/*|.agents/*|.grok/*|.gemini/*) return 0 ;;
        AGENTS.md|CLAUDE.md|GEMINI.md|README.md) return 0 ;;
    esac
    return 1
}

# BRAIN_MISSING_FILES = listed template files this brain lacks. A file that is
# already in this brain's history or in the online copy as last fetched is
# skipped (it only needs fetching, and adding it here would block that).
_brain_find_missing_files() {
    local tdir src rel dest dir repo=0
    tdir="$(_brain_template_dir)"
    dir="$(brain_dir)"
    BRAIN_MISSING_FILES=()
    [ -d "$tdir" ] || return 0
    _brain_is_repo "$dir" && repo=1
    while IFS= read -r -d '' src; do
        rel="${src#"$tdir"/}"
        _brain_offer_listed "$rel" || continue
        dest="$dir/$rel"
        { [ -e "$dest" ] || [ -L "$dest" ]; } && continue
        _brain_dest_safe "$rel" || continue
        if [ "$repo" -eq 1 ]; then
            git -C "$dir" --literal-pathspecs cat-file -e "HEAD:$rel" 2>/dev/null && continue
            git -C "$dir" --literal-pathspecs cat-file -e "@{u}:$rel" 2>/dev/null && continue
        fi
        BRAIN_MISSING_FILES+=("$rel")
    done < <(find "$tdir" -type f -print0 | sort -z)
}

# Under the brain lock: makes the missing folders, then adds the listed files.
# Never overwrites. BRAIN_ADDED_FILES = what was added, BRAIN_FAILED = misses.
_brain_apply_offer() {
    local rel src tdir folders_added=0
    tdir="$(_brain_template_dir)"
    BRAIN_ADDED_FILES=()
    BRAIN_FAILED=0
    BRAIN_FAILED_FOLDERS=0
    if [ "${#BRAIN_MISSING[@]}" -gt 0 ]; then
        _brain_make_folders >/dev/null 2>&1
        folders_added="$BRAIN_ADDED"
        BRAIN_FAILED_FOLDERS="$BRAIN_FAILED"
    fi
    BRAIN_FAILED="$BRAIN_FAILED_FOLDERS"
    BRAIN_FOLDERS_ADDED="$folders_added"
    for rel in "${BRAIN_MISSING_FILES[@]}"; do
        src="$tdir/$rel"
        if _brain_dest_safe "$rel" && mkdir -p -- "$(dirname "$(brain_dir)/$rel")" 2>/dev/null \
            && _brain_copy_new "$src" "$(brain_dir)/$rel"; then
            BRAIN_ADDED_FILES+=("$rel")
        else
            BRAIN_FAILED=$((BRAIN_FAILED + 1))
        fi
    done
    return 0
}

# One plain line saying where the new files are and what saving will pick up.
_brain_say_new_files() {
    local rel kept=() other=()
    for rel in "${BRAIN_ADDED_FILES[@]}"; do
        case "$rel" in skills/*) kept+=("$rel") ;; *) other+=("$rel") ;; esac
    done
    [ "${#BRAIN_ADDED_FILES[@]}" -gt 0 ] || return 0
    if [ "${#other[@]}" -eq 0 ]; then
        ui_note 'The new files are on this computer. Save my notes now will pick them up.'
    elif [ "${#kept[@]}" -eq 0 ]; then
        ui_note 'The new files are on this computer only. Save my notes now will not pick them up yet.'
    else
        ui_note 'The new files are on this computer. Save my notes now will pick up the ones in skills, but not the others yet.'
    fi
}

# Lists missing folders and starter files together, adds them after one yes.
# A no is remembered for this run. 0 = done or declined, 1 = could not add.
brain_check_folders() {
    local root dir i key rc offer_key
    dir="$(brain_dir)"
    root="$(resolve_path "$dir")" || return 1
    _brain_sync_for_offer
    _brain_find_missing
    for key in "${BRAIN_UNSAFE[@]}"; do
        ui_warn "The $(_brain_default_rel "$key") folder points outside your brain, so I will leave it alone."
    done
    _brain_find_missing_files
    if [ "${#BRAIN_MISSING[@]}" -eq 0 ] && [ "${#BRAIN_MISSING_FILES[@]}" -eq 0 ]; then
        [ "${#BRAIN_UNSAFE[@]}" -eq 0 ] && ui_tick 'All the usual brain folders are there.'
        _brain_note_agents_skills
        return 0
    fi
    offer_key="$root|${BRAIN_MISSING[*]}|${BRAIN_MISSING_FILES[*]}"
    if [ "${BRAIN_OFFER_DECLINED:-}" = "$offer_key" ]; then _brain_note_agents_skills; return 0; fi
    if [ "${#BRAIN_MISSING[@]}" -gt 0 ] && [ "${#BRAIN_MISSING_FILES[@]}" -gt 0 ]; then
        ui_say 'Your brain is missing these folders and starter files:'
    elif [ "${#BRAIN_MISSING[@]}" -gt 0 ]; then
        ui_say 'Your brain is missing these folders:'
    else
        ui_say 'Your brain is missing these starter files:'
    fi
    for ((i = 0; i < ${#BRAIN_MISSING[@]}; i++)); do ui_note "  ${BRAIN_MISSING[i]#"$root"/}"; done
    for ((i = 0; i < ${#BRAIN_MISSING_FILES[@]}; i++)); do ui_note "  ${BRAIN_MISSING_FILES[i]}"; done
    if ! ui_confirm 'Add them now? Nothing that exists will be changed.' y; then
        BRAIN_OFFER_DECLINED="$offer_key"
        _brain_note_agents_skills
        return 0
    fi
    soa_with_lock brain 10 _brain_apply_offer
    rc=$?
    if [ "$rc" -eq 75 ]; then
        ui_warn 'Your brain is busy right now. Please try again in a moment.'
        return 1
    fi
    if [ "$BRAIN_FAILED" -gt 0 ]; then
        ui_warn 'I could not add everything. Check that your brain folder can be written to.'
    fi
    if [ $((BRAIN_FOLDERS_ADDED + ${#BRAIN_ADDED_FILES[@]})) -gt 0 ]; then
        ui_tick "Added $((BRAIN_FOLDERS_ADDED + ${#BRAIN_ADDED_FILES[@]})) item(s)."
        _brain_say_new_files
    fi
    _brain_note_agents_skills
    [ "$BRAIN_FAILED" -eq 0 ]
}

# Reads only. If AGENTS.md exists and never mentions the skills folder, says
# what line to add. The file is never changed. Once per call.
_brain_note_agents_skills() {
    local agents
    agents="$(brain_dir)/AGENTS.md"
    [ -f "$agents" ] && [ ! -L "$agents" ] || return 0
    [ -f "$(brain_dir)/skills/grill-me.md" ] || return 0
    grep -qF 'skills/' -- "$agents" 2>/dev/null && return 0
    ui_say 'Your AGENTS.md has no line about skills, so saying "grill me" will not work in plain words yet.'
    ui_note 'I have not changed your file. To switch it on, add this line to AGENTS.md yourself, or ask your AI to:'
    ui_note "  When the person says \"grill me\" or types /grill-me (in Codex, \$grill-me), follow \`skills/grill-me.md\`."
    return 0
}

# ---- git helpers ----------------------------------------------------------

# Is DIR the top folder of its own git repository?
_brain_is_repo() {
    local top
    top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 1
    [ "$(resolve_path "$top")" = "$(resolve_path "$1")" ]
}

# True while a merge, rebase or similar is half finished.
_brain_midway() {
    local p x
    for p in MERGE_HEAD rebase-merge rebase-apply CHERRY_PICK_HEAD REVERT_HEAD; do
        x="$(git -C "$1" rev-parse --git-path "$p" 2>/dev/null)"
        case "$x" in /*) ;; *) x="$1/$x" ;; esac
        [ -e "$x" ] && return 0
    done
    return 1
}

# BRAIN_NOTE_RELS = note folders relative to the brain top; BRAIN_UNSAFE = keys
# whose folder is not safe.
_brain_note_rels() {
    local root key abs rc
    BRAIN_NOTE_RELS=()
    BRAIN_UNSAFE=()
    root="$(resolve_path "$1")" || return 1
    for key in "${SOA_BRAIN_KEYS[@]}" SKILLS_DIR; do
        abs="$(brain_conf_get "$key")"
        rc=$?
        if [ "$rc" -eq 2 ]; then BRAIN_UNSAFE+=("$key"); continue; fi
        BRAIN_NOTE_RELS+=("${abs#"$root"/}")
    done
}

_brain_in_notes() {
    local p="$1" i rel
    for ((i = 0; i < ${#BRAIN_NOTE_RELS[@]}; i++)); do
        rel="${BRAIN_NOTE_RELS[i]}"
        [ "$p" = "$rel" ] && return 0
        case "$p" in "$rel"/*) return 0 ;; esac
    done
    return 1
}

# BRAIN_CHANGED = changed or new files inside the note folders.
_brain_changed_paths() {
    local rec
    BRAIN_CHANGED=()
    _brain_note_rels "$1" || return 0
    [ "${#BRAIN_NOTE_RELS[@]}" -gt 0 ] || return 0
    # --no-renames: a move shows as its two halves, and both are kept.
    while IFS= read -r -d '' rec; do
        BRAIN_CHANGED+=("${rec:3}")
    done < <(git -C "$1" --literal-pathspecs status --porcelain=v1 -z --no-renames --untracked-files=all -- "${BRAIN_NOTE_RELS[@]}" 2>/dev/null)
}

# Text safe to show: control characters become "?".
_brain_show() { printf '%s' "${1//[[:cntrl:]]/?}"; }

# ---- launch update ---------------------------------------------------------

_brain_fetch() {
    local dir="$1" branch="$2" remote
    remote="$(git -C "$dir" config "branch.$branch.remote" 2>/dev/null)"
    [ -n "$remote" ] && [ "$remote" != . ] || return 0
    run_limited "${SOA_NET_TIMEOUT:-20}" env GIT_TERMINAL_PROMPT=0 git -C "$dir" fetch --quiet -- "$remote" >/dev/null 2>&1
    return 0
}

# Fast-forward when nothing could be lost. 1 = a warning was already shown.
_brain_try_pull() {
    local dir="$1" behind
    behind="$(git -C "$dir" rev-list --count 'HEAD..@{u}' 2>/dev/null)" || return 0
    [ "${behind:-0}" -gt 0 ] || return 0
    if ai_active_in "$dir"; then
        ui_warn 'An AI is working in your brain, so I have not downloaded the latest notes yet.'
        return 1
    fi
    if git -C "$dir" merge --ff-only --no-overwrite-ignore --quiet '@{u}' >/dev/null 2>&1; then
        ui_tick "Brain brought up to date ($behind new update(s) from GitHub)."
        return 0
    fi
    ui_warn 'GitHub has newer notes, but I could not add them safely. Your files are untouched. Ask your AI to help.'
    return 1
}

_brain_report() {
    local dir="$1" behind ahead unsaved
    behind="$(git -C "$dir" rev-list --count 'HEAD..@{u}' 2>/dev/null)" || behind=0
    ahead="$(git -C "$dir" rev-list --count '@{u}..HEAD' 2>/dev/null)" || ahead=0
    [ "${behind:-0}" -gt 0 ] && [ -z "${BRAIN_WARNED:-}" ] && ui_warn "Your brain is $behind update(s) behind GitHub."
    _brain_plan_files "$dir"
    unsaved="${#BRAIN_SAVE_FILES[@]}"
    [ "$unsaved" -gt 0 ] && ui_warn "$unsaved note file(s) have not been saved yet. Use Settings, then Save my notes now."
    [ "${ahead:-0}" -gt 0 ] && ui_warn "$ahead saved update(s) have not been sent to GitHub yet."
    return 0
}

_brain_update_locked() {
    local dir="$1" branch
    BRAIN_WARNED=''
    git -C "$dir" rev-parse --verify -q HEAD >/dev/null 2>&1 || return 0
    branch="$(git -C "$dir" symbolic-ref -q --short HEAD 2>/dev/null)" || return 0
    git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1 || return 0
    _brain_fetch "$dir" "$branch"
    if _brain_midway "$dir"; then
        ui_warn 'An update to your brain was never finished. Nothing was downloaded. Ask your AI to help finish it.'
        BRAIN_WARNED=1
    else
        _brain_try_pull "$dir" || BRAIN_WARNED=1
    fi
    _brain_report "$dir"
    return 0
}

# Always returns 0 and prints only warnings. Never saves anything itself.
brain_update_at_launch() {
    local dir
    dir="$(brain_dir)"
    [ -d "$dir" ] || return 0
    _brain_is_repo "$dir" || return 0
    soa_with_lock brain 3 _brain_update_locked "$dir"
    return 0
}


# ---- private-looking text ---------------------------------------------------

_BRAIN_SECRET_1='(password|passwd|secret|api[_-]?key|access[_-]?key|token|bearer)[[:space:]]*[:=][[:space:]]*[^[:space:]]{4,}'
_BRAIN_SECRET_2='sk-[A-Za-z0-9]{16,}|ghp_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{12,}|eyJ[A-Za-z0-9_-]{20,}|BEGIN [A-Z ]*PRIVATE KEY'
# shellcheck disable=SC2016
_BRAIN_RE_VAR='^\$(\{[^}]*\}|[A-Za-z_][A-Za-z0-9_]*)$'

# Is the whole value V a placeholder? REST = the text after it on the line;
# QUOTED = 1 when V was a complete quoted value (its spaces are part of it).
# Only a value that IS a placeholder is exempt; a placeholder word inside a
# longer value is not.
_brain_whole_placeholder() {
    local v="$1" rest="$2" quoted="$3" full after
    [ "$quoted" = 1 ] || v="${v%[\"\',;.]}"
    [[ "$v" =~ $_BRAIN_RE_VAR ]] && return 0
    [[ "$v" =~ ^[xX*]+$ ]] && return 0
    [[ "$v" =~ ^YOUR_[A-Z0-9_]*$ ]] && return 0
    case "${v,,}" in changeme|redacted|todo) return 0 ;; esac
    # shellcheck disable=SC2088
    case "$v" in /*|./*|../*|'~/'*) [[ "$v" != *[[:space:]]* ]] && return 0 ;; esac
    full="$v"
    [ "$quoted" = 1 ] || full="$v$rest"
    case "$v" in
        '<'*) case "$full" in *'>'*) after="${full#*>}"; [[ "$after" =~ ^[[:space:]]*[,\;.]?[[:space:]]*$ ]] && return 0 ;; esac ;;
        '{{'*) case "$full" in *'}}'*) after="${full#*'}}'}"; [[ "$after" =~ ^[[:space:]]*[,\;.]?[[:space:]]*$ ]] && return 0 ;; esac ;;
    esac
    return 1
}

# A key-shaped token whose body is only x's is a dummy.
_brain_dummy_token() {
    local b
    case "$1" in
        sk-*) b="${1#sk-}" ;; ghp_*) b="${1#ghp_}" ;; AKIA*) b="${1#AKIA}" ;; eyJ*) b="${1#eyJ}" ;;
        *) return 1 ;;
    esac
    [[ "$b" =~ ^[xX*]+$ ]]
}

# The value after a key, read whole: a quoted value runs to its closing quote.
# Sets BRAIN_VAL, BRAIN_VAL_REST and BRAIN_VAL_QUOTED, and BRAIN_VAL_END (where
# reading goes on). Status 1 = could not be read cleanly (an open quote).
_brain_read_value() {
    local line="$1" at="$2" q inner
    BRAIN_VAL_QUOTED=0
    q="${line:at:1}"
    if [ "$q" = '"' ] || [ "$q" = "'" ]; then
        inner="${line:at+1}"
        case "$inner" in *"$q"*) ;; *) return 1 ;; esac
        BRAIN_VAL="${inner%%"$q"*}"
        BRAIN_VAL_END=$((at + 1 + ${#BRAIN_VAL} + 1))
        BRAIN_VAL_QUOTED=1
    else
        BRAIN_VAL="${line:at}"
        BRAIN_VAL="${BRAIN_VAL%%[[:space:]]*}"
        BRAIN_VAL_END=$((at + ${#BRAIN_VAL}))
    fi
    BRAIN_VAL_REST="${line:BRAIN_VAL_END}"
}

# Does LINE hold a "password: value" style secret? (key words matched without
# regard to case; the value is looked at as typed). A value that cannot be
# read cleanly counts as a possible password.
_brain_line_secret_kv() {
    local line="$1" low rest m start off=0 val at
    low="${line,,}"
    [ "${#low}" -eq "${#line}" ] || line="$low"
    while [[ "${low:off}" =~ $_BRAIN_SECRET_1 ]]; do
        m="${BASH_REMATCH[0]}"
        rest="${low:off}"
        rest="${rest%%"$m"*}"
        start=$((off + ${#rest}))
        m="${line:start:${#m}}"
        val="${m#*[:=]}"
        val="${val#"${val%%[![:space:]]*}"}"
        at=$((start + ${#m} - ${#val}))
        _brain_read_value "$line" "$at" || return 0
        off="$BRAIN_VAL_END"
        _brain_whole_placeholder "$BRAIN_VAL" "$BRAIN_VAL_REST" "$BRAIN_VAL_QUOTED" || return 0
    done
    return 1
}

_brain_line_secret_token() {
    local rest="$1" m
    while [[ "$rest" =~ $_BRAIN_SECRET_2 ]]; do
        m="${BASH_REMATCH[0]}"
        _brain_dummy_token "$m" || return 0
        rest="${rest#*"$m"}"
    done
    return 1
}

# Reads text on standard input. 0 = something private-looking was found.
_brain_stream_secret() {
    local line
    while IFS= read -r line || [ -n "$line" ]; do
        _brain_line_secret_kv "$line" && return 0
        _brain_line_secret_token "$line" && return 0
    done < <(grep -aEi -e "$_BRAIN_SECRET_1|$_BRAIN_SECRET_2")
    return 1
}

_BRAIN_MAX_CHECK=2097152

# A file too big to check counts as private-looking (it is left out).
_brain_looks_secret() {
    [ "$(wc -c <"$1" 2>/dev/null || echo 0)" -le "$_BRAIN_MAX_CHECK" ] || return 0
    _brain_stream_secret <"$1"
}

_brain_secret_name() {
    local b="${1##*/}"
    b="${b,,}"
    case "$b" in .env*|*.pem|*.key|id_rsa*|*credentials*) return 0 ;; esac
    return 1
}

# ---- Save my notes now ---------------------------------------------------

# BRAIN_SAVE_FILES = what will be saved; BRAIN_LEFT_OUT = private-looking files.
_brain_plan_files() {
    local dir="$1" i p
    BRAIN_SAVE_FILES=()
    BRAIN_LEFT_OUT=()
    _brain_changed_paths "$dir"
    for ((i = 0; i < ${#BRAIN_CHANGED[@]}; i++)); do
        p="${BRAIN_CHANGED[i]}"
        git -C "$dir" check-ignore -q --no-index -- "$p" 2>/dev/null && continue
        if _brain_secret_name "$p" || { [ -f "$dir/$p" ] && _brain_looks_secret "$dir/$p"; }; then
            BRAIN_LEFT_OUT+=("$p")
        else
            BRAIN_SAVE_FILES+=("$p")
        fi
    done
}

# BRAIN_PLAN_SIG = each file to save with a fingerprint of its content, so
# "what was approved" can be compared with "what is there now".
_brain_plan_sig() {
    local dir="$1" i p h
    BRAIN_PLAN_SIG=''
    for ((i = 0; i < ${#BRAIN_SAVE_FILES[@]}; i++)); do
        p="${BRAIN_SAVE_FILES[i]}"
        if [ -L "$dir/$p" ]; then h="link:$(readlink "$dir/$p")"
        elif [ -f "$dir/$p" ]; then h="$(git -C "$dir" hash-object --no-filters -- "$p" 2>/dev/null)"
        else h=gone; fi
        BRAIN_PLAN_SIG+="$p"$'\t'"$h"$'\n'
    done
}

# BRAIN_STAGED_OUT = staged changes outside the note folders.
_brain_staged_outside() {
    local p
    BRAIN_STAGED_OUT=()
    while IFS= read -r -d '' p; do
        _brain_in_notes "$p" || BRAIN_STAGED_OUT+=("$p")
    done < <(git -C "$1" diff --cached --name-only --no-renames -z 2>/dev/null)
    [ "${#BRAIN_STAGED_OUT[@]}" -gt 0 ]
}

_brain_refuse_staged() {
    local i
    ui_warn 'Some other changes are already lined up to be saved, outside your notes.'
    ui_note 'I will not mix them in, and I have not touched them:'
    for ((i = 0; i < ${#BRAIN_STAGED_OUT[@]} && i < 10; i++)); do ui_note "  $(_brain_show "${BRAIN_STAGED_OUT[i]}")"; done
    ui_note 'Save or set those aside first (your AI can help), then try again.'
}

# Everything that must be true before anything is saved. Checked again under
# the lock right before saving, because time passes while a person decides.
_brain_save_ready() {
    local dir="$1" key
    if ai_active_in "$dir"; then
        ui_warn 'An AI is working in your brain right now. Please try again when it has finished.'
        return 1
    fi
    if _brain_midway "$dir"; then
        ui_warn 'An update to your brain was never finished, so I cannot save yet. Ask your AI to help finish it.'
        return 1
    fi
    _brain_note_rels "$dir" || return 1
    for key in "${BRAIN_UNSAFE[@]}"; do
        ui_warn "The $(_brain_default_rel "$key") folder points outside your brain, so I left it alone."
    done
    if [ "${#BRAIN_NOTE_RELS[@]}" -eq 0 ]; then
        ui_warn 'None of your note folders is safe to use, so nothing was saved.'
        return 1
    fi
    if _brain_staged_outside "$dir"; then _brain_refuse_staged; return 1; fi
    return 0
}

# Large files kept in a separate store (Git LFS) cannot be saved or sent here:
# hooks are off, so the store would never be filled and the send would break
# the brain for everyone else. MODE is save (nothing happened yet) or send,
# then SAVED, the save made just now (empty when only earlier saves are
# waiting to be sent).
_brain_lfs_stop() {
    local tail_msg='Nothing was saved or sent.'
    if [ "${1:-save}" = send ]; then
        if [ -n "${2:-}" ]; then tail_msg="Today's notes are saved on this computer, but nothing was sent."
        else tail_msg='Nothing was sent. Your notes on this computer are unchanged.'; fi
    fi
    ui_warn "This brain keeps some large files in a separate store, which Save my notes cannot send. $tail_msg Use your usual git tool for this brain."
}

# 0 = the text on stdin is an LFS pointer: the first line (a trailing carriage
# return ignored) is the current or the older version line, and a line starting
# "oid sha256:" follows. The caller has already checked the size.
_brain_lfs_pointer_stream() {
    local line first=1
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        if [ "$first" = 1 ]; then
            first=0
            case "$line" in
                'version https://git-lfs.github.com/spec/v1' | 'version https://hawser.github.com/spec/v1') ;;
                *) return 1 ;;
            esac
        elif [[ "$line" == 'oid sha256:'* ]]; then
            return 0
        fi
    done
    return 1
}

# 0 = this saved blob is an LFS pointer (a tiny file of that shape).
_brain_blob_is_lfs() {
    local dir="$1" id="$2"
    [ "$(git -C "$dir" cat-file -s "$id" 2>/dev/null || echo 99999)" -lt 1024 ] || return 1
    git -C "$dir" cat-file -p "$id" 2>/dev/null | _brain_lfs_pointer_stream
}

# 0 = this file on disk is an LFS pointer.
_brain_file_is_lfs() {
    local f="$1"
    [ -f "$f" ] && [ ! -L "$f" ] || return 1
    [ "$(wc -c <"$f" 2>/dev/null || echo 99999)" -lt 1024 ] || return 1
    _brain_lfs_pointer_stream <"$f"
}

# 0 = one of the files about to be saved is an LFS pointer or has an LFS rule.
_brain_save_has_lfs() {
    local dir="$1" i p attr val
    for ((i = 0; i < ${#BRAIN_SAVE_FILES[@]}; i++)); do
        p="${BRAIN_SAVE_FILES[i]}"
        _brain_file_is_lfs "$dir/$p" && return 0
        val="$(git -C "$dir" check-attr filter -- "$p" 2>/dev/null)"
        attr="${val##*: }"
        [ "$attr" = lfs ] && return 0
    done
    return 1
}

# 0 = ready to ask, 1 = refused (said why), 2 = nothing to save.
_brain_save_plan() {
    _brain_save_ready "$1" || return 1
    _brain_plan_files "$1"
    _brain_plan_sig "$1"
    if _brain_save_has_lfs "$1"; then _brain_lfs_stop; return 1; fi
    [ "${#BRAIN_SAVE_FILES[@]}" -gt 0 ] || return 2
    return 0
}

_brain_show_plan() {
    local i
    ui_say "These ${#BRAIN_SAVE_FILES[@]} note file(s) will be saved on this computer:"
    for ((i = 0; i < ${#BRAIN_SAVE_FILES[@]}; i++)); do ui_note "  $(_brain_show "${BRAIN_SAVE_FILES[i]}")"; done
    _brain_show_leftovers
}

_brain_show_leftovers() {
    local i
    [ "${#BRAIN_LEFT_OUT[@]}" -gt 0 ] || return 0
    ui_warn 'Left out because they look private (passwords or keys), or are too big to check:'
    for ((i = 0; i < ${#BRAIN_LEFT_OUT[@]}; i++)); do ui_note "  $(_brain_show "${BRAIN_LEFT_OUT[i]}")"; done
}

# Stage the approved files that exist (a removed file needs no staging: the
# commit below takes its removal from the path itself).
_brain_stage_existing() {
    local dir="$1" i p
    local -a present=()
    for ((i = 0; i < ${#BRAIN_SAVE_FILES[@]}; i++)); do
        p="${BRAIN_SAVE_FILES[i]}"
        { [ -e "$dir/$p" ] || [ -L "$dir/$p" ]; } && present+=("$p")
    done
    [ "${#present[@]}" -eq 0 ] && return 0
    git -C "$dir" --literal-pathspecs add -- "${present[@]}" >/dev/null 2>&1
}

# Under the lock: check again, and save exactly what was approved.
# 0 = saved (BRAIN_SAVED_SHA set), 3 = the notes changed since approval.
_brain_save_commit() {
    local dir="$1" approved="$BRAIN_PLAN_SIG" msg
    _brain_save_ready "$dir" || return 4
    _brain_plan_files "$dir"
    _brain_plan_sig "$dir"
    [ "$BRAIN_PLAN_SIG" = "$approved" ] || return 3
    if _brain_save_has_lfs "$dir"; then _brain_lfs_stop; return 4; fi
    msg="Save notes $(date +%Y-%m-%d) (${#BRAIN_SAVE_FILES[@]} files)"
    _brain_stage_existing "$dir" || return 1
    git -C "$dir" -c core.hooksPath=/dev/null --literal-pathspecs commit --only --no-verify --quiet -m "$msg" -- "${BRAIN_SAVE_FILES[@]}" >/dev/null 2>&1 || return 1
    BRAIN_SAVED_SHA="$(git -C "$dir" rev-parse --verify -q HEAD)"
}

# One round: plan, ask, save. 0 = saved, 2 = nothing to save, 3 = changed
# while deciding (ask again), anything else = stop.
_brain_save_round() {
    local dir="$1" rc
    soa_with_lock brain 10 _brain_save_plan "$dir"
    rc=$?
    case "$rc" in
        0) ;;
        75) ui_warn 'Your brain is busy right now. Please try again in a moment.'; return 1 ;;
        *) return "$rc" ;;
    esac
    _brain_show_plan
    ui_confirm "Save these ${#BRAIN_SAVE_FILES[@]} file(s)?" y || { ui_note 'Nothing was saved.'; return 1; }
    soa_with_lock brain 10 _brain_save_commit "$dir"
    rc=$?
    [ "$rc" -eq 75 ] && { ui_warn 'Your brain is busy right now. Please try again in a moment.'; return 1; }
    [ "$rc" -eq 1 ] && ui_warn 'I could not save your notes. If this is the first time, check your name in Settings, GitHub sign-in.'
    return "$rc"
}

# Settings, Save my notes now. 0 = done (saved, or nothing to save, and any
# send finished or declined); 1 = something stopped it.
brain_save_notes() {
    local dir rc attempt
    dir="$(brain_dir)"
    if [ ! -d "$dir" ] || ! _brain_is_repo "$dir"; then
        ui_warn 'Your brain is not ready for saving yet. Choose Brain in Settings to link or make one.'
        return 1
    fi
    BRAIN_SAVED_SHA=''
    for attempt in 1 2 3; do
        _brain_save_round "$dir"
        rc=$?
        [ "$rc" -eq 3 ] || break
        ui_warn 'Your notes changed while you were deciding. Here is the new list.'
    done
    case "$rc" in
        0) ui_tick "Saved ${#BRAIN_SAVE_FILES[@]} file(s) on this computer. Nothing has been sent to GitHub yet." ;;
        2) ui_tick 'Nothing new to save.'; _brain_show_leftovers ;;
        3) ui_warn 'Your notes kept changing, so nothing was saved. Please try again.'; return 1 ;;
        *) return 1 ;;
    esac
    _brain_offer_send "$dir" "$BRAIN_SAVED_SHA"
}
