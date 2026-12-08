#!/usr/bin/env bash
# More than one brain (lane 2i, A19): adding a brain through each existing
# route, backing out, taking a brain off, and the Settings, Brain screen.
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

# A fresh set-up: one brain, "Work", already a real brain folder.
fresh() {
    rm -rf "$HOME/Work" "$(config_dir)" "${STUB_GH_HOME:?}"/* "${STUB_GH_REMOTES:?}"/* "$T_TMP/state"
    export SOA_STATE_DIR="$T_TMP/state"
    mkdir -p "$HOME/Work"
    b_rows work=Work
    git init -q -b main "$(b_dir work)"
    printf 'keep me\n' >"$(b_dir work)/note.md"
    b_window work
}
run() {   # run FUNCTION with the keys in $1, screen in $T_TMP/out, in THIS shell
    local keys="$1"; shift
    printf '%b' "$keys" >"$T_TMP/k"
    "$@" <"$T_TMP/k" >"$T_TMP/out" 2>&1
    T_RC=$?
    T_OUT="$(cat "$T_TMP/out")"
}
state() { printf '%s|%s|%s|%s' "$SOA_WIN_ID" "$(config_get BRAIN_NAME)" "$(config_get BRAIN_DIR)" "$(brains_count)"; }
make_remote_brain() {
    local seed="$T_TMP/seed-$1"
    rm -rf "$seed"; mkdir -p "$seed/notes/daily"
    git init -q "$seed"; git -C "$seed" symbolic-ref HEAD refs/heads/main
    printf 'hi\n' >"$seed/notes/daily/2026-01-01.md"
    git -C "$seed" add -A && git -C "$seed" commit -q -m seed
    git clone -q --bare "$seed" "$STUB_GH_REMOTES/$1.git"
}

# ---- each route reaches the existing flow ------------------------------------------
fresh
run 'Shared\n3' brains_add
t_case 'add, "not now" (this computer only): the existing flow ran and made a brain folder'
assert_contains "$T_OUT" 'Kept on this computer only'
assert_eq "$([ -f "$HOME/Work/shared-brain/brain.conf" ] || [ -d "$HOME/Work/shared-brain/.git" ] && echo yes)" yes
t_case 'add: the row has the name typed, an id from it and the default folder'
assert_eq "$(brains_row shared)" "$HOME/Work/shared-brain	Shared"
t_case 'add: this window is in it and it is the usual brain now'
assert_eq "$(state)" "shared|Shared|$HOME/Work/shared-brain|2"
t_case 'add: the first brain and its files are untouched'
assert_eq "$(cat "$(b_dir work)/note.md")|$(brains_row work | cut -f2)" 'keep me|Work'
t_case 'add: it says where the window is now'
assert_contains "$T_OUT" 'You are now in Shared.'

fresh
run 'Shared\n2\n' brains_add
t_case 'add, "make me a new one": the folder name offered is the brain default and the flow finishes'
assert_contains "$T_OUT" '(Enter = shared-brain)'
assert_eq "$(state)" "shared|Shared|$HOME/Work/shared-brain|2"
assert_eq "$([ -d "$HOME/Work/shared-brain/notes" ] && echo starter)" starter

fresh
mkdir -p "$HOME/Work/mine"; git init -q -b main "$HOME/Work/mine"
run "Shared\n13$HOME/Work/mine\nn" brains_add
t_case 'add, "a folder on this computer": uses that folder and keeps the name typed (not the folder name)'
assert_eq "$(brains_row shared)" "$HOME/Work/mine	Shared"
assert_eq "$(state)" "shared|Shared|$HOME/Work/mine|2"

fresh
: >"$STUB_GH_HOME/gh-signed-in"; make_remote_brain shorty
run 'Shared\n12tester/shorty\nn' brains_add
t_case 'add, "paste an address": downloads it and keeps the name typed'
assert_eq "$(brains_row shared)" "$HOME/Work/shorty	Shared"
assert_eq "$(state)" "shared|Shared|$HOME/Work/shorty|2"

fresh
: >"$STUB_GH_HOME/gh-signed-in"; make_remote_brain pick-me
printf '[{"nameWithOwner":"tester/pick-me","isPrivate":true}]\n' >"$STUB_GH_HOME/repos.json"
run 'Shared\n111n' brains_add
t_case 'add, "one of mine on GitHub": downloads the one picked and keeps the name typed'
assert_eq "$(brains_row shared)" "$HOME/Work/pick-me	Shared"

# ---- backing out restores everything and deletes nothing -----------------------------
fresh; before="$(state)"; usc="$(cat "$(config_file)")"
run 'Shared\n0' brains_add
t_case 'back out of the link step: the window, the default and the list are as before'
assert_eq "$(state)|$(cat "$(config_file)")" "$before|$usc"
assert_contains "$T_OUT" 'No brain was added.'
t_case 'back out: no folder was made'
assert_eq "$([ -e "$HOME/Work/shared-brain" ] && echo made)" ''
run '\033' brains_add
t_case 'back out at the name question: nothing changes'
assert_eq "$(state)" "$before"
run '' brains_add
t_case 'end of input at the name question: nothing changes and it does not loop'
assert_eq "$(state)" "$before"

# A route that made a folder but could not finish: the folder stays and is named.
fresh; before="$(state)"
brains_set_default_real="$(declare -f brains_set_default)"
brains_set_default() { return 1; }
run 'Shared\n2\n' brains_add
eval "$brains_set_default_real"
t_case 'a failure after the folder was made: the list, window and default go back'
assert_eq "$(state)" "$before"
t_case 'a failure after the folder was made: the folder and its files are NOT deleted, and the screen says where it is'
assert_eq "$([ -d "$HOME/Work/shared-brain/notes" ] && echo kept)" kept
assert_contains "$T_OUT" "A folder was made and I left it as it is: $HOME/Work/shared-brain"
t_case 'a failure: the old brain keeps its adopted state (no stray row or setting)'
assert_eq "$(b_list)" 'work=Work'

# ---- the default folder must be free ------------------------------------------------------
fresh; before="$(state)"
mkdir -p "$HOME/Work/shared-brain"; printf 'x\n' >"$HOME/Work/shared-brain/other.txt"
run 'Shared\n3' brains_add
t_case 'folder rule: a folder with other things in it is refused with a plain reason, nothing changes'
assert_contains "$T_OUT" 'already has other things in it'
assert_eq "$(state)" "$before"
rm -f "$HOME/Work/shared-brain/other.txt"
run 'Shared\n3' brains_add
t_case 'folder rule: an empty folder is fine'
assert_eq "$(state)" "shared|Shared|$HOME/Work/shared-brain|2"
fresh; mkdir -p "$HOME/Work/shared-brain"; git init -q -b main "$HOME/Work/shared-brain"; printf 'NAME=x\n' >"$HOME/Work/shared-brain/brain.conf"
run 'Shared\n3' brains_add
t_case 'folder rule: a brain folder the list does not have is fine, and is used as it is'
assert_eq "$(brains_count)|$(cat "$HOME/Work/shared-brain/brain.conf")" '2|NAME=x'
fresh; mkdir -p "$HOME/Work/elsewhere"; ln -s "$HOME/Work/elsewhere" "$HOME/Work/shared-brain"
run 'Shared\n3' brains_add
t_case 'folder rule: a link is refused'
assert_contains "$T_OUT" 'is a link'
assert_eq "$(brains_count)" 1
fresh; printf 'plain file\n' >"$HOME/Work/shared-brain"
run 'Shared\n3' brains_add
t_case 'folder rule: a file in the way is refused'
assert_contains "$T_OUT" 'not a folder'
fresh; brains_add_row other "$HOME/Work/shared-brain" Other; mkdir -p "$HOME/Work/shared-brain"
run 'Shared\n3' brains_add
t_case 'folder rule: a folder another brain on the list already has is refused'
assert_contains "$T_OUT" 'same as, inside, or around the brain Other'
t_case 'name rule: a name another brain has is asked for again (ASCII case ignored)'
fresh
run 'WORK\nShared\n3' brains_add
assert_contains "$T_OUT" 'You already have a brain with that name'
assert_eq "$(brains_row shared | cut -f2)" 'Shared'
t_case 'id rule: an id that is taken gets -2'
fresh; brains_add_row 'work-brain' "$HOME/Work/x1" 'Other'
run 'work brain!\n3' brains_add
assert_eq "$(b_list | tr '\n' ',')" 'work=Work,work-brain=Other,work-brain-2=work brain!,'
assert_eq "$([ -d "$HOME/Work/work-brain-2-brain" ] && echo yes)" yes

# ---- taking a brain off ----------------------------------------------------------------------
fresh
brains_add_row home "$HOME/Work/home-brain" Home; mkdir -p "$HOME/Work/home-brain"; printf 'dear diary\n' >"$HOME/Work/home-brain/d.md"
mkdir -p "$(config_dir)/brains/home"; printf 'p\t%s\n' "$HOME" >"$(config_dir)/brains/home/projects.tsv"
run '' brains_remove work
t_case 'remove: refused for the brain this window is in'
assert_contains "$T_OUT" 'Switch to another brain first.'
assert_eq "$(brains_count)" 2
b_chat_start "$HOME/Work/home-brain"
run 'y' brains_remove home
t_case 'remove: refused for a brain with a chat running in it, and the chat is left alone'
assert_contains "$T_OUT" 'Please close the chat that is still open in this brain first: Home'
assert_eq "$(brains_count)" 2
kill -0 "$B_CHAT" 2>/dev/null; assert_rc $? 0
b_chat_end
run 'n' brains_remove home
t_case 'remove: a no keeps it'
assert_eq "$(brains_count)" 2
run 'y' brains_remove home
t_case 'remove: shows the folder and says it stays'
assert_contains "$T_OUT" "Folder: $HOME/Work/home-brain"
assert_contains "$T_OUT" 'Nothing is deleted.'
t_case 'remove: the row is gone, the folder and its notes stay, and the project list is moved aside, not deleted'
assert_eq "$(b_list)|$(cat "$HOME/Work/home-brain/d.md")|$(cat "$(config_dir)"/brains/.removed-home-*/projects.tsv | cut -c1)" 'work=Work|dear diary|p'
t_case 'remove: an unknown brain is refused'
brains_remove nosuch >/dev/null 2>&1; assert_rc $? 1
t_case 'remove: when the usual brain is the one taken off, this window brain becomes the usual one'
fresh; brains_add_row home "$HOME/Work/home-brain" Home; mkdir -p "$HOME/Work/home-brain"
brains_set_default home
run 'y' brains_remove home 2>/dev/null
b_window work; brains_set_default home; run 'y' brains_remove home
assert_eq "$(config_get BRAIN_NAME)|$(config_get BRAIN_DIR)" "Work|$(b_dir work)"
t_case 'remove: from the Settings screen, pick a brain from a plain list, name last on its line'
fresh; brains_add_row home "$HOME/Work/home-brain" Home
run '6' brains_remove_screen
assert_contains "$T_OUT" '[1]  Home'
assert_eq "$(grep -E 'Home' "$T_TMP/out" | grep -cE '[║╔╗╚╝╠╣═]|[[:space:]]$')" 0
run '10' brains_remove_screen
t_case 'remove: Back from the list changes nothing'
assert_eq "$(brains_count)" 2

