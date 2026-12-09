#!/usr/bin/env bash
# First-run wizard order and the Settings screens owned by core.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119
source "$(dirname "$0")/helpers.sh"
t_sandbox
t_load
ui_init

t_case 'wizard runs the eight steps in order'
calls=''
setup_git_name_step() { calls+='name '; return 0; }
setup_github_step() { calls+='github '; return 0; }
brain_setup_step() { calls+='brain '; return 0; }
name_setup_step() { calls+='callit '; return 0; }
talk_setup_step() { calls+='talk '; return 0; }
setup_ai_first_run() { calls+='ai '; return 0; }
careful_setup_step() { calls+='careful '; return 0; }
setup_shortcut_step() { calls+='shortcut '; return 0; }
t_only_stubs
setup_wizard >"$T_TMP/o" </dev/null
assert_eq "$calls" 'name github brain callit talk ai careful shortcut '

t_case 'wizard shows a filling progress bar'
assert_contains "$(cat "$T_TMP/o")" 'Step 8 of 8'

t_case 'wizard marks setup as done'
assert_eq "$(config_get SETUP_DONE)" 'yes'

t_case 'a step can go back one step'
calls=''
went_back=0
brain_setup_step() { calls+='brain '; if [ "$went_back" = 0 ]; then went_back=1; return "$SOA_BACK"; fi; return 0; }
setup_wizard >/dev/null </dev/null
assert_eq "$calls" 'name github brain github brain callit talk ai careful shortcut '

t_case 'a skipped step says it can be done later'
setup_github_step() { return 1; }
assert_contains "$(setup_wizard </dev/null)" 'later in Settings'

t_case 'AI step is ticked off when an AI is already ready'
t_sandbox
t_load
ui_init
setup_ai_first_run() { echo CALLED; }
out="$(setup_wizard_ai_step)"
assert_contains "$out" 'Claude is set up.'

t_case 'settings: careful mode explains what each AI may do'
out="$(printf '0' | settings_careful)"
assert_contains "$out" 'Claude chats: Claude can read your files without asking, but asks before'
t_case 'settings: careful mode explains second opinions too'
assert_contains "$out" 'Codex second opinions: As the second opinion Codex can read files'
t_case 'settings: choosing go shows what go allows'
assert_contains "$(printf '2n' | settings_careful)" 'Claude chats: Claude acts without asking'

t_case 'settings: careful mode go needs a clear yes'
printf '2n' | settings_careful >/dev/null
assert_eq "$(config_get CAREFUL)" 'ask'

t_case 'settings: careful mode go after yes'
printf '2y' | settings_careful >/dev/null
assert_eq "$(config_get CAREFUL)" 'go'

t_case 'settings: careful mode back to ask'
printf '1' | settings_careful >/dev/null
assert_eq "$(config_get CAREFUL)" 'ask'

t_case 'settings: go mode warning is plain'
assert_contains "$(printf '2n' | settings_careful)" 'without checking with you'

t_case 'settings: phone remote on'
printf 'y' | settings_phone_remote >/dev/null
assert_eq "$(config_get PHONE_REMOTE)" 'on'

t_case 'settings: phone remote off'
printf 'y' | settings_phone_remote >/dev/null
assert_eq "$(config_get PHONE_REMOTE)" 'off'

t_case 'settings: projects folder'
printf '%s\n' "$HOME/Code" | settings_projects_home >/dev/null
assert_eq "$(config_get PROJECTS_HOME)" "$HOME/Code"

t_case 'settings: projects folder must be a full path'
printf 'Code\n' | settings_projects_home >/dev/null
assert_eq "$(config_get PROJECTS_HOME)" "$HOME/Code"

t_case 'settings: Enter keeps the projects folder'
printf '\n' | settings_projects_home >/dev/null
assert_eq "$(config_get PROJECTS_HOME)" "$HOME/Code"

t_case 'settings menu lists every item'
out="$(printf '0' | settings_menu)"
missing=''
for label in 'Add an AI' 'GitHub sign-in' 'Brain' 'Projects folder' 'Careful mode' 'Phone remote' 'Save my notes now' 'Update now' 'Back'; do
    [[ "$out" == *"$label"* ]] || missing+="$label "
done
assert_eq "$missing" ''

t_case 'settings items reach the optional screens'
out="$(printf '1370' | settings_menu)"
assert_contains "$out" 'FIXTURE add an AI'

t_finish
