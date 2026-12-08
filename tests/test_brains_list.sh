#!/usr/bin/env bash
# More than one brain (lane 2i, A19): the list, ids, names, migration, the
# per-brain project list, config_set_many.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2154
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/brains_lib.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1
t_load
ui_init

# ---- reading the list: bad lines are ignored --------------------------------
mkdir -p "$(config_dir)"
F="$(brains_file)"
printf '%s\n' \
    "work$(printf '\t')$HOME/Work/w$(printf '\t')Work" \
    "bad id$(printf '\t')$HOME/Work/x$(printf '\t')Bad id" \
    "UPPER$(printf '\t')$HOME/Work/x$(printf '\t')Upper" \
    "rel$(printf '\t')Work/x$(printf '\t')Relative folder" \
    "two$(printf '\t')$HOME/Work/x" \
    "four$(printf '\t')$HOME/Work/x$(printf '\t')Four$(printf '\t')extra" \
    "ctl$(printf '\t')$HOME/Work/x$(printf '\t')Con$(printf '\001')trol" \
    "empty$(printf '\t')$HOME/Work/x$(printf '\t')" \
    "work$(printf '\t')$HOME/Work/other$(printf '\t')Repeated id" \
    '' \
    "home$(printf '\t')$HOME/Work/h$(printf '\t')Home" >"$F"
{
    printf 'bad%s\t%s\t%s\n' "$(printf '\377')" "$HOME/Work/x" 'Bad utf'
    printf 'utf\t%s\t%s\n' "$HOME/Work/u" "$(printf 'Caf\xc3\xa9 \xff')"
    printf 'nonl\t%s\tNo newline' "$HOME/Work/n"
} >>"$F"
t_case 'list: only well-formed rows are read, the first row of an id wins, a last line without a line break counts'
assert_eq "$(b_list | tr '\n' ',')" 'work=Work,home=Home,nonl=No newline,'
t_case 'list: a missing file is an empty list'
rm -f "$F"
assert_eq "$(brains_count)" 0

# ---- ids ---------------------------------------------------------------------
t_case 'id: letters lower-cased, digits kept, anything else a dash, runs squeezed, ends trimmed'
assert_eq "$(brains_id_from_name '  My Work_Brain!! 2 ')" 'my-work-brain-2'
t_case 'id: non-ASCII characters become dashes'
assert_eq "$(brains_id_from_name $'\xc3\x9cn\xc3\xaf Caf\xc3\xa9')" 'n-caf'
t_case 'id: nothing usable becomes "brain"'
assert_eq "$(brains_id_from_name $'\xf0\x9f\x99\x82 !!')" 'brain'
t_case 'id: at most 24 characters and no dash left at the end'
assert_eq "$(brains_id_from_name 'abcdefghijklmnopqrstuvwx-yz')" 'abcdefghijklmnopqrstuvwx'
assert_eq "$(brains_id_from_name 'abcdefghijklmnopqrstuvw-xyz')" 'abcdefghijklmnopqrstuvw'
t_case 'id: the result always passes slug_ok'
slug_ok "$(brains_id_from_name '$(touch x) ; ../../etc')"; assert_rc $? 0
t_case 'id: unique ones count up'
b_rows work=Work work-2=Two
assert_eq "$(brains_unique_id 'Work')" 'work-3'
assert_eq "$(brains_unique_id 'Home')" 'home'

# ---- names ---------------------------------------------------------------------
t_case 'name: a name another brain has is refused, ASCII case ignored'
brains_name_taken 'WORK'; assert_rc $? 0
t_case 'name: but a new name is free'
brains_name_taken 'Home'; assert_rc $? 1
t_case 'name: and the brain itself may keep its own name'
brains_name_taken 'work' work; assert_rc $? 1
t_case 'name: ask again until the answer is good and new (empty, too long, no letter, already used, bad bytes)'
out="$(printf '\n%s\n!!!\nwork\n%s\nHome\n' 'A name that is far far too long to be accepted' $'\xc3\x28' | _brains_ask_name; echo "got=$BRAINS_NEW_NAME")"
assert_contains "$out" 'Please type a name.'
assert_contains "$out" 'too long'
assert_contains "$out" 'at least one letter or number'
assert_contains "$out" 'You already have a brain with that name'
assert_contains "$out" 'cannot read'
printf '\n!!!\nwork\nHome\n' >"$T_TMP/k"
_brains_ask_name <"$T_TMP/k" >/dev/null 2>&1
t_case 'name: and the good one is kept, cleaned'
assert_eq "$BRAINS_NEW_NAME" 'Home'
t_case 'name: Esc goes back'
printf '\033' >"$T_TMP/k"; _brains_ask_name <"$T_TMP/k" >/dev/null 2>&1; assert_rc $? 1
t_case 'name: end of input goes back and does not loop'
_brains_ask_name </dev/null >/dev/null 2>&1; assert_rc $? 1