# ---- Settings, Brain -----------------------------------------------------------------------------
fresh
run '0' brain_settings
t_case 'settings: with one brain: the old rows, plus Add another brain; no Switch or Take off row'
assert_contains "$T_OUT" 'Link or make a different brain'
assert_contains "$T_OUT" 'Add another brain'
assert_not_contains "$T_OUT" 'Switch brain'
assert_not_contains "$T_OUT" 'Take a brain off'
t_case 'settings: with one brain the keys 5 and 6 do nothing'
run '56\n0' brain_settings
assert_eq "$(brains_count)" 1
brains_add_row home "$HOME/Work/home-brain" Home
run '0' brain_settings
t_case 'settings: with two brains: Switch brain and Take a brain off this computer appear'
assert_contains "$T_OUT" '[5]  Switch brain'
assert_contains "$T_OUT" '[6]  Take a brain off this computer'
assert_contains "$T_OUT" 'Brain: Work'
t_case 'settings: Switch brain from here works and says what is still open'
b_chat_start "$(b_dir work)"
run '51\n0' brain_settings
assert_eq "$SOA_WIN_ID" home
assert_contains "$T_OUT" '1 chat is still open in Work. It carries on there.'
b_chat_end
t_case 'settings: the old rows work for the brain this window is in (Check my folders)'
mkdir -p "$HOME/Work/home-brain"; git init -q -b main "$HOME/Work/home-brain"
run '2y0' brain_settings
assert_contains "$T_OUT" 'Brain: Home'
assert_contains "$T_OUT" 'Added'

t_finish
