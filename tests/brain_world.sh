#!/usr/bin/env bash
# Shared set-up for the "bringing notes together" tests (A22). Not a test
# itself: those tests source it after helpers.sh and t_sandbox. A local bare
# repository stands in for GitHub; computers A, B and C are clones of it, each
# with its own settings and state folder. Nothing outside the test's folder.
# shellcheck disable=SC2034,SC2154

: "${T_TMP:?source brain_world.sh after t_sandbox}"

unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_NET_TIMEOUT=5 SOA_BRAIN_LOCK_WAIT=2

ORIGIN="$T_TMP/origin.git"
BA="$HOME/Work/brain a"
BB="$HOME/Work/brain b"
BC="$HOME/Work/brain c"

# A fresh online copy with a first save, and three computers cloned from it.
new_world() {
    local c
    rm -rf "$ORIGIN" "$BA" "$BB" "$BC" "$T_TMP/seed" "$T_TMP/cfg" "$T_TMP/state"
    git init -q --bare "$ORIGIN"
    git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
    git clone -q "$ORIGIN" "$T_TMP/seed" 2>/dev/null
    git -C "$T_TMP/seed" symbolic-ref HEAD refs/heads/main
    mkdir -p "$T_TMP/seed/notes/daily" "$T_TMP/seed/notes/topics"
    printf 'hello\n' >"$T_TMP/seed/notes/daily/a.md"
    printf 'line one\nline two\nline three\n' >"$T_TMP/seed/notes/topics/shared.md"
    printf 'NAME=Anton\n' >"$T_TMP/seed/brain.conf"
    git -C "$T_TMP/seed" add -A && git -C "$T_TMP/seed" commit -q -m first && git -C "$T_TMP/seed" push -q -u origin main
    rm -rf "$T_TMP/seed"
    for c in a b c; do
        git clone -q "$ORIGIN" "$(brain_of "$c")" 2>/dev/null
        mkdir -p "$T_TMP/cfg/$c" "$T_TMP/state/$c"
        printf 'BRAIN_DIR=%s\nBRAIN_NAME=brain\n' "$(brain_of "$c")" >"$T_TMP/cfg/$c/config"
    done
    export SOA_CONFIG_DIR="$T_TMP/cfg/a" SOA_STATE_DIR="$T_TMP/state/a"
}

brain_of() { case "$1" in a) printf '%s' "$BA" ;; b) printf '%s' "$BB" ;; c) printf '%s' "$BC" ;; esac; }

# on COMPUTER COMMAND...: run as computer a, b or c (its own settings and state).
on() {
    local c="$1"
    shift
    SOA_CONFIG_DIR="$T_TMP/cfg/$c" SOA_STATE_DIR="$T_TMP/state/$c" "$@"
}

online_tip() { git -C "$ORIGIN" rev-parse refs/heads/main; }
head_of() { git -C "$(brain_of "$1")" rev-parse HEAD; }
online_file() { git -C "$ORIGIN" show "refs/heads/main:$1" 2>/dev/null; }

# A change saved and sent from a computer with plain git (as another tool would).
plain_send() {
    local c="$1" rel="$2" text="$3" d
    d="$(brain_of "$c")"
    mkdir -p "$(dirname "$d/$rel")"
    printf '%s\n' "$text" >"$d/$rel"
    git -C "$d" add -- "$rel" && git -C "$d" commit -q -m "plain $rel" && git -C "$d" push -q origin HEAD:main
}

# Everything that must stay the same when "nothing here was changed".
snap_brain() {
    local d="$1"
    git -C "$d" rev-parse HEAD
    git -C "$d" ls-files -s
    git -C "$d" --no-optional-locks status --porcelain=v1 --untracked-files=all
    (cd "$d" && find . -path ./.git -prune -o -type f -print0 | LC_ALL=C sort -z | xargs -0 -r git hash-object --)
    [ -e "$d/.git/MERGE_HEAD" ] && echo MERGE_HEAD
    return 0
}

# Remember the place a computer's brain is sent to, as a person's approved send would.
_confirm_here() { brain_join_target "$1" && brain_place_remember "$1" "$BRAIN_DEST_LOCAL" "$BRAIN_DEST_RAW" "$BRAIN_DEST_BRANCH"; }
confirm_place() { on "$1" _confirm_here "$(brain_of "$1")"; }

# A message sent from a computer, straight to the online copy.
msg_from() { printf '%s\n' "$3" | on "$1" soa_msg_main send --as "$2" --to helper-one >/dev/null 2>&1; }

# A "git" first on PATH that runs the real one, but first does one thing when
# a given git command starts: STUB_GIT_ON=word (merge, push), STUB_GIT_DO=
# signal NAME PID, stop NAME PID (signal, then do not run git at all),
# after FILE (run git, then add a line to FILE), killafter PID (run git,
# then KILL PID), or sleep SECONDS. It logs each such start to STUB_GIT_LOG.
REAL_GIT="$(command -v git)"
git_stub_on() {
    t_stub git <<EOS
#!/bin/bash
for a in "\$@"; do
    if [ "\$a" = "\${STUB_GIT_ON:-none}" ]; then
        printf '%s\\n' "\$a" >>"\${STUB_GIT_LOG:-/dev/null}"
        case "\${STUB_GIT_DO:-}" in
            signal\ *) read -r _ s p <<<"\$STUB_GIT_DO"; kill -s "\$s" "\$p" ;;
            stop\ *) read -r _ s p <<<"\$STUB_GIT_DO"; kill -s "\$s" "\$p"; exit 1 ;;
            after\ *) "$REAL_GIT" "\$@"; r=\$?; printf 'changed\\n' >>"\${STUB_GIT_DO#after }"; exit "\$r" ;;
            killafter\ *) read -r _ p <<<"\$STUB_GIT_DO"; "$REAL_GIT" "\$@"; r=\$?; kill -s KILL "\$p"; exit "\$r" ;;
            sleep\ *) sleep "\${STUB_GIT_DO#sleep }" ;;
        esac
        break
    fi
done
exec "$REAL_GIT" "\$@"
EOS
    hash -r
}
git_stub_off() { rm -f "$T_TMP/bin/git"; hash -r; }