# ---- config_set_many ---------------------------------------------------------------
rm -rf "$(config_dir)"
t_case 'config_set_many: writes every pair in one go, keeps other lines'
config_set CAREFUL go
config_set_many BRAIN_DIR "$HOME/Work/a" BRAIN_NAME 'A b'
assert_eq "$(config_get BRAIN_DIR)|$(config_get BRAIN_NAME)|$(config_get CAREFUL)" "$HOME/Work/a|A b|go"
t_case 'config_set_many: one bad value and nothing is written'
config_set_many BRAIN_DIR "$HOME/Work/z" BRAIN_NAME $'two\nlines' 2>/dev/null; rc=$?
assert_eq "$rc|$(config_get BRAIN_DIR)|$(config_get BRAIN_NAME)" "1|$HOME/Work/a|A b"
t_case 'config_set_many: an unknown key and an odd number of arguments are refused'
config_set_many NOPE x 2>/dev/null; r1=$?; config_set_many BRAIN_DIR 2>/dev/null; r2=$?
assert_eq "$r1$r2" '11'
t_case 'config_set_many: each key appears once in the file afterwards'
config_set_many BRAIN_DIR "$HOME/Work/b" BRAIN_NAME 'B'
assert_eq "$(grep -c '^BRAIN_DIR=' "$(config_file)")$(grep -c '^BRAIN_NAME=' "$(config_file)")" '11'

# ---- silent migration ------------------------------------------------------------
rm -rf "$(config_dir)"; mkdir -p "$(config_dir)"
config_set_many BRAIN_DIR "$HOME/Work/home-notes" BRAIN_NAME 'Home notes'
printf 'site\t%s\n' "$HOME/Work" >"$(config_dir)/projects.tsv"
before_cfg="$(cat "$(config_file)")"
t_case 'migration: says nothing'
out="$(brains_migrate 2>&1)"; assert_eq "$out" ''
brains_migrate
t_case 'migration: adds one row for the current brain, id from its name'
assert_eq "$(b_list)" 'home-notes=Home notes'
t_case 'migration: the row points at the same folder'
assert_eq "$(brains_row home-notes | cut -f1)" "$HOME/Work/home-notes"
t_case 'migration: the settings file is not changed'
assert_eq "$(cat "$(config_file)")" "$before_cfg"
t_case 'migration: the old project list is copied to the first brain and left in place'
assert_eq "$(cat "$(config_dir)/brains/home-notes/projects.tsv")|$(cat "$(config_dir)/projects.tsv")" "site	$HOME/Work|site	$HOME/Work"
t_case 'migration: running it again changes nothing'
sum="$(cksum <"$(brains_file)")"; brains_migrate
assert_eq "$(cksum <"$(brains_file)")" "$sum"
t_case 'migration: a folder that is the same through a link counts as the same brain'
mkdir -p "$HOME/Work/home-notes"; ln -s "$HOME/Work/home-notes" "$HOME/Work/link"
config_set BRAIN_DIR "$HOME/Work/link"; brains_migrate
assert_eq "$(brains_count)" 1
t_case 'migration: with no settings at all the usual folder gets a row named my-brain'
rm -rf "$(config_dir)"; brains_migrate
assert_eq "$(b_list)|$(brains_row my-brain | cut -f1)" "my-brain=my brain|$HOME/Work/brain"
t_case 'migration: a second brain in the list means the old project list is not copied again'
rm -rf "$(config_dir)"; mkdir -p "$(config_dir)"
printf 'old\t%s\n' "$HOME" >"$(config_dir)/projects.tsv"
b_rows one=One; brains_add_row two "$HOME/Work/two" Two
config_set_many BRAIN_DIR "$HOME/Work/two" BRAIN_NAME Two; brains_migrate
assert_eq "$([ -e "$(config_dir)/brains/two/projects.tsv" ] && echo copied || echo no)" no

# ---- which brain a window is in --------------------------------------------------
b_rows work=Work home=Home
t_case 'window: with no window brain the usual brain answers'
b_no_window
assert_eq "$(brain_dir)|$(brain_name)" "$(b_dir work)|Work"
t_case 'window: in another brain, folder and name are that brain'
b_window home
assert_eq "$(brain_dir)|$(brain_name)" "$(b_dir home)|Home"
t_case 'window: the usual brain in the settings file did not change'
assert_eq "$(config_get BRAIN_DIR)|$(config_get BRAIN_NAME)" "$(b_dir work)|Work"
t_case 'window: a renamed row shows at once (the row is read each time)'
brains_adopt "$(b_dir home)" 'Home sweet home' >/dev/null
assert_eq "$(brain_name)|$(config_get BRAIN_NAME)" 'Home sweet home|Work'
t_case 'window: the current brain row, not the settings file, is changed when the brain is not the usual one'
assert_eq "$(brains_row work | cut -f2)" 'Work'
t_case 'window: relinking the usual brain changes its row and the settings together'
b_window work
brains_adopt "$HOME/Work/relinked" 'Work two' >/dev/null
assert_eq "$(brains_row work)|$(config_get BRAIN_DIR)|$(config_get BRAIN_NAME)" "$HOME/Work/relinked	Work two|$HOME/Work/relinked|Work two"
t_case 'window: a folder another brain already has is refused and nothing changes'
out="$(brains_adopt "$(b_dir home)" 'Whatever' 2>&1)"; rc=$?
assert_eq "$rc|$(brains_row work | cut -f1)" "1|$HOME/Work/relinked"
assert_contains "$out" 'same as, inside, or around the brain'
t_case 'window: a name another brain has is refused (ASCII case ignored) and nothing changes'
out="$(brains_adopt "$HOME/Work/relinked" 'HOME SWEET HOME' 2>&1)"; rc=$?
assert_eq "$rc|$(brains_row work | cut -f2)" '1|Work two'
assert_contains "$out" 'Another brain already has that name'

