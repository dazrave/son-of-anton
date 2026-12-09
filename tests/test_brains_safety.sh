#!/usr/bin/env bash
# More than one brain (lane 2i, A19, round 2): a window never falls back to
# another brain; adding a brain is all or nothing; the folder is kept as
# configured; no brain inside another; removal moves the project list aside;
# the migration keeps the name; the "stays where it is" line; what "already a
# brain" means.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2154
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/brains_lib.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR GIT_CONFIG_GLOBAL
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=2 SOA_HOUR=9
git config --global user.name 'Sam Smith'; git config --global user.email 'sam@example.invalid'
t_load
ui_init

fresh() {
    rm -rf "$HOME/Work" "$(config_dir)" "$T_TMP/state"
    export SOA_STATE_DIR="$T_TMP/state"
    mkdir -p "$HOME/Work"
    config_set PROJECTS_HOME "$HOME/Work"
    SOA_NOTICE=''; B_CHAT=''
    b_no_window
}
run() {
    local keys="$1"; shift
    printf '%b' "$keys" >"$T_TMP/k"
    "$@" <"$T_TMP/k" >"$T_TMP/out" 2>&1
    T_RC=$?
    T_OUT="$(cat "$T_TMP/out")"
}
strip() { sed $'s/\033\\[[0-9;]*[A-Za-z]//g'; }
tsv() { cat "$(brains_file)" 2>/dev/null; }

# ---- 1. no fallback to the usual brain ------------------------------------------
fresh
b_rows home=Home work=Work
b_window work
before_tsv="$(tsv)"; before_cfg="$(cat "$(config_dir)/config")"
(brains_drop_row work)   # another window takes Work off
t_case 'gone brain: brain_dir fails and prints nothing'
out="$(brain_dir)"; rc=$?
assert_eq "$rc|$out" '1|'
t_case 'gone brain: brain_name fails and prints nothing'
out="$(brain_name)"; rc=$?
assert_eq "$rc|$out" '1|'
t_case 'gone brain: projects_tsv fails and prints nothing'
out="$(projects_tsv)"; rc=$?
assert_eq "$rc|$out" '1|'
t_case 'gone brain: brains_adopt (link, rename) is refused and changes nothing'
list_now="$(tsv)"; cfg_now="$(cat "$(config_dir)/config")"
brains_adopt "$HOME/Work/other" Other >/dev/null 2>&1; rc=$?
assert_eq "$([ "$rc" -ne 0 ] && echo refused)|$(tsv)|$(cat "$(config_dir)/config")" "refused|$list_now|$cfg_now"

# Settings and its screens: the window is checked on entry and before each action.
queue=()
ui_menu() {
    local e="${queue[0]:-}"
    queue=("${queue[@]:1}")
    case "$e" in drop:*) brains_drop_row "${e#drop:}"; e="${queue[0]:-}"; queue=("${queue[@]:1}") ;; esac
    [ -n "$e" ] || return 1
    UI_CHOICE="$e"
}
hits=''
brain_link_step() { hits+='link '; }
brain_check_folders() { hits+='check '; }
brain_make_online_copy() { hits+='online '; }
brain_save_notes() { hits+='save '; }
talk_settings() { hits+='talk '; }
name_settings() { hits+='name '; }
settings_projects_home() { hits+='projects '; }
settings_careful() { hits+='careful '; }
walk() {   # walk NAME QUEUE...: window in Work, another window takes Work off at "drop:"
    fresh; b_rows home=Home work=Work; b_window work; hits=''; SOA_NOTICE=''
    queue=("${@:2}")
    ( "$1" ) >"$T_TMP/out" 2>&1 </dev/null
    :
}
for pair in 'Brain, link:3 drop:work 1' 'Brain, check folders:3 drop:work 2' 'Brain, online copy:3 drop:work 3' \
    'Settings, save notes:drop:work 7' 'Settings, talk:drop:work V' 'Settings, name:drop:work N' 'Settings, projects folder:drop:work 4'; do
    label="${pair%%:*}"; keys="${pair#*:}"
    fresh; b_rows home=Home work=Work; b_window work; hits=''
    read -ra queue <<<"$keys"
    settings_menu >"$T_TMP/out" 2>&1 </dev/null
    t_case "gone brain, in Settings: $label does nothing to another brain"
    assert_eq "[$hits]" '[]'
    t_case "gone brain, in Settings: $label moves this window to the usual brain and says so"
    assert_eq "$SOA_WIN_ID|$(strip <"$T_TMP/out" | grep -c 'taken off the list')" 'home|1'
    t_case "gone brain, in Settings: $label leaves the other brain's folder and list alone"
    assert_eq "$(tsv)|$(config_get BRAIN_NAME)" "home	$(b_dir home)	Home|Home"
