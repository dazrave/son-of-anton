#!/usr/bin/env bash
# Input that ends at ANY setup step must end setup: the real wizard with the
# real steps, GitHub signed in and signed out, ends within 10 seconds with
# bounded output, never says "All set." and does not mark setup done.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2154
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/brains_lib.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR GIT_CONFIG_GLOBAL
export GIT_CONFIG_NOSYSTEM=1 SOA_NET_TIMEOUT=5 SOA_BRAIN_LOCK_WAIT=2
export STUB_GH_HOME="$T_TMP/ghhome" STUB_GH_REMOTES="$T_TMP/github"
mkdir -p "$STUB_GH_HOME" "$STUB_GH_REMOTES"
git config --global user.name 'Sam Smith'; git config --global user.email 'sam@example.invalid'
t_load
ui_init
REAL=("${SOA_WIZARD_STEPS[@]}")
skip_step() { return 0; }

run_bounded() {
    local pid i
    ( setup_wizard </dev/null >"$T_TMP/out" 2>&1 ) &
    pid=$!
    for ((i = 0; i < 100; i++)); do kill -0 "$pid" 2>/dev/null || { wait "$pid"; return 0; }; sleep 0.1; done
    kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
    return 124
}
fresh() {
    rm -rf "$HOME/Work" "$(config_dir)" "$T_TMP/state" "${STUB_GH_REMOTES:?}"/*
    export SOA_STATE_DIR="$T_TMP/state"; mkdir -p "$HOME/Work"
    config_set PROJECTS_HOME "$HOME/Work"
    b_no_window; SOA_NOTICE=''
}

for mode in in out; do
    for ((k = 0; k < ${#REAL[@]}; k++)); do
        fresh
        if [ "$mode" = in ]; then : >"$STUB_GH_HOME/gh-signed-in"; else rm -f "$STUB_GH_HOME/gh-signed-in"; fi
        # a brain already made, so the brain step asks its new question
        brains_settle >/dev/null 2>&1
        printf '2\nn' | brain_link_step >/dev/null 2>&1
        brains_settle >/dev/null 2>&1
        SOA_WIZARD_STEPS=()
        for ((j = 0; j < ${#REAL[@]}; j++)); do
            if [ "$j" -lt "$k" ]; then SOA_WIZARD_STEPS+=("skip_step|${REAL[j]#*|}"); else SOA_WIZARD_STEPS+=("${REAL[j]}"); fi
        done
        run_bounded; rc=$?
        label="step $((k + 1)) (${REAL[k]%%|*}), GitHub signed $mode"
        t_case "$label: input ends, setup ends within 10 seconds"
        assert_eq "$rc" 0
        # On WSL the shortcut step asks nothing (the Windows setup makes it), so
        # there is no input to end there and finishing is correct.
        if [ "${REAL[k]%%|*}" = setup_shortcut_step ] && [ "$(shortcut_platform)" = wsl ]; then :; else
            t_case "$label: setup is not marked done"
            assert_eq "$(config_get SETUP_DONE)" no
            t_case "$label: it never says All set."
            assert_not_contains "$(cat "$T_TMP/out")" 'All set.'
        fi
        t_case "$label: the output is bounded"
        assert_eq "$([ "$(wc -l <"$T_TMP/out")" -lt 400 ] && echo bounded)" bounded
    done
done

t_finish
