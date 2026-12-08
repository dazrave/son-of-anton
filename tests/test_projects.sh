#!/usr/bin/env bash
# Lane 2c, projects: the brain's project pages, projects.tsv, downloading,
# starting a project chat, and adding a project. Stub AIs, local repos as
# "GitHub", no network.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
t_load
ui_init

brain="$HOME/Work/brain"
mkdir -p "$brain/projects"
config_set BRAIN_DIR "$brain"
nl=$'\n'
# Fixture for lane 2b's real function.
brain_conf_get() {
    [ "$1" = PROJECTS_DIR ] || return 1
    [ -z "${FIX_UNSAFE:-}" ] || return 2
    printf '%s\n' "$(brain_dir)/projects"
}

count_pages() { find "$brain/projects" -mindepth 1 -maxdepth 1 | wc -l; }
run_fn() { local keys="$1"; shift; "$@" >"$T_TMP/out" 2>&1 < <(printf '%s' "$keys"); T_RC=$?; T_OUT="$(cat "$T_TMP/out")"; }
arg_after() { awk -v f="ARG=$1" 'p { sub(/^ARG=/, ""); print; exit } $0 == f { p = 1 }' "$STUB_LOG"; }
new_repo() {
    mkdir -p "$1" && git -C "$1" init -q -b main && printf 'hello\n' >"$1/file.txt" &&
        git -C "$1" add file.txt && git -C "$1" commit -q -m "$2"
}
write_page() {
    mkdir -p "$brain/projects/$1"
    printf '%s\n' "name: $2" "repo: $3" "summary: $4" 'status: active' '' "# $2" 'Page body here.' >"$brain/projects/$1/README.md"
}
t_only_stubs claude

# ---- project pages and the header (case 1)
tricky="$HOME/Work/my site's \"x\" \$HOME & a;b \\ c"
new_repo "$tricky" 'first real commit'
printf 'wip\n' >"$tricky/unsaved.txt"
printf 'Project rules: be kind.\n' >"$tricky/AGENTS.md"
write_page site 'My Site' "$HOME/nowhere.git" 'A site {{BRANCH}} $(touch "$HOME/pwned") & more'
printf '# notes\nLatest: fixed the footer {{README}}\n' >"$brain/projects/site/notes.md"
mkdir -p "$brain/projects/Bad_Slug" "$brain/projects/not-a-page"
printf 'name: x\n' >"$brain/projects/Bad_Slug/README.md"

t_case 'the project list comes from the brain, with the header parsed'
run_fn '0' projects_menu
assert_contains "$T_OUT" 'My Site'
t_case 'the summary is shown'
assert_contains "$T_OUT" 'A site {{BRANCH}}'
t_case 'a header is parsed, never run'
[ ! -e "$HOME/pwned" ] && t_ok || t_bad 'the header was executed'
t_case 'bad slugs and folders without a page are not listed'
assert_not_contains "$T_OUT" 'Bad_Slug'
t_case 'backing out starts nothing'
assert_eq "$(t_stub_log)" ''

# ---- projects.tsv (case 2)
t_case 'project_path is unknown before anything is recorded'
project_path site >/dev/null; assert_rc $? 1
t_case 'a path with spaces, quotes and symbols is recorded and read back whole'
_project_record site "$tricky"
assert_eq "$(project_path site)" "$tricky"
t_case 'recording again replaces the old line'
_project_record site "$tricky"
assert_eq "$(grep -c '^site	' "$(projects_tsv)")" '1'
t_case 'a path with a tab or line break is refused'
_project_record site "$HOME/a"$'\t'"b" >/dev/null 2>&1; assert_rc $? 1
t_case 'a bad slug is refused'
_project_record 'Bad Slug' "$HOME" >/dev/null 2>&1; assert_rc $? 1
t_case 'a relative folder is refused'
_project_record site 'relative/dir' >/dev/null 2>&1; assert_rc $? 1
t_case 'project_path refuses a bad slug'
project_path '../etc' >/dev/null; assert_rc $? 1