done
fresh; b_rows home=Home work=Work; b_window work; hits=''
(brains_drop_row work)
queue=(0)
settings_menu >"$T_TMP/out" 2>&1 </dev/null
t_case 'gone brain: entering Settings checks the window before anything is drawn from the brain'
assert_eq "$SOA_WIN_ID" home
t_case 'gone brain, in a sub-screen: a rename after another window took the brain off is refused'
fresh; b_rows home=Home work=Work; b_window work; hits=''
queue=(drop:work 1)
brain_settings >"$T_TMP/out" 2>&1 </dev/null
assert_eq "[$hits]|$SOA_WIN_ID" '[]|home'

t_case 'static: nothing outside the list files (brains.sh, brains-rows.sh) reads BRAIN_DIR or BRAIN_NAME from the settings'
hits_static="$(grep -rnE 'config_(get|read_raw)[ (]+.?BRAIN_(DIR|NAME)' "$SOA_ROOT/lib" "$SOA_ROOT/bin" "$SOA_ROOT/providers" 2>/dev/null | grep -vE '/lib/brains(-rows)?\.sh:')"
assert_eq "$hits_static" ''
# Every early-exit command in bin/soa is in this table, and each one that uses
# a brain settles STRICTLY before it does. A new command not in the table fails.
# (This reads bin/soa as text: it cannot see what the command does after the
# settle, only that the settle line comes before the first call of the command.)
declare -A early=([second-opinion]=soa_opinion_main [msg]=soa_msg_main [save]=soa_save_main)
cmds="$(grep -oE '^if \[ "\$\{1:-\}" = [a-z-]+ \]' "$SOA_ROOT/bin/soa" | sed 's/.*= //; s/ \]//' | sort | tr '\n' ' ')"
t_case 'static: every early-exit command in bin/soa is named in this test table'
assert_eq "$cmds" "$(printf '%s\n' "${!early[@]}" | sort | tr '\n' ' ')"
for cmd in "${!early[@]}"; do
    t_case "static: soa $cmd settles strictly before it uses a brain"
    block="$(sed -n "/= $cmd \]/,/^fi/p" "$SOA_ROOT/bin/soa")"
    first="$(printf '%s\n' "$block" | grep -n 'SOA_BRAIN_STRICT=1 brains_settle' | head -1 | cut -d: -f1)"
    use="$(printf '%s\n' "$block" | grep -n "${early[$cmd]}" | tail -1 | cut -d: -f1)"
    assert_eq "$([ -n "$first" ] && [ -n "$use" ] && [ "$first" -lt "$use" ] && echo before)" before
done

# No path-building call takes the brain folder unchecked. This reads the
# library text: the brain folder may be asked for only as brain_root or
# brain_canonical, in an assignment whose status is checked (|| or &&), or in
# a "[ ! -d ... ]" test; "BRAIN_DIR=" lines are brief text, not paths. It
# cannot see a folder passed on in a variable after it was checked, or a
# helper that ignores a failure it was handed; the "gone brain" tests in
# test_brains_gone.sh cover those by running each action.
t_case 'static: no library file uses brain_dir inline (except brief text and the list files; state.sh is covered by resolve_path failing on empty)'
bad="$(grep -rn 'brain_dir)' "$SOA_ROOT/lib" | grep -vE '/lib/(brains[a-z-]*|state)\.sh:' | grep -v '"BRAIN_DIR=\$(brain_dir)"')"
assert_eq "$bad" ''
t_case 'static: brain_root and brain_canonical are only used with their status checked'
bad="$(grep -rnE 'brain_(root|canonical)\)' "$SOA_ROOT/lib" | grep -vE '/lib/brains[a-z-]*\.sh:' | grep -vE '[A-Za-z_]+="\$\(brain_(root|canonical)\)" *(\|\||&&)|\[ ! -d "\$\(brain_root\)" \]')"
assert_eq "$bad" ''

