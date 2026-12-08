#!/usr/bin/env bash
# Sending saved notes to GitHub: work out one approved destination, review
# everything that would travel, and send exactly one reviewed save. Loaded by
# setup-github.sh (core's load order does not list this file).

# ---- sending saved notes to GitHub -------------------------------------------
# What is shown is what is done. The destination is ONE address, worked out
# once, shown, and then used itself (not the remote's name) for one explicit,
# non-forcing send of one reviewed save. What is outgoing is worked out against
# that exact address and branch, never against some other copy.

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

# Does a web address carry a sign-in (user, token or password)?
_brain_url_has_login() {
    local rest auth
    case "$1" in
        http://*|https://*) rest="${1#*://}"; auth="${rest%%/*}"; [ "${auth#*@}" != "$auth" ] ;;
        *) return 1 ;;
    esac
}

# Does any url.<base>.insteadOf / pushInsteadOf rule (at any config level, as
# git sees them from the brain) start with the beginning of ADDRESS? Then git
# would quietly use another address, so we refuse rather than out-think git.
_brain_url_redirected() {
    local dir="$1" address="$2" rec prefix
    while IFS= read -r -d '' rec; do
        prefix="${rec#*$'\n'}"
        [[ "$address" == "$prefix"* ]] && return 0
    done < <(git -C "$dir" config -z --get-regexp '^url\..*\.(instead|pushinstead)of$' 2>/dev/null)
    return 1
}

# A full address only: https://, ssh://, git@host:path or an absolute folder.
# Never the name of another saved link (git would swap in that link's
# addresses), a bare word or a relative path.
_brain_addr_concrete() {
    local dir="$1" u="$2" r
    case "$u" in
        https://?* | ssh://?* | git@?*:?* | /?*) ;;
        *) return 1 ;;
    esac
    while IFS= read -r r; do
        [ "$u" = "$r" ] && return 1
    done < <(git -C "$dir" remote 2>/dev/null)
    return 0
}

# The single address a send to REMOTE would use. Refuses (BRAIN_DEST_WHY)
# when there is more than one, because git would send to all of them.
_brain_single_push_url() {
    local dir="$1" remote="$2" u
    local -a urls=()
    # The addresses as written in the settings, before any rewrite rule.
    mapfile -t urls < <(git -C "$dir" config --get-all "remote.$remote.pushurl" 2>/dev/null)
    [ "${#urls[@]}" -gt 0 ] || mapfile -t urls < <(git -C "$dir" config --get-all "remote.$remote.url" 2>/dev/null)
    if [ "${#urls[@]}" -ne 1 ] || [ -z "${urls[0]}" ]; then
        BRAIN_DEST_WHY=multi
        return 1
    fi
    u="${urls[0]}"
    case "$u" in -*) BRAIN_DEST_WHY=multi; return 1 ;; esac
    if ! _brain_addr_concrete "$dir" "$u"; then BRAIN_DEST_WHY=concrete; return 1; fi
    if _brain_url_has_login "$u"; then BRAIN_DEST_WHY=login; return 1; fi
    if _brain_url_redirected "$dir" "$u"; then BRAIN_DEST_WHY=redirect; return 1; fi
    BRAIN_DEST_RAW="$u"
    BRAIN_DEST_URL="$(_brain_plain_url "$u")"
}

# Work out the branch and remote a send would use, without asking anything.
# 0 = chosen, 1 = nowhere (BRAIN_DEST_WHY says why), 2 = several saved links
# and none is set up to follow, so the person would be asked (BRAIN_DEST_REMOTES).
_brain_dest_choose() {
    local dir="$1" merge
    BRAIN_DEST_WHY='link'
    BRAIN_DEST_REMOTES=()
    BRAIN_DEST_LOCAL="$(git -C "$dir" symbolic-ref -q --short HEAD 2>/dev/null)" || { BRAIN_DEST_WHY=branch; return 1; }
    BRAIN_DEST_REMOTE="$(git -C "$dir" config "branch.$BRAIN_DEST_LOCAL.remote" 2>/dev/null)"
    merge="$(git -C "$dir" config "branch.$BRAIN_DEST_LOCAL.merge" 2>/dev/null)"
    if [ -n "$BRAIN_DEST_REMOTE" ] && [ "$BRAIN_DEST_REMOTE" != . ] && [ -n "$merge" ]; then
        BRAIN_DEST_BRANCH="${merge#refs/heads/}"
        return 0
    fi
    mapfile -t BRAIN_DEST_REMOTES < <(git -C "$dir" remote 2>/dev/null)
    [ "${#BRAIN_DEST_REMOTES[@]}" -gt 0 ] || return 1
    BRAIN_DEST_REMOTE="${BRAIN_DEST_REMOTES[0]}"
    BRAIN_DEST_BRANCH="$BRAIN_DEST_LOCAL"
    [ "${#BRAIN_DEST_REMOTES[@]}" -gt 1 ] && return 2
    return 0
}

