#!/usr/bin/env bash
# Git name, GitHub sign-in and linking or making a brain (lane 2b, cases 5-9, 18).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR GIT_CONFIG_GLOBAL
export GIT_CONFIG_NOSYSTEM=1 SOA_NET_TIMEOUT=5
export STUB_GH_HOME="$T_TMP/ghhome" STUB_GH_REMOTES="$T_TMP/github"
mkdir -p "$STUB_GH_HOME" "$STUB_GH_REMOTES"
t_load
ui_init

signed_in() { : >"$STUB_GH_HOME/gh-signed-in"; }
signed_out() { rm -f "$STUB_GH_HOME/gh-signed-in"; }
gh_calls() { grep -a '^ARG=' "$STUB_LOG" | tr '\n' ' '; }
reset_log() { : >"$STUB_LOG"; }
fresh_home() { rm -rf "$HOME/Work" "$HOME/.config" "$HOME/.gitconfig"; mkdir -p "$HOME/Work"; signed_out; reset_log; rm -rf "${STUB_GH_REMOTES:?}"/*; rm -f "$STUB_GH_HOME/repos.json"; }
keys() { printf '%b' "$1"; }

# A brain on "GitHub" that has a README and one note folder only.
make_remote_brain() {
    local seed="$T_TMP/seed-$1"
    rm -rf "$seed"; mkdir -p "$seed/notes/daily"
    git init -q "$seed"; git -C "$seed" symbolic-ref HEAD refs/heads/main
    printf 'my own readme\n' >"$seed/README.md"
    printf 'hi\n' >"$seed/notes/daily/2026-01-01.md"
    git -C "$seed" add -A && git -C "$seed" commit -q -m seed
    git clone -q --bare "$seed" "$STUB_GH_REMOTES/$1.git"
}

# ---- git name (case 18) ----
fresh_home
t_case 'name: missing name is asked and set globally'
keys 'Sam Smith\n\n' | setup_git_name_step >/dev/null
assert_eq "$(git config --global user.name)" 'Sam Smith'
t_case 'name: an email is set too when missing'
assert_contains "$(git config --global user.email)" 'sam-smith@'
t_case 'name: returns 0 when done'
fresh_home; keys 'Sam\n\n' | setup_git_name_step >/dev/null; assert_rc $? 0

t_case 'name: an existing name is never overwritten'
git config --global user.name 'Already Set'
git config --global user.email 'a@example.invalid'
out="$(keys 'Other Name\n' | setup_git_name_step)"
assert_eq "$(git config --global user.name)" 'Already Set'
t_case 'name: an existing name is shown, with a tick'
assert_contains "$out" 'Already Set'
t_case 'name: an existing name asks no question'
assert_not_contains "$out" 'What name'

t_case 'name: Enter accepts the suggested name'
fresh_home
out="$(keys '\n\n' | setup_git_name_step)"
assert_eq "$(git config --global user.name)" "$(_git_guess_name)"
t_case 'name: Esc backs out and sets nothing'
fresh_home
keys '\033' | setup_git_name_step >/dev/null
rc=$?
assert_eq "$rc|$(git config --global user.name 2>/dev/null)" '1|'
t_case 'name: end of input asks the wizard to stop (it is the first step; the wizard says so and exits non-zero)'
fresh_home
setup_git_name_step </dev/null >/dev/null; assert_rc $? "$SOA_BACK"
t_case 'name: change shows the current value as the Enter default'
git config --global user.name 'Old Name'
out="$(keys '\n' | setup_git_name_change)"
assert_contains "$out" 'Enter = Old Name'
t_case 'name: change with Enter keeps it'
assert_eq "$(git config --global user.name)" 'Old Name'
t_case 'name: change can set a new one'
keys 'New Name\n' | setup_git_name_change >/dev/null
assert_eq "$(git config --global user.name)" 'New Name'
t_case 'name: a name with a quote and spaces is stored as typed'
keys "O'Neil \"Q\"  X\n" | setup_git_name_change >/dev/null
assert_eq "$(git config --global user.name)" "O'Neil \"Q\"  X"

# ---- GitHub step (case 18) ----
fresh_home
t_case 'github: signed in already is ticked and asks nothing'
signed_in
out="$(setup_github_step </dev/null)"
assert_contains "$out" 'Signed in to GitHub as tester'
t_case 'github: signed in already still connects git to GitHub'
assert_contains "$(gh_calls)" 'setup-git'
t_case 'github: signed in already is not a login'
assert_not_contains "$(gh_calls)" 'ARG=login'

fresh_home
t_case 'github: sign in runs the web flow'
out="$(keys '1' | setup_github_step)"
assert_contains "$(gh_calls)" 'login '
t_case 'github: sign in uses the web flow'
assert_contains "$(gh_calls)" '--web'
t_case 'github: setup-git comes after login'
assert_eq "$(grep -a '^ARG=\(login\|setup-git\)$' "$STUB_LOG" | tr '\n' ' ')" 'ARG=login ARG=setup-git '
t_case 'github: sign in finishes with a tick'
assert_contains "$out" 'Signed in to GitHub.'
t_case 'github: sign in returns 0'
fresh_home; keys '1' | setup_github_step >/dev/null; assert_rc $? 0

t_case 'github: not now is a skip, with no login'
fresh_home
keys '2' | setup_github_step >/dev/null; rc=$?
assert_eq "$rc|$(gh_calls | grep -c 'ARG=login')" '1|0'
t_case 'github: back returns SOA_BACK'
keys '0' | setup_github_step >/dev/null; assert_rc $? 10
t_case 'github: Esc is back too'
keys '\033' | setup_github_step >/dev/null; assert_rc $? 10
t_case 'github: end of input is a skip, not an endless back'
setup_github_step </dev/null >/dev/null; assert_rc $? 1
t_case 'github: a failed login says so plainly and can be skipped'
export STUB_GH_LOGIN_RC=1
out="$(keys '12' | setup_github_step)"
unset STUB_GH_LOGIN_RC
assert_contains "$out" 'did not finish'
t_case 'github: no helper installed says what to do'
nogh="$T_TMP/nogh"; mkdir -p "$nogh"
t_mirror_tools "$nogh" gh
signed_out
out="$(PATH="$nogh" keys '1' | PATH="$nogh" setup_github_step)"
assert_contains "$out" 'installer again'
t_case 'github: settings shows the sign-in state'
signed_in
assert_contains "$(keys '0' | setup_github_settings)" 'Signed in to GitHub as tester'
t_case 'github: no jargon on the sign-in screen'
out="$(keys '0' | setup_github_step; keys '0' | setup_github_settings)"
bad=0; for w in repo clone commit push auth; do case "${out,,}" in *"$w"*) bad=1 ;; esac; done
assert_eq "$bad" 0

# ---- linking an existing brain (case 5) ----
fresh_home; signed_in
make_remote_brain my-notes
printf '[{"nameWithOwner":"tester/my-notes","isPrivate":true},{"nameWithOwner":"tester/other","isPrivate":false}]\n' >"$STUB_GH_HOME/repos.json"
out="$(keys '111y' | brain_link_step)"
t_case 'link: a GitHub repo is downloaded into the projects folder'
assert_file "$HOME/Work/my-notes/README.md"
t_case 'link: BRAIN_DIR is set'
assert_eq "$(config_get BRAIN_DIR)" "$HOME/Work/my-notes"
t_case 'link: BRAIN_NAME is set'
assert_eq "$(config_get BRAIN_NAME)" 'my notes'
t_case 'link: returns 0'
fresh_home; signed_in; make_remote_brain my-notes
printf '[{"nameWithOwner":"tester/my-notes","isPrivate":true}]\n' >"$STUB_GH_HOME/repos.json"
keys '111y' | brain_link_step >/dev/null; assert_rc $? 0
t_case 'link: the list shows names and private/public'
fresh_home; signed_in; make_remote_brain my-notes
printf '[{"nameWithOwner":"tester/my-notes","isPrivate":true},{"nameWithOwner":"tester/other","isPrivate":false}]\n' >"$STUB_GH_HOME/repos.json"
out="$(keys '110' | brain_link_step)"
assert_contains "$out" 'tester/other'
t_case 'link: missing folders are listed'
fresh_home; signed_in; make_remote_brain my-notes
printf '[{"nameWithOwner":"tester/my-notes","isPrivate":true}]\n' >"$STUB_GH_HOME/repos.json"
out="$(keys '111n' | brain_link_step)"
assert_contains "$out" 'missing these folders'
t_case 'link: no adds nothing'
assert_eq "$([ -d "$HOME/Work/my-notes/memory" ] && echo yes)" ''
fresh_home; signed_in; make_remote_brain my-notes
printf '[{"nameWithOwner":"tester/my-notes","isPrivate":true}]\n' >"$STUB_GH_HOME/repos.json"
keys '111y' | brain_link_step >/dev/null
t_case 'link: yes adds the missing folders'
assert_file "$HOME/Work/my-notes/memory/README.md"
t_case 'link: existing files are left as they were'
assert_eq "$(cat "$HOME/Work/my-notes/README.md")" 'my own readme'
t_case 'link: the missing rule file is added in the same offer'
assert_eq "$([ -e "$HOME/Work/my-notes/AGENTS.md" ] && echo yes)" yes
t_case 'link: but not a per-folder README into a folder that already exists'
assert_eq "$([ -e "$HOME/Work/my-notes/notes/daily/README.md" ] && echo yes)" ''

t_case 'link: a taken folder name is refused, nothing replaced'
fresh_home; signed_in; make_remote_brain my-notes
printf '[{"nameWithOwner":"tester/my-notes","isPrivate":true}]\n' >"$STUB_GH_HOME/repos.json"
mkdir -p "$HOME/Work/my-notes"; printf 'precious\n' >"$HOME/Work/my-notes/mine.txt"
out="$(keys '111' | brain_link_step)"
assert_contains "$out" 'already something called my-notes'
t_case 'link: the taken folder is untouched'
assert_eq "$(cat "$HOME/Work/my-notes/mine.txt")" precious

t_case 'link: not signed in, the list says so'
fresh_home
assert_contains "$(keys '11' | brain_link_step)" 'not signed in to GitHub'

t_case 'link: a pasted https address is downloaded'
fresh_home
git config --global url."$STUB_GH_REMOTES/".insteadOf 'https://git.example.com/'
mkdir -p "$STUB_GH_REMOTES/me"; make_remote_brain pasted; mv "$STUB_GH_REMOTES/pasted.git" "$STUB_GH_REMOTES/me/pasted.git"
keys '12https://git.example.com/me/pasted.git\ny' | brain_link_step >/dev/null
assert_eq "$(config_get BRAIN_DIR)" "$HOME/Work/pasted"
t_case 'link: a pasted owner/name uses GitHub'
fresh_home; signed_in; make_remote_brain shorty
keys '12tester/shorty\ny' | brain_link_step >/dev/null
assert_eq "$(config_get BRAIN_DIR)" "$HOME/Work/shorty"
t_case 'link: a pasted address that looks like an option is refused'
fresh_home
out="$(keys '12--upload-pack=touch /tmp/x\n' | brain_link_step)"
assert_contains "$out" 'does not look like an address'
t_case 'link: an ext:: address is refused'
out="$(keys '12ext::sh -c touch% /tmp/x\n' | brain_link_step)"
assert_contains "$out" 'does not look like an address'
t_case 'link: a bad address changes no settings'
assert_eq "$(config_get BRAIN_DIR)" ''
t_case 'link: an address that cannot be reached says why in plain words'
fresh_home
git config --global url."$T_TMP/nowhere/".insteadOf 'https://git.example.com/'
out="$(keys '12https://git.example.com/me/none.git\n' | brain_link_step)"
assert_contains "$out" 'could not download it'
t_case 'link: a failed download leaves no folder behind'
assert_eq "$(ls "$HOME/Work")" ''

# addresses with sign-in details or helper syntax are refused up front
for bad in 'https://user:pw123@github.com/o/n.git' 'https://token@github.com/o/n.git' 'ssh://user:pw123@github.com/o/n.git' \
    'ssh://other@github.com/o/n.git' 'https::https://github.com/o/n.git' 'ext::sh -c x' 'file:///etc' '/abs/local/path' \
    'git@github.com:o/n.git@evil' 'https://github.com/../x' '../x' 'http://github.com/o/n.git'; do
    t_case "address: refused: $bad"
    _brain_address_ok "$bad" && t_bad 'accepted' || t_ok
done
for good in 'https://github.com/o/n.git' 'https://github.com/o/n' 'git@github.com:o/n.git' 'ssh://git@github.com/o/n.git' 'o/n' 'me/my-brain.v2'; do
    t_case "address: accepted: $good"
    _brain_address_ok "$good" && t_ok || t_bad 'refused'
done
t_case 'address: a refused address downloads and stores nothing'
fresh_home
out="$(keys '12https://user:pw123@github.com/o/n.git\n' | brain_link_step)"
assert_eq "$(config_get BRAIN_DIR)|$(ls "$HOME/Work")|$(cat "$HOME/.config/son-of-anton/config" 2>/dev/null | grep -c pw123)" '||0'
t_case 'address: the refusal does not repeat the address'
assert_not_contains "${out#*Paste the GitHub address}" 'user:pw123@github.com/o/n.git"'
t_case 'address: the refusal explains in plain words'
assert_contains "$out" 'does not look like an address'

# ---- a folder already here (case 6) ----
t_case 'folder: used as it is'
fresh_home
mkdir -p "$HOME/my notes folder"; git init -q "$HOME/my notes folder"
printf 'keep\n' >"$HOME/my notes folder/file.md"
keys "13$HOME/my notes folder\nn" | brain_link_step >/dev/null
assert_eq "$(config_get BRAIN_DIR)" "$HOME/my notes folder"
t_case 'folder: its files are untouched'
assert_eq "$(ls "$HOME/my notes folder")" 'file.md'
t_case 'folder: a folder that is not set up for saving is set up after a yes'
fresh_home; mkdir -p "$HOME/plain"
keys "13$HOME/plain\nyn" | brain_link_step >/dev/null
assert_eq "$(_brain_is_repo "$HOME/plain" && echo yes)" yes
t_case 'folder: a no leaves it exactly as it was'
fresh_home; mkdir -p "$HOME/plain2"
keys "13$HOME/plain2\nnn" | brain_link_step >/dev/null
assert_eq "$([ -e "$HOME/plain2/.git" ] && echo repo)" ''
t_case 'folder: a missing folder is refused'
out="$(keys "13$HOME/nope\n" | brain_link_step)"
assert_contains "$out" 'cannot find that folder'
t_case 'folder: a relative path is refused'
out="$(keys '13relative/path\n' | brain_link_step)"
assert_contains "$out" 'full path'

# ---- make a new one (case 7) ----
t_case 'new: folder is made from the starter files'
fresh_home; signed_in
keys '2\nyy' | brain_link_step >/dev/null
assert_file "$HOME/Work/my-brain/AGENTS.md"
t_case 'new: every note folder has its README'
assert_file "$HOME/Work/my-brain/notes/incidents/README.md"
t_case 'new: BRAIN_DIR is set'
assert_eq "$(config_get BRAIN_DIR)" "$HOME/Work/my-brain"
t_case 'new: the first version is saved'
assert_eq "$(git -C "$HOME/Work/my-brain" log -1 --format=%s)" 'Start my brain'
t_case 'new: a private GitHub copy is offered and made'
assert_contains "$(gh_calls)" '--private'
t_case 'new: the copy has the brain in it'
assert_eq "$(git -C "$STUB_GH_REMOTES/my-brain.git" rev-parse main)" "$(git -C "$HOME/Work/my-brain" rev-parse HEAD)"
t_case 'new: tracking is set so later saves know where to send'
assert_eq "$(git -C "$HOME/Work/my-brain" rev-parse --abbrev-ref '@{u}')" 'origin/main'
t_case 'new: saying no to the GitHub copy makes none'
fresh_home; signed_in
keys '2\nn' | brain_link_step >/dev/null
assert_eq "$(gh_calls | grep -c 'repo create')" 0
t_case 'new: not signed in, no copy is attempted'
fresh_home
out="$(keys '2\n' | brain_link_step)"
assert_eq "$(gh_calls | grep -c create)|$(config_get BRAIN_DIR)" "0|$HOME/Work/my-brain"
t_case 'new: not signed in explains how to add GitHub later'
assert_contains "$out" 'Make a private copy on GitHub'
t_case 'new: a GitHub failure leaves the local brain in place'
fresh_home; signed_in
out="$(STUB_GH_CREATE_FAIL=1 keys '2\ny' | STUB_GH_CREATE_FAIL=1 brain_link_step)"
assert_contains "$out" 'GitHub would not make it'
t_case 'new: and the brain still works locally'
assert_file "$HOME/Work/my-brain/AGENTS.md"
t_case 'new: a chosen name is used'
fresh_home
keys '2Fancy Notes\nn' | brain_link_step >/dev/null
assert_eq "$(config_get BRAIN_DIR)" "$HOME/Work/fancy-notes"
t_case 'new: an existing folder with that name is never overwritten'
fresh_home; mkdir -p "$HOME/Work/my-brain"; printf 'mine\n' >"$HOME/Work/my-brain/AGENTS.md"
out="$(keys '2\n' | brain_link_step)"
assert_eq "$(cat "$HOME/Work/my-brain/AGENTS.md")" mine
t_case 'new: and it says the name is taken'
assert_contains "$out" 'already something called my-brain'

t_case 'suggest: with no brain on GitHub, Enter makes a new one'
fresh_home; signed_in; printf '[{"nameWithOwner":"tester/website","isPrivate":false}]\n' >"$STUB_GH_HOME/repos.json"
keys '\n\nn' | brain_link_step >/dev/null
assert_file "$HOME/Work/my-brain/AGENTS.md"
t_case 'suggest: with a brain on GitHub, Enter offers the ones you have'
fresh_home; signed_in; printf '[{"nameWithOwner":"tester/my-brain","isPrivate":true}]\n' >"$STUB_GH_HOME/repos.json"
assert_contains "$(keys '\n0' | brain_link_step)" 'Use a brain you already have'

# ---- not now (case 8) ----
t_case 'local: a brain is made on this computer only'
fresh_home; signed_in
out="$(keys '3' | brain_link_step)"
assert_eq "$(config_get BRAIN_DIR)" "$HOME/Work/brain"
t_case 'local: it has the starter files'
assert_file "$HOME/Work/brain/notes/daily/README.md"
t_case 'local: GitHub is not touched'
assert_eq "$(gh_calls | grep -c 'repo create')" 0
t_case 'local: an existing brain folder is used, not overwritten'
fresh_home; mkdir -p "$HOME/Work/brain"; printf 'mine\n' >"$HOME/Work/brain/AGENTS.md"
keys '3n' | brain_link_step >/dev/null
assert_eq "$(cat "$HOME/Work/brain/AGENTS.md")" mine

# ---- back and end of input ----
t_case 'steps: 0 goes back'
fresh_home; keys '0' | brain_link_step >/dev/null; assert_rc $? 10
t_case 'steps: end of input skips'
fresh_home; brain_link_step </dev/null >/dev/null; assert_rc $? 1
t_case 'steps: backing out of the second menu returns to the first'
fresh_home; out="$(keys '10' | brain_link_step)"
assert_eq "$(printf '%s' "$out" | grep -c 'Make me a new one')" 2
t_case 'steps: no jargon on the brain screens'
out="$(keys '10' | brain_link_step; keys '2\n' | brain_link_step)"
bad=''; for w in clone commit push ' repo ' auth; do case "${out,,}" in *"$w"*) bad="$w" ;; esac; done
assert_eq "$bad" ''

# ---- Settings, Brain ----
t_case 'settings: shows the brain and where it lives'
fresh_home; keys '3' | brain_link_step >/dev/null
out="$(keys '0' | brain_settings)"
assert_contains "$out" "$HOME/Work/brain"
t_case 'settings: says GitHub is not used for a local brain'
assert_contains "$out" 'Set to send to: nowhere'
t_case 'settings: check my folders adds a missing one'
rm -rf "$HOME/Work/brain/memory"
keys '2y0' | brain_settings >/dev/null
assert_file "$HOME/Work/brain/memory"


# ---- claiming a new folder safely ----
t_case 'claim: a folder that appears after the name check is not adopted'
fresh_home
orig_dest="$(declare -f _brain_new_dest)"
_brain_new_dest() {
    local rc
    mkdir -p "$HOME/Work"
    case "$1" in my-brain) ;; *) ;; esac
    BRAIN_DEST="$HOME/Work/$1"
    mkdir -p "$BRAIN_DEST" && printf 'someone else\n' >"$BRAIN_DEST/theirs.txt"
    return 0
}
out="$(keys '2\n' | brain_link_step)"
assert_contains "$out" 'already something called my-brain'
t_case 'claim: the other folder is untouched and not made into a brain'
assert_eq "$(ls -A "$HOME/Work/my-brain")" 'theirs.txt'
t_case 'claim: nothing was remembered'
assert_eq "$(config_get BRAIN_DIR)" ''
t_case 'claim: a link put in the way is refused and not followed'
fresh_home; mkdir -p "$T_TMP/elsewhere"
_brain_new_dest() { BRAIN_DEST="$HOME/Work/$1"; ln -s "$T_TMP/elsewhere" "$BRAIN_DEST"; return 0; }
keys '2\n' | brain_link_step >/dev/null
assert_eq "$(find "$T_TMP/elsewhere" -mindepth 1 | wc -l | tr -d ' ')" 0
eval "$orig_dest"

t_case 'claim: only the starter files are saved, nothing that appears meanwhile'
fresh_home
orig_scaffold="$(declare -f brain_scaffold)"
brain_scaffold() {
    local rc
    eval "$(printf '%s\n' "$orig_scaffold" | sed '1s/^brain_scaffold/real_scaffold/')"
    real_scaffold; rc=$?
    printf 'stray\n' >"$(brain_dir)/stray.txt"
    return "$rc"
}
keys '2\nn' | brain_link_step >/dev/null
assert_eq "$(git -C "$HOME/Work/my-brain" ls-tree -r --name-only HEAD | grep -c stray)" 0
t_case 'claim: the stray file is still there, untouched and unsaved'
assert_eq "$(cat "$HOME/Work/my-brain/stray.txt")" stray
eval "$orig_scaffold"

t_case 'claim: setup runs while the brain lock is held'
fresh_home
orig_scaffold="$(declare -f brain_scaffold)"
brain_scaffold() {
    eval "$(printf '%s\n' "$orig_scaffold" | sed '1s/^brain_scaffold/real_scaffold/')"
    soa_with_lock brain 0 true; echo "$?" >"$T_TMP/lockrc"
    real_scaffold
}
keys '2\nn' | brain_link_step >/dev/null
assert_eq "$(cat "$T_TMP/lockrc")" 75
eval "$orig_scaffold"

# ---- name: scope is explained, local is offered ----
t_case 'name: the first-time question says other projects share it'
fresh_home
assert_contains "$(keys '\n\n' | setup_git_name_step)" 'other code project'
t_case 'name: change offers just this brain'
fresh_home; keys '3' | brain_link_step >/dev/null
git config --global user.name 'Global Name'
out="$(keys '0' | setup_git_name_change)"
assert_contains "$out" 'Just for this brain'
t_case 'name: just this brain sets only the local name'
keys '1Local Name\n' | setup_git_name_change >/dev/null
assert_eq "$(git -C "$HOME/Work/brain" config user.name)|$(git config --global user.name)" 'Local Name|Global Name'
t_case 'name: everywhere changes the global name and says so'
out="$(keys '2Everyone\n' | setup_git_name_change)"
assert_eq "$(git config --global user.name)" Everyone
t_case 'name: the everywhere choice is explained'
assert_contains "$out" 'every code project'

# ---- sign-in problems are not hidden ----
t_case 'github: already signed in but git could not be connected says so'
fresh_home; signed_in
out="$(STUB_GH_SETUP_GIT_RC=1 setup_github_step </dev/null)"
assert_contains "$out" 'could not connect GitHub to your notes'

# ---- a local brain can get a private copy later ----
t_case 'online: a local brain gets a private copy from Settings'
fresh_home; signed_in; keys '3' | brain_link_step >/dev/null
out="$(keys '\ny' | brain_make_online_copy)"
assert_eq "$(git -C "$STUB_GH_REMOTES/brain.git" rev-parse main 2>/dev/null)" "$(git -C "$HOME/Work/brain" rev-parse HEAD)"
t_case 'online: it says it is private and sent'
assert_contains "$out" 'Made an empty private copy on GitHub'
t_case 'online: the call asked for a private copy'
assert_contains "$(gh_calls)" '--private'
t_case 'online: afterwards the brain is linked for later saves'
assert_eq "$(git -C "$HOME/Work/brain" rev-parse --abbrev-ref 'main@{u}')" 'origin/main'
t_case 'online: a brain that already has a copy is left alone'
assert_contains "$(brain_make_online_copy)" 'Everything is already at'
t_case 'online: signed out, it offers to sign in first'
fresh_home; keys '3' | brain_link_step >/dev/null
assert_contains "$(keys 'n' | brain_make_online_copy)" 'sign in to GitHub first'
t_case 'online: a GitHub failure is a plain message and returns 1'
signed_in
keys '\n' | STUB_GH_CREATE_FAIL=1 brain_make_online_copy >/dev/null; assert_rc $? 1
t_case 'online: with nothing saved yet it says so'
fresh_home; signed_in; mkdir -p "$HOME/Work/empty"; git init -q "$HOME/Work/empty"; config_set BRAIN_DIR "$HOME/Work/empty"
assert_contains "$(keys '\n' | brain_make_online_copy)" 'Nothing is saved in your brain yet'
t_case 'online: a copy that cannot be filled says it is empty, not "already there"'
fresh_home; signed_in; keys '3' | brain_link_step >/dev/null
out="$(keys '\ny' | STUB_GH_REMOTE_REJECT=1 brain_make_online_copy)"
assert_contains "$out" 'still empty'
# ---- the private copy goes through the same review ----
eval "$(declare -f ui_confirm | sed '1s/^ui_confirm/real_ui_confirm/')"
CONFIRM_HOOK=''
ui_confirm() { [ -n "$CONFIRM_HOOK" ] && "$CONFIRM_HOOK" "$1"; real_ui_confirm "$@"; }
local_brain() { fresh_home; signed_in; keys '3' | brain_link_step >/dev/null; BRN="$HOME/Work/brain"; }

local_brain
printf 'password: hunter22x\n' >"$BRN/notes/daily/old.md"
git -C "$BRN" add -f notes/daily/old.md && git -C "$BRN" commit -q -m old
git -C "$BRN" rm -q notes/daily/old.md && git -C "$BRN" commit -q -m 'gone again'
out="$(keys '\ny' | brain_make_online_copy)"
t_case 'online: a secret in old history stops the upload'
assert_contains "$out" 'looks private'
t_case 'online: the copy stays empty'
assert_eq "$(git -C "$STUB_GH_REMOTES/brain.git" for-each-ref | wc -l | tr -d ' ')" 0
t_case 'online: and the message says it is still empty'
assert_contains "$out" 'still empty'

local_brain
printf 'unrelated\n' >"$BRN/stuff.txt"; git -C "$BRN" add stuff.txt && git -C "$BRN" commit -q -m unrelated
out="$(keys '\nn' | brain_make_online_copy)"
t_case 'online: unrelated content is listed before anything is sent'
assert_contains "$out" 'stuff.txt'
t_case 'online: a no leaves the copy empty'
assert_eq "$(git -C "$STUB_GH_REMOTES/brain.git" for-each-ref | wc -l | tr -d ' ')" 0
t_case 'online: a no says the copy is still empty'
assert_contains "$out" 'still empty'
t_case 'online: Enter alone is not a yes for an existing brain'
local_brain
keys '\n\n' | brain_make_online_copy >/dev/null
assert_eq "$(git -C "$STUB_GH_REMOTES/brain.git" for-each-ref | wc -l | tr -d ' ')" 0

local_brain
sleep 30 & holder=$!
chat_register "$holder" "$BRN" claude
reset_log
out="$(keys '\ny' | brain_make_online_copy)"
t_case 'online: an AI in the brain stops the copy being made'
assert_contains "$out" 'An AI is working in your brain'
t_case 'online: nothing was created on GitHub'
assert_eq "$(gh_calls | grep -c 'create')" 0
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null; rm -rf "$(state_dir)/running"

local_brain
sleep 30 & holder=$!
start_ai() { case "$1" in Send*|Review*) chat_register "$holder" "$BRN" claude ;; esac; }
CONFIRM_HOOK=start_ai
out="$(keys '\ny' | brain_make_online_copy)"
CONFIRM_HOOK=''
t_case 'online: an AI starting while the person decides does not stop the reviewed upload (A22)'
assert_contains "$out" 'Sent to'
t_case 'online: and exactly the reviewed first version is in the copy'
assert_eq "$(git -C "$STUB_GH_REMOTES/brain.git" for-each-ref | wc -l | tr -d ' ')" 1
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null; rm -rf "$(state_dir)/running"

t_case 'status: an address that is set up but empty is not called a copy'
local_brain
git init -q --bare "$T_TMP/emptyorigin.git"
git -C "$BRN" remote add origin "$T_TMP/emptyorigin.git"
out="$(keys 'n' | brain_make_online_copy)"
assert_contains "$out" 'not all there yet'
t_case 'status: it offers to review and send'
assert_contains "$out" 'Review and send them now?'
t_case 'status: saying yes goes through the review'
out="$(keys 'yy' | brain_make_online_copy)"
assert_eq "$(git -C "$T_TMP/emptyorigin.git" rev-parse main 2>/dev/null)" "$(git -C "$BRN" rev-parse HEAD)"

# ---- name scope ----
t_case 'name: everywhere with no brain still states its scope'
fresh_home
git config --global user.name 'Before'
assert_contains "$(keys 'After\n' | setup_git_name_change)" 'every code project on this computer'
t_case 'name: everywhere while the brain has its own name explains and offers to drop it'
local_brain
git -C "$BRN" config user.name 'Brain Only'
out="$(keys '2Shared\ny' | setup_git_name_change)"
assert_contains "$out" 'has its own name (Brain Only)'
t_case 'name: saying yes removes the brain-only name'
assert_eq "$(git -C "$BRN" config --local user.name 2>/dev/null)|$(git -C "$BRN" config user.name)" '|Shared'
t_case 'name: saying no keeps it and says so'
git -C "$BRN" config user.name 'Brain Only'
out="$(keys '2Other\nn' | setup_git_name_change)"
assert_contains "$out" 'keeps its own name'

t_case 'online: it says private only when GitHub says so'
local_brain
out="$(keys '\ny' | STUB_GH_PUBLIC=1 brain_make_online_copy)"
assert_contains "$out" 'could not confirm it is private'
t_case 'online: and does not claim it then'
assert_not_contains "$out" 'empty private copy'
t_case 'settings: a configured address is shown as where it will be sent, not as a GitHub copy'
local_brain
git -C "$BRN" remote add origin "$T_TMP/somewhere.git"
out="$(keys '0' | brain_settings)"
assert_contains "$out" "Set to send to: $T_TMP/somewhere.git"
t_case 'settings: it does not claim GitHub'
assert_not_contains "$out" 'Kept on GitHub'
t_case 'online: Brain settings offers it'
assert_contains "$(keys '0' | brain_settings)" 'Make a private copy on GitHub'

t_case 'wording: no "repositories" or "merge" on any screen'
bad=$(grep -nE "ui_(say|note|warn|tick|ask|confirm)[^#]*(repositor|[Mm]erge)" "$SOA_ROOT/lib/brain.sh" "$SOA_ROOT/lib/setup-github.sh" || true)
assert_eq "$bad" ''

t_finish
