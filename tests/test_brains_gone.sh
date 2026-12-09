#!/usr/bin/env bash
# More than one brain (lane 2i, A19, round 3): when this window's brain is taken
# off the list from another window, NOTHING that builds a path or runs git from
# the brain folder may land in the current folder (or anywhere else). Each
# action below is tried from a folder that is a git repository top level and
# from one that is not, after the brain went away, and a full before/after
# listing plus git status and log of the current folder must be identical.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2154
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/brains_lib.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR GIT_CONFIG_GLOBAL
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=2 SOA_HOUR=9
git config --global user.name 'Sam Smith'; git config --global user.email 'sam@example.invalid'
t_load
ui_init
mkdir -p "$T_TMP/art"
strip() { sed $'s/\033\\[[0-9;]*[A-Za-z]//g'; }

# What is on disk everywhere in the sandbox except the config folder, this
# test's own notes and the lock files; plus git status and log of the folder.
snapshot() {
    ( cd "$T_TMP" && find . \( -path ./art -o -path ./home/.config/son-of-anton -o -path ./state/locks \) -prune -o -print0 |
        sort -z | xargs -0 cksum 2>/dev/null )
    git -C "$1" status --porcelain 2>/dev/null
    git -C "$1" log --oneline 2>/dev/null
    git config --global --list 2>/dev/null
}

queue=()
ui_menu() { local e="${queue[0]:-}"; queue=("${queue[@]:1}"); [ -n "$e" ] || return 1; UI_CHOICE="$e"; }
_name_ask() { NAME_ANSWER='Zed'; return 0; }
ui_ask() { UI_ANSWER='Zed'; return 0; }
ui_confirm() { return 0; }
export STUB_GH_HOME="$T_TMP/ghhome" STUB_GH_REMOTES="$T_TMP/github"; mkdir -p "$STUB_GH_HOME" "$STUB_GH_REMOTES"

proj="$T_TMP/area/proj"; plain="$T_TMP/area/plain"
mkdir -p "$proj" "$plain"; git init -q -b main "$proj"
git -C "$proj" commit -q --allow-empty -m first

