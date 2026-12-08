#!/usr/bin/env bash
# Setup resumes, it never starts the brain step over: when the usual brain is
# already a real brain, the step says so and carries on with what had not
# finished (the online copy, the send), and a different brain goes through the
# all-or-nothing add flow so the first one stays on the list.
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
strip() { sed $'s/\033\\[[0-9;]*[A-Za-z]//g'; }

fresh() {
    rm -rf "$HOME/Work" "$(config_dir)" "$T_TMP/state" "${STUB_GH_REMOTES:?}"/*
    rm -f "$STUB_GH_HOME/repos.json"
    export SOA_STATE_DIR="$T_TMP/state"
    mkdir -p "$HOME/Work"; : >"$STUB_GH_HOME/gh-signed-in"
    config_set PROJECTS_HOME "$HOME/Work"
    b_no_window; SOA_NOTICE=''
}
# One screen of setup: a first step that wants a line (so the end of the input
# stops setup the way the real first step does), then the brain step.
first_step() { ui_ask 'Ready?' x && return 0; return "$SOA_BACK"; }
REAL_STEPS_SAVED=("${SOA_WIZARD_STEPS[@]}")
SOA_WIZARD_STEPS=('first_step|Ready' 'brain_setup_step|Your brain')
start() {   # start KEYS: a real start (migrate and settle), then setup
    brains_settle >/dev/null 2>&1
    printf '%b' "$1" >"$T_TMP/k"
    setup_wizard <"$T_TMP/k" >"$T_TMP/out" 2>&1
    T_RC=$?
    T_OUT="$(strip <"$T_TMP/out")"
}
made_first() {   # the brain and its GitHub copy were made, the send was not answered
    brains_settle >/dev/null 2>&1
    printf '2\nyn' | brain_link_step >"$T_TMP/out1" 2>&1
}
count_dirs() { find "$HOME/Work" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' '; }

# ---- stop after the brain and its copy were made, before the send ---------------
fresh; made_first
t_case 'resume: the first run made one brain and a copy on GitHub, with the send not done'
assert_eq "$(brains_count)|$(git -C "$HOME/Work/my-brain" remote | tr -d '\n')|$(git -C "$STUB_GH_REMOTES/my-brain.git" rev-parse -q --verify main 2>/dev/null | wc -l | tr -d ' ')" '1|origin|0'
start '\n\n\n\n'
t_case 'resume: pressing Enter throughout: still exactly one brain in the list and one on disk'
assert_eq "$(brains_count)|$(count_dirs)" '1|1'
t_case 'resume: it is the usual brain'
assert_eq "$(config_get BRAIN_DIR)|$(config_get BRAIN_NAME)" "$HOME/Work/my-brain|my brain"
t_case 'resume: it says the brain is already set up, with its name and folder'
assert_contains "$T_OUT" "Your brain is already set up: my brain, in $HOME/Work/my-brain."
t_case 'resume: it never asks for the brain folder again'
assert_not_contains "$T_OUT" 'already something called'
assert_not_contains "$T_OUT" 'Make me a new one'
t_case 'resume: setup finishes'
assert_contains "$T_OUT" 'All set.'
assert_eq "$T_RC|$(config_get SETUP_DONE)" '0|yes'
t_case 'resume: the send that was left is offered, and Enter sends it'
assert_eq "$(git -C "$STUB_GH_REMOTES/my-brain.git" rev-parse main)" "$(git -C "$HOME/Work/my-brain" rev-parse HEAD)"

# ---- stop after the copy, before the send: the second run offers only the send ---
fresh; made_first
start '\n\n\n\n'
t_case 'resume: the second run does not offer a GitHub copy again, only the send'
assert_not_contains "$T_OUT" 'Keep a private copy'
assert_contains "$T_OUT" 'save(s)'
t_case 'resume: and a third run, with everything sent, asks nothing about the brain'
start '\n\n'
assert_not_contains "$T_OUT" 'save(s)'
assert_contains "$T_OUT" 'All set.'

# ---- stop before anything was made: unchanged ----------------------------------
fresh
start '\n2\nn'
t_case 'unchanged: with no brain yet, the normal choices are shown and a brain is made'
assert_contains "$T_OUT" 'Make me a new one'
assert_eq "$(brains_count)|$([ -f "$HOME/Work/my-brain/AGENTS.md" ] && echo made)" '1|made'

# ---- the folder was deleted between runs ---------------------------------------
fresh; made_first
rm -rf "${HOME:?}/Work/my-brain"
start '\n0\n'
t_case 'deleted folder: it says plainly that the folder is gone and shows the normal choices'
assert_contains "$T_OUT" "I cannot find your brain folder: $HOME/Work/my-brain"
assert_contains "$T_OUT" 'Make me a new one'
assert_not_contains "$T_OUT" 'already set up'

# ---- a different brain: all or nothing, the first one stays --------------------
fresh; made_first
start '\n2\nSecond\n2\nn'
t_case 'different: the first brain stays on the list and the new one is added'
assert_eq "$(b_list | tr '\n' ' ')" 'my-brain=my brain second=Second '
t_case 'different: the new one is the usual brain, the first folder is untouched'
assert_eq "$(config_get BRAIN_NAME)|$([ -d "$HOME/Work/my-brain/.git" ] && echo kept)" 'Second|kept'

# ---- end of input at the new question -----------------------------------------
# Input that has ended is never "go back": the step returns 1 like every other
# step and leaves UI_EOF set (the wizard, or the branch that makes it stop, sees it).
fresh; made_first; brains_settle >/dev/null 2>&1
UI_EOF=0; brain_setup_step </dev/null >"$T_TMP/out" 2>&1; rc=$?
t_case 'end of input at the new question: the step returns 1 (skip), never go back'
assert_eq "$rc" 1
t_case 'end of input at the new question: UI_EOF is left set for the wizard'
assert_eq "$UI_EOF" 1
printf '\033' >"$T_TMP/k"; UI_EOF=0
brain_setup_step <"$T_TMP/k" >"$T_TMP/out" 2>&1; rc=$?
t_case 'Escape at the new question goes back one step'
assert_eq "$rc" "$SOA_BACK"

# The REAL wizard, real steps, GitHub signed in or out, input ending at the
# brain question: it ends within 10 seconds with bounded output.
REAL_STEPS=("${REAL_STEPS_SAVED[@]}")
run_bounded() {   # run_bounded: the wizard on empty input; 0 = ended, 124 = still running after 10 s
    local pid i
    ( setup_wizard </dev/null >"$T_TMP/out" 2>&1 ) &
    pid=$!
    for ((i = 0; i < 100; i++)); do kill -0 "$pid" 2>/dev/null || { wait "$pid"; return 0; }; sleep 0.1; done
    kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
    return 124
}
for mode in in out; do
    fresh; made_first
    [ "$mode" = in ] || rm -f "$STUB_GH_HOME/gh-signed-in"
    SOA_WIZARD_STEPS=("${REAL_STEPS[@]}"); brains_settle >/dev/null 2>&1
    run_bounded; rc=$?
    t_case "real wizard, GitHub signed $mode, input ends at the brain question: it ends within 10 s"
    assert_eq "$rc" 0
    t_case "real wizard, GitHub signed $mode, input ends at the brain question: the output is bounded"
    assert_eq "$([ "$(wc -l <"$T_TMP/out")" -lt 300 ] && echo bounded)" bounded
done
SOA_WIZARD_STEPS=('first_step|Ready' 'brain_setup_step|Your brain')

# ---- R2: a listed brain chosen inside an add ends the add with nothing added ---------
phantom() {   # phantom ENTRY KEYS
    fresh; made_first; brains_settle >/dev/null 2>&1
    printf '%b' "$2" >"$T_TMP/k"
    "$1" <"$T_TMP/k" >"$T_TMP/out" 2>&1
    T_OUT="$(strip <"$T_TMP/out")"
}
for entry in brain_setup_step brains_add; do
    if [ "$entry" = brain_setup_step ]; then keys='2Second\n2my-brain\ny'; else keys='Second\n2my-brain\ny'; fi
    phantom "$entry" "$keys"
    t_case "add ($entry): choosing a brain already on the list adds nothing to the list"
    assert_eq "$(b_list | tr '\n' ' ')" 'my-brain=my brain '
    t_case "add ($entry): no folder was made for the half-added brain"
    assert_eq "$(count_dirs)|$([ -e "$HOME/Work/second-brain" ] && echo phantom)" '1|'
    t_case "add ($entry): the screen says the brain you are in, not the one that was not added"
    assert_contains "$T_OUT" 'You are now in my brain.'
    assert_not_contains "$T_OUT" 'You are now in Second.'
    t_case "add ($entry): the window and the usual brain are the chosen one, and no stray pending brain"
    assert_eq "$SOA_WIN_ID|$(config_get BRAIN_NAME)|$(config_get BRAIN_DIR)|$SOA_PENDING_ID" "my-brain|my brain|$HOME/Work/my-brain|"
done

# ---- R3: the "real brain" check and the fresh-start silence -----------------------
fresh
mkdir -p "$HOME/Work/plain-folder"
brains_settle >/dev/null 2>&1
config_set_many BRAIN_DIR "$HOME/Work/plain-folder" BRAIN_NAME 'plain'
brains_add_row plain "$HOME/Work/plain-folder" plain; b_window plain
start '\n0\n'
t_case 'not a real brain: an empty usual folder gets the normal choices, never "Keep it"'
assert_contains "$T_OUT" 'Make me a new one'
assert_not_contains "$T_OUT" 'already set up'
fresh
mkdir -p "$HOME/Work/other-project"; git init -q -b main "$HOME/Work/other-project"
brains_settle >/dev/null 2>&1
config_set_many BRAIN_DIR "$HOME/Work/other-project" BRAIN_NAME 'proj'
brains_add_row proj "$HOME/Work/other-project" proj; b_window proj
start '\n0\n'
t_case 'not a real brain: an unrelated git project as the usual folder gets the normal choices'
assert_contains "$T_OUT" 'Make me a new one'
assert_not_contains "$T_OUT" 'already set up'
fresh
start '\n0\n'
t_case 'fresh start: the untouched default folder is not mentioned'
assert_not_contains "$T_OUT" 'cannot find'
fresh; made_first
rm -rf "${HOME:?}/Work/my-brain"
t_case 'deleted brain that setup made: it is mentioned even though it is the first brain'
start '\n0\n'
assert_contains "$T_OUT" 'I cannot find your brain folder'
fresh; brains_settle >/dev/null 2>&1
printf '3' | brain_link_step >/dev/null 2>&1   # "Not now": a brain made at the default folder, then deleted
brains_settle >/dev/null 2>&1
rm -rf "${HOME:?}/Work/brain"
start '\n0\n'
t_case 'deleted brain made by "Not now" at the default folder: still mentioned (decided by the record, not the folder name)'
assert_contains "$T_OUT" 'I cannot find your brain folder'

# ---- a listed brain whose folder is gone is remade at its own folder (see test_brains_remake.sh)
fresh; made_first
brains_settle >/dev/null 2>&1
rm -rf "${HOME:?}/Work/my-brain"
printf '2\nn\n\n' >"$T_TMP/k"
brain_link_step <"$T_TMP/k" >"$T_TMP/out" 2>&1
out="$(strip <"$T_TMP/out")"
t_case 'gone listed brain: it says the folder was gone and a fresh brain was made there'
assert_contains "$out" 'folder was gone, so I made a fresh one there'
t_case 'gone listed brain: one entry, and a real brain at that folder'
assert_eq "$(brains_count)|$(_brains_looks_like_brain "$HOME/Work/my-brain" && echo real)" '1|real'

# ---- first-version trust is about the files, not the save's name ----------------
fresh; made_first
git -C "$HOME/Work/my-brain" commit -q --amend -m 'Something else entirely'
start '\n\n\n\n'
t_case 'trust: a single save holding only the starter files is trusted whatever it is called'
assert_eq "$(git -C "$STUB_GH_REMOTES/my-brain.git" rev-parse main 2>/dev/null)" "$(git -C "$HOME/Work/my-brain" rev-parse HEAD)"
fresh; made_first
printf 'mine\n' >"$HOME/Work/my-brain/extra.txt"; git -C "$HOME/Work/my-brain" add extra.txt
git -C "$HOME/Work/my-brain" commit -q --amend -m 'Start my brain'
start '\n\n\n\n'
t_case 'trust: a save called "Start my brain" that holds other files is not trusted (Enter does not send)'
assert_eq "$(git -C "$STUB_GH_REMOTES/my-brain.git" rev-parse -q --verify main 2>/dev/null | wc -l | tr -d ' ')" 0

# ---- a name that is already on the list is never a dead end --------------------
fresh; made_first
brains_settle >/dev/null 2>&1
printf '2\nmy-brain\ny' >"$T_TMP/k"
brain_link_step <"$T_TMP/k" >"$T_TMP/out" 2>&1; rc=$?
out="$(strip <"$T_TMP/out")"
t_case 'known name: typing the name of a brain already on the list offers to use it'
assert_contains "$out" 'That is a brain you already have: my brain'
assert_eq "$rc|$(brains_count)|$(count_dirs)" '0|1|1'

t_finish
