#!/usr/bin/env bash
# A brain on the list whose folder is gone: the person chooses "Make a fresh one
# there" (same list entry, same id), "I already have one" (downloaded into that
# same folder, same entry) or Back. NOTHING changes (list, window, usual brain,
# pending add) until that has fully worked; a failure, Back, Escape or end of
# input leaves everything as it was. A folder that is not a real brain is never
# accepted as "a brain you already have". The "ever made a brain" record is
# written only after the brain exists; first-version trust compares content.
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

# ---- setup resume, folder deleted: Enter throughout still ends with a brain ----
fresh; make_local
id_before="$(b_list | cut -d= -f1)"
rm -rf "${HOME:?}/Work/my-brain"
start '\n\n\n\n\n\n'
t_case 'remake: exactly one list entry, with the same id as before'
assert_eq "$(b_list | cut -d= -f1 | tr '\n' ' ')|$id_before" "my-brain |my-brain"
t_case 'remake: a real brain stands at the same folder, and it is the usual brain'
assert_eq "$(real_brain "$HOME/Work/my-brain")|$(config_get BRAIN_DIR)" "real|$HOME/Work/my-brain"
t_case 'remake: setup finishes and says the folder is gone, then that a fresh one was made'
assert_contains "$T_OUT" 'All set.'
assert_contains "$T_OUT" "That brain's folder is gone"
assert_contains "$T_OUT" 'I made a fresh one there. Notes that were only in the old folder are not in it.'
assert_contains "$T_OUT" "choose 'I already have one' instead"

# ---- setup resume: Back, Escape and end of input change nothing ------------------
for keys in '\n\n\n0' '\n\n\n\033' '\n\n\n'; do
    fresh; make_local
    rm -rf "${HOME:?}/Work/my-brain"
    list_before="$(cat "$(brains_file)")"; dir_before="$(config_get BRAIN_DIR)"
    start "$keys"
    t_case "gone, keys [$keys]: the list and the usual brain are exactly as before, nothing was made"
    assert_eq "$(cat "$(brains_file)")|$(config_get BRAIN_DIR)|$([ -e "$HOME/Work/my-brain" ] && echo made)" "$list_before|$dir_before|"
    t_case "gone, keys [$keys]: it says nothing was changed, never I made a fresh one, never All set."
    assert_contains "$T_OUT" 'Nothing was changed.'
    assert_not_contains "$T_OUT" 'I made a fresh one'
    assert_not_contains "$T_OUT" 'All set.'
done

# ---- a file where the folder was (the brain being set up from the add flow) -----
fresh; b_rows home=Home other=Other
for n in home other; do git init -q -b main "$(b_dir "$n")"; printf 'NAME=x\n' >"$(b_dir "$n")/brain.conf"; done
brains_settle >/dev/null 2>&1
rm -rf "$(b_dir other)"; printf 'a file\n' >"$(b_dir other)"
rows_before="$(cat "$(brains_file)")"
printf 'Third\n2other-brain\nthird-x\nn' >"$T_TMP/k"
brains_add <"$T_TMP/k" >"$T_TMP/out" 2>&1
out="$(strip <"$T_TMP/out")"
t_case 'case A: the other entry is untouched (same id, name, folder), a real new Third is added once'
assert_eq "$(grep -c '^other	' "$(brains_file)")|$(grep '^other	' "$(brains_file)")|$(b_list | tr '\n' ' ')" "1|other	$(b_dir other)	Other|home=Home other=Other third=Third "
t_case 'case A: the new brain is a real one at the folder just typed, and it is the usual brain'
assert_eq "$(real_brain "$HOME/Work/third-x")|$(config_get BRAIN_DIR)" "real|$HOME/Work/third-x"
t_case 'case A: it says something is in the way, and never says it made a fresh one for the other brain'
assert_contains "$out" 'Something is in the way'
assert_not_contains "$out" 'I made a fresh one'
t_case 'case A: the file is still a file'
assert_eq "$(cat "$(b_dir other)")" 'a file'