# Sets BRAIN_DEST_LOCAL, _REMOTE, _BRANCH, _RAW (the address used), _URL (the
# address shown). Status 1 = nowhere to send; BRAIN_DEST_WHY says why.
_brain_dest_resolve() {
    local dir="$1" rc i
    _brain_dest_choose "$dir"
    rc=$?
    [ "$rc" -ne 1 ] || return 1
    if [ "$rc" -eq 2 ]; then
        ui_pick 'Which GitHub copy should the notes go to?' 1 "${BRAIN_DEST_REMOTES[@]}" || return 1
        [ "$UI_CHOICE" -ge 1 ] 2>/dev/null || return 1
        i=$((UI_CHOICE - 1))
        BRAIN_DEST_REMOTE="${BRAIN_DEST_REMOTES[i]}"
    fi
    case "$BRAIN_DEST_REMOTE" in -*) return 1 ;; esac
    git check-ref-format "refs/heads/$BRAIN_DEST_BRANCH" 2>/dev/null || return 1
    _brain_single_push_url "$dir" "$BRAIN_DEST_REMOTE"
}

# One plain line for Brain settings, from the same rules the send uses.
_brain_dest_line() {
    local dir="$1" rc
    _brain_dest_choose "$dir"
    rc=$?
    if [ "$rc" -eq 2 ]; then printf 'more than one place is saved, so I will ask you which one when you send'; return 0; fi
    if [ "$rc" -eq 1 ]; then
        if [ "$BRAIN_DEST_WHY" = branch ]; then printf 'nowhere (your brain is not on a normal branch)'; else printf 'nowhere (kept on this computer only)'; fi
        return 0
    fi
    if _brain_single_push_url "$dir" "$BRAIN_DEST_REMOTE"; then printf '%s' "$BRAIN_DEST_URL"; return 0; fi
    case "$BRAIN_DEST_WHY" in
        multi) printf 'not sure (it has more than one place to send to)' ;;
        redirect) printf 'not sure (this computer redirects that address)' ;;
        login) printf 'not sure (the address has a password inside it)' ;;
        *) printf 'not sure (the link is not a full GitHub address)' ;;
    esac
}

_brain_explain_no_dest() {
    case "$BRAIN_DEST_WHY" in
        branch) ui_note 'Your brain is not on a normal branch, so nothing can be sent.' ;;
        multi) ui_warn 'This GitHub link has more than one place to send to, and I will not choose for you. Nothing was sent. Ask your AI to leave just one.' ;;
        redirect) ui_warn 'This computer is set to redirect that GitHub address to somewhere else, so nothing was sent. Ask your AI to look at the "url" settings in your git setup.' ;;
        concrete) ui_warn 'The GitHub link is not a full address (it is a short name, or another link, or a relative folder), so I will not use it. Nothing was sent. Ask your AI to put the full address in.' ;;
        login) ui_warn 'The GitHub address has a password or sign-in inside it, so I will not use it. Nothing was sent. Ask your AI to change it.' ;;
        *) ui_note 'Your brain is not linked to GitHub, so these notes are kept on this computer only.' ;;
    esac
}