# ---- 2. adding a brain is all or nothing ----------------------------------------
fresh; b_rows home=Home; b_window home; git init -q -b main "$(b_dir home)"
seen=''
ui_ask() { UI_ANSWER='Work'; }
brain_link_step() { seen="$(brains_count)|$SOA_WIN_ID|$(brain_dir)"; return 1; }
brains_add >"$T_TMP/out" 2>&1 </dev/null
t_case 'add: while the flow runs, the brain is not on the list (the window carries it)'
assert_eq "$seen" "1|work|$HOME/Work/work-brain"
t_case 'add: a flow that fails leaves the list as it was and the window where it was'
assert_eq "$(b_list)|$SOA_WIN_ID" 'home=Home|home'
fresh; b_rows home=Home; b_window home; git init -q -b main "$(b_dir home)"
brain_link_step() { mkdir -p "$HOME/Work/work-brain"; kill -TERM "$BASHPID"; sleep 5; }
( brains_add ) >"$T_TMP/out" 2>&1 </dev/null; rc=$?
t_case 'add: killed in the middle (TERM), the list has no half-made brain'
assert_eq "$(b_list)|$(config_get BRAIN_NAME)" 'home=Home|Home'
t_case 'add: killed in the middle, the name can be used again'
assert_eq "$(brains_name_taken Work && echo taken || echo free)" free
fresh; b_rows home=Home; b_window home; git init -q -b main "$(b_dir home)"
brain_link_step() { kill -HUP "$BASHPID"; sleep 5; }
( brains_add ) >"$T_TMP/out" 2>&1 </dev/null
t_case 'add: killed in the middle (HUP), the list has no half-made brain'
assert_eq "$(b_list)" 'home=Home'
fresh; b_rows home=Home; b_window home; git init -q -b main "$(b_dir home)"
brain_link_step() { kill -INT "$BASHPID"; sleep 5; }
( brains_add ) >"$T_TMP/out" 2>&1 </dev/null
t_case 'add: stopped in the middle (INT), the list has no half-made brain'
assert_eq "$(b_list)" 'home=Home'
fresh; b_rows home=Home; b_window home; git init -q -b main "$(b_dir home)"
brain_link_step() { BRAIN_DEST=''; brains_adopt "$HOME/Work/work-brain" Work; mkdir -p "$HOME/Work/work-brain"; return 0; }
brains_add >"$T_TMP/out" 2>&1 </dev/null
t_case 'add: a flow that works puts the brain on the list, makes the window and the usual brain it'
assert_eq "$(b_list | tr '\n' ' ')|$SOA_WIN_ID|$(config_get BRAIN_NAME)|$(config_get BRAIN_DIR)" "home=Home work=Work |work|Work|$HOME/Work/work-brain"

# ---- 3. the folder is kept as configured ---------------------------------------
fresh
mkdir -p "$T_TMP/real/brain"; ln -s "$T_TMP/real/brain" "$HOME/Work/brain"
printf 'BRAIN_DIR=%s\nBRAIN_NAME=Linked\nSETUP_DONE=yes\n' "$HOME/Work/brain" >"$(config_dir)/config"
brains_settle >/dev/null 2>&1
t_case 'linked folder: after the silent move to the list, the folder is the one that was set'
assert_eq "$(brain_dir)|$(config_get BRAIN_DIR)" "$HOME/Work/brain|$HOME/Work/brain"
t_case 'linked folder: and so is the stored row'
assert_eq "$(tsv)" "linked	$HOME/Work/brain	Linked"
t_case 'linked folder: the Brain screen shows that folder'
queue=()
brain_settings >"$T_TMP/out" 2>&1 </dev/null
assert_contains "$(strip <"$T_TMP/out")" "Folder: $HOME/Work/brain"
t_case 'linked folder: the folder an AI is started in is the configured one'
SOA_CMD_CWD=''; SOA_CMD=()
assert_eq "$(brain_dir)" "$HOME/Work/brain"
t_case 'linked folder: history is looked up by the resolved place, which is the same for both spellings'
assert_eq "$(brain_canonical)" "$(resolve_path "$T_TMP/real/brain")"
t_case 'two entries that resolve to the same place count as one brain'
printf 'linked\t%s\tLinked\nsame\t%s\tSame\n' "$HOME/Work/brain" "$T_TMP/real/brain" >"$(brains_file)"
assert_eq "$(brains_count)" 1
t_case 'two entries at the same place: the first one is kept'
assert_eq "$(b_list)" 'linked=Linked'

