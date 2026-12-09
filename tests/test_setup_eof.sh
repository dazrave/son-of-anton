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

t_case 'later steps: end of input is a skip (1) in the step itself; the wizard is what stops'
for step in setup_github_step brain_link_step; do
    "$step" >/dev/null 2>&1 </dev/null
    assert_rc $? 1
done

# ---- end of input at EACH step in turn (the steps are read from the wizard's own list) ----
real_name_step="$(declare -f setup_git_name_step)"
mapfile -t STEP_FNS < <(printf '%s\n' "${SOA_WIZARD_STEPS[@]}" | cut -d'|' -f1)
total="${#STEP_FNS[@]}"
stub_steps() { # stub_steps EOF_AT (-1 = none): earlier steps succeed, step EOF_AT hits end of input, later ones record that they ran
    local k fn
    ran=''
    for ((k = 0; k < total; k++)); do
        fn="${STEP_FNS[k]}"
        if [ "$k" = "$1" ]; then eval "$fn() { ran+='$k '; ui_read_key </dev/null; return 1; }"
        else eval "$fn() { ran+='$k '; return 0; }"; fi
    done
}
for ((k = 0; k < total; k++)); do
    config_set SETUP_DONE no
    stub_steps "$k"
    out="$(setup_wizard 2>&1 </dev/null)"; rc=$?
    stub_steps "$k"; setup_wizard >/dev/null 2>&1 </dev/null; ranlist="$ran"
    t_case "eof at step $((k + 1)) of $total (${STEP_FNS[k]}): stopped line, exit 1, no All set., not marked done"
    assert_rc "$rc" 1
    assert_contains "$out" 'Setup was stopped before it finished.'
    assert_not_contains "$out" 'All set.'
    [ "$(config_get SETUP_DONE)" != yes ] && t_ok || t_bad 'SETUP_DONE was written'
    t_case "eof at step $((k + 1)) of $total: no later step runs"
    last="$(printf '%s' "$ranlist" | awk '{print $NF}')"
    assert_eq "$last" "$k"
done

config_set SETUP_DONE no
stub_steps -1
out="$(setup_wizard 2>&1 </dev/null)"; rc=$?
t_case 'a complete run still says All set. and marks setup done'
assert_rc "$rc" 0
assert_contains "$out" 'All set.'
assert_eq "$(config_get SETUP_DONE)" yes

# ---- stopped once, asked again from the first step with earlier answers kept ----
rm -f "$HOME/.gitconfig"; config_set SETUP_DONE no
stub_steps -1
eval "$real_name_step"   # the real first step back
# step 2 hits end of input; the name typed at step 1 is already saved by then
setup_github_step() { ran+='1 '; ui_read_key </dev/null; return 1; }
out="$(printf 'Sam Smith\n\n' | setup_wizard 2>&1)"; rc=$?
t_case 'stopped half-way: setup is not done, and the name typed before the stop is kept'
assert_rc "$rc" 1
assert_eq "$(git config --global user.name)" 'Sam Smith'
[ "$(config_get SETUP_DONE)" != yes ] && t_ok || t_bad 'SETUP_DONE was written'
t_case 'next start: setup runs again from step 1 and the saved name is used, not asked again'
stub_steps -1
eval "$real_name_step"
setup_github_step() { ran+='1 '; return 0; }
out="$(soa_setup_only 2>&1 </dev/null)"; rc=$?
assert_rc "$rc" 0
assert_contains "$out" 'Step 1 of'
assert_contains "$out" 'Saved notes will carry the name: Sam Smith'
assert_contains "$out" 'All set.'
assert_eq "$(config_get SETUP_DONE)" yes

t_finish
