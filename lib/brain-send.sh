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
    done < <(brain_git -C "$dir" config -z --get-regexp '^url\..*\.(instead|pushinstead)of$' 2>/dev/null)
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
    done < <(brain_git -C "$dir" remote 2>/dev/null)
    return 0
}

# The single address a send to REMOTE would use. Refuses (BRAIN_DEST_WHY)
# when there is more than one, because git would send to all of them.
_brain_single_push_url() {
    local dir="$1" remote="$2" u
    local -a urls=()
    # The addresses as written in the settings, before any rewrite rule.
    mapfile -t urls < <(brain_git -C "$dir" config --get-all "remote.$remote.pushurl" 2>/dev/null)
    [ "${#urls[@]}" -gt 0 ] || mapfile -t urls < <(brain_git -C "$dir" config --get-all "remote.$remote.url" 2>/dev/null)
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
    BRAIN_DEST_LOCAL="$(brain_git -C "$dir" symbolic-ref -q --short HEAD 2>/dev/null)" || { BRAIN_DEST_WHY=branch; return 1; }
    BRAIN_DEST_REMOTE="$(brain_git -C "$dir" config "branch.$BRAIN_DEST_LOCAL.remote" 2>/dev/null)"
    merge="$(brain_git -C "$dir" config "branch.$BRAIN_DEST_LOCAL.merge" 2>/dev/null)"
    if [ -n "$BRAIN_DEST_REMOTE" ] && [ "$BRAIN_DEST_REMOTE" != . ] && [ -n "$merge" ]; then
        BRAIN_DEST_BRANCH="${merge#refs/heads/}"
        return 0
    fi
    mapfile -t BRAIN_DEST_REMOTES < <(brain_git -C "$dir" remote 2>/dev/null)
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
        # Back (0, Esc or end of input) is not "not linked": it says nothing.
        ui_pick 'Which GitHub copy should the notes go to?' 1 "${BRAIN_DEST_REMOTES[@]}" || { BRAIN_DEST_WHY=back; return 1; }
        [ "$UI_CHOICE" -ge 1 ] 2>/dev/null || { BRAIN_DEST_WHY=back; return 1; }
        i=$((UI_CHOICE - 1))
        BRAIN_DEST_REMOTE="${BRAIN_DEST_REMOTES[i]}"
    fi
    case "$BRAIN_DEST_REMOTE" in -*) return 1 ;; esac
    brain_git check-ref-format "refs/heads/$BRAIN_DEST_BRANCH" 2>/dev/null || return 1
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
        back) ;;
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
    out="$(run_limited "$(soa_net_secs 1)" brain_git -C "$dir" ls-remote --heads -- "$BRAIN_DEST_RAW" "$want" 2>/dev/null)" || return 1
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
    brain_git -C "$1" cat-file -e "$2^{commit}" >/dev/null 2>&1
}

_brain_fetch_tip() {
    local dir="$1" tip="$2"
    _brain_have_commit "$dir" "$tip" && return 0
    run_limited "$(soa_net_secs 1)" brain_git -C "$dir" fetch --quiet --no-write-fetch-head --no-tags --no-recurse-submodules --refmap= -- "$BRAIN_DEST_RAW" "refs/heads/$BRAIN_DEST_BRANCH" >/dev/null 2>&1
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
    if [ "$tip" = "$sha" ] || brain_git -C "$dir" merge-base --is-ancestor "$sha" "$tip" 2>/dev/null; then
        BRAIN_DEST_STATE=same
    elif brain_git -C "$dir" merge-base --is-ancestor "$tip" "$sha" 2>/dev/null; then
        BRAIN_DEST_STATE=behind
        BRAIN_OUT_ARGS=("$tip..$sha")
    else
        BRAIN_DEST_STATE=ahead
    fi
}

# BRAIN_BASES = the parents save C is compared with. A join is compared only
# with its parents that are already at the destination (BRAIN_OUT_SET holds
# the saves that would travel): what the join brings there, and not the other
# side's notes, which are there already. If every parent travels too, all of
# them. Any other save: its one parent, or none for a first save.
_brain_commit_bases() {
    local dir="$1" c="$2" p
    local -a parts=() parents=()
    BRAIN_BASES=()
    read -r -a parts < <(brain_git -C "$dir" rev-list --parents -n 1 "$c" -- 2>/dev/null)
    parents=("${parts[@]:1}")
    if [ "${#parents[@]}" -le 1 ]; then BRAIN_BASES=("${parents[@]}"); return 0; fi
    for p in "${parents[@]}"; do [ -n "${BRAIN_OUT_SET[$p]+x}" ] || BRAIN_BASES+=("$p"); done
    [ "${#BRAIN_BASES[@]}" -gt 0 ] || BRAIN_BASES=("${parents[@]}")
}