set_up() {   # window in Work; another window takes Work off
    rm -rf "$(config_dir)" "$HOME/Work" "$T_TMP/state" "$T_TMP/art"/*
    export SOA_STATE_DIR="$T_TMP/state"; mkdir -p "$SOA_STATE_DIR"
    b_rows home=Home work=Work
    git init -q -b main "$(b_dir work)"; git init -q -b main "$(b_dir home)"
    config_set PROJECTS_HOME "$HOME/Work"
    b_window work
    queue=(); SOA_NOTICE=''
    ( brains_drop_row work )
}

# Each action: a name, whether it must say something, and a command (a function).
a_name()       { name_save 'Zed'; }
a_name_screen(){ queue=(1 0); _name_ask() { ( brains_drop_row work ); NAME_ANSWER=Zed; return 0; }; set_up_pre; name_settings; }
a_tone()       { talk_save 'be brief'; }
a_git_here()   { queue=(1); setup_git_name_change; }
a_git_all()    { queue=(2); setup_git_name_change; }
a_check()      { brain_check_folders; }
a_online()     { brain_make_online_copy; }
a_save()       { brain_save_notes; }
a_chat()       { session_build new claude '' '' 'hi'; }
a_history()    { history_add "$(date +%s)" claude '' solo '' ''; }
a_msg()        { msg_ready; }
a_opinion()    { OP_PROJECT=''; _opinion_folder; }
a_opinion_prep(){ _opinion_prepare; }
a_tidy()       { _tidy_worktrees; }
a_scaffold()   { brain_scaffold; }
a_project()    { _proj_tsv_write x y; }
a_conf()       { brain_conf_get MESSAGES_DIR; }
a_handoff()    { brain_subdir_check handoff; }
a_soa_save()   { soa_save_main 'what changed'; }
a_soa_join()   { soa_save_main --join; }
a_soa_stop()   { soa_save_main --join --stop; }
set_up_pre() { :; }

for action in name tone git_here git_all check online save chat history msg opinion opinion_prep tidy scaffold project conf handoff soa_save soa_join soa_stop; do
    for where in "$proj" "$plain"; do
        set_up
        cd "$where" || exit 1
        before="$(snapshot "$where")"
        out="$("a_$action" 2>&1)"; rc=$?
        after="$(snapshot "$where")"
        cd "$T_TMP" || exit 1
        case "$action" in
            git_here | git_all | tidy) ;;   # screens that say a line and return to the menu (status 0)
            *)
                t_case "gone brain, $action, from $([ "$where" = "$proj" ] && echo 'a git folder' || echo 'a plain folder'): it fails"
                assert_eq "$([ "$rc" -ne 0 ] && echo failed || echo "rc=$rc")" failed ;;
        esac
        t_case "gone brain, $action, from $([ "$where" = "$proj" ] && echo 'a git folder' || echo 'a plain folder'): nothing was created or changed anywhere"
        assert_eq "$after" "$before"
    done
done

# The ones a person sees say one plain line.
for action in name tone git_here check online save chat soa_save soa_join soa_stop; do
    set_up; cd "$proj" || exit 1
    out="$("a_$action" 2>&1 | strip)"
    cd "$T_TMP" || exit 1
    t_case "gone brain, $action: one plain line says what happened"
    assert_eq "$(printf '%s\n' "$out" | grep -c .)" 1
    assert_not_contains "$out" "$proj"
done

# Name screen: the brain goes away between the guard and the write.
set_up_pre() { :; }
set_up; b_window work; ( cd "$T_TMP" && :; ); cd "$proj" || exit 1
queue=(); SOA_WIN_ID=work
rm -rf "$(config_dir)"; b_rows home=Home work=Work; b_window work
git init -q -b main "$(b_dir work)" 2>/dev/null
before="$(snapshot "$proj")"
queue=(1 0)
_name_ask() { ( brains_drop_row work ); NAME_ANSWER='Zed'; return 0; }
name_settings >"$T_TMP/art/out" 2>&1 </dev/null
after="$(snapshot "$proj")"
cd "$T_TMP" || exit 1
t_case 'name screen: the brain leaves between the guard and the write, nothing lands in the current folder'
assert_eq "$after" "$before"

# resolve_path with nothing in it never means "here".
t_case 'resolve_path: an empty path fails and prints nothing'
out="$(cd "$proj" && resolve_path '')"; rc=$?
assert_eq "$rc|$out" '1|'
t_case 'brain_canonical: fails with no brain'
set_up; out="$(cd "$proj" && brain_canonical)"; rc=$?
assert_eq "$rc|$out" '1|'
t_case 'brain_root: fails with no brain'
out="$(brain_root)"; rc=$?
assert_eq "$rc|$out" '1|'
t_case '_brain_is_repo: an empty folder is never "here"'
( cd "$proj" && _brain_is_repo '' ); assert_eq "$?" 1

# Each layer holds on its own: even if brain_dir wrongly succeeds with nothing
# (a bug upstream), no helper treats that as the current folder.
real_brain_dir="$(declare -f brain_dir)"
brain_dir() { return 0; }
set_up_empty() { cd "$proj" || exit 1; }
set_up_empty
t_case 'empty brain_dir: brain_root fails'
out="$(brain_root)"; rc=$?; assert_eq "$rc|$out" '1|'
t_case 'empty brain_dir: brain_canonical fails'
out="$(brain_canonical)"; rc=$?; assert_eq "$rc|$out" '1|'
t_case 'empty brain_dir: session_build fails and sets no folder'
SOA_CMD_CWD=''; session_build new claude '' '' 'hi' >/dev/null 2>&1; rc=$?
assert_eq "$([ "$rc" -ne 0 ] && echo failed)|$SOA_CMD_CWD" 'failed|'
t_case 'empty brain_dir: a brain.conf read fails'
rc=0; brain_conf_get MESSAGES_DIR >/dev/null 2>&1 || rc=1; assert_eq "$rc" 1
t_case 'empty brain_dir: the old direct use of the checked helpers still fails'
rc=0; brain_subdir_check handoff >/dev/null 2>&1 || rc=1; assert_eq "$rc" 1
cd "$T_TMP" || exit 1
eval "$real_brain_dir"

t_finish
