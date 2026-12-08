#!/usr/bin/env bash
# Shared set-up for the message tests (lane 2g). Not a test itself: the
# message tests source it after helpers.sh. Everything lives inside the test's
# own temporary folder; a local bare repository stands in for GitHub.
# shellcheck disable=SC2034,SC2154

# Source this after t_sandbox: every path below is inside the test's own folder.
: "${T_TMP:?source msg_world.sh after t_sandbox}"

# Keep the real lane libraries and providers (these tests do not use stand-ins).
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_NET_TIMEOUT=5 SOA_BRAIN_LOCK_WAIT=2

ORIGIN="$T_TMP/origin.git"
BR="$HOME/Work/brain one"        # the first computer's brain (the launcher runs here)
BR2="$HOME/Work/brain two"       # a second computer's brain
CFG1="$T_TMP/cfg1"
CFG2="$T_TMP/cfg2"
SEED="$T_TMP/seed"
MSGS=messages

# A fresh online copy with a first save, and two computers cloned from it.
new_world() {
    rm -rf "$ORIGIN" "$BR" "$BR2" "$SEED" "$CFG1" "$CFG2"
    git init -q --bare "$ORIGIN"
    git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
    git clone -q "$ORIGIN" "$SEED" 2>/dev/null
    git -C "$SEED" symbolic-ref HEAD refs/heads/main
    mkdir -p "$SEED/notes/daily"
    printf 'hello\n' >"$SEED/notes/daily/a.md"
    git -C "$SEED" add -A && git -C "$SEED" commit -q -m first && git -C "$SEED" push -q -u origin main
    git clone -q "$ORIGIN" "$BR" 2>/dev/null
    git clone -q "$ORIGIN" "$BR2" 2>/dev/null
    mkdir -p "$CFG1" "$CFG2"
    printf 'BRAIN_DIR=%s\n' "$BR" >"$CFG1/config"
    printf 'BRAIN_DIR=%s\n' "$BR2" >"$CFG2/config"
    export SOA_CONFIG_DIR="$CFG1"
}

# on_computer 1|2 COMMAND...: run a command as the first or second computer.
on_computer() {
    local n="$1"
    shift
    if [ "$n" = 2 ]; then SOA_CONFIG_DIR="$CFG2" "$@"; else SOA_CONFIG_DIR="$CFG1" "$@"; fi
}

tip() { git -C "$ORIGIN" rev-parse refs/heads/main; }

# Everything that must stay the same on a computer while messages move: files,
# the real index (byte for byte), every ref, HEAD, FETCH_HEAD, the git settings.
snap() {
    local d="$1"
    git -C "$d" --no-optional-locks status --porcelain
    git -C "$d" rev-parse HEAD
    git -C "$d" for-each-ref --format='%(refname) %(objectname)'
    printf 'index %s\n' "$(git hash-object "$d/.git/index")"
    printf 'config %s\n' "$(git hash-object "$d/.git/config")"
    printf 'headfile %s\n' "$(cat "$d/.git/HEAD")"
    if [ -e "$d/.git/FETCH_HEAD" ]; then printf 'fetchhead %s\n' "$(git hash-object "$d/.git/FETCH_HEAD")"; else echo no-fetch-head; fi
    (cd "$d" && find . -path ./.git -prune -o -print | LC_ALL=C sort)
    (cd "$d" && find . -path ./.git -prune -o -type f -exec git hash-object {} +)
}

# run_snap LABEL N COMMAND...: run a command as computer N and check that
# nothing local changed in that computer's brain. Output in T_OUT, status T_RC.
run_snap() {
    local label="$1" n="$2" before after brain
    shift 2
    if [ "$n" = 2 ]; then brain="$BR2"; else brain="$BR"; fi
    before="$(snap "$brain")"
    T_OUT="$(on_computer "$n" "$@" 2>&1)"
    T_RC=$?
    after="$(snap "$brain")"
    t_case "nothing local changed: $label"
    assert_eq "$after" "$before"
}

# send_as N FROM TO TEXT [extra args]: send a message from computer N.
send_as() {
    local n="$1" from="$2" to="$3" text="$4"
    shift 4
    printf '%s\n' "$text" | on_computer "$n" soa_msg_main send --as "$from" --to "$to" "$@" 2>&1
}

# Files in the messages folder online (names only), one per line.
online_files() { git -C "$ORIGIN" ls-tree --name-only "refs/heads/main" -- "$MSGS/" 2>/dev/null | sed "s|^$MSGS/||"; }

# The id of the newest message file online (no receipts).
online_ids() { online_files | grep -v '\.\(seen\|taken\|done\)-by-' | grep '\.md$' | grep -v README | sed 's/\.md$//'; }

# Put a file straight into the online copy, as an outside app would: a commit
# made in a scratch clone and pushed. add_online NAME CONTENT [NAME CONTENT]...
# ADD_DATE (any date git understands) sets the time of that commit.
add_online() {
    local work="$T_TMP/outside" when="${ADD_DATE:-}"
    rm -rf "$work"
    git clone -q "$ORIGIN" "$work" 2>/dev/null
    mkdir -p "$work/$MSGS"
    while [ "$#" -ge 2 ]; do
        mkdir -p "$(dirname "$work/$MSGS/$1")"
        printf '%s\n' "$2" >"$work/$MSGS/$1"
        shift 2
    done
    git -C "$work" add -A
    if [ -n "$when" ]; then
        GIT_COMMITTER_DATE="$when" GIT_AUTHOR_DATE="$when" git -C "$work" commit -q -m outside
    else
        git -C "$work" commit -q -m outside
    fi
    git -C "$work" push -q origin HEAD:main
    rm -rf "$work"
}

# forge PARENT [MODE PATH CONTENT]...: a save on top of PARENT built by hand in
# a throwaway index (not by the code under test). MODE is a git mode, or DEL.
# Prints the new commit id. The objects are stored in the first brain.
forge() {
    local parent="$1" idx="$T_TMP/forge-index" mode path content sha tree
    shift
    rm -f "$idx"
    # Make sure the objects are here (no ref and no FETCH_HEAD are written).
    git -C "$BR" fetch -q --no-write-fetch-head "$ORIGIN" refs/heads/main 2>/dev/null
    GIT_INDEX_FILE="$idx" git -C "$BR" read-tree "$parent" || { echo "forge: cannot read $parent" >&2; return 1; }
    while [ "$#" -ge 3 ]; do
        mode="$1" path="$2" content="$3"
        shift 3
        if [ "$mode" = DEL ]; then
            GIT_INDEX_FILE="$idx" git -C "$BR" update-index --force-remove -- "$path"
        else
            sha="$(printf '%s' "$content" | git -C "$BR" hash-object -w --stdin)"
            GIT_INDEX_FILE="$idx" git -C "$BR" update-index --add --cacheinfo "$mode,$sha,$path"
        fi
    done
    tree="$(GIT_INDEX_FILE="$idx" git -C "$BR" write-tree)" || return 1
    git -C "$BR" commit-tree "$tree" -p "$parent" -m forged
}

# A well-formed message file name and content, for the cases that need one.
GOOD_NAME='20261208-140322-voice-to-network-engineer-abcd.md'
GOOD_BODY=$'to: network-engineer\nfrom: voice\nsent: 2026-12-08T14:03:22Z\n\nHello there.'
