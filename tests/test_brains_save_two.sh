#!/usr/bin/env bash
# soa save with more than one brain (A22 with A19): two windows, each in its
# own brain, each saves only its own notes; kept copies and approved send
# places live in that brain's own settings folder (brains/<id>/), so two
# brains never share them, and a brain taken off the list takes them along.
# shellcheck source=tests/helpers.sh disable=SC2016,SC2034,SC2154
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/brains_lib.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR GIT_CONFIG_GLOBAL
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=2
git config --global user.name 'Sam Smith'; git config --global user.email 'sam@example.invalid'
t_load
ui_init
export SOA_STATE_DIR="$T_TMP/state"; mkdir -p "$SOA_STATE_DIR"

b_rows work=Work home=Home
for id in work home; do
    git init -q -b main "$(b_dir "$id")"
    mkdir -p "$(b_dir "$id")/notes/topics"
    printf 'first\n' >"$(b_dir "$id")/notes/topics/a.md"
    git -C "$(b_dir "$id")" add -A && git -C "$(b_dir "$id")" commit -q -m first
done
config_set PROJECTS_HOME "$HOME/Work"
count() { git -C "$(b_dir "$1")" rev-list --count HEAD; }

# Both brains have a new note; window 1 is in Work, window 2 in Home.
printf 'work note\n' >"$(b_dir work)/notes/topics/w.md"
printf 'home note\n' >"$(b_dir home)/notes/topics/h.md"
( b_window work; soa_save_main 'work note' ) >"$T_TMP/out1" 2>&1
t_case 'two windows: soa save in the Work window saves Work'
assert_eq "$(count work)|$(git -C "$(b_dir work)" status --porcelain)" '2|'
t_case 'two windows: soa save in the Work window leaves Home untouched'
assert_eq "$(count home)|$(git -C "$(b_dir home)" status --porcelain)" '1|?? notes/topics/h.md'
( b_window home; soa_save_main 'home note' ) >"$T_TMP/out2" 2>&1
t_case 'two windows: soa save in the Home window saves Home only'
assert_eq "$(count home)|$(count work)|$(git -C "$(b_dir home)" log -1 --format=%s)" '2|2|home note'
t_case 'two windows: each save holds only its own note'
assert_eq "$(git -C "$(b_dir work)" show --name-only --format= HEAD)|$(git -C "$(b_dir home)" show --name-only --format= HEAD)" 'notes/topics/w.md|notes/topics/h.md'

t_case 'per-brain state: the state home of each brain is its own brains/<id>/ folder'
w="$(b_window work; brain_state_home "$(b_dir work)")"
h="$(b_window home; brain_state_home "$(b_dir home)")"
assert_eq "$w|$h" "$(config_dir)/brains/work|$(config_dir)/brains/home"

t_case 'per-brain state: the home is found by folder, whichever window asks'
o="$(b_window work; brain_state_home "$(b_dir home)")"
assert_eq "$o" "$(config_dir)/brains/home"
t_case 'per-brain state: a folder that is not on the list gets its own folder-keyed home'
mkdir -p "$T_TMP/loose"
o="$(b_window work; brain_state_home "$T_TMP/loose")"
assert_eq "${o#"$SOA_STATE_DIR/brain/"}" "$(_bguard_key "$T_TMP/loose")"

t_case 'per-brain state: kept copies of two brains never land in the same folder'
( b_window work; brain_keep_copy "$(b_dir work)" notes/topics/a.md >/dev/null; printf '%s' "$BRAIN_KEPT_DIR" ) >"$T_TMP/k1"
( b_window home; brain_keep_copy "$(b_dir home)" notes/topics/a.md >/dev/null; printf '%s' "$BRAIN_KEPT_DIR" ) >"$T_TMP/k2"
assert_eq "$(dirname "$(cat "$T_TMP/k1")")|$(dirname "$(cat "$T_TMP/k2")")" "$(config_dir)/brains/work/kept|$(config_dir)/brains/home/kept"

t_case 'per-brain state: an approved send place is remembered for that brain only'
( b_window work; brain_place_remember "$(b_dir work)" main 'git@example.invalid:sam/work.git' main )
assert_eq "$([ -f "$(config_dir)/brains/work/send-places.tsv" ] && echo yes)|$([ -e "$(config_dir)/brains/home/send-places.tsv" ] && echo yes)" 'yes|'

t_finish
