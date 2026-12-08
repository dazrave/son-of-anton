#!/usr/bin/env bash
# The one way the launcher runs git in a brain (and in the messages lane,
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
# It calls `git` by name (so a test may stand a small script or function in
# front of it, as the message tests do). Locks never leak into git (see soa_with_lock), so a credential cache or
# anything else git starts cannot keep the brain lock.

brain_git() {
    local -x GIT_NO_REPLACE_OBJECTS=1 GIT_TERMINAL_PROMPT=0 GIT_EDITOR=: GIT_SEQUENCE_EDITOR=: GIT_MERGE_AUTOEDIT=no
    git -c core.hooksPath=/dev/null -c submodule.recurse=false -c fetch.recurseSubmodules=false \
        -c push.recurseSubmodules=no -c gc.auto=0 -c maintenance.auto=false -c commit.gpgSign=false \
        -c tag.gpgSign=false -c core.fsmonitor=false -c rerere.enabled=false -c merge.autoStash=false \
        -c core.editor=: "$@"
}
