#!/usr/bin/env bash
# Messages between AIs (A17): reading the online copy and writing to it
# without touching anything on this computer.
#
# Reading: find the newest save at the one approved address, make sure it is
# here (no ref and no FETCH_HEAD are written) and read it with ls-tree and
# cat-file. Writing: build one new save on top of that tip with a private
# temporary index, then send exactly that save (msg_push). Nothing in the
# working folder, the real index, the local branch or any ref is changed, so
# this works while an AI is busy in the brain.
#
# This is a second, narrow way to send, and msg_push is the only function
# here that runs git push. It re-checks everything itself, every time.
# shellcheck disable=SC2153  # MSG_* names are set across the msg-*.sh files

# Globals set by msg_ready: MSG_DIR (the brain), MSG_REL (the messages
# folder inside it). Set by msg_sync: MSG_TIP. By msg_load: MSG_FILE (name
# -> blob), MSG_IDS (sorted message ids), MSG_REC ("id|kind|who" -> blob).

msg_err() { printf '%s\n' "$1" >&2; }

msg_not_online() { msg_err 'Messages need your brain to be saved online first.'; }

# The messages folder, relative to the brain, from brain.conf (checked).
_msg_folder() {
    local abs root
    abs="$(brain_conf_get MESSAGES_DIR)" || return 1
    root="$(resolve_path "$MSG_DIR")" || return 1
    case "$abs" in "$root"/*) ;; *) return 1 ;; esac
    MSG_REL="${abs#"$root"/}"
    [[ "$MSG_REL" =~ ^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$ ]]
}

# Work out the one approved address, exactly as saving notes does, but never
# ask a question (nobody is at the keyboard). 0 = ready. Otherwise the reason
# is printed on standard error and the status is 1.
msg_ready() {
    local rc
    MSG_DIR="$(brain_dir)"
    if ! declare -F _brain_dest_resolve >/dev/null || [ ! -d "$MSG_DIR" ] || ! _brain_is_repo "$MSG_DIR"; then
        msg_not_online
        return 1
    fi
    _brain_dest_choose "$MSG_DIR"
    rc=$?
    if [ "$rc" -eq 2 ]; then BRAIN_DEST_WHY=multi; _brain_explain_no_dest >&2; return 1; fi
    if [ "$rc" -eq 1 ] || ! _brain_dest_resolve "$MSG_DIR"; then
        case "$BRAIN_DEST_WHY" in
            link|branch) msg_not_online ;;
            *) _brain_explain_no_dest >&2 ;;
        esac
        return 1
    fi
    _msg_folder || { msg_err 'The messages folder in your brain settings is not safe to use, so nothing was done.'; return 1; }
}

# Bring the objects for TIP here without touching any ref, FETCH_HEAD or
# remote-tracking name (newer git updates origin/main on its own when the
# address matches a remote, unless --refmap= is empty).
_msg_fetch_tip() {
    local tip="$1"
    _brain_have_commit "$MSG_DIR" "$tip" && return 0
    run_limited "${SOA_NET_TIMEOUT:-20}" env GIT_TERMINAL_PROMPT=0 git -C "$MSG_DIR" fetch --quiet --no-write-fetch-head --no-tags --refmap= -- "$BRAIN_DEST_RAW" "refs/heads/$BRAIN_DEST_BRANCH" >/dev/null 2>&1
    _brain_have_commit "$MSG_DIR" "$tip"
}

# Find the newest save online and make sure it is here. Sets MSG_TIP.
# 0 = ok, 1 = could not reach it, 2 = the branch is not online yet.
msg_sync() {
    local tip try
    for try in 1 2; do
        tip="$(_brain_remote_tip "$MSG_DIR")" || continue
        [ -n "$tip" ] || return 2
        if _msg_fetch_tip "$tip"; then MSG_TIP="$tip"; return 0; fi
    done
    return 1
}

# Say what went wrong with msg_sync, in plain words.
msg_sync_say() {
    case "$1" in
        2) msg_not_online ;;
        *) msg_err 'I could not reach the online copy just now. Please try again.' ;;
    esac
}

# ---- reading the online copy -------------------------------------------------

# msg_ls REL: the plain files (mode 100644) directly inside folder REL at the
# tip. Fills MSG_LS_NAME and MSG_LS_BLOB (same order). Anything else (links,
# programs, folders) is ignored. Status 1 when git could not answer.
msg_ls() {
    local rel="$1" rec meta name mode type sha
    MSG_LS_NAME=() MSG_LS_BLOB=()
    git -C "$MSG_DIR" cat-file -e "$MSG_TIP^{tree}" 2>/dev/null || return 1
    while IFS= read -r -d '' rec; do
        meta="${rec%%$'\t'*}"
        name="${rec#*$'\t'}"
        read -r mode type sha <<<"$meta"
        [ "$mode" = 100644 ] && [ "$type" = blob ] || continue
        msg_blob_ok "$sha" || continue
        name="${name#"$rel"/}"
        case "$name" in */*|'') continue ;; esac
        MSG_LS_NAME+=("$name") MSG_LS_BLOB+=("$sha")
    done < <(git -C "$MSG_DIR" ls-tree -z --full-tree "$MSG_TIP" -- "$rel/" 2>/dev/null)
}

