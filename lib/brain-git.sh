#!/usr/bin/env bash
# The one way the launcher runs git in a brain (and in the messages library,
# through msg_git). A brain is a folder AIs and other tools write to, so
# nothing kept in it may decide what git does for the launcher:
#  - no program kept in the brain runs (hooks: core.hooksPath=/dev/null,
#    which covers post-merge, post-checkout, reference-transaction and all)
#  - submodules are never fetched or sent along (they could go to an
#    address nobody was shown)
#  - no background tidy-up (gc.auto=0, maintenance.auto=false)
#  - no editor, no signing, no password prompt, no file monitor, no replayed
#    old answers (rerere), no shelving of changes during a join (autostash)
#  - replacement objects are off, so what is checked is what is sent
#  - ssh runs in batch mode (never a question), unless the person set their own
# It calls `git` by name (so a test may stand a small script or function in
# front of it, as the message tests do). Locks never leak into git (see soa_with_lock), so a credential cache or
# anything else git starts cannot keep the brain lock.

# ssh never stops to ask (a passphrase, an unknown host): it fails at once
# instead, for the network calls, unless the person set their own way to
# run ssh (GIT_SSH_COMMAND, GIT_SSH or core.sshCommand).
_brain_git_ssh() {
    local a dir=''
    [ -z "${GIT_SSH_COMMAND:-}" ] && [ -z "${GIT_SSH:-}" ] || return 1
    [ "${1:-}" = -C ] && dir="${2:-}"
    for a in "$@"; do
        case "$a" in fetch | push | ls-remote | clone)
            if [ -n "$dir" ]; then brain_git -C "$dir" config --get core.sshCommand >/dev/null 2>&1 && return 1
            else brain_git config --get core.sshCommand >/dev/null 2>&1 && return 1; fi
            return 0 ;;
        esac
    done
    return 1
}

brain_git() {
    local -x GIT_NO_REPLACE_OBJECTS=1 GIT_TERMINAL_PROMPT=0 GIT_EDITOR=: GIT_SEQUENCE_EDITOR=: GIT_MERGE_AUTOEDIT=no
    if _brain_git_ssh "$@"; then local -x GIT_SSH_COMMAND='ssh -o BatchMode=yes'; fi
    git -c core.hooksPath=/dev/null -c submodule.recurse=false -c fetch.recurseSubmodules=false \
        -c push.recurseSubmodules=no -c gc.auto=0 -c maintenance.auto=false -c commit.gpgSign=false \
        -c tag.gpgSign=false -c core.fsmonitor=false -c rerere.enabled=false -c merge.autoStash=false \
        -c core.editor=: "$@"
}

# Network time limits: SOA_NET_TIMEOUT seconds (a plain whole number from 1 to
# 3600, checked before any arithmetic, else 20), times MULT.
soa_net_secs() {
    local base
    base="$(soa_num "${SOA_NET_TIMEOUT:-}" 1 3600 20)"
    printf '%s' "$((base * ${1:-1}))"
}