# ---- 4. no brain inside or around another -------------------------------------------
fresh
b_rows home=Home
git init -q -b main "$(b_dir home)"
mkdir -p "$(b_dir home)/sub"
printf 'BRAIN_DIR=%s\nBRAIN_NAME=Home\n' "$(b_dir home)" >"$(config_dir)/config"
b_window home
# the Work window is made by hand: a row we then try to repoint
printf '%s\twork\t.\n' x >/dev/null
brains_add_row work "$HOME/Work/elsewhere" Work
b_window work
t_case 'nested: linking a folder INSIDE another brain is refused'
brains_adopt "$(b_dir home)/sub" Work >/dev/null 2>&1; rc=$?
assert_eq "$([ "$rc" -ne 0 ] && echo refused)|$(brains_row work | cut -f1)" "refused|$HOME/Work/elsewhere"
t_case 'nested: linking a folder that CONTAINS another brain is refused'
brains_adopt "$HOME/Work" Work >/dev/null 2>&1; rc=$?
assert_eq "$([ "$rc" -ne 0 ] && echo refused)|$(brains_row work | cut -f1)" "refused|$HOME/Work/elsewhere"
t_case 'nested: a new brain folder inside another is not usable'
out="$(_brains_dir_usable "$(b_dir home)/sub/x" 2>&1)"; rc=$?
assert_eq "$([ "$rc" -ne 0 ] && echo refused)" refused
t_case 'nested: a new brain folder around another is not usable'
out="$(_brains_dir_usable "$HOME/Work" 2>&1)"; rc=$?
assert_eq "$([ "$rc" -ne 0 ] && echo refused)" refused
t_case 'nested: a list that already has one inside another ignores the later line'
printf 'home\t%s\tHome\nwork\t%s/sub\tWork\nthird\t%s\tThird\n' "$(b_dir home)" "$(b_dir home)" "$HOME/Work/third-brain" >"$(brains_file)"
assert_eq "$(b_list | tr '\n' ' ')" 'home=Home third=Third '
t_case 'nested: and the person is told once, in one plain line, when the launcher settles'
b_no_window
out="$(brains_settle 2>&1 >/dev/null; true)"
assert_eq "$(printf '%s\n' "$out" | grep -c 'inside another')" 1

# ---- 5. taking a brain off moves its project list aside --------------------------
fresh
b_rows home=Home work=Work
b_window home
mkdir -p "$(config_dir)/brains/work"; printf 'secret\t/x\n' >"$(config_dir)/brains/work/projects.tsv"
today="$(date +%Y-%m-%d)"
run 'y' brains_remove work
t_case 'remove: the old project list is moved to a dated folder, not deleted'
assert_eq "$(cat "$(config_dir)/brains/.removed-work-$today/projects.tsv" 2>/dev/null)|$([ -e "$(config_dir)/brains/work" ] && echo still-there)" "$(printf 'secret\t/x')|"
t_case 'remove: a new brain with the same name starts with no project list'
assert_eq "$([ -e "$(config_dir)/brains/$(brains_unique_id Work)" ] && echo inherited || echo empty)" empty
t_case 'remove: an id whose project folder already exists is never reused'
mkdir -p "$(config_dir)/brains/foo"; printf 'old\t/z\n' >"$(config_dir)/brains/foo/projects.tsv"
assert_eq "$(brains_unique_id Foo)" foo-2
t_case 'remove: a second removal on the same day gets its own folder'
brains_add_row work "$(b_dir work)" Work
mkdir -p "$(config_dir)/brains/work"; printf 'second\t/y\n' >"$(config_dir)/brains/work/projects.tsv"
run 'y' brains_remove work
assert_eq "$(cat "$(config_dir)/brains/.removed-work-$today/projects.tsv")|$(find "$(config_dir)/brains" -maxdepth 1 -name '.removed-work-*' | wc -l | tr -d ' ')" "$(printf 'secret\t/x')|2"
t_case 'remove: a brain that has no project list is still taken off'
b_rows home=Home work=Work; b_window home
rm -rf "$(config_dir)/brains"
run 'y' brains_remove work
assert_eq "$(b_list)" 'home=Home'