# ---- Work on a project (cases 4, 5, 6)
run_fn "1${nl}1" projects_menu
t_case 'the AI starts in the brain'
assert_contains "$(t_stub_log)" "CWD=$brain"
t_case 'the project is its one extra folder, kept whole'
assert_eq "$(arg_after --add-dir)" "$tricky"
t_case 'exactly one extra folder'
assert_eq "$(grep -c '^ARG=--add-dir' "$STUB_LOG")" '1'
prompt="$(t_stub_log)"
t_case 'the brief holds the project page'
assert_contains "$prompt" 'Page body here.'
t_case 'the brief holds the latest notes, and brace markers stay as typed'
assert_contains "$prompt" 'Latest: fixed the footer {{README}}'
t_case 'the brief says where the folder is'
assert_contains "$prompt" "$tricky"
t_case 'the brief names the branch'
assert_contains "$prompt" 'BEGIN BRANCH'
t_case 'the brief shows unsaved changes'
assert_contains "$prompt" 'unsaved.txt'
t_case 'the brief shows recent commits'
assert_contains "$prompt" 'first real commit'
t_case 'the brief tells the AI to read the project instruction files'
assert_contains "$prompt" "First read the project's own instruction files"
t_case 'the brief keeps code in the project and notes in the brain'
assert_contains "$prompt" 'Keep every code change, and every code commit, in the project folder'
t_case 'the summary keeps its dollar signs and ampersand'
assert_contains "$prompt" 'A site {{BRANCH}} $(touch "$HOME/pwned") & more'
t_case 'the brief is plain: no raw AI commands'
assert_not_contains "$prompt" 'claude -p'
t_case 'history records the chat with the project slug'
assert_eq "$(cut -f5,6 "$(history_file)" | tail -n 1)" "site	solo"
t_case 'the project folder was not touched by the brief'
assert_eq "$(git -C "$tricky" status --porcelain | wc -l)" '2'

# ---- not on this machine: download (case 3)
origin="$T_TMP/origin-repo.git"
new_repo "$T_TMP/seed" 'seed commit'
git clone -q --bare "$T_TMP/seed" "$origin"
write_page remote 'Remote Thing' "$origin" 'Lives elsewhere'
: >"$STUB_LOG"
t_case 'asking to download shows where it goes'
run_fn "1n" projects_menu
assert_contains "$T_OUT" "$HOME/Work/remote"
t_case 'saying no downloads nothing and starts nothing'
[ ! -e "$HOME/Work/remote" ] && [ -z "$(t_stub_log)" ] && t_ok || t_bad 'something happened'
t_case 'saying yes downloads into PROJECTS_HOME'
run_fn "1y1" projects_menu
assert_file "$HOME/Work/remote/file.txt"
t_case 'and records it in projects.tsv'
assert_eq "$(project_path remote)" "$HOME/Work/remote"
t_case 'then starts the chat with that folder'
assert_eq "$(arg_after --add-dir)" "$HOME/Work/remote"

t_case 'an address starting with a dash is never an option'
write_page evil 'Evil' '--upload-pack=touch /tmp/x' 'bad'
run_fn "1y" projects_menu
assert_contains "$T_OUT" 'no download address'
t_case 'no folder was made for it'
[ ! -e "$HOME/Work/evil" ] && t_ok || t_bad 'folder made'
t_case 'a folder path from the person is checked'
run_fn "1-x${nl}" projects_menu
assert_contains "$T_OUT" 'not found'
t_case 'typing a real folder records it'
run_fn "1$tricky${nl}1" projects_menu
assert_eq "$(project_path evil)" "$tricky"
rm -f "$brain/projects/evil/README.md"; rmdir "$brain/projects/evil"

t_case 'a failed download says so plainly and records nothing'
write_page broken 'Broken' "$T_TMP/does-not-exist.git" 'x'
run_fn "1y" projects_menu
rc_out="$T_OUT"
project_path broken >/dev/null; rc=$?
[ "$rc" -eq 1 ] && [[ "$rc_out" == *'did not download'* ]] && t_ok || t_bad "$rc $rc_out"
rm -rf "$brain/projects/broken"

# ---- an unsafe projects folder: refuse (case 1)
t_case 'no safe projects folder: nothing is listed or written'
FIX_UNSAFE=1
run_fn "1" projects_menu
assert_contains "$T_OUT" 'no safe folder'
t_case 'adding is refused too'
run_fn "1${nl}x${nl}" projects_add
[ "$T_RC" -eq 1 ] && t_ok || t_bad "rc $T_RC"
t_case 'and the brief is refused'
project_brief site >/dev/null 2>&1; assert_rc $? 2
unset FIX_UNSAFE