# The exact commit id of branch BRANCH at the approved address. ls-remote
# patterns match the END of names, so the output is filtered here for the one
# exact full name. Prints the id, or nothing when the branch is absent.
# Status 1 = could not find out, or the answer was inconsistent.
_brain_remote_tip() {
    local dir="$1" want="refs/heads/$BRAIN_DEST_BRANCH" out line id name found=0 tip=''
    out="$(run_limited "${SOA_NET_TIMEOUT:-20}" env GIT_TERMINAL_PROMPT=0 git -C "$dir" ls-remote --heads -- "$BRAIN_DEST_RAW" "$want" 2>/dev/null)" || return 1
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        id="${line%%[[:space:]]*}"
        name="${line#*[[:space:]]}"
        name="${name#"${name%%[![:space:]]*}"}"
        [[ "$id" =~ ^[0-9a-f]{40,64}$ ]] || return 1
        [ "$name" = "$want" ] || continue
        found=$((found + 1))
        tip="$id"
    done <<<"$out"
    [ "$found" -le 1 ] || return 1
    printf '%s\n' "$tip"
}

# Make sure commit TIP is here. Nothing is stored: no ref, no FETCH_HEAD.
_brain_have_commit() {
    git -C "$1" cat-file -e "$2^{commit}" >/dev/null 2>&1
}

_brain_fetch_tip() {
    local dir="$1" tip="$2"
    _brain_have_commit "$dir" "$tip" && return 0
    run_limited "${SOA_NET_TIMEOUT:-20}" env GIT_TERMINAL_PROMPT=0 git -C "$dir" fetch --quiet --no-write-fetch-head --no-tags --refmap= -- "$BRAIN_DEST_RAW" "refs/heads/$BRAIN_DEST_BRANCH" >/dev/null 2>&1
    _brain_have_commit "$dir" "$tip"
}

# What is at the approved address now? Sets BRAIN_DEST_STATE to one of
#   absent (reachable, branch not there), same (it holds all of ours),
#   behind (we are ahead of it), ahead (it has things we do not),
#   unknown (could not find out, or the answers did not agree)
# and BRAIN_OUT_ARGS, what to list: only what the address lacks, or the
# whole history unless the state is plain. No temporary refs are used.
_brain_dest_state() {
    local dir="$1" sha="$2" tip try
    BRAIN_OUT_ARGS=("$sha")
    BRAIN_DEST_STATE=unknown
    for try in 1 2; do
        tip="$(_brain_remote_tip "$dir")" || return 0
        if [ -z "$tip" ]; then BRAIN_DEST_STATE=absent; return 0; fi
        _brain_fetch_tip "$dir" "$tip" && break
        tip=''
    done
    [ -n "$tip" ] || return 0
    if [ "$tip" = "$sha" ] || git -C "$dir" merge-base --is-ancestor "$sha" "$tip" 2>/dev/null; then
        BRAIN_DEST_STATE=same
    elif git -C "$dir" merge-base --is-ancestor "$tip" "$sha" 2>/dev/null; then
        BRAIN_DEST_STATE=behind
        BRAIN_OUT_ARGS=("$tip..$sha")
    else
        BRAIN_DEST_STATE=ahead
    fi
}

# Every path (and new content) a save touches, merges against every parent.
# Prints "newsha<TAB>path" lines, NUL separated pairs.
_brain_commit_changes() {
    git -C "$1" diff-tree -m --no-commit-id --raw -r -z --no-renames --root "$2" 2>/dev/null
}

# Review one save: note folders only? anything private-looking, even if it
# was deleted in a later save? Sets BRAIN_OUT_OUTSIDE and BRAIN_OUT_PRIVATE.
_brain_review_commit() {
    local dir="$1" c="$2" meta path new
    while IFS= read -r -d '' meta && IFS= read -r -d '' path; do
        read -r _ _ _ new _ <<<"$meta"
        _brain_in_notes "$path" || BRAIN_OUT_OUTSIDE=1
        if [ "${new//0/}" != "" ] && _brain_blob_is_lfs "$dir" "$new"; then BRAIN_OUT_LFS=1; fi
        if _brain_secret_name "$path"; then BRAIN_OUT_PRIVATE+=("$path"); continue; fi
        [ "${new//0/}" = "" ] && continue
        if [ "$(git -C "$dir" cat-file -s "$new" 2>/dev/null || echo 0)" -gt "$_BRAIN_MAX_CHECK" ] \
            || git -C "$dir" cat-file -p "$new" 2>/dev/null | _brain_stream_secret; then
            BRAIN_OUT_PRIVATE+=("$path")
        fi
    done < <(_brain_commit_changes "$dir" "$c")
    return 0
}