# Read the messages folder at MSG_TIP into MSG_FILE, MSG_IDS and MSG_REC.
msg_load() {
    local i name
    MSG_IDS=()
    declare -gA MSG_FILE=() MSG_REC=()
    msg_ls "$MSG_REL" || return 1
    for ((i = 0; i < ${#MSG_LS_NAME[@]}; i++)); do
        name="${MSG_LS_NAME[i]}"
        MSG_FILE["$name"]="${MSG_LS_BLOB[i]}"
        if msg_file_is_receipt "$name"; then
            MSG_REC["$MSG_R_ID|$MSG_R_KIND|$MSG_R_WHO"]="${MSG_LS_BLOB[i]}"
        elif msg_file_is_message "$name"; then
            MSG_IDS+=("${name%.md}")
        fi
    done
    if [ "${#MSG_IDS[@]}" -gt 0 ]; then
        mapfile -t MSG_IDS < <(printf '%s\n' "${MSG_IDS[@]}" | LC_ALL=C sort)
    fi
}

# msg_text BLOB: the file's text, cleaned, at most 64 KB. Prints a note on
# the end when it was cut. Status 1 when it cannot be read.
msg_text() {
    local blob="$1" size
    msg_blob_ok "$blob" || return 1
    size="$(git -C "$MSG_DIR" cat-file -s "$blob" 2>/dev/null)" || return 1
    head -c "$MSG_MAX_BYTES" < <(git -C "$MSG_DIR" cat-file blob "$blob" 2>/dev/null) | msg_clean_stream
    if [ "$size" -gt "$MSG_MAX_BYTES" ]; then printf '\n(Cut short: the rest is not shown.)\n'; fi
}

# The furthest receipt for ID: sets MSG_S_RANK (0-3) and MSG_S_WHO (who gave it).
msg_state_of() {
    local id="$1" key kind rank best=0
    MSG_S_WHO=''
    for key in "${!MSG_REC[@]}"; do
        [[ "$key" == "$id|"* ]] || continue
        kind="${key#*|}"
        kind="${kind%%|*}"
        rank="$(msg_state_rank "$kind")"
        if [ "$rank" -gt "$best" ]; then best="$rank"; MSG_S_WHO="${key##*|}"; fi
    done
    MSG_S_RANK="$best"
}

# Does a receipt of KIND by WHO exist for ID?
msg_has_receipt() { [ -n "${MSG_REC["$1|$2|$3"]+x}" ]; }

# Is there a receipt of KIND for ID from anyone? Sets MSG_S_WHO to one giver.
msg_any_receipt() {
    local key
    MSG_S_WHO=''
    for key in "${!MSG_REC[@]}"; do
        [[ "$key" == "$1|$2|"* ]] || continue
        MSG_S_WHO="${key##*|}"
        return 0
    done
    return 1
}

# ---- private-looking text ----------------------------------------------------

# Status 0 when TEXT looks like it holds a password or key (the same check
# that guards saved notes).
msg_text_private() { _brain_stream_secret <<<"$1"; }

# ---- building one new save ---------------------------------------------------

# The plan for a save: paths to add (with their content) and paths to remove.
# Set by the command's plan function with msg_add and msg_remove.
MSG_ADD_PATH=() MSG_ADD_TEXT=() MSG_ADD_BLOB=() MSG_DEL_PATH=()
MSG_SUBJECT=''

msg_plan_reset() { MSG_ADD_PATH=() MSG_ADD_TEXT=() MSG_ADD_BLOB=() MSG_DEL_PATH=() MSG_SUBJECT=''; }
# msg_add PATH TEXT: a new file. msg_add_blob PATH BLOB: a file that is
# already stored online (moving it keeps its exact bytes).
msg_add() { MSG_ADD_PATH+=("$1") MSG_ADD_TEXT+=("$2") MSG_ADD_BLOB+=(''); }
msg_add_blob() { MSG_ADD_PATH+=("$1") MSG_ADD_TEXT+=('') MSG_ADD_BLOB+=("$2"); }
msg_remove() { MSG_DEL_PATH+=("$1"); }

# Build the save in a private temporary index on top of MSG_TIP and print its
# id. Runs in its own process so the temporary folder is always removed, even
# on Ctrl+C. Nothing is changed in the brain: only new objects are stored.
_msg_build_inner() {
    local tmp="$1" i sha tree
    local -x GIT_INDEX_FILE="$tmp/index"
    git -C "$MSG_DIR" read-tree "$MSG_TIP" >/dev/null 2>&1 || return 1
    for ((i = 0; i < ${#MSG_ADD_PATH[@]}; i++)); do
        sha="${MSG_ADD_BLOB[i]}"
        if [ -z "$sha" ]; then
            sha="$(printf '%s\n' "${MSG_ADD_TEXT[i]}" | git -C "$MSG_DIR" hash-object -w --no-filters --stdin 2>/dev/null)" || return 1
        fi
        msg_blob_ok "$sha" || return 1
        git -C "$MSG_DIR" update-index --add --cacheinfo "100644,$sha,${MSG_ADD_PATH[i]}" >/dev/null 2>&1 || return 1
    done
    for ((i = 0; i < ${#MSG_DEL_PATH[@]}; i++)); do
        git -C "$MSG_DIR" update-index --force-remove -- "${MSG_DEL_PATH[i]}" >/dev/null 2>&1 || return 1
    done
    tree="$(git -C "$MSG_DIR" write-tree 2>/dev/null)" || return 1
    git -C "$MSG_DIR" -c commit.gpgsign=false commit-tree "$tree" -p "$MSG_TIP" -m "$MSG_SUBJECT" 2>/dev/null
}

msg_build() {
    (
        tmp="$(mktemp -d "${TMPDIR:-/tmp}/soa-msg.XXXXXX")" || exit 1
        trap 'rm -rf "$tmp"' EXIT
        trap 'exit 130' INT TERM
        _msg_build_inner "$tmp"
    )
}

# ---- the checks before anything is sent --------------------------------------

# Says what a path inside the messages folder is allowed to be. Sets
# MSG_C_CLASS to message, receipt, helper or archive, and MSG_C_NAME to the
# file name. Status 1 = not an allowed shape.
_msg_path_class() {
    local path="$1" rest name
    MSG_C_CLASS='' MSG_C_NAME=''
    case "$path" in "$MSG_REL"/*) rest="${path#"$MSG_REL"/}" ;; *) return 1 ;; esac
    case "$rest" in
        helpers/*)
            name="${rest#helpers/}"
            case "$name" in */*|'') return 1 ;; esac
            [[ "$name" == *.md ]] && msg_name_ok "${name%.md}" || return 1
            MSG_C_CLASS=helper MSG_C_NAME="$name" ;;
        archive/*/*)
            name="${rest##*/}"
            [[ "${rest#archive/}" =~ ^[0-9]{4}-[0-9]{2}/[^/]+$ ]] || return 1
            { msg_file_is_message "$name" || msg_file_is_receipt "$name"; } || return 1
            MSG_C_CLASS=archive MSG_C_NAME="$name" ;;
        */*|'') return 1 ;;
        *)
            name="$rest"
            if msg_file_is_receipt "$name"; then MSG_C_CLASS=receipt
            elif [[ "$name" == *.md ]] && msg_id_strict_ok "${name%.md}"; then MSG_C_CLASS=message
            elif [ "$MSG_MODE" = tidy ] && msg_file_is_message "$name"; then MSG_C_CLASS=old
            else return 1; fi
            MSG_C_NAME="$name" ;;
    esac
}

# One line of the comparison. Status 0 = allowed. MSG_MODE is "normal" (add
# message, receipt and helper files only) or "tidy" (move old files into the
# archive and nothing else).
_msg_check_entry() {
    local status="$1" omode="$2" nmode="$3" osha="$4" nsha="$5" path="$6" size text
    _msg_path_class "$path" || { MSG_WHY=shape; return 1; }
    if [ "$status" = A ]; then
        [ "$omode" = 000000 ] && [ "$nmode" = 100644 ] || { MSG_WHY=mode; return 1; }
        case "$MSG_C_CLASS" in
            message|receipt|helper) [ "$MSG_MODE" = normal ] || { MSG_WHY=shape; return 1; } ;;
            archive) [ "$MSG_MODE" = tidy ] || { MSG_WHY=shape; return 1; } ;;
            *) MSG_WHY=shape; return 1 ;;
        esac
        msg_blob_ok "$nsha" || { MSG_WHY=shape; return 1; }
        size="$(git -C "$MSG_DIR" cat-file -s "$nsha" 2>/dev/null)" || { MSG_WHY=shape; return 1; }
        [ "$size" -lt "$MSG_MAX_BYTES" ] || { MSG_WHY=size; return 1; }
        text="$(git -C "$MSG_DIR" cat-file blob "$nsha" 2>/dev/null)" || { MSG_WHY=shape; return 1; }
        if msg_text_private "$text"; then MSG_WHY=private; return 1; fi
        MSG_C_ADDED["$MSG_C_NAME"]="$nsha"
    elif [ "$status" = D ] && [ "$MSG_MODE" = tidy ]; then
        [ "$omode" = 100644 ] && [ "$nmode" = 000000 ] || { MSG_WHY=mode; return 1; }
        case "$MSG_C_CLASS" in message|receipt|old) ;; *) MSG_WHY=shape; return 1 ;; esac
        msg_blob_ok "$osha" || { MSG_WHY=shape; return 1; }
        MSG_C_REMOVED["$MSG_C_NAME"]="$osha"
    else
        MSG_WHY=shape
        return 1
    fi
}

# Does the save hold exactly one parent, the tip we just read?
_msg_check_parent() {
    local commit="$1" parent="$2" self p1 extra
    read -r self p1 extra < <(git -C "$MSG_DIR" rev-list --parents -n 1 "$commit" -- 2>/dev/null)
    [ "$self" = "$commit" ] && [ "$p1" = "$parent" ] && [ -z "$extra" ]
}

# After a tidy: every file removed came back, unchanged, in the archive.
_msg_check_moves() {
    local name
    [ "${#MSG_C_ADDED[@]}" -eq "${#MSG_C_REMOVED[@]}" ] || return 1
    for name in "${!MSG_C_REMOVED[@]}"; do
        [ -n "${MSG_C_REMOVED[$name]}" ] && [ "${MSG_C_ADDED[$name]:-}" = "${MSG_C_REMOVED[$name]}" ] || return 1
    done
}

# Go through the list of changes in FILE (NUL separated, from diff-tree).
_msg_check_list() {
    local meta path count=0 omode nmode osha nsha status
    while IFS= read -r -d '' meta && IFS= read -r -d '' path; do
        read -r omode nmode osha nsha status <<<"${meta#:}"
        _msg_check_entry "$status" "$omode" "$nmode" "$osha" "$nsha" "$path" || return 1
        count=$((count + 1))
    done <"$1"
    [ "$count" -gt 0 ] || { MSG_WHY=empty; return 1; }
    if [ "$MSG_MODE" = tidy ]; then _msg_check_moves || { MSG_WHY=moves; return 1; }; fi
}

# Compare COMMIT with its parent. Sets MSG_WHY (parent, empty, shape, mode,
# size, private, moves) and returns 1 on the first thing that is not allowed.
# The list of changes is written to a file first, so that git failing half way
# can never look like a shorter, cleaner list.
msg_check_commit() {
    local commit="$1" parent="$2" list rc
    declare -gA MSG_C_ADDED=() MSG_C_REMOVED=()
    MSG_C_ADDED=() MSG_C_REMOVED=()
    msg_blob_ok "$commit" || { MSG_WHY=parent; return 1; }
    msg_blob_ok "$parent" || { MSG_WHY=parent; return 1; }
    _msg_check_parent "$commit" "$parent" || { MSG_WHY=parent; return 1; }
    list="$(mktemp "${TMPDIR:-/tmp}/soa-msg.XXXXXX")" || { MSG_WHY=shape; return 1; }
    if ! git -C "$MSG_DIR" diff-tree -r --no-renames --raw -z "$parent" "$commit" -- >"$list" 2>/dev/null; then
        rm -f "$list"
        MSG_WHY=shape
        return 1
    fi
    _msg_check_list "$list"
    rc=$?
    rm -f "$list"
    return "$rc"
}

msg_say_refused() {
    case "$MSG_WHY" in
        private) msg_err 'That looks like it has a password or key in it, so nothing was sent. Please leave it out.' ;;
        size) msg_err 'That is too long to send. Please make it shorter.' ;;
        *) msg_err 'That could not be sent safely, so nothing was sent.' ;;
    esac
}

# ---- sending: the one place this lane runs git push ---------------------------

# msg_push COMMIT PARENT MODE (MODE = normal or tidy)
# Applies every rule itself, whatever the caller already checked:
#  - the one concrete approved address, found again right now (a refusal
#    there is a refusal here);
#  - never forced, hooks off, never asks for a password;
#  - the save has exactly one parent, the tip just read;
#  - compared with that parent it only adds plain files (100644), directly in
#    the messages folder (or its helpers folder), with names of the allowed
#    shapes, each under 64 KB, and none that looks private. In tidy mode it
#    only moves old files into the archive.
# 0 = sent, 2 = refused (nothing sent, the reason was printed), 3 = the push
# itself did not go through (the online copy moved, or no connection).
msg_push() {
    local commit="$1" parent="$2" MSG_MODE="${3:-normal}" MSG_WHY=''
    local -x GIT_TERMINAL_PROMPT=0
    case "$MSG_MODE" in normal|tidy) ;; *) msg_say_refused; return 2 ;; esac
    msg_ready || return 2
    if ! msg_check_commit "$commit" "$parent"; then msg_say_refused; return 2; fi
    # The address is given as a one-off remote with no fetch rule, so newer git
    # has no remote-tracking name (origin/main) to move when this goes through.
    run_limited $((${SOA_NET_TIMEOUT:-20} * 3)) git -C "$MSG_DIR" -c core.hooksPath=/dev/null -c push.followTags=false \
        -c "remote.soa-msg-send.url=$BRAIN_DEST_RAW" \
        push --quiet --no-verify --no-follow-tags --no-recurse-submodules -- \
        soa-msg-send "$commit:refs/heads/$BRAIN_DEST_BRANCH" >/dev/null 2>&1 || return 3
    return 0
}

# ---- one whole change, with retries ------------------------------------------

# msg_transact PLAN_FN MODE: up to 5 times, read the newest online save, ask
# PLAN_FN (which calls msg_add / msg_remove and sets MSG_SUBJECT) what to
# change, build it on that tip, check it and send it without force. A refused
# send means the online copy moved: read it again, plan again, retry.
# 0 = sent, 3 = PLAN_FN had nothing to do, 1 = failed (reason printed).
msg_transact() {
    local plan_fn="$1" mode="${2:-normal}" try rc commit
    for try in 1 2 3 4 5; do
        msg_sync; rc=$?
        [ "$rc" -eq 0 ] || { msg_sync_say "$rc"; return 1; }
        msg_load || { msg_err 'I could not read the messages just now. Please try again.'; return 1; }
        msg_plan_reset
        "$plan_fn"; rc=$?
        [ "$rc" -eq 0 ] || return "$rc"
        commit="$(msg_build)" || { msg_err 'I could not write that just now. Check your name and email in Settings, then try again.'; return 1; }
        msg_push "$commit" "$MSG_TIP" "$mode"; rc=$?
        case "$rc" in 0) return 0 ;; 2) return 1 ;; esac
    done
    msg_err 'Could not send just now. Please try again.'
    return 1
}