# ---- input ends mid-way inside an add (the gone brain's menu) --------------------
fresh; b_rows home=Home other=Other
for n in home other; do git init -q -b main "$(b_dir "$n")"; printf 'NAME=x\n' >"$(b_dir "$n")/brain.conf"; done
brains_settle >/dev/null 2>&1
rm -rf "$(b_dir other)"
rows_before="$(cat "$(brains_file)")"; win_before="${SOA_WIN_ID:-}"
printf 'Third\n2other-brain\n' >"$T_TMP/k"
brains_add <"$T_TMP/k" >"$T_TMP/out" 2>&1
out="$(strip <"$T_TMP/out")"
t_case 'case B: input ended: the list, the usual brain and the window are exactly as before'
assert_eq "$(cat "$(brains_file)")|$(config_get BRAIN_DIR)|${SOA_WIN_ID:-}" "$rows_before|$(b_dir home)|$win_before"
t_case 'case B: it says no brain was added and nothing was made'
assert_contains "$out" 'No brain was added.'
assert_not_contains "$out" 'I made a fresh one'
assert_eq "$([ -e "$(b_dir other)" ] && echo made)" ''
t_case 'case B: Enter alone does not choose (the other brains still have folders)'
printf 'Third\n2other-brain\n\n\n' >"$T_TMP/k"
brains_add <"$T_TMP/k" >"$T_TMP/out" 2>&1
assert_eq "$([ -e "$(b_dir other)" ] && echo made)|$(cat "$(brains_file)")" "|$rows_before"

# ---- the gone brain is remade from the add flow when asked ------------------------
printf 'Third\n2other-brain\n1' >"$T_TMP/k"
brains_add <"$T_TMP/k" >"$T_TMP/out" 2>&1
out="$(strip <"$T_TMP/out")"
t_case 'add flow, gone folder, Make a fresh one: same entry, a real brain there, nothing named Third'
assert_eq "$(b_list | tr '\n' ' ')|$(real_brain "$(b_dir other)")" 'home=Home other=Other |real'
t_case 'add flow, gone folder, Make a fresh one: the window is in it and the screen says so'
assert_contains "$out" 'I made a fresh one there'
assert_contains "$out" 'You are now in Other.'
assert_eq "$SOA_WIN_ID|$(config_get BRAIN_DIR)" "other|$(b_dir other)"

# ---- "I already have one" downloads into that same folder, same entry -------------
fresh; make_online
git -C "$STUB_GH_REMOTES/my-brain.git" symbolic-ref HEAD refs/heads/main   # the stub makes its copy on the git default branch
printf '[{"nameWithOwner":"tester/my-brain","isPrivate":true}]\n' >"$STUB_GH_HOME/repos.json"
rm -rf "${HOME:?}/Work/my-brain"
start '\n2\n211y'
t_case 'I already have one: one entry, same id, the folder holds the online notes, the usual brain'
assert_eq "$(b_list | tr '\n' ' ')|$(git -C "$HOME/Work/my-brain" rev-parse HEAD 2>/dev/null)|$(config_get BRAIN_DIR)" "my-brain=my brain |$(git -C "$STUB_GH_REMOTES/my-brain.git" rev-parse main)|$HOME/Work/my-brain"
t_case 'I already have one: setup finishes and does not say a fresh one was made'
assert_contains "$T_OUT" 'All set.'
assert_not_contains "$T_OUT" 'I made a fresh one'
rm -f "$STUB_GH_HOME/repos.json"

