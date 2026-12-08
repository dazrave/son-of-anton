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
    [ -d "$tdir" ] || return 1
    while IFS= read -r -d '' src; do
        rel="${src#"$tdir"/}"
        dest="$(brain_dir)/$rel"
        if [ -e "$dest" ] || [ -L "$dest" ]; then continue; fi
        if ! _brain_dest_safe "$rel"; then BRAIN_SKIPPED=$((BRAIN_SKIPPED + 1)); continue; fi
        if mkdir -p -- "$(dirname "$dest")" && _brain_copy_new "$src" "$dest"; then
            BRAIN_ADDED=$((BRAIN_ADDED + 1))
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
    for ((i = 0; i < ${#BRAIN_MISSING[@]}; i++)); do
        dir="${BRAIN_MISSING[i]}"
        rel="${dir#"$root"/}"
        mkdir -p -- "$dir" || { ui_warn "I could not make the folder $rel."; continue; }
        BRAIN_ADDED=$((BRAIN_ADDED + 1))
        [ -f "$tdir/$rel/README.md" ] && _brain_copy_new "$tdir/$rel/README.md" "$dir/README.md"
    done
    return 0
}

# Lists missing folders and adds them after a yes. 0 = all there afterwards.
brain_check_folders() {
    local root i key
    root="$(resolve_path "$(brain_dir)")" || return 1
    _brain_find_missing
    for key in "${BRAIN_UNSAFE[@]}"; do
        ui_warn "The $(_brain_default_rel "$key") folder points outside your brain, so I will leave it alone."
    done
    if [ "${#BRAIN_MISSING[@]}" -eq 0 ]; then
        [ "${#BRAIN_UNSAFE[@]}" -eq 0 ] && ui_tick 'All the usual brain folders are there.'
        return 0
    fi
    ui_say 'Your brain is missing these folders:'
    for ((i = 0; i < ${#BRAIN_MISSING[@]}; i++)); do ui_note "  ${BRAIN_MISSING[i]#"$root"/}"; done
    ui_confirm 'Add them now? Nothing that exists will be changed.' y || return 1
    soa_with_lock brain 10 _brain_make_folders || return 1
    ui_tick "Added $BRAIN_ADDED folder(s)."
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
    for key in "${SOA_BRAIN_KEYS[@]}"; do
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
    local rec x
    BRAIN_CHANGED=()
    _brain_note_rels "$1" || return 0
    [ "${#BRAIN_NOTE_RELS[@]}" -gt 0 ] || return 0
    while IFS= read -r -d '' rec; do
        x="${rec:0:1}"
        BRAIN_CHANGED+=("${rec:3}")
        case "$x" in R|C) IFS= read -r -d '' _ ;; esac
    done < <(git -C "$1" --literal-pathspecs status --porcelain=v1 -z --untracked-files=all -- "${BRAIN_NOTE_RELS[@]}" 2>/dev/null)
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
    _brain_changed_paths "$dir"
    unsaved="${#BRAIN_CHANGED[@]}"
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
        ui_warn 'A merge in your brain was never finished. Nothing was downloaded. Ask your AI to help finish it.'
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

# ---- Save my notes now ---------------------------------------------------

_BRAIN_SECRET_1='(password|passwd|secret|api[_-]?key|access[_-]?key|token|bearer)[[:space:]]*[:=][[:space:]]*[^[:space:]]{4,}'
_BRAIN_SECRET_2='sk-[A-Za-z0-9]{16,}|ghp_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{12,}|eyJ[A-Za-z0-9_-]{20,}|BEGIN [A-Z ]*PRIVATE KEY'

# A matched text that is only a placeholder or a path is not a secret.
_brain_placeholder() {
    local m="${1,,}" val
    case "$m" in
        *'<'*|*'$'*|*'{{'*|*xxx*|*your_*|*changeme*|*redacted*|*todo*) return 0 ;;
    esac
    val="${m#*[:=]}"
    val="${val#"${val%%[![:space:]]*}"}"
    case "$val" in /*|./*|../*|'~'*) return 0 ;; esac
    return 1
}

_brain_secret_name() {
    local b="${1##*/}"
    b="${b,,}"
    case "$b" in .env*|*.pem|*.key|id_rsa*|*credentials*) return 0 ;; esac
    return 1
}

_brain_looks_secret() {
    local f="$1" m
    while IFS= read -r m; do
        _brain_placeholder "$m" || return 0
    done < <(grep -aEio -e "$_BRAIN_SECRET_1" -- "$f" 2>/dev/null; grep -aEo -e "$_BRAIN_SECRET_2" -- "$f" 2>/dev/null)
    return 1
}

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

# Checks, then lists what would be saved. 0 = ready, 1 = refused (said why),
# 2 = nothing to save.
_brain_save_plan() {
    local dir="$1" key
    if _brain_midway "$dir"; then
        ui_warn 'A merge in your brain was never finished, so I cannot save yet. Ask your AI to help finish it.'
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
    _brain_plan_files "$dir"
    [ "${#BRAIN_SAVE_FILES[@]}" -gt 0 ] || return 2
    return 0
}

_brain_show_plan() {
    local i
    ui_say "These ${#BRAIN_SAVE_FILES[@]} note file(s) will be saved:"
    for ((i = 0; i < ${#BRAIN_SAVE_FILES[@]}; i++)); do ui_note "  $(_brain_show "${BRAIN_SAVE_FILES[i]}")"; done
    if [ "${#BRAIN_LEFT_OUT[@]}" -gt 0 ]; then
        ui_warn 'Left out because they look private (passwords or keys):'
        for ((i = 0; i < ${#BRAIN_LEFT_OUT[@]}; i++)); do ui_note "  $(_brain_show "${BRAIN_LEFT_OUT[i]}")"; done
    fi
}

# Commit exactly BRAIN_SAVE_FILES. Under the brain lock; checks again first.
_brain_save_commit() {
    local dir="$1" msg
    _brain_note_rels "$dir" || return 1
    if _brain_staged_outside "$dir"; then _brain_refuse_staged; return 1; fi
    msg="Save notes $(date +%Y-%m-%d) (${#BRAIN_SAVE_FILES[@]} files)"
    git -C "$dir" --literal-pathspecs add -- "${BRAIN_SAVE_FILES[@]}" >/dev/null 2>&1 || return 1
    git -C "$dir" --literal-pathspecs commit --only --quiet -m "$msg" -- "${BRAIN_SAVE_FILES[@]}" >/dev/null 2>&1
}

# Where would a send go? Sets BRAIN_PUSH_REMOTE, _BRANCH, _NEW (needs -u),
# _COUNT and _URL. Status 1 = nowhere to send.
_brain_push_target() {
    local dir="$1" url rest auth
    BRAIN_PUSH_BRANCH="$(git -C "$dir" symbolic-ref -q --short HEAD 2>/dev/null)" || return 1
    BRAIN_PUSH_REMOTE="$(git -C "$dir" config "branch.$BRAIN_PUSH_BRANCH.remote" 2>/dev/null)"
    if git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1 && [ -n "$BRAIN_PUSH_REMOTE" ]; then
        BRAIN_PUSH_NEW=''
        BRAIN_PUSH_COUNT="$(git -C "$dir" rev-list --count '@{u}..HEAD' 2>/dev/null)"
    else
        BRAIN_PUSH_REMOTE="$(git -C "$dir" remote 2>/dev/null | head -n 1)"
        [ -n "$BRAIN_PUSH_REMOTE" ] || return 1
        BRAIN_PUSH_NEW=1
        BRAIN_PUSH_COUNT="$(git -C "$dir" rev-list --count HEAD --not "--remotes=$BRAIN_PUSH_REMOTE" 2>/dev/null)"
    fi
    url="$(git -C "$dir" remote get-url "$BRAIN_PUSH_REMOTE" 2>/dev/null)" || return 1
    case "$url" in
        *://*)
            rest="${url#*://}"
            auth="${rest%%/*}"
            [ "${auth#*@}" != "$auth" ] && url="${url%%://*}://${rest#*@}" ;;
    esac
    BRAIN_PUSH_URL="$url"
    return 0
}

_brain_send() {
    local dir="$1" out rc
    out="$(mktemp)" || return 1
    if [ -n "$BRAIN_PUSH_NEW" ]; then
        run_limited $((${SOA_NET_TIMEOUT:-20} * 3)) env GIT_TERMINAL_PROMPT=0 git -C "$dir" push --quiet -u -- "$BRAIN_PUSH_REMOTE" "$BRAIN_PUSH_BRANCH" >"$out" 2>&1
    else
        run_limited $((${SOA_NET_TIMEOUT:-20} * 3)) env GIT_TERMINAL_PROMPT=0 git -C "$dir" push --quiet >"$out" 2>&1
    fi
    rc=$?
    if [ "$rc" -eq 0 ]; then
        ui_tick 'Sent to GitHub.'
    elif grep -qaiE 'rejected|non-fast-forward|fetch first' "$out"; then
        ui_warn 'GitHub has newer notes than this computer, so nothing was sent. Close your AIs, open Son of Anton again to download them, then save again.'
    else
        ui_warn 'I could not reach GitHub just now (no internet, or you are not signed in). Your notes are safe on this computer.'
    fi
    rm -f "$out"
    return "$rc"
}

_brain_offer_send() {
    local dir="$1"
    if ! _brain_push_target "$dir"; then
        ui_note 'Your brain is not linked to GitHub, so these notes are kept on this computer only.'
        return 0
    fi
    if [ "${BRAIN_PUSH_COUNT:-0}" -eq 0 ]; then ui_tick 'Everything is already on GitHub.'; return 0; fi
    ui_say "Ready to send $BRAIN_PUSH_COUNT saved update(s) to:"
    ui_note "  $(_brain_show "$BRAIN_PUSH_URL")"
    ui_confirm 'Send them to GitHub now?' y || { ui_note 'Not sent. They are saved here and will go next time.'; return 0; }
    _brain_send "$dir"
    return 0
}

# Settings, Save my notes now. 0 = notes saved (or nothing to save), 1 = not.
brain_save_notes() {
    local dir rc
    dir="$(brain_dir)"
    if [ ! -d "$dir" ] || ! _brain_is_repo "$dir"; then
        ui_warn 'Your brain is not ready for saving yet. Choose Brain in Settings to link or make one.'
        return 1
    fi
    soa_with_lock brain 10 _brain_save_plan "$dir"
    rc=$?
    case "$rc" in
        0) ;;
        2) ui_tick 'Nothing new to save.'; _brain_show_leftovers; _brain_offer_send "$dir"; return 0 ;;
        75) ui_warn 'Your brain is busy right now. Please try again in a moment.'; return 1 ;;
        *) return 1 ;;
    esac
    _brain_show_plan
    ui_confirm "Save these ${#BRAIN_SAVE_FILES[@]} file(s)?" y || { ui_note 'Nothing was saved.'; return 1; }
    if soa_with_lock brain 10 _brain_save_commit "$dir"; then
        ui_tick "Saved ${#BRAIN_SAVE_FILES[@]} file(s)."
    else
        ui_warn 'I could not save your notes. If this is the first time, check your name in Settings, GitHub sign-in.'
        return 1
    fi
    _brain_offer_send "$dir"
    return 0
}

_brain_show_leftovers() {
    [ "${#BRAIN_LEFT_OUT[@]}" -gt 0 ] || return 0
    ui_warn "${#BRAIN_LEFT_OUT[@]} file(s) were left out because they look private."
}