# One screenful at a time when the list is long.
_brain_page_note() {
    BRAIN_PAGE_LINES=$((${BRAIN_PAGE_LINES:-0} + 1))
    if [ $((BRAIN_PAGE_LINES % 20)) -eq 0 ]; then ui_pause 'Press any key for more...'; printf '\n'; fi
    ui_note "$1"
}

# Paths of one save, de-duplicated, into BRAIN_LIST_PATHS. They are all read
# first: showing them reads the keyboard (paging), which must never share an
# input with the list itself.
_brain_collect_paths() {
    local dir="$1" c="$2" path i dup
    BRAIN_LIST_PATHS=()
    while IFS= read -r -d '' path; do
        dup=0
        for ((i = 0; i < ${#BRAIN_LIST_PATHS[@]}; i++)); do [ "${BRAIN_LIST_PATHS[i]}" = "$path" ] && dup=1; done
        [ "$dup" -eq 1 ] || BRAIN_LIST_PATHS+=("$path")
    done < <(git -C "$dir" diff-tree -m --no-commit-id --name-only -r -z --no-renames --root "$c" 2>/dev/null)
}

_brain_list_commit() {
    local dir="$1" c="$2" i
    _brain_collect_paths "$dir" "$c"
    _brain_page_note "  $(_brain_show "$(git -C "$dir" log -1 --format='%ad  %s' --date=short "$c")")"
    for ((i = 0; i < ${#BRAIN_LIST_PATHS[@]}; i++)); do
        _brain_page_note "      $(_brain_show "${BRAIN_LIST_PATHS[i]}")"
    done
    return 0
}

_brain_show_outgoing() {
    local dir="$1" saved="$2" c earlier=0 i
    BRAIN_PAGE_LINES=0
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
    BRAIN_OUT_LFS=0
    _brain_note_rels "$dir" || return 1
    for ((i = 0; i < ${#BRAIN_OUT_COMMITS[@]}; i++)); do
        _brain_review_commit "$dir" "${BRAIN_OUT_COMMITS[i]}"
    done
    if [ "$BRAIN_OUT_LFS" = 1 ]; then _brain_lfs_stop send "$saved"; return 1; fi
    _brain_show_outgoing "$dir" "$saved"
    if [ "${#BRAIN_OUT_PRIVATE[@]}" -gt 0 ]; then
        ui_warn 'Something waiting to be sent looks private (a password or key), so nothing was sent:'
        for ((i = 0; i < ${#BRAIN_OUT_PRIVATE[@]}; i++)); do ui_note "  $(_brain_show "${BRAIN_OUT_PRIVATE[i]}")"; done
        ui_note 'Your notes stay saved on this computer. Ask your AI to help take it out of the saved history first.'
        return 1
    fi
    return 0
}

# Send exactly SHA to the address RAW (branch BRANCH). Not forced; nothing
# else goes along. Run under the brain lock. 0 = sent (BRAIN_SENT=1).
# Hooks are switched off (core.hooksPath, --no-verify): a pre-push hook in the
# brain is code that could send somewhere else after the person approved one
# address, and the review above replaces it.
_brain_push_exact() {
    local dir="$1" raw="$2" branch="$3" sha="$4" remote="$5" local_branch="$6" out rc fetch tracking
    out="$(mktemp)" || return 1
    run_limited $((${SOA_NET_TIMEOUT:-20} * 3)) env GIT_TERMINAL_PROMPT=0 \
        git -C "$dir" -c core.hooksPath=/dev/null -c push.followTags=false \
        push --quiet --no-verify --no-follow-tags -- "$raw" "$sha:refs/heads/$branch" >"$out" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ]; then
        BRAIN_SENT=1
        tracking="refs/remotes/$remote/$branch"
        fetch="$(git -C "$dir" config --get "remote.$remote.url" 2>/dev/null)"
        # Keep what we know in step, as git itself would (never through a link).
        if [ "$fetch" = "$raw" ] && git check-ref-format "$tracking" 2>/dev/null; then
            git -C "$dir" update-ref --no-deref "$tracking" "$sha" >/dev/null 2>&1
            git -C "$dir" rev-parse -q --verify "$local_branch@{u}" >/dev/null 2>&1 \
                || git -C "$dir" branch --quiet --set-upstream-to="$remote/$branch" "$local_branch" >/dev/null 2>&1
        fi
        ui_tick "Sent to $(_brain_plain_url "$raw")"
    elif grep -qaiE 'rejected|non-fast-forward|fetch first' "$out"; then
        ui_warn 'The place you send to has newer notes than this computer, so nothing was sent. Close your AIs, open Son of Anton again to download them, then save again.'
    else
        ui_warn 'I could not reach that address just now (no internet, or you are not signed in). Your notes are safe on this computer.'
    fi
    rm -f "$out"
    return "$rc"
}

# Under the lock, immediately before every send: no AI at work in the brain,
# and still exactly the one address that was shown.
_brain_push_checked() {
    local dir="$1" sha="$2"
    if ai_active_in "$dir"; then
        ui_warn 'An AI started working in your brain while you were deciding, so nothing was sent. Please try again when it has finished.'
        return 1
    fi
    if ! _brain_single_push_url "$dir" "$BRAIN_DEST_REMOTE"; then
        if [ "$BRAIN_DEST_WHY" = concrete ]; then _brain_explain_no_dest; return 1; fi
        ui_warn 'The GitHub address changed while you were deciding, so nothing was sent. Please try again.'
        return 1
    fi
    if [ "$BRAIN_DEST_RAW" != "$BRAIN_APPROVED_RAW" ]; then
        ui_warn 'The GitHub address changed while you were deciding, so nothing was sent. Please try again.'
        return 1
    fi
    _brain_push_exact "$dir" "$BRAIN_DEST_RAW" "$BRAIN_DEST_BRANCH" "$sha" "$BRAIN_DEST_REMOTE" "$BRAIN_DEST_LOCAL"
}

# Show what is at the destination, and say so when it cannot be known.
_brain_explain_state() {
    case "$BRAIN_DEST_STATE" in
        absent) ui_note "The branch $BRAIN_DEST_BRANCH is not there yet, so everything saved so far will go." ;;
        unknown) ui_warn 'I could not reach GitHub to see what is already there (or the answer did not make sense), so nothing was sent. Your notes are safe on this computer.' ;;
        ahead) ui_warn 'The place you send to has newer notes than this computer, so nothing was sent. Close your AIs, open Son of Anton again to download them, then save again.' ;;
        same) ui_tick "Everything is already at $BRAIN_DEST_URL" ;;
    esac
}

# Work out where a send would go, show it with every save that would travel,
# and send only the reviewed save after a yes. SAVED = the save just made
# (empty when there was nothing new). 0 = sent or declined, 1 = stopped.
_brain_offer_send() {
    local dir="$1" saved="$2" trusted="${3:-}" sha def=y q rc
    BRAIN_SENT=0
    sha="$(git -C "$dir" rev-parse --verify -q HEAD)" || { ui_note 'Nothing is saved yet, so there is nothing to send.'; return 0; }
    if ! _brain_dest_resolve "$dir"; then
        _brain_explain_no_dest
        [ "$BRAIN_DEST_WHY" = link ] || [ "$BRAIN_DEST_WHY" = branch ]
        return $?
    fi
    BRAIN_APPROVED_RAW="$BRAIN_DEST_RAW"
    _brain_dest_state "$dir" "$sha"
    _brain_explain_state
    case "$BRAIN_DEST_STATE" in same) return 0 ;; unknown|ahead) return 1 ;; esac
    mapfile -t BRAIN_OUT_COMMITS < <(git -C "$dir" rev-list --reverse "${BRAIN_OUT_ARGS[@]}" 2>/dev/null)
    ui_say "Ready to send to: $BRAIN_DEST_URL (branch $BRAIN_DEST_BRANCH)"
    _brain_review_all "$dir" "$saved" || return 1
    q="Send ${#BRAIN_OUT_COMMITS[@]} save(s) to that address now?"
    # A first version the launcher has just made from its own starter files is
    # the one case that needs no extra warning (the private scan still ran).
    if [ -n "$trusted" ] && [ "${#BRAIN_OUT_COMMITS[@]}" -eq 1 ] && [ "${BRAIN_OUT_COMMITS[0]}" = "$trusted" ]; then
        BRAIN_OUT_EARLIER=0
        BRAIN_OUT_OUTSIDE=0
    fi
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