# ---- a failed attempt in a gone brain's folder leaves nothing behind -------------
# The download dies half way (files written, then failure), or is killed by the
# time limit; the make fails at the starter files. List, usual brain, window and
# disk are exactly as before, the remake menu comes back, and a fresh make works.
eval "$(declare -f run_limited | sed '1s/run_limited/_real_run_limited/')"
run_limited() { local s="$1"; shift; [ "$s" = 300 ] && s=2; _real_run_limited "$s" "$@"; }
leftovers() { find "$HOME/Work" -maxdepth 1 -name 'other-brain*' -o -maxdepth 1 -name 'my-brain*' | wc -l | tr -d ' '; }
real_scaffold="$(declare -f brain_scaffold)"
for mode in partial hang; do
    fresh; make_online
    git -C "$STUB_GH_REMOTES/my-brain.git" symbolic-ref HEAD refs/heads/main
    printf '[{"nameWithOwner":"tester/my-brain","isPrivate":true}]\n' >"$STUB_GH_HOME/repos.json"
    rm -rf "${HOME:?}/Work/my-brain"
    list_before="$(cat "$(brains_file)")"; dir_before="$(config_get BRAIN_DIR)"; win_before="${SOA_WIN_ID:-}"
    STUB_GH_CLONE_MODE=$mode start '\n2\n2110'
    t_case "download that fails ($mode): list, usual brain, window and disk are exactly as before"
    assert_eq "$(cat "$(brains_file)")|$(config_get BRAIN_DIR)|${SOA_WIN_ID:-}|$(leftovers)" "$list_before|$dir_before|$win_before|0"
    t_case "download that fails ($mode): it says nothing was changed, and that is true"
    assert_contains "$T_OUT" 'Nothing was changed.'
    assert_not_contains "$T_OUT" 'All set.'
    fresh; make_online
    git -C "$STUB_GH_REMOTES/my-brain.git" symbolic-ref HEAD refs/heads/main
    printf '[{"nameWithOwner":"tester/my-brain","isPrivate":true}]\n' >"$STUB_GH_HOME/repos.json"
    rm -rf "${HOME:?}/Work/my-brain"
    STUB_GH_CLONE_MODE=$mode start '\n2\n21101'
    t_case "download that fails ($mode): the menu is offered again and a fresh make then succeeds"
    assert_eq "$(real_brain "$HOME/Work/my-brain")|$(b_list | tr '\n' ' ')|$(leftovers)" 'real|my-brain=my brain |1'
    assert_contains "$T_OUT" 'All set.'
done
rm -f "$STUB_GH_HOME/repos.json"

# the same from the add flow: the window and the usual brain must not move
fresh; b_rows home=Home other=Other
for n in home other; do git init -q -b main "$(b_dir "$n")"; printf 'NAME=x\n' >"$(b_dir "$n")/brain.conf"; done
brains_settle >/dev/null 2>&1
git init -q --bare -b main "$STUB_GH_REMOTES/other-brain.git"
printf '[{"nameWithOwner":"tester/other-brain","isPrivate":true}]\n' >"$STUB_GH_HOME/repos.json"
rm -rf "$(b_dir other)"
rows_before="$(cat "$(brains_file)")"; win_before="${SOA_WIN_ID:-}"
printf 'Third\n2other-brain\n2110' >"$T_TMP/k"
STUB_GH_CLONE_MODE=partial brains_add <"$T_TMP/k" >"$T_TMP/out" 2>&1
t_case 'download that fails inside an add: list, window, usual brain and disk are exactly as before'
assert_eq "$(cat "$(brains_file)")|${SOA_WIN_ID:-}|$(config_get BRAIN_DIR)|$([ -e "$(b_dir other)" ] && echo made)|$(find "$HOME/Work" -maxdepth 1 -name '*soa-new*' | wc -l | tr -d ' ')" "$rows_before|$win_before|$(b_dir home)||0"
rm -f "$STUB_GH_HOME/repos.json"

# "Make a fresh one there" fails at the starter files
fresh; make_local
rm -rf "${HOME:?}/Work/my-brain"
list_before="$(cat "$(brains_file)")"; dir_before="$(config_get BRAIN_DIR)"; win_before="${SOA_WIN_ID:-}"
brain_scaffold() { return 1; }
start '\n\n\n1'
eval "$real_scaffold"
t_case 'a make that fails: list, usual brain, window and disk are exactly as before'
assert_eq "$(cat "$(brains_file)")|$(config_get BRAIN_DIR)|${SOA_WIN_ID:-}|$(leftovers)" "$list_before|$dir_before|$win_before|0"
t_case 'a make that fails: it says nothing was changed, never I made a fresh one, never All set.'
assert_contains "$T_OUT" 'Nothing was changed.'
assert_not_contains "$T_OUT" 'I made a fresh one'
assert_not_contains "$T_OUT" 'All set.'
t_case 'a make that fails: the next try makes it fresh'
start '\n\n\n1'
assert_eq "$(real_brain "$HOME/Work/my-brain")|$(leftovers)" 'real|1'

