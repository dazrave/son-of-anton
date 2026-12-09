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

# Every git call in this lane goes through here, and so through the brain's
# one git wrapper (lib/brain-git.sh): replacement objects are off, so what is
# checked is exactly what is sent; git never stops to ask for a password; no
# hook, submodule or background tidy-up runs.
msg_git() {
    local -x GIT_NO_REPLACE_OBJECTS=1 GIT_TERMINAL_PROMPT=0
    brain_git "$@"
}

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
    MSG_DIR="$(brain_root)" || { msg_err 'I cannot find that brain just now, so nothing was done.'; return 1; }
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

# Is commit TIP here already?
_msg_have_commit() { msg_git -C "$MSG_DIR" cat-file -e "$1^{commit}" >/dev/null 2>&1; }

# What is at the approved address now, for the branch: the exact id, or
# nothing when the branch is not online. Status 1 when it could not be read or
# the answers were not clear.
_msg_remote_tip() {
    local want="refs/heads/$BRAIN_DEST_BRANCH" out line id name found=0 tip=''
    out="$(run_limited "$(soa_net_secs 1)" msg_git -C "$MSG_DIR" ls-remote --heads -- "$BRAIN_DEST_RAW" "$want" 2>/dev/null)" || return 1
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        id="${line%%[[:space:]]*}"
        name="${line#*[[:space:]]}"
        name="${name#"${name%%[![:space:]]*}"}"
        msg_blob_ok "$id" || return 1
        [ "$name" = "$want" ] || continue
        found=$((found + 1))
        tip="$id"
    done <<<"$out"
    [ "$found" -le 1 ] || return 1
    printf '%s\n' "$tip"
}

# Bring the objects for TIP here without touching any ref, FETCH_HEAD or
# remote-tracking name (newer git updates origin/main on its own when the
# address matches a remote, unless --refmap= is empty).
_msg_fetch_tip() {
    local tip="$1"
    _msg_have_commit "$tip" && return 0
    run_limited "$(soa_net_secs 1)" msg_git -C "$MSG_DIR" fetch --quiet --no-write-fetch-head --no-tags --refmap= -- "$BRAIN_DEST_RAW" "refs/heads/$BRAIN_DEST_BRANCH" >/dev/null 2>&1
    _msg_have_commit "$tip"
}

# Find the newest save online and make sure it is here. Sets MSG_TIP.
# 0 = ok, 1 = could not reach it, 2 = the branch is not online yet.
msg_sync() {
    local tip try
    for try in 1 2; do
        tip="$(_msg_remote_tip)" || continue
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
    msg_git -C "$MSG_DIR" cat-file -e "$MSG_TIP^{tree}" 2>/dev/null || return 1
    while IFS= read -r -d '' rec; do
        meta="${rec%%$'\t'*}"
        name="${rec#*$'\t'}"
        read -r mode type sha <<<"$meta"
        [ "$mode" = 100644 ] && [ "$type" = blob ] || continue
        msg_blob_ok "$sha" || continue
        name="${name#"$rel"/}"
        case "$name" in */*|'') continue ;; esac
        MSG_LS_NAME+=("$name") MSG_LS_BLOB+=("$sha")
    done < <(msg_git -C "$MSG_DIR" ls-tree -z --full-tree "$MSG_TIP" -- "$rel/" 2>/dev/null)
}

# Read the messages folder at MSG_TIP into MSG_FILE, MSG_IDS and MSG_REC, and
# index the receipts once: MSG_BEST_RANK and MSG_BEST_WHO (the furthest receipt
# per message id), MSG_ANY ("id|kind" -> one giver) and MSG_RECS_OF (id ->
# lines of "kind|who").
# MSG_ORDER: the loaded message ids, oldest first, in the order the saves
# that added them were made (one look at the history), never by the time in
# a name: two messages sent in the same second keep the order they arrived
# in. Ids added in one save, or not found in the history, are ordered by name
# (those not found first).
msg_ids_by_arrival() {
    local p id rest n=0
    local -A at=()
    MSG_ORDER=()
    while IFS= read -r p; do
        rest="${p#"$MSG_REL"/}"
        [ "$rest" != "$p" ] || continue
        case "$rest" in */* | '') continue ;; esac
        id="${rest%.md}"
        [ -n "${MSG_FILE["$id.md"]+x}" ] && [ -z "${at[$id]+x}" ] || continue
        n=$((n + 1)); at["$id"]="$n"
    done < <(msg_git -C "$MSG_DIR" log --reverse --no-renames --diff-filter=A --format= --name-only "$MSG_TIP" -- "$MSG_REL" 2>/dev/null)
    mapfile -t MSG_ORDER < <(for id in "${MSG_IDS[@]}"; do printf '%s\t%s\n' "${at[$id]:-0}" "$id"; done | LC_ALL=C sort -t $'\t' -k1,1n -k2,2 | cut -f2)
}