# ---- 6. the migration keeps the name byte for byte ------------------------------------
fresh
mkdir -p "$HOME/Work/my--notes_"
printf 'BRAIN_DIR=%s\nBRAIN_NAME=%s\nSETUP_DONE=yes\n' "$HOME/Work/my--notes_" 'my  notes ' >"$(config_dir)/config"
brains_settle >/dev/null 2>&1
t_case 'migration: a name with two spaces and a trailing space is kept as it was'
assert_eq "[$(brain_name)]" '[my  notes ]'

# ---- 7. "Your brain stays where it is" only when it is news --------------------------
note_for() {   # note_for NEWDIR: run the Projects folder screen, print what it said
    printf '%s\n' "$1" >"$T_TMP/k"
    ui_ask() { UI_ANSWER="$1"; return 0; }
    settings_projects_home 2>&1 | strip
}
fresh; b_rows home=Home; b_window home
unset -f settings_projects_home 2>/dev/null; t_load
out="$(ui_ask() { UI_ANSWER="$HOME/Work"; }; settings_projects_home 2>&1 | strip)"
t_case 'stays: one brain inside the new Projects folder: nothing extra is said'
assert_not_contains "$out" 'stays where it is'
fresh; b_rows home=Home; b_window home
mkdir -p "$HOME/Code"
out="$(ui_ask() { UI_ANSWER="$HOME/Code"; }; settings_projects_home 2>&1 | strip)"
t_case 'stays: one brain outside the new Projects folder: it is news, so it is said'
assert_contains "$out" "Your brain stays where it is: $(b_dir home)"
fresh; b_rows home=Home work=Work; b_window home
out="$(ui_ask() { UI_ANSWER="$HOME/Work"; }; settings_projects_home 2>&1 | strip)"
t_case 'stays: two brains: it is said'
assert_contains "$out" 'stays where it is'
fresh; b_rows home=Home; b_window home
out="$(ui_ask() { UI_ANSWER="$HOME/Code"; }; config_set() { return 1; }; settings_projects_home 2>&1 | strip)"
t_case 'stays: when the setting could not be saved, it is not said'
assert_not_contains "$out" 'stays where it is'

# ---- 8. brain names are last on the three remove lines, to the very end --------------
fresh; b_rows home=Home work=Work; b_window home
b_chat_start "$(b_dir work)"
run 'y' brains_remove work
t_case 'remove walk: the "chat is still open" line ends with the name'
assert_eq "$(strip <"$T_TMP/out" | grep -i 'still open' | sed 's/[[:space:]]*$//')" "  ! Please close the chat that is still open in this brain first: Work"
b_chat_end
run 'n' brains_remove work
t_case 'remove walk: the question ends with the name (before the y/N hint)'
assert_contains "$(strip <"$T_TMP/out")" "Take this brain off this computer's list: Work [y/N]"
run 'y' brains_remove work
t_case 'remove walk: the last line says it is done and ends with the name'
assert_eq "$(strip <"$T_TMP/out" | grep -v '^$' | tail -1 | sed 's/[[:space:]]*$//')" "  ✓ Taken off the list, its folder was not touched: Work"

# ---- 10. "already a brain" means this launcher's own marks --------------------------
fresh
plain="$HOME/Work/plain"; mkdir -p "$plain"; git init -q -b main "$plain"
t_case 'looks like a brain: an unrelated git project is not one'
_brains_looks_like_brain "$plain"; assert_eq "$?" 1
conf="$HOME/Work/withconf"; mkdir -p "$conf"; git init -q -b main "$conf"; printf 'NAME=X\n' >"$conf/brain.conf"
t_case 'looks like a brain: its own brain.conf and its own git top level is one'
_brains_looks_like_brain "$conf"; assert_eq "$?" 0
agents="$HOME/Work/withagents"; mkdir -p "$agents"; git init -q -b main "$agents"; printf 'x\n' >"$agents/AGENTS.md"
t_case 'looks like a brain: the starter AGENTS.md and its own git top level is one'
_brains_looks_like_brain "$agents"; assert_eq "$?" 0
inner="$conf/inner"; mkdir -p "$inner"; printf 'NAME=X\n' >"$inner/brain.conf"
t_case 'looks like a brain: a folder inside someone else git folder is not its own top level'
_brains_looks_like_brain "$inner"; assert_eq "$?" 1
loose="$HOME/Work/loose"; mkdir -p "$loose"; printf 'NAME=X\n' >"$loose/brain.conf"
t_case 'looks like a brain: brain.conf without git is not enough'
_brains_looks_like_brain "$loose"; assert_eq "$?" 1

t_finish