# ---- Add a project (case 7)
t_case 'adding from a GitHub address downloads and writes both files'
rm -rf "$HOME/Work/fresh"
run_fn "1$origin${nl}Fresh One${nl}Does fresh things${nl}" projects_add
assert_file "$brain/projects/fresh-one/README.md"
t_case 'the page holds the header'
assert_contains "$(cat "$brain/projects/fresh-one/README.md")" "repo: $origin"
t_case 'the summary is on the page'
assert_contains "$(cat "$brain/projects/fresh-one/README.md")" 'summary: Does fresh things'
t_case 'notes.md exists'
assert_file "$brain/projects/fresh-one/notes.md"
t_case 'the code went to PROJECTS_HOME, not the brain'
[ -f "$HOME/Work/fresh-one/file.txt" ] && [ ! -e "$brain/projects/fresh-one/file.txt" ] && t_ok || t_bad 'wrong place'
t_case 'and is recorded'
assert_eq "$(project_path fresh-one)" "$HOME/Work/fresh-one"
t_case 'it says what was done'
assert_contains "$T_OUT" 'Added Fresh One'

t_case 'adding again never overwrites the page or the notes'
printf 'MY OWN NOTES\n' >"$brain/projects/fresh-one/notes.md"
printf 'name: Fresh One\nrepo: x\nsummary: handwritten\nstatus: active\n' >"$brain/projects/fresh-one/README.md"
run_fn "1$origin${nl}Fresh One${nl}Different words${nl}y" projects_add
[ "$(cat "$brain/projects/fresh-one/notes.md")" = 'MY OWN NOTES' ] && grep -q 'handwritten' "$brain/projects/fresh-one/README.md" && t_ok || t_bad 'overwritten'
t_case 'and tells the person it kept the page'
assert_contains "$T_OUT" 'left it as it was'

t_case 'a dash address is refused when adding'
run_fn "1--upload-pack=x${nl}" projects_add
assert_contains "$T_OUT" 'does not look like an address'
t_case 'the owner/name short form is completed'
_proj_addr_ok 'owner/some-repo'; assert_eq "$PROJ_ADDR" 'https://github.com/owner/some-repo.git'
t_case 'a github.com address is completed'
_proj_addr_ok 'github.com/owner/some-repo'; assert_eq "$PROJ_ADDR" 'https://github.com/owner/some-repo'
t_case 'an address with a space is refused'
_proj_addr_ok 'https://x/a b' ; assert_rc $? 1

t_case 'adding from a folder found on this computer'
new_repo "$HOME/Work/found it" 'x'
git -C "$HOME/Work/found it" remote add origin "$origin"
run_fn "2" projects_add
assert_contains "$T_OUT" 'found it'
t_case 'the brain and recorded projects are not offered'
assert_not_contains "$T_OUT" "$brain"
t_case 'picking it, naming it, and describing it'
run_fn "21${nl}${nl}A thing I found${nl}" projects_add
assert_eq "$(project_path found-it)" "$HOME/Work/found it"
t_case 'its page got the repo address from the folder'
assert_contains "$(cat "$brain/projects/found-it/README.md")" "repo: $origin"
t_case 'typing a folder somewhere else works'
mkdir -p "$T_TMP/else here"
n_found="$(_proj_find_folders | wc -l)"
run_fn "2$((n_found + 1))$T_TMP/else here${nl}Else${nl}Typed by hand${nl}" projects_add
assert_eq "$(project_path else)" "$T_TMP/else here"
t_case 'a typed folder that does not exist is refused'
n_found="$(_proj_find_folders | wc -l)"
run_fn "2$((n_found + 1))$T_TMP/nope${nl}" projects_add
assert_contains "$T_OUT" 'was not found'

t_case 'back at the first question adds nothing'
before="$(count_pages)"
run_fn "0" projects_add
assert_eq "$(count_pages)" "$before"
t_case 'Esc at the name question adds nothing'
run_fn "1$origin${nl}"$'\033' projects_add
assert_eq "$(count_pages)" "$before"

t_finish