# _brain_commit_diff DIR C DIFF-TREE-OPTIONS...: what save C changes against
# each of its BRAIN_BASES (or everything, for a first save).
_brain_commit_diff() {
    local dir="$1" c="$2" b
    shift 2
    _brain_commit_bases "$dir" "$c"
    if [ "${#BRAIN_BASES[@]}" -eq 0 ]; then
        brain_git -C "$dir" diff-tree --no-commit-id -r -z --no-renames --root "$@" "$c" 2>/dev/null
        return 0
    fi
    for b in "${BRAIN_BASES[@]}"; do
        brain_git -C "$dir" diff-tree --no-commit-id -r -z --no-renames "$@" "$b" "$c" 2>/dev/null
    done
}

# Every path (and new content) a save touches. NUL separated "meta", "path".
_brain_commit_changes() { _brain_commit_diff "$1" "$2" --raw; }

# BRAIN_OUT_SET from BRAIN_OUT_COMMITS.
_brain_out_set() {
    local c
    declare -gA BRAIN_OUT_SET=()
    BRAIN_OUT_SET=()
    for c in "${BRAIN_OUT_COMMITS[@]}"; do BRAIN_OUT_SET["$c"]=1; done
}

# Review one save: note folders only? anything private-looking, even if it
# was deleted in a later save? Sets BRAIN_OUT_OUTSIDE and BRAIN_OUT_PRIVATE.
_brain_review_commit() {
    local dir="$1" c="$2" meta path new
    while IFS= read -r -d '' meta && IFS= read -r -d '' path; do
        read -r _ _ _ new _ <<<"$meta"
        _brain_in_notes "$path" || { BRAIN_OUT_OUTSIDE=1; BRAIN_OUT_OUTSIDE_PATHS+=("$path"); }
        if [ "${new//0/}" != "" ] && _brain_blob_is_lfs "$dir" "$new"; then BRAIN_OUT_LFS=1; fi
        if _brain_secret_name "$path"; then BRAIN_OUT_PRIVATE+=("$path"); continue; fi
        [ "${new//0/}" = "" ] && continue
        if [ "$(brain_git -C "$dir" cat-file -s "$new" 2>/dev/null || echo 0)" -gt "$_BRAIN_MAX_CHECK" ] \
            || brain_git -C "$dir" cat-file -p "$new" 2>/dev/null | _brain_stream_secret; then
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
    done < <(_brain_commit_diff "$dir" "$c" --name-only)
}

_brain_list_commit() {
    local dir="$1" c="$2" i
    _brain_collect_paths "$dir" "$c"
    _brain_page_note "  $(_brain_show "$(brain_git -C "$dir" log -1 --format='%ad  %s' --date=short "$c")")"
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
        elif [ -n "$saved" ] && [ "$c" = "${BRAIN_JOIN_MADE:-}" ]; then ui_say 'Brought together just now with the notes on GitHub:'
        elif [ "$earlier" -eq 0 ]; then earlier=1; ui_say 'These earlier saves will be sent too:'; fi
        _brain_list_commit "$dir" "$c"
        [ "$c" = "$saved" ] || { [ -n "$saved" ] && [ "$c" = "${BRAIN_JOIN_MADE:-}" ]; } || BRAIN_OUT_EARLIER=1
    done
}