# a leftover attempt from a hard kill is cleared at the next attempt, only when it is
# exactly ours (the exact folder shape AND the marker file) and over a minute old
fresh; make_local
rm -rf "${HOME:?}/Work/my-brain"
W="$HOME/Work"
mkdir "$W/my-brain.soa-new.backup-old" "$W/my-brain.soa-new.Ab12Cd" "$W/my-brain.soa-new.backup" "$W/my-brain.soa-new.Zz99Yy" "$W/my-brain.soa-new.Qq11Ww"
printf '%s\n' 0123456789abcdef01234567 >"$W/my-brain.soa-new.Zz99Yy/soa-attempt"      # ours, old: removed
printf '%s\n' 0123456789abcdef01234567 >"$W/my-brain.soa-new.Qq11Ww/soa-attempt"      # ours, but new: kept
printf 'mine\n' >"$W/my-brain.soa-new.backup/notes.txt"
printf 'tok\n' >"$W/my-brain.soa-new.backup/soa-attempt"      # six letters and a marker file, but not a token
printf '%s\n' 0123456789abcdef01234567 >"$W/my-brain.soa-new.backup-old/soa-attempt"   # a real-looking marker, but not the exact name
for d in Ab12Cd backup backup-old Zz99Yy; do touch -d '10 minutes ago' "$W/my-brain.soa-new.$d"; done
start '\n\n\n1'
t_case 'sweep: a person'"'"'s NAME.soa-new.backup and an unmarked NAME.soa-new.Ab12Cd (both old) survive'
assert_eq "$([ -e "$W/my-brain.soa-new.backup/notes.txt" ] && echo kept)|$([ -d "$W/my-brain.soa-new.Ab12Cd" ] && echo kept)|$([ -d "$W/my-brain.soa-new.backup-old" ] && echo kept)" 'kept|kept|kept'
t_case 'sweep: an old attempt with the marker is removed; a new one is left alone'
assert_eq "$([ -e "$W/my-brain.soa-new.Zz99Yy" ] && echo kept)|$([ -e "$W/my-brain.soa-new.Qq11Ww" ] && echo kept)" '|kept'
rm -rf "${W:?}"/my-brain.soa-new.*

# ---- the real path is never moved into, replaced or removed unless it is proven ours
# A folder appears at the real path just before the rename (the test hook).
for T in 1 0; do
    for shape in empty file; do
        fresh; make_local
        rm -rf "${HOME:?}/Work/my-brain"
        list_before="$(cat "$(brains_file)")"; dir_before="$(config_get BRAIN_DIR)"
        _BRAIN_MV_T=$T
        _brain_before_rename() { mkdir -p "$1"; [ "$shape" = file ] && printf 'mine\n' >"$1/mine.txt"; return 0; }
        MV_CALLS=0; mv() { MV_CALLS=$((MV_CALLS + 1)); command mv "$@"; }
        start '\n\n\n1'
        unset -f mv
        eval '_brain_before_rename() { :; }'
        unset _BRAIN_MV_T
        t_case "folder appears before the rename ($shape, mv -T=$T): in the way, the person's folder is untouched, nothing of ours inside"
        assert_eq "$(find "$W/my-brain" -mindepth 1 | sed "s|^$W/my-brain/||" | sort | tr '\n' ' ')|$(cat "$(brains_file)")|$(config_get BRAIN_DIR)|$(find "$W" -maxdepth 1 -name '*soa-new*' | wc -l | tr -d ' ')" "$([ "$shape" = file ] && echo 'mine.txt ')|$list_before|$dir_before|0"
        assert_contains "$T_OUT" 'Something is in the way'
        assert_not_contains "$T_OUT" 'I made a fresh one'
        t_case "folder appears before the rename ($shape, mv -T=$T): the move is never even tried"
        assert_eq "$MV_CALLS" 0
        rm -rf "${W:?}/my-brain"
    done
done