# ---- a project list for each brain ------------------------------------------------
rm -rf "$(config_dir)"; mkdir -p "$(config_dir)" "$HOME/Work/p1" "$HOME/Work/p2"
printf 'legacy\t%s\n' "$HOME/Work/p1" >"$(config_dir)/projects.tsv"
legacy_sum="$(cksum <"$(config_dir)/projects.tsv")"
b_rows a=A b=B
b_window a; _project_record one "$HOME/Work/p1" >/dev/null
b_window b; _project_record two "$HOME/Work/p2" >/dev/null
t_case 'projects: each brain has its own list file'
assert_eq "$(projects_tsv | sed "s#$(config_dir)/##")" 'brains/b/projects.tsv'
assert_eq "$(cat "$(config_dir)/brains/a/projects.tsv")" "one	$HOME/Work/p1"
t_case 'projects: a project of one brain is unknown in the other'
b_window a; project_path two; r1=$?; project_path one >/dev/null; r2=$?
assert_eq "$r1$r2" '10'
t_case 'projects: the old single list is left in place, untouched'
assert_eq "$(cksum <"$(config_dir)/projects.tsv")" "$legacy_sum"
t_case 'projects: with no window brain the old list is still the one used'
b_no_window
assert_eq "$(projects_tsv)" "$(config_dir)/projects.tsv"
t_case 'projects: removing a brain keeps its project list file'
b_window a; brains_drop_row b
assert_file "$(config_dir)/brains/b/projects.tsv"

# ---- the space report covers every listed brain -------------------------------------
t_case 'tidy: the worktrees of the projects of every brain are listed'
rm -rf "$(config_dir)"; mkdir -p "$(config_dir)"
for p in pa pb; do
    git init -q -b main "$HOME/Work/$p"; git -C "$HOME/Work/$p" commit -q --allow-empty -m x
    git -C "$HOME/Work/$p" worktree add -q "$HOME/Work/$p-extra" -b "x-$p" 2>/dev/null
done
b_rows a=A b=B
mkdir -p "$(config_dir)/brains/a" "$(config_dir)/brains/b"
printf 'pa\t%s\n' "$HOME/Work/pa" >"$(config_dir)/brains/a/projects.tsv"
printf 'pb\t%s\n' "$HOME/Work/pb" >"$(config_dir)/brains/b/projects.tsv"
b_window a
out="$(_tidy_worktrees 2>&1)"
assert_contains "$out" "$HOME/Work/pa-extra"
assert_contains "$out" "$HOME/Work/pb-extra"
t_case 'tidy: a project listed in two brains is counted once'
printf 'pa\t%s\n' "$HOME/Work/pa" >>"$(config_dir)/brains/b/projects.tsv"
assert_eq "$(_tidy_worktrees 2>&1 | grep -c 'pa-extra')" 1

# ---- a brain on the list never moves with the Projects folder (review D11) -----------
rm -rf "$(config_dir)"; mkdir -p "$(config_dir)" "$HOME/Elsewhere"; b_no_window
t_case 'D11: with no brain step done, the brain is first worked out from the Projects folder'
assert_eq "$(brain_dir)" "$HOME/Work/brain"
brains_migrate
t_case 'D11: the silent migration writes the real folder into the list and into BRAIN_DIR'
assert_eq "$(brains_row my-brain | cut -f1)|$(config_get BRAIN_DIR)" "$HOME/Work/brain|$HOME/Work/brain"
t_case 'D11: changing the Projects folder leaves the brain where it is and says so in one line'
printf '%s\n' "$HOME/Elsewhere" >"$T_TMP/k"
settings_projects_home <"$T_TMP/k" >"$T_TMP/out" 2>&1
assert_contains "$(cat "$T_TMP/out")" "Your brain stays where it is: $HOME/Work/brain"
assert_eq "$(config_get PROJECTS_HOME)|$(brain_dir)" "$HOME/Elsewhere|$HOME/Work/brain"
t_case 'D11: a window settled on that brain also stays put'
b_window my-brain; config_set PROJECTS_HOME "$HOME/Work"
assert_eq "$(brain_dir)" "$HOME/Work/brain"
t_case 'D11: a list that already had a row but an empty BRAIN_DIR is fixed too'
rm -rf "$(config_dir)"; mkdir -p "$(config_dir)"; b_no_window
printf 'x\t%s\tX\n' "$HOME/Work/brain" >"$(brains_file)"; brains_migrate
assert_eq "$(config_get BRAIN_DIR)" "$HOME/Work/brain"

t_finish