msg_load() {
    local i name rank
    MSG_IDS=()
    declare -gA MSG_FILE=() MSG_REC=() MSG_BEST_RANK=() MSG_BEST_WHO=() MSG_ANY=() MSG_RECS_OF=()
    MSG_FILE=() MSG_REC=() MSG_BEST_RANK=() MSG_BEST_WHO=() MSG_ANY=() MSG_RECS_OF=()
    msg_ls "$MSG_REL" || return 1
    for ((i = 0; i < ${#MSG_LS_NAME[@]}; i++)); do
        name="${MSG_LS_NAME[i]}"
        MSG_FILE["$name"]="${MSG_LS_BLOB[i]}"
        if msg_file_is_receipt "$name"; then
            MSG_REC["$MSG_R_ID|$MSG_R_KIND|$MSG_R_WHO"]="${MSG_LS_BLOB[i]}"
            MSG_ANY["$MSG_R_ID|$MSG_R_KIND"]="$MSG_R_WHO"
            MSG_RECS_OF["$MSG_R_ID"]+="$MSG_R_KIND|$MSG_R_WHO"$'\n'
            case "$MSG_R_KIND" in seen) rank=1 ;; taken) rank=2 ;; done) rank=3 ;; *) rank=0 ;; esac
            if [ "$rank" -gt "${MSG_BEST_RANK["$MSG_R_ID"]:-0}" ]; then
                MSG_BEST_RANK["$MSG_R_ID"]="$rank"
                MSG_BEST_WHO["$MSG_R_ID"]="$MSG_R_WHO"
            fi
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
    size="$(msg_git -C "$MSG_DIR" cat-file -s "$blob" 2>/dev/null)" || return 1
    head -c "$MSG_MAX_BYTES" < <(msg_git -C "$MSG_DIR" cat-file blob "$blob" 2>/dev/null) | msg_clean_stream
    if [ "$size" -gt "$MSG_MAX_BYTES" ]; then printf '\n(Cut short: the rest is not shown.)\n'; fi
}

# The furthest receipt for ID: sets MSG_S_RANK (0-3) and MSG_S_WHO (who gave it).
msg_state_of() {
    MSG_S_RANK="${MSG_BEST_RANK["$1"]:-0}"
    MSG_S_WHO="${MSG_BEST_WHO["$1"]:-}"
}

# Does a receipt of KIND by WHO exist for ID?
msg_has_receipt() { [ -n "${MSG_REC["$1|$2|$3"]+x}" ]; }