# The folder appears AFTER the last check, during the move itself (no -T): what the
# move put inside it is found by its token and removed; nothing of theirs is touched.
for shape in empty file; do
    fresh; make_local
    rm -rf "${HOME:?}/Work/my-brain"
    list_before="$(cat "$(brains_file)")"; dir_before="$(config_get BRAIN_DIR)"
    _BRAIN_MV_T=0
    mv() { mkdir -p "$W/my-brain"; [ "$shape" = file ] && printf 'mine\n' >"$W/my-brain/mine.txt"; command mv "$@"; }
    start '\n\n\n1'
    unset -f mv; unset _BRAIN_MV_T
    t_case "folder appears during the move ($shape): nothing of ours is left inside it, theirs is intact, list unchanged"
    assert_eq "$(find "$W/my-brain" -mindepth 1 | sed "s|^$W/my-brain/||" | sort | tr '\n' ' ')|$(cat "$(brains_file)")|$(config_get BRAIN_DIR)|$(find "$W" -maxdepth 1 -name '*soa-new*' | wc -l | tr -d ' ')" "$([ "$shape" = file ] && echo 'mine.txt ')|$list_before|$dir_before|0"
    assert_contains "$T_OUT" 'Something is in the way'
    assert_not_contains "$T_OUT" 'I made a fresh one'
    rm -rf "${W:?}/my-brain"
done

# An exported _BRAIN_MV_T in the person's environment changes nothing: the file is
# loaded fresh, and the probe runs.
t_case 'an exported _BRAIN_MV_T=0 in the environment is ignored when the file loads'
assert_eq "$(env _BRAIN_MV_T=0 bash -c 'source "$1"; echo "[${_BRAIN_MV_T}]"' _ "$SOA_ROOT/lib/setup-github.sh" 2>/dev/null)" '[]'

# The list refuses the brain after it was placed: only the placed brain goes.
fresh; make_local
rm -rf "${HOME:?}/Work/my-brain"
list_before="$(cat "$(brains_file)")"
real_adopt="$(declare -f brains_adopt)"
brains_adopt() { return 1; }
start '\n\n\n1'
eval "$real_adopt"
t_case 'the list refuses after the rename: the placed brain is removed, the list is unchanged'
assert_eq "$([ -e "$W/my-brain" ] && echo left)|$(cat "$(brains_file)")|$(find "$W" -maxdepth 1 -name '*soa-new*' | wc -l | tr -d ' ')" "|$list_before|0"
# ... the same, with a person's folder at the real path by then (a race): nothing of theirs goes
fresh; make_local
rm -rf "${HOME:?}/Work/my-brain"
brains_adopt() { rm -rf "$W/my-brain"; mkdir "$W/my-brain"; printf 'mine\n' >"$W/my-brain/mine.txt"; return 1; }
start '\n\n\n1'
eval "$real_adopt"
t_case 'the list refuses and a person'"'"'s folder is at the real path: nothing of theirs is removed, and it says so'
assert_eq "$(cat "$W/my-brain/mine.txt" 2>/dev/null)" mine
assert_contains "$T_OUT" 'not the one I made'
rm -rf "${W:?}/my-brain"
# a successful attempt leaves no proof file behind
fresh; make_local
rm -rf "${HOME:?}/Work/my-brain"
start '\n\n\n1'
t_case 'success: the proof file is gone from the brain, and nothing was saved in its notes history'
assert_eq "$([ -e "$W/my-brain/.git/soa-attempt" ] && echo left)|$(git -C "$W/my-brain" ls-files -- '*soa-attempt*')" '|'

# ---- a folder that is not a real brain (a killed download leaves only .git) -------
fresh; make_local
rm -rf "${HOME:?}/Work/my-brain"; git init -q -b main "$HOME/Work/my-brain"
list_before="$(cat "$(brains_file)")"
start '\n\n\n\n\n\n'
t_case 'hollow folder: never offered as "a brain you already have", never All set., list unchanged'
assert_not_contains "$T_OUT" 'Use it?'
assert_not_contains "$T_OUT" 'All set.'
assert_contains "$T_OUT" 'not a working brain'
assert_eq "$(cat "$(brains_file)")" "$list_before"
t_case 'hollow folder: nothing was put into it'
assert_eq "$(find "$HOME/Work/my-brain" -mindepth 1 -maxdepth 1 -printf '%f ')" '.git '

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