# Look through every save that would travel (nothing is shown). Sets
# BRAIN_OUT_OUTSIDE (and _PATHS), BRAIN_OUT_PRIVATE, BRAIN_OUT_LFS.
_brain_review_scan() {
    local dir="$1" i
    BRAIN_OUT_OUTSIDE=0
    BRAIN_OUT_EARLIER=0
    BRAIN_OUT_PRIVATE=()
    BRAIN_OUT_LFS=0
    BRAIN_OUT_OUTSIDE_PATHS=()
    _brain_out_set
    _brain_note_rels "$dir" || return 1
    for ((i = 0; i < ${#BRAIN_OUT_COMMITS[@]}; i++)); do
        _brain_review_commit "$dir" "${BRAIN_OUT_COMMITS[i]}"
    done
}

_brain_review_all() {
    local dir="$1" saved="$2" i
    _brain_review_scan "$dir" || return 1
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

# Send exactly SHA to the address RAW (branch BRANCH). Not forced (so only a
# fast-forward is accepted), nothing else goes along, no submodule. Runs
# WITHOUT the brain lock: it sends a save that is already made and changes
# nothing in the folder, so a chat can start in another window meanwhile.
# Hooks are off (brain_git, --no-verify): a pre-push hook in the brain is code
# that could send somewhere else after the person approved one address.
# 0 = sent, 1 = refused because GitHub moved on (BRAIN_PUSH_WHY=moved) or
# could not reach it (BRAIN_PUSH_WHY=offline).
_brain_push_send() {
    local dir="$1" raw="$2" branch="$3" sha="$4" out rc line flag range old
    BRAIN_PUSH_WHY='' BRAIN_PUSH_NEW=''
    out="$(mktemp)" || { BRAIN_PUSH_WHY=offline; return 1; }
    run_limited "$(soa_net_secs 3)" brain_git -C "$dir" -c push.followTags=false \
        push --porcelain --no-verify --no-follow-tags --no-recurse-submodules -- "$raw" "$sha:refs/heads/$branch" >"$out" 2>&1
    rc=$?
    if [ "$rc" -ne 0 ]; then
        BRAIN_PUSH_WHY=offline
        grep -qaiE 'rejected|non-fast-forward|fetch first' "$out" && BRAIN_PUSH_WHY=moved
    else
        # BRAIN_PUSH_NEW: how many saves GitHub did not have yet (another chat
        # may have sent some or all of them a moment ago). Empty = not known.
        while IFS= read -r line; do
            case "$line" in $'='$'\t'*) BRAIN_PUSH_NEW=0 ;;
                $' '$'\t'* | $'*'$'\t'*)
                    IFS=$'\t' read -r flag _ range <<<"$line"
                    old="${range%%..*}"
                    if [ "$range" = "[new branch]" ]; then BRAIN_PUSH_NEW="$(brain_git -C "$dir" rev-list --count "$sha" 2>/dev/null)"
                    elif [[ "$old" =~ ^[0-9a-f]{4,64}$ ]]; then BRAIN_PUSH_NEW="$(brain_git -C "$dir" rev-list --count "$old..$sha" 2>/dev/null)"; fi ;;
            esac
        done <"$out"
    fi
    rm -f "$out"
    return "$rc"
}

# After a send, briefly under the brain lock: keep what this computer knows
# in step, as git itself would (never through a link), and remember that the
# person sent this brain to this address (see brain_place_remember).
_brain_push_record() {
    local dir="$1" raw="$2" branch="$3" sha="$4" remote="$5" local_branch="$6" approved="${7:-}" fetch tracking
    tracking="refs/remotes/$remote/$branch"
    fetch="$(brain_git -C "$dir" config --get "remote.$remote.url" 2>/dev/null)"
    if [ "$fetch" = "$raw" ] && brain_git check-ref-format "$tracking" 2>/dev/null; then
        brain_git -C "$dir" update-ref --no-deref "$tracking" "$sha" >/dev/null 2>&1
        brain_git -C "$dir" rev-parse -q --verify "$local_branch@{u}" >/dev/null 2>&1 \
            || brain_git -C "$dir" branch --quiet --set-upstream-to="$remote/$branch" "$local_branch" >/dev/null 2>&1
    fi
    [ "$approved" != 1 ] || brain_place_remember "$dir" "$local_branch" "$raw" "$branch"
    return 0
}

# Immediately before every send the person approved: still exactly the one
# address that was shown. Then send, then record.
_brain_push_checked() {
    local dir="$1" sha="$2" rc
    if ! _brain_single_push_url "$dir" "$BRAIN_DEST_REMOTE"; then
        if [ "$BRAIN_DEST_WHY" = concrete ]; then _brain_explain_no_dest; return 1; fi
        ui_warn 'The GitHub address changed while you were deciding, so nothing was sent. Please try again.'
        return 1
    fi
    if [ "$BRAIN_DEST_RAW" != "$BRAIN_APPROVED_RAW" ]; then
        ui_warn 'The GitHub address changed while you were deciding, so nothing was sent. Please try again.'
        return 1
    fi
    if ! _brain_push_send "$dir" "$BRAIN_DEST_RAW" "$BRAIN_DEST_BRANCH" "$sha"; then
        if [ "$BRAIN_PUSH_WHY" = moved ]; then
            ui_warn 'GitHub got newer notes while you were deciding, so nothing was sent. Choose Save my notes now again: it will bring them together and then send.'
        else
            ui_warn 'I could not reach that address just now (no internet, or you are not signed in). Your notes are safe on this computer.'
        fi
        return 1
    fi
    BRAIN_SENT=1
    ui_tick "Sent to $(_brain_plain_url "$BRAIN_DEST_RAW")"
    soa_with_lock brain 10 _brain_push_record "$dir" "$BRAIN_DEST_RAW" "$BRAIN_DEST_BRANCH" "$sha" \
        "$BRAIN_DEST_REMOTE" "$BRAIN_DEST_LOCAL" 1
    rc=$?
    [ "$rc" -eq 0 ] || ui_note 'Sent, but I could not note that on this computer. The next start will catch up.'
    return 0
}

# ---- the place this brain is sent to from this computer ----------------------
# Kept outside the brain (in the launcher's state folder), one line per brain:
# brain folder, local branch, address, branch there. Written only after a send
# the person approved on screen; `soa save` sends only to a place found here.

# One file per brain, in that brain's own settings folder (brain_state_home),
# so two brains never share a line and a brain taken off the list takes it along.
_brain_places_file() { printf '%s/send-places.tsv\n' "$(brain_state_home "$1")"; }

_brain_place_line_ok() { [[ "$1" != *[$'\t\n\r']* ]]; }

# brain_place_remember DIR LOCAL_BRANCH ADDRESS BRANCH
brain_place_remember() {
    local dir key f
    dir="$(resolve_path "$1")" || return 1
    key="$dir"$'\t'"$2"
    for f in "$dir" "$2" "$3" "$4"; do _brain_place_line_ok "$f" || return 1; done
    soa_with_lock config 10 _brain_place_write "$key" "$3"$'\t'"$4" "$dir"
}

_brain_place_write() {
    local key="$1" val="$2" file tmp line
    file="$(_brain_places_file "$3")" || return 1
    mkdir -p "$(dirname "$file")" || return 1
    tmp="$(mktemp "$file.XXXXXX")" || return 1
    if [ -f "$file" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            case "$line" in "$key"$'\t'*) ;; *) printf '%s\n' "$line" ;; esac
        done <"$file" >"$tmp"
    fi
    if printf '%s\t%s\n' "$key" "$val" >>"$tmp" && mv -f -- "$tmp" "$file"; then return 0; fi
    rm -f -- "$tmp"
    return 1
}

# brain_place_confirmed DIR: 0 when the destination worked out now (the
# BRAIN_DEST_* values) is the place the person approved for this brain. An
# approval given before the brain was on the list (the folder-keyed file in
# the state folder) still counts: each line names its own brain folder.
brain_place_confirmed() {
    local dir file line want
    dir="$(resolve_path "$1")" || return 1
    want="$dir"$'\t'"$BRAIN_DEST_LOCAL"$'\t'"$BRAIN_DEST_RAW"$'\t'"$BRAIN_DEST_BRANCH"
    for file in "$(_brain_places_file "$dir")" "$(state_dir)/brain/$(_bguard_key "$dir")/send-places.tsv"; do
        [ -f "$file" ] || continue
        while IFS= read -r line || [ -n "$line" ]; do
            [ "$line" = "$want" ] && return 0
        done <"$file"
    done
    return 1
}

# Show what is at the destination, and say so when it cannot be known.
_brain_explain_state() {
    case "$BRAIN_DEST_STATE" in
        absent) ui_note "The branch $BRAIN_DEST_BRANCH is not there yet, so everything saved so far will go." ;;
        unknown) ui_warn 'I could not reach GitHub to see what is already there (or the answer did not make sense), so nothing was sent. Your notes are safe on this computer.' ;;
        ahead) ui_warn 'GitHub has newer notes than this computer, so nothing was sent. Choose Save my notes now: it will bring them together and then send.' ;;
        same) ui_tick "Everything is already at $BRAIN_DEST_URL" ;;
    esac
}