# Is there a receipt of KIND for ID from anyone? Sets MSG_S_WHO to one giver.
msg_any_receipt() {
    MSG_S_WHO="${MSG_ANY["$1|$2"]:-}"
    [ -n "${MSG_ANY["$1|$2"]+x}" ]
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
    msg_git -C "$MSG_DIR" read-tree "$MSG_TIP" >/dev/null 2>&1 || return 1
    for ((i = 0; i < ${#MSG_ADD_PATH[@]}; i++)); do
        sha="${MSG_ADD_BLOB[i]}"
        if [ -z "$sha" ]; then
            sha="$(printf '%s\n' "${MSG_ADD_TEXT[i]}" | msg_git -C "$MSG_DIR" hash-object -w --no-filters --stdin 2>/dev/null)" || return 1
        fi
        msg_blob_ok "$sha" || return 1
        msg_git -C "$MSG_DIR" update-index --add --cacheinfo "100644,$sha,${MSG_ADD_PATH[i]}" >/dev/null 2>&1 || return 1
    done
    for ((i = 0; i < ${#MSG_DEL_PATH[@]}; i++)); do
        msg_git -C "$MSG_DIR" update-index --force-remove -- "${MSG_DEL_PATH[i]}" >/dev/null 2>&1 || return 1
    done
    tree="$(msg_git -C "$MSG_DIR" write-tree 2>/dev/null)" || return 1
    msg_git -C "$MSG_DIR" -c commit.gpgsign=false commit-tree "$tree" -p "$MSG_TIP" -m "$MSG_SUBJECT" 2>/dev/null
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
        size="$(msg_git -C "$MSG_DIR" cat-file -s "$nsha" 2>/dev/null)" || { MSG_WHY=shape; return 1; }
        [ "$size" -lt "$MSG_MAX_BYTES" ] || { MSG_WHY=size; return 1; }
        text="$(msg_git -C "$MSG_DIR" cat-file blob "$nsha" 2>/dev/null)" || { MSG_WHY=shape; return 1; }
        if msg_text_private "$text"; then MSG_WHY=private; return 1; fi
        MSG_C_ADDED["$MSG_C_NAME"]="$nsha"
        MSG_C_ADDN["$MSG_C_NAME"]=$((${MSG_C_ADDN["$MSG_C_NAME"]:-0} + 1))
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

# Does the save hold exactly one parent, and is it the tip? MSG_WHY is
# "parent" when the save is not of that shape (refused) and "moved" when it is
# built on something else than the tip (try again from the real tip).
_msg_check_parent() {
    local commit="$1" parent="$2" self p1 extra
    read -r self p1 extra < <(msg_git -C "$MSG_DIR" rev-list --parents -n 1 "$commit" -- 2>/dev/null)
    if [ "$self" != "$commit" ] || [ -z "$p1" ] || [ -n "$extra" ]; then MSG_WHY=parent; return 1; fi
    if [ "$p1" != "$parent" ]; then MSG_WHY=moved; return 1; fi
}

# After a tidy: every file removed came back once, unchanged, in the archive,
# and every file added to the archive is one of those. Counted per name, so two
# archive files of one name can never hide behind each other.
_msg_check_moves() {
    local name total=0 n
    for n in "${!MSG_C_ADDN[@]}"; do total=$((total + MSG_C_ADDN[$n])); done
    [ "$total" -eq "${#MSG_C_REMOVED[@]}" ] || return 1
    for name in "${!MSG_C_REMOVED[@]}"; do
        [ -n "${MSG_C_REMOVED[$name]}" ] || return 1
        [ "${MSG_C_ADDN[$name]:-0}" -eq 1 ] || return 1
        [ "${MSG_C_ADDED[$name]:-}" = "${MSG_C_REMOVED[$name]}" ] || return 1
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
    declare -gA MSG_C_ADDED=() MSG_C_ADDN=() MSG_C_REMOVED=()
    MSG_C_ADDED=() MSG_C_ADDN=() MSG_C_REMOVED=()
    msg_blob_ok "$commit" || { MSG_WHY=parent; return 1; }
    msg_blob_ok "$parent" || { MSG_WHY=parent; return 1; }
    _msg_check_parent "$commit" "$parent" || return 1
    list="$(mktemp "${TMPDIR:-/tmp}/soa-msg.XXXXXX")" || { MSG_WHY=shape; return 1; }
    if ! msg_git -C "$MSG_DIR" diff-tree -r --no-renames --raw -z "$parent" "$commit" -- >"$list" 2>/dev/null; then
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

# The one-off name the push goes through. Nothing may be set for it.
MSG_PUSH_REMOTE=soa-msg-send

# Status 0 when no git setting at all (any level) exists for the one-off name.
_msg_remote_name_clear() {
    local out rc
    out="$(msg_git -C "$MSG_DIR" config --get-regexp "^remote[.]${MSG_PUSH_REMOTE}[.]" 2>/dev/null)"
    rc=$?
    [ "$rc" -eq 1 ] && [ -z "$out" ]
}

# msg_push COMMIT [MODE] (MODE = normal or tidy)
# Applies every rule itself, whatever the caller already checked:
#  - the one concrete approved address, found again right now (a refusal
#    there is a refusal here), and nothing set on this computer for the
#    one-off name the send goes through;
#  - the branch's real tip is asked of that address just before sending, and
#    the save must have exactly that one parent (no parent is taken on trust);
#  - never forced, hooks off, never asks for a password, replacement objects off;
#  - compared with that parent it only adds plain files (100644), directly in
#    the messages folder (or its helpers folder), with names of the allowed
#    shapes, each under 64 KB, and none that looks private. In tidy mode it
#    only moves old files into the archive, one for one.
# 0 = sent, 2 = refused (nothing sent, the reason was printed), 3 = not sent,
# try again (the online copy moved, or no connection).
msg_push() {
    local commit="$1" MSG_MODE="${2:-normal}" MSG_WHY='' tip
    case "$MSG_MODE" in normal|tidy) ;; *) msg_say_refused; return 2 ;; esac
    msg_ready || return 2
    if ! _msg_remote_name_clear; then
        msg_err 'Could not send: a git setting on this computer is in the way.'
        return 2
    fi
    tip="$(_msg_remote_tip)" || return 3
    [ -n "$tip" ] || return 3
    if ! msg_check_commit "$commit" "$tip"; then
        [ "$MSG_WHY" != moved ] || return 3
        msg_say_refused
        return 2
    fi
    # The address is given as a one-off remote with no fetch rule, so newer git
    # has no remote-tracking name (origin/main) to move when this goes through.
    run_limited "$(soa_net_secs 3)" msg_git -C "$MSG_DIR" -c core.hooksPath=/dev/null -c push.followTags=false \
        -c "remote.$MSG_PUSH_REMOTE.url=$BRAIN_DEST_RAW" \
        push --quiet --no-verify --no-follow-tags --no-recurse-submodules -- \
        "$MSG_PUSH_REMOTE" "$commit:refs/heads/$BRAIN_DEST_BRANCH" >/dev/null 2>&1 || return 3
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
        msg_push "$commit" "$mode"; rc=$?
        case "$rc" in 0) return 0 ;; 2) return 1 ;; esac
    done
    msg_err 'Could not send just now. Please try again.'
    return 1
}
