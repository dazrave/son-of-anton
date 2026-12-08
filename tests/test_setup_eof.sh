#!/usr/bin/env bash
# End of input in the first-run wizard: it must stop at the first question
# ("Setup was stopped before it finished."), exit non-zero, and never say
# "All set." or write SETUP_DONE=yes. Found by running the installer on bare
# distro containers, where no git name is set.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR GIT_CONFIG_GLOBAL
export GIT_CONFIG_NOSYSTEM=1 SOA_NET_TIMEOUT=5
t_load
ui_init

rm -f "$HOME/.gitconfig"
t_case 'eof at the first question (no git name yet): the step asks the wizard to go back'
setup_git_name_step >/dev/null 2>&1 </dev/null
assert_rc $? "$SOA_BACK"

t_case 'eof at the first question: the wizard stops, says so, and exits non-zero'
out="$(setup_wizard 2>&1 </dev/null)"; rc=$?
assert_rc "$rc" 1
assert_contains "$out" 'Setup was stopped before it finished.'
t_case 'eof at the first question: never says All set. and never marks setup done'
assert_not_contains "$out" 'All set.'
[ "$(config_get SETUP_DONE)" != yes ] && t_ok || t_bad 'SETUP_DONE was written'

t_case 'eof at the first question: a git name that is already set skips the question'
git config --global user.name Sam; git config --global user.email sam@example.com
setup_git_name_step >/dev/null 2>&1 </dev/null
assert_rc $? 0

t_case 'later steps: end of input is a skip (1), never a go-back, so a half-finished wizard cannot loop'
for step in setup_github_step brain_link_step; do
    "$step" >/dev/null 2>&1 </dev/null
    assert_rc $? 1
done

t_finish
