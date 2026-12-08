#!/usr/bin/env bash
# A brain on the list whose folder was deleted is REMADE at its own folder when
# the person asks for that name (same list entry, same id), bringing the notes
# back from the online copy when one is recorded; a fresh empty brain is never
# sent over an online copy that has notes; the "ever made a brain" record is
# written only after the brain exists; the first-version trust compares content.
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
    export SOA_STATE_DIR="$T_TMP/state"
    mkdir -p "$HOME/Work"; : >"$STUB_GH_HOME/gh-signed-in"
    config_set PROJECTS_HOME "$HOME/Work"
    b_no_window; SOA_NOTICE=''
}
first_step() { ui_ask 'Ready?' x && return 0; return "$SOA_BACK"; }
SOA_WIZARD_STEPS=('first_step|Ready' 'brain_setup_step|Your brain')
start() {
    brains_settle >/dev/null 2>&1
    printf '%b' "$1" >"$T_TMP/k"
    setup_wizard <"$T_TMP/k" >"$T_TMP/out" 2>&1
    T_RC=$?
    T_OUT="$(strip <"$T_TMP/out")"
}
make_local() { brains_settle >/dev/null 2>&1; printf '2\nn' | brain_link_step >/dev/null 2>&1; }       # made, no GitHub copy
make_online() { brains_settle >/dev/null 2>&1; printf '2\nyy' | brain_link_step >/dev/null 2>&1; }     # made, copy made, notes sent
remote_main() { git -C "$STUB_GH_REMOTES/my-brain.git" rev-parse -q --verify main 2>/dev/null; }
real_brain() { _brains_looks_like_brain "$1" && echo real; }

# ---- the folder was deleted, no online copy: Enter throughout remakes it -------------
fresh; make_local
id_before="$(b_list | cut -d= -f1)"
rm -rf "${HOME:?}/Work/my-brain"
start '\n\n\n\n\n\n'
t_case 'remake: exactly one list entry, with the same id as before'
assert_eq "$(b_list | cut -d= -f1 | tr '\n' ' ')|$id_before" "my-brain |my-brain"
t_case 'remake: a real brain stands at the same folder, and it is the usual brain'
assert_eq "$(real_brain "$HOME/Work/my-brain")|$(config_get BRAIN_DIR)" "real|$HOME/Work/my-brain"
t_case 'remake: setup finishes, and says the folder was gone and a fresh brain was made'
assert_contains "$T_OUT" 'All set.'
assert_contains "$T_OUT" 'folder was gone, so I made a fresh one there'

# ---- with an online copy recorded: the notes come back from it ------------------
fresh; make_online
t_case 'remake with a copy: the online copy is recorded for the brain'
assert_eq "$([ -s "$(config_dir)/brains/my-brain/origin" ] && echo recorded)" recorded
rm -rf "${HOME:?}/Work/my-brain"
start '\n\n\n\n\n\n'
t_case 'remake with a copy: the notes are brought back (the folder holds the online copy)'
assert_eq "$(git -C "$HOME/Work/my-brain" rev-parse HEAD 2>/dev/null)" "$(remote_main)"
t_case 'remake with a copy: still one entry, the same brain, the usual one, All set.'
assert_eq "$(b_list | tr '\n' ' ')|$(config_get BRAIN_DIR)" "my-brain=my brain |$HOME/Work/my-brain"
assert_contains "$T_OUT" 'All set.'

# ---- declining the copy: a fresh empty brain never overwrites the online notes ---
fresh; make_online
before="$(remote_main)"
rm -rf "${HOME:?}/Work/my-brain"
start '\n\n\nn\n\n\n\n\n'
t_case 'remake, copy declined: a fresh brain stands there, one entry'
assert_eq "$(real_brain "$HOME/Work/my-brain")|$(brains_count)" 'real|1'
t_case 'remake, copy declined: the online copy still holds the original notes'
assert_eq "$(remote_main)" "$before"
t_case 'remake, copy declined: asking for a private copy again does not overwrite the online notes'
printf '\n\n\n\n' >"$T_TMP/k"; brain_make_online_copy <"$T_TMP/k" >"$T_TMP/out" 2>&1
assert_eq "$(remote_main)" "$before"

# ---- a different listed brain with a gone folder, chosen by name from the add flow -
fresh; b_rows home=Home other=Other
for n in home other; do git init -q -b main "$(b_dir "$n")"; printf 'NAME=x\n' >"$(b_dir "$n")/brain.conf"; done
brains_settle >/dev/null 2>&1
rm -rf "${HOME:?}/Work/other-brain"
printf 'Third\n2other-brain\n\n\n' >"$T_TMP/k"
brains_add <"$T_TMP/k" >"$T_TMP/out" 2>&1
out="$(strip <"$T_TMP/out")"
t_case 'add flow, other brain with a gone folder: remade in place, one entry each, nothing named Third'
assert_eq "$(b_list | tr '\n' ' ')|$(real_brain "$(b_dir other)")" 'home=Home other=Other |real'
t_case 'add flow, other brain with a gone folder: the screen says it was remade and which brain you are in'
assert_contains "$out" 'folder was gone, so I made a fresh one there'
assert_contains "$out" 'You are now in Other.'
assert_eq "$SOA_WIN_ID" other

# ---- the "ever made a brain" record only after the brain exists -----------------
fresh; brains_settle >/dev/null 2>&1
real_scaffold="$(declare -f brain_scaffold)"
brain_scaffold() { return 1; }
printf '2\nn' | brain_link_step >/dev/null 2>&1
eval "$real_scaffold"
t_case 'record: a make that failed leaves no "ever made a brain" record'
assert_eq "$([ -e "$(config_dir)/brain-linked" ] && echo written)" ''
fresh; make_local
t_case 'record: a make that worked writes it'
assert_eq "$([ -e "$(config_dir)/brain-linked" ] && echo written)" written

# ---- first-version trust compares the content, not only the names --------------
fresh; make_local
config_set SETUP_DONE no
printf 'something else\n' >"$HOME/Work/my-brain/AGENTS.md"
git -C "$HOME/Work/my-brain" commit -q -a --amend --no-edit
start '\n\n\n\n'
t_case 'trust: a starter-named file holding other text is not trusted (Enter does not send)'
assert_eq "$(git -C "$STUB_GH_REMOTES/my-brain.git" rev-parse -q --verify main 2>/dev/null | wc -l | tr -d ' ')" 0
fresh; make_local
start '\n\n\n\n'
t_case 'trust: the untouched starter save is trusted (Enter sends)'
assert_eq "$(git -C "$STUB_GH_REMOTES/my-brain.git" rev-parse main 2>/dev/null)" "$(git -C "$HOME/Work/my-brain" rev-parse HEAD)"

t_finish