# Work out where a send would go, show it with every save that would travel,
# and send only the reviewed save after a yes. SAVED = the save just made
# (empty when there was nothing new). 0 = sent or declined, 1 = stopped.
_brain_offer_send() {
    local dir="$1" saved="$2" trusted="${3:-}" sha def=y q
    BRAIN_SENT=0
    sha="$(brain_git -C "$dir" rev-parse --verify -q HEAD)" || { ui_note 'Nothing is saved yet, so there is nothing to send.'; return 0; }
    # BRAIN_DEST_READY = the caller has just worked the destination out (and
    # asked, if there were several), so it is not asked again.
    if [ -z "${BRAIN_DEST_READY:-}" ] && ! _brain_dest_resolve "$dir"; then
        _brain_explain_no_dest
        [ "$BRAIN_DEST_WHY" = link ] || [ "$BRAIN_DEST_WHY" = branch ]
        return $?
    fi
    BRAIN_APPROVED_RAW="$BRAIN_DEST_RAW"
    _brain_dest_state "$dir" "$sha"
    _brain_explain_state
    case "$BRAIN_DEST_STATE" in same) return 0 ;; unknown|ahead) return 1 ;; esac
    mapfile -t BRAIN_OUT_COMMITS < <(brain_git -C "$dir" rev-list --reverse "${BRAIN_OUT_ARGS[@]}" 2>/dev/null)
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
    _brain_push_checked "$dir" "$sha" || return 1
    return 0
}
