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
    local key="$1" file line root
    root="$(brain_root)" || return 1
    file="$root/brain.conf"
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
    local root target base
    _normal_rel_ok "$1" || return 1
    base="$(brain_root)" || return 1
    root="$(resolve_path "$base")" || return 1
    target="$(resolve_path "$base/$1")" || return 1
    path_inside "$target" "$root" && [ "$target" != "$root" ]
}

# Copy SRC to DEST only if DEST does not exist (noclobber gives an atomic
# "create new" and refuses to follow a link).
_brain_copy_new() { ( set -o noclobber; cat -- "$1" >"$2" ) 2>/dev/null; }

# Adds the template files that are missing; never overwrites. Counts in
# BRAIN_ADDED and BRAIN_SKIPPED. Call under the brain lock.
brain_scaffold() {
    local tdir src rel dest base
    base="${1:-}"
    [ -n "$base" ] || base="$(brain_root)" || return 1
    tdir="$(_brain_template_dir)"
    BRAIN_ADDED=0
    BRAIN_SKIPPED=0
    BRAIN_CREATED=()
    [ -d "$tdir" ] || return 1
    while IFS= read -r -d '' src; do
        rel="${src#"$tdir"/}"
        dest="$base/$rel"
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
    local root dir rel tdir i base
    base="$(brain_root)" || return 1
    root="$(resolve_path "$base")" || return 1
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

# Brings this brain up to date with the online copy before the offer (the same
# step as at start-up), so a starter file another computer already sent is
# not made twice. Says only what that step says. Always returns 0.
_brain_sync_for_offer() {
    brain_update_at_launch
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
    BRAIN_MISSING_FILES=()
    dir="$(brain_root)" || return 0
    [ -d "$tdir" ] || return 0
    _brain_is_repo "$dir" && repo=1
    while IFS= read -r -d '' src; do
        rel="${src#"$tdir"/}"
        _brain_offer_listed "$rel" || continue
        dest="$dir/$rel"
        { [ -e "$dest" ] || [ -L "$dest" ]; } && continue
        _brain_dest_safe "$rel" || continue
        if [ "$repo" -eq 1 ]; then
            brain_git -C "$dir" --literal-pathspecs cat-file -e "HEAD:$rel" 2>/dev/null && continue
            brain_git -C "$dir" --literal-pathspecs cat-file -e "@{u}:$rel" 2>/dev/null && continue
            brain_git -C "$dir" --literal-pathspecs ls-files --error-unmatch -- "$rel" >/dev/null 2>&1 && continue
        fi
        BRAIN_MISSING_FILES+=("$rel")
    done < <(find "$tdir" -type f -print0 | sort -z)
}

# Under the brain lock: makes the missing folders, then adds the listed files.
# Never overwrites. BRAIN_ADDED_FILES = what was added, BRAIN_FAILED = misses.
_brain_apply_offer() {
    local rel src tdir base folders_added=0
    tdir="$(_brain_template_dir)"
    base="$(brain_root)" || return 1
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
        if _brain_dest_safe "$rel" && mkdir -p -- "$(dirname "$base/$rel")" 2>/dev/null \
            && _brain_copy_new "$src" "$base/$rel"; then
            BRAIN_ADDED_FILES+=("$rel")
        else
            BRAIN_FAILED=$((BRAIN_FAILED + 1))
        fi
    done
    _brain_commit_offer "$base"
    return 0
}

# Takes back exactly the paths this step staged, so nothing is left lined up.
# Never resets more than the named files: no paths, the brain folder itself,
# or a path that is not a plain path inside it is refused.
_brain_unstage_offer() {
    local dir="$1" p
    shift
    [ "$#" -gt 0 ] || return 1
    for p in "$@"; do
        case "$p" in ''|.|/*|..|../*|*/..|*/../*) return 1 ;; esac
        [ "$p" != "$dir" ] || return 1
        _normal_rel_ok "$p" || return 1
    done
    brain_git -C "$dir" --literal-pathspecs reset -q -- "$@" >/dev/null 2>&1
    return 0
}

# Under the brain lock: keep the files in BRAIN_ADDED_FILES as one save, by
# explicit path (nothing else is touched or staged), through the same commit
# step Save my notes uses (so it is recorded as made on this computer and git's
# own reason is kept). Hooks are off in brain_git, so no --no-verify is needed
# here. BRAIN_OFFER_SHA = the new save. BRAIN_OFFER_WHY says why none was made:
# none, first, ai, midway, ignored, lfs, fail. BRAIN_OFFER_IGNORED lists the
# files the person's own ignore settings keep out of any save.
_brain_commit_offer() {
    local dir="$1" rel
    local -a keep=() old_files=("${BRAIN_SAVE_FILES[@]}")
    BRAIN_OFFER_SHA='' BRAIN_OFFER_WHY='' BRAIN_OFFER_IGNORED=() BRAIN_OFFER_ERR=''
    [ "${#BRAIN_ADDED_FILES[@]}" -gt 0 ] || return 0
    _brain_is_repo "$dir" || { BRAIN_OFFER_WHY=none; return 0; }
    brain_git -C "$dir" rev-parse --verify -q HEAD >/dev/null 2>&1 || { BRAIN_OFFER_WHY=first; return 0; }
    if ai_active_in "$dir"; then BRAIN_OFFER_WHY=ai; return 0; fi
    if _brain_midway "$dir" || brain_join_chat_open "$dir"; then BRAIN_OFFER_WHY=midway; return 0; fi
    for rel in "${BRAIN_ADDED_FILES[@]}"; do
        if brain_git -C "$dir" check-ignore -q --no-index -- "$rel" 2>/dev/null; then BRAIN_OFFER_IGNORED+=("$rel")
        else keep+=("$rel"); fi
    done
    if [ "${#keep[@]}" -eq 0 ]; then BRAIN_OFFER_WHY=ignored; return 0; fi
    BRAIN_SAVE_FILES=("${keep[@]}")
    if _brain_save_has_lfs "$dir"; then BRAIN_OFFER_WHY=lfs; BRAIN_SAVE_FILES=("${old_files[@]}"); return 0; fi
    if ! brain_git -C "$dir" --literal-pathspecs add -- "${keep[@]}" >/dev/null 2>&1; then
        _brain_unstage_offer "$dir" "${keep[@]}"
        BRAIN_OFFER_WHY=fail
    elif ! _brain_commit_files "$dir" 'Add starter files'; then
        _brain_unstage_offer "$dir" "${keep[@]}"
        BRAIN_OFFER_WHY=fail
        if [ "$BRAIN_COMMIT_WHY" = who ]; then BRAIN_OFFER_ERR='Check the name and email in Settings.'
        else BRAIN_OFFER_ERR="${BRAIN_COMMIT_ERR:-git gave no reason.}"; fi
    else
        BRAIN_OFFER_SHA="$(brain_git -C "$dir" rev-parse --verify -q HEAD)"
    fi
    BRAIN_SAVE_FILES=("${old_files[@]}")
    return 0
}

# One plain line about the files just added, then the offer to send them.
_brain_say_new_files() {
    local dir="$1"
    [ "${#BRAIN_ADDED_FILES[@]}" -gt 0 ] || return 0
    if [ "${#BRAIN_OFFER_IGNORED[@]}" -gt 0 ]; then
        ui_note "Not saved, because your brain's settings (.gitignore) ignore them: ${BRAIN_OFFER_IGNORED[*]}. They stay on this computer."
    fi
    if [ -n "$BRAIN_OFFER_SHA" ]; then
        ui_tick 'Saved the new files on this computer.'
        [ -n "$(brain_git -C "$dir" remote 2>/dev/null)" ] && _brain_offer_send "$dir" "$BRAIN_OFFER_SHA" "$BRAIN_OFFER_SHA"
        return 0
    fi
    case "$BRAIN_OFFER_WHY" in
        ai) ui_note 'An AI is working in your brain, so the new files are on this computer but not saved yet. Run this check again when it has finished.' ;;
        midway) ui_note 'Your notes are part way through being brought together, so the new files are on this computer but not saved yet. Run this check again when that is finished.' ;;
        first) ui_note 'The new files are on this computer. Nothing is saved in this brain yet, so use Save my notes now first, then run this check again.' ;;
        ignored) ;;
        lfs) ui_note 'The new files are on this computer, but this brain keeps large files in a separate store, so I did not save them. Use your usual git tool for them.' ;;
        fail) ui_note "The new files are on this computer, but I could not save them: ${BRAIN_OFFER_ERR:-git gave no reason.}" ;;
        *) ui_note 'The new files are on this computer. This brain is not set up for saving, so they stay here.' ;;
    esac
}

# Starter files from an earlier offer that are on disk but in no save: listed,
# on disk as a plain file, not in HEAD or the online copy, not ignored, and
# byte for byte the shipped version (one the person edited is theirs).
# BRAIN_UNSAVED_STARTERS.
_brain_find_unsaved_starters() {
    local tdir src rel dir
    BRAIN_UNSAVED_STARTERS=()
    tdir="$(_brain_template_dir)"
    dir="$(brain_root)" || return 0
    [ -d "$tdir" ] && _brain_is_repo "$dir" || return 0
    brain_git -C "$dir" rev-parse --verify -q HEAD >/dev/null 2>&1 || return 0
    while IFS= read -r -d '' src; do
        rel="${src#"$tdir"/}"
        _brain_offer_listed "$rel" || continue
        [ -f "$dir/$rel" ] && [ ! -L "$dir/$rel" ] || continue
        _brain_dest_safe "$rel" || continue
        cmp -s -- "$src" "$dir/$rel" || continue
        brain_git -C "$dir" --literal-pathspecs cat-file -e "HEAD:$rel" 2>/dev/null && continue
        brain_git -C "$dir" --literal-pathspecs cat-file -e "@{u}:$rel" 2>/dev/null && continue
        brain_git -C "$dir" --literal-pathspecs ls-files --error-unmatch -- "$rel" >/dev/null 2>&1 && continue
        brain_git -C "$dir" check-ignore -q --no-index -- "$rel" 2>/dev/null && continue
        BRAIN_UNSAVED_STARTERS+=("$rel")
    done < <(find "$tdir" -type f -print0 | sort -z)
}

_brain_save_unsaved_locked() {
    BRAIN_ADDED_FILES=("${BRAIN_UNSAVED_STARTERS[@]}")
    _brain_commit_offer "$1"
}

# After the main offer: starter files left unsaved by an earlier skipped save.
_brain_offer_unsaved_starters() {
    local dir i rc
    [ -z "${BRAIN_OFFER_WHY:-}" ] || return 0
    dir="$(brain_root)" || return 0
    _brain_find_unsaved_starters
    [ "${#BRAIN_UNSAVED_STARTERS[@]}" -gt 0 ] || return 0
    ui_say 'Some starter files from an earlier offer were never saved:'
    for ((i = 0; i < ${#BRAIN_UNSAVED_STARTERS[@]}; i++)); do ui_note "  ${BRAIN_UNSAVED_STARTERS[i]}"; done
    ui_confirm 'Save them now?' y || return 0
    soa_with_lock brain 10 _brain_save_unsaved_locked "$dir"
    rc=$?
    if [ "$rc" -eq 75 ]; then ui_warn 'Your brain is busy right now. Please try again in a moment.'; return 0; fi
    _brain_say_new_files "$dir"
    return 0
}

# Lists missing folders and starter files together, adds them after one yes.
# A no is remembered for this run. 0 = done or declined, 1 = could not add.
_brain_check_folders_main() {
    local root dir i key rc offer_key base
    base="$(brain_root)" || { brain_gone_say; return 1; }
    dir="$base"
    root="$(resolve_path "$base")" || return 1
    BRAIN_OFFER_WHY=''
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
        _brain_say_new_files "$dir"
    fi
    _brain_note_agents_skills
    [ "$BRAIN_FAILED" -eq 0 ]
}

brain_check_folders() {
    local rc
    _brain_check_folders_main
    rc=$?
    _brain_offer_unsaved_starters
    return "$rc"
}

# Reads only. If AGENTS.md exists and never mentions the skills folder, says
# what line to add. The file is never changed. Once per call.
_brain_note_agents_skills() {
    local agents base
    base="$(brain_root)" || return 0
    agents="$base/AGENTS.md"
    [ -f "$agents" ] && [ ! -L "$agents" ] || return 0
    [ -f "$base/skills/grill-me.md" ] || return 0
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
    [ -n "$1" ] || return 1   # git -C "" means "here": never
    top="$(brain_git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 1
    [ "$(resolve_path "$top")" = "$(resolve_path "$1")" ]
}

# True while a merge, rebase or similar is half finished.
_brain_midway() {
    local p x
    for p in MERGE_HEAD rebase-merge rebase-apply CHERRY_PICK_HEAD REVERT_HEAD; do
        x="$(brain_git -C "$1" rev-parse --git-path "$p" 2>/dev/null)"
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

# The brain's own top-level files that are saved with the notes, by Save my
# notes and soa save alike. This is the ONE place that names them. (Another
# branch will add a fixed `skills` folder here.)
SOA_BRAIN_SAVED_TOP=(AGENTS.md CLAUDE.md GEMINI.md README.md brain.conf)

# 0 = P is one of the brain's own top-level saved files.
_brain_is_saved_top() {
    local t
    for t in "${SOA_BRAIN_SAVED_TOP[@]}"; do [ "$1" = "$t" ] && return 0; done
    return 1
}

# One look at everything changed or new in the brain. Sets:
#   BRAIN_CHANGED = changed or new files in the saved set (note folders plus
#                   the top-level files above), to be planned;
#   BRAIN_NESTED  = folders in a note folder that have their own git (never
#                   saved from here);
#   BRAIN_OTHER   = anything else changed or new that is not ignored, and
#                   links or non-files among the top-level saved files: none
#                   of it is saved.
_brain_changed_paths() {
    local rec p q dir="$1"
    BRAIN_CHANGED=()
    BRAIN_NESTED=()
    BRAIN_OTHER=()
    _brain_note_rels "$dir" || return 0
    [ "${#BRAIN_NOTE_RELS[@]}" -gt 0 ] || return 0
    # --no-renames: a move shows as its two halves, and both are kept.
    while IFS= read -r -d '' rec; do
        p="${rec:3}"
        q="${p%/}"
        if _brain_in_notes "$q"; then
            if [ "$q" != "$p" ]; then BRAIN_NESTED+=("$q"); else BRAIN_CHANGED+=("$p"); fi
        elif _brain_is_saved_top "$p"; then
            if [ -L "$dir/$p" ] || [ -d "$dir/$p" ] || { [ -e "$dir/$p" ] && [ ! -f "$dir/$p" ]; }; then BRAIN_OTHER+=("$p")
            else BRAIN_CHANGED+=("$p"); fi
        else
            brain_git -C "$dir" check-ignore -q --no-index -- "$p" 2>/dev/null || BRAIN_OTHER+=("$p")
        fi
    done < <(brain_git -C "$dir" status --porcelain=v1 -z --no-renames --untracked-files=all 2>/dev/null)
}

# Text safe to show: control characters become "?".
_brain_show() { printf '%s' "${1//[[:cntrl:]]/?}"; }

# ---- launch update ---------------------------------------------------------
# The download (objects only, from the checked address) happens without the
# lock; the lock is held across the "is an AI working here" check and the
# change itself, so a chat can never start in between. See brain-join.sh.

# Does the branch follow a saved place (the start-up update only runs then)?
_brain_has_upstream() {
    local branch remote
    branch="$(brain_git -C "$1" symbolic-ref -q --short HEAD 2>/dev/null)" || return 1
    remote="$(brain_git -C "$1" config "branch.$branch.remote" 2>/dev/null)"
    [ -n "$remote" ] && [ "$remote" != . ] && [ -n "$(brain_git -C "$1" config "branch.$branch.merge" 2>/dev/null)" ]
}

# BRAIN_BEHIND / BRAIN_AHEAD against the newest online save when it is known
# (ONLINE = 1), otherwise against what this computer last knew.
_brain_counts() {
    local dir="$1" online="$2"
    BRAIN_BEHIND=0 BRAIN_AHEAD=0
    if [ "$online" = 1 ] && [ -n "${BRAIN_JOIN_TIP:-}" ]; then
        BRAIN_BEHIND="$(brain_git -C "$dir" rev-list --count "HEAD..$BRAIN_JOIN_TIP" 2>/dev/null)" || BRAIN_BEHIND=0
        BRAIN_AHEAD="$(brain_git -C "$dir" rev-list --count "$BRAIN_JOIN_TIP..HEAD" 2>/dev/null)" || BRAIN_AHEAD=0
        return 0
    fi
    BRAIN_BEHIND="$(brain_git -C "$dir" rev-list --count 'HEAD..@{u}' 2>/dev/null)" || BRAIN_BEHIND=0
    BRAIN_AHEAD="$(brain_git -C "$dir" rev-list --count '@{u}..HEAD' 2>/dev/null)" || BRAIN_AHEAD=0
}

_brain_report() {
    local dir="$1" online="$2" unsaved
    _brain_counts "$dir" "$online"
    [ "${BRAIN_BEHIND:-0}" -gt 0 ] && [ -z "${BRAIN_WARNED:-}" ] && ui_warn "Your brain is $BRAIN_BEHIND update(s) behind GitHub."
    _brain_plan_files "$dir"
    unsaved="${#BRAIN_SAVE_FILES[@]}"
    [ "$unsaved" -gt 0 ] && ui_warn "$unsaved note file(s) have not been saved yet. Use Settings, then Save my notes now."
    [ "${BRAIN_AHEAD:-0}" -gt 0 ] && ui_warn "$BRAIN_AHEAD saved update(s) have not been sent to GitHub yet."
    return 0
}

# A join that is waiting (or half done), said plainly. 0 = one was there.
_brain_say_midway() {
    if brain_join_chat_open "$1"; then brain_join_say 6; return 0; fi
    if _brain_midway "$1"; then brain_join_say 7; return 0; fi
    return 1
}

_brain_update_locked() {
    local dir="$1" online="$2" rc
    BRAIN_WARNED=''
    brain_git -C "$dir" rev-parse --verify -q HEAD >/dev/null 2>&1 || return 0
    brain_git -C "$dir" symbolic-ref -q HEAD >/dev/null 2>&1 || return 0
    if ai_active_in "$dir"; then
        # Nothing in the folder is changed while an AI works in it.
        if _brain_say_midway "$dir"; then BRAIN_WARNED=1
        elif [ "$online" = 1 ] && [ -n "${BRAIN_JOIN_TIP:-}" ] \
            && ! brain_git -C "$dir" merge-base --is-ancestor "$BRAIN_JOIN_TIP" HEAD 2>/dev/null; then
            _bjoin_note_tip "$dir" "$BRAIN_JOIN_TIP"
            ui_warn 'An AI is working in your brain, so I have not downloaded the latest notes yet.'
            BRAIN_WARNED=1
        fi
    else
        [ "$online" = 1 ] || BRAIN_JOIN_TIP=''
        brain_join_locked "$dir"
        rc=$?
        brain_join_say "$rc"
        [ "$rc" -eq 0 ] || BRAIN_WARNED=1
    fi
    _brain_report "$dir" "$online"
    return 0
}

# Always returns 0 and prints only what happened and warnings. Never saves
# anything itself (a join of two saved histories is not a save of new notes).
brain_update_at_launch() {
    local dir online=0
    dir="$(brain_root)" || return 0
    [ -d "$dir" ] || return 0
    _brain_is_repo "$dir" || return 0
    _brain_has_upstream "$dir" || return 0
    BRAIN_JOIN_TIP=''
    if brain_join_target "$dir" && brain_join_fetch "$dir"; then online=1; fi
    soa_with_lock brain 3 _brain_update_locked "$dir" "$online"
    brain_join_after_signal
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
        brain_git -C "$dir" check-ignore -q --no-index -- "$p" 2>/dev/null && continue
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
        elif [ -f "$dir/$p" ]; then h="$(brain_git -C "$dir" hash-object --no-filters -- "$p" 2>/dev/null)"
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
    done < <(brain_git -C "$1" diff --cached --name-only --no-renames -z 2>/dev/null)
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
# An AI may be working in the brain: saving only reads its files, and a
# join never overwrites a file with unsaved changes (see brain-join.sh).
_brain_save_ready() {
    local dir="$1" key line
    BRAIN_JOIN_RECOVERED=''
    brain_join_recover "$dir"
    line="$(brain_join_recovered_line)"
    [ -z "$line" ] || ui_note "$line"
    if brain_join_chat_open "$dir"; then
        ui_warn 'Your notes are part way through being brought together in a chat, so I cannot save here yet.'
        ui_note 'Start a chat and say: finish bringing my notes together. Or say: stop bringing my notes together.'
        return 1
    fi
    if _brain_midway "$dir"; then
        ui_warn 'An update to your brain was never finished, so I cannot save yet. Ask your AI to help finish it.'
        return 1
    fi
    brain_pending_finish "$dir"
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
    [ "$(brain_git -C "$dir" cat-file -s "$id" 2>/dev/null || echo 99999)" -lt 1024 ] || return 1
    brain_git -C "$dir" cat-file -p "$id" 2>/dev/null | _brain_lfs_pointer_stream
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
        val="$(brain_git -C "$dir" check-attr filter -- "$p" 2>/dev/null)"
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
    _brain_show_extras
}

_brain_refuse_gitlinks() {
    local i
    ui_warn 'Nothing was saved, because a folder here has its own history and cannot be saved as notes:'
    for ((i = 0; i < ${#BRAIN_GITLINKS[@]} && i < 5; i++)); do ui_note "  $(_brain_show "${BRAIN_GITLINKS[i]}")"; done
}

_brain_show_leftovers() {
    local i
    [ "${#BRAIN_LEFT_OUT[@]}" -gt 0 ] || return 0
    ui_warn 'Left out because they look private (passwords or keys), or are too big to check:'
    for ((i = 0; i < ${#BRAIN_LEFT_OUT[@]}; i++)); do ui_note "  $(_brain_show "${BRAIN_LEFT_OUT[i]}")"; done
}

# 0 = none of the files to save is (or would become) a folder with its own
# git; otherwise BRAIN_GITLINKS lists the ones that are.
_brain_no_gitlinks() {
    local dir="$1" mode rest
    BRAIN_GITLINKS=()
    [ "${#BRAIN_SAVE_FILES[@]}" -gt 0 ] || return 0
    while IFS= read -r -d '' rest; do
        mode="${rest%% *}"
        [ "$mode" = 160000 ] && BRAIN_GITLINKS+=("${rest#*$'\t'}")
    done < <(brain_git -C "$dir" --literal-pathspecs ls-files -s -z -- "${BRAIN_SAVE_FILES[@]}" 2>/dev/null)
    [ "${#BRAIN_GITLINKS[@]}" -eq 0 ]
}

# 0 = P is a real folder on disk (a file that became a folder): git cannot take
# the old file's name as a path to save while a folder stands there. Its notes
# are saved by their own paths, and that records the old file as removed.
_brain_is_real_dir() { [ -d "$1/$2" ] && [ ! -L "$1/$2" ]; }

# Stage the approved files that exist (a removed file needs no staging: the
# commit below takes its removal from the path itself). 0 = staged, 1 = could
# not, 2 = one of them would be saved as a folder with its own git (nothing was
# staged; BRAIN_GITLINKS names them).
_brain_stage_existing() {
    local dir="$1" i p
    local -a present=()
    _brain_no_gitlinks "$dir" || return 2
    for ((i = 0; i < ${#BRAIN_SAVE_FILES[@]}; i++)); do
        p="${BRAIN_SAVE_FILES[i]}"
        _brain_is_real_dir "$dir" "$p" && continue
        { [ -e "$dir/$p" ] || [ -L "$dir/$p" ]; } && present+=("$p")
    done
    [ "${#present[@]}" -eq 0 ] && return 0
    brain_git -C "$dir" --literal-pathspecs add -- "${present[@]}" >/dev/null 2>&1 || return 1
    if ! _brain_no_gitlinks "$dir"; then
        brain_git -C "$dir" --literal-pathspecs reset -q -- "${present[@]}" >/dev/null 2>&1
        return 2
    fi
}

# Save the approved files with message MSG. 0 = saved. 1 = git refused:
# BRAIN_COMMIT_WHY is who (the name and email are not set) or other, and
# BRAIN_COMMIT_ERR is git's own first error line, plain and safe to show.
_brain_commit_files() {
    local dir="$1" msg="$2" i p out line
    local -a paths=()
    BRAIN_COMMIT_WHY=other BRAIN_COMMIT_ERR=''
    for ((i = 0; i < ${#BRAIN_SAVE_FILES[@]}; i++)); do
        p="${BRAIN_SAVE_FILES[i]}"
        _brain_is_real_dir "$dir" "$p" || paths+=("$p")
    done
    if out="$(brain_git -C "$dir" -c core.hooksPath=/dev/null --literal-pathspecs commit --only --no-verify --quiet -m "$msg" -- "${paths[@]}" 2>&1 >/dev/null)"; then
        declare -F brain_saved_here_add >/dev/null && brain_saved_here_add "$dir"
        return 0
    fi
    while IFS= read -r line; do
        line="${line#fatal: }"
        line="${line#error: }"
        [ -n "$line" ] || continue
        BRAIN_COMMIT_ERR="$(_brain_show "${line:0:200}")"
        break
    done <<<"$out"
    case "$out" in
        *user.name*|*user.email*|*'tell me who you are'*|*'empty ident'*|*'no name was given'*|*'no email was given'*|*'unable to auto-detect email'*) BRAIN_COMMIT_WHY='who' ;;
    esac
    return 1
}

# What a failed save says, in plain words (BRAIN_COMMIT_ERR is shown as text).
_brain_commit_fail_text() {
    if [ "$BRAIN_COMMIT_WHY" = who ]; then printf '%s' 'The notes could not be saved. Check the name and email in Settings.'
    elif [ -n "$BRAIN_COMMIT_ERR" ]; then printf 'The notes could not be saved: %s' "$BRAIN_COMMIT_ERR"
    else printf '%s' 'The notes could not be saved, and no reason was given. Tell the person.'; fi
}

# The folders with their own git that were left out, one plain line each.
_brain_nested_lines() {
    local i
    for ((i = 0; i < ${#BRAIN_NESTED[@]} && i < 5; i++)); do
        printf 'This folder has its own history, so its notes cannot be saved from here: %s.\n' "$(_brain_show "${BRAIN_NESTED[i]}")"
    done
}

# What is not saved and why, as lines on stdout: folders with their own git,
# then the other changed files. Prints nothing when there is none.
_brain_extras_lines() {
    local i n="${#BRAIN_OTHER[@]}"
    _brain_nested_lines
    [ "$n" -gt 0 ] || return 0
    printf '%s other file(s) in this brain are not notes, so they were not saved:\n' "$n"
    for ((i = 0; i < n && i < 5; i++)); do printf '  %s\n' "$(_brain_show "${BRAIN_OTHER[i]}")"; done
    [ "$n" -le 5 ] || printf '  and %s more\n' "$((n - 5))"
}

_brain_show_extras() {
    local line
    while IFS= read -r line; do ui_note "$line"; done < <(_brain_extras_lines)
}

# Under the lock: check again, and save exactly what was approved.
# 0 = saved (BRAIN_SAVED_SHA set), 3 = the notes changed since approval.
_brain_save_commit() {
    local dir="$1" approved="$BRAIN_PLAN_SIG" msg rc
    _brain_save_ready "$dir" || return 4
    _brain_plan_files "$dir"
    _brain_plan_sig "$dir"
    [ "$BRAIN_PLAN_SIG" = "$approved" ] || return 3
    if _brain_save_has_lfs "$dir"; then _brain_lfs_stop; return 4; fi
    msg="Save notes $(date +%Y-%m-%d) (${#BRAIN_SAVE_FILES[@]} files)"
    _brain_stage_existing "$dir"
    rc=$?
    if [ "$rc" -eq 2 ]; then _brain_refuse_gitlinks; return 4; fi
    [ "$rc" -eq 0 ] || return 1
    _brain_commit_files "$dir" "$msg" || return 1
    BRAIN_SAVED_SHA="$(brain_git -C "$dir" rev-parse --verify -q HEAD)"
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
    [ "$rc" -eq 1 ] && ui_warn "$(_brain_commit_fail_text)"
    return "$rc"
}

# Settings, Save my notes now. 0 = done (saved, or nothing to save, and any
# send finished or declined); 1 = something stopped it.
brain_save_notes() {
    local dir rc attempt
    dir="$(brain_root)" || { brain_gone_say; return 1; }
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
        2) ui_tick 'Nothing new to save.'; _brain_show_leftovers; _brain_show_extras ;;
        3) ui_warn 'Your notes kept changing, so nothing was saved. Please try again.'; return 1 ;;
        *) return 1 ;;
    esac
    BRAIN_DEST_READY='' BRAIN_JOIN_MADE=''
    if ! _brain_dest_resolve "$dir"; then
        _brain_explain_no_dest
        [ "$BRAIN_DEST_WHY" = link ] || [ "$BRAIN_DEST_WHY" = branch ]
        return $?
    fi
    _brain_save_bring_together "$dir" || return 1
    BRAIN_DEST_READY=1
    _brain_offer_send "$dir" "$BRAIN_SAVED_SHA"
    local rc2=$?
    BRAIN_DEST_READY=''
    return "$rc2"
}

# After saving, before sending: if the online copy has moved on, bring it
# together with this computer's saves first. 0 = go on and offer the send
# (also when GitHub could not be reached: the send then says so).
_brain_save_bring_together() {
    local dir="$1" rc
    BRAIN_JOIN_TIP=''
    brain_join_fetch "$dir" || return 0
    [ -n "$BRAIN_JOIN_TIP" ] || return 0
    soa_with_lock brain 10 brain_join_locked "$dir"
    rc=$?
    if [ "$rc" -eq 75 ]; then ui_warn 'Your brain is busy right now, so nothing was sent. Please try again in a moment.'; return 1; fi
    brain_join_say "$rc"
    brain_join_after_signal
    [ "$rc" -eq 0 ] || return 1
    if [ "${BRAIN_JOIN_DID:-none}" != none ] && ai_active_in "$dir"; then
        ui_note 'An AI is working in your brain. If it has one of these notes open, ask it to read them again.'
    fi
    return 0
}
