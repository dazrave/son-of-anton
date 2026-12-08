#!/usr/bin/env bash
# The storage keeper (test folders) and how your AI talks, together: the
# Settings menu, the opening brief, and a talk save next to a chat's TMPDIR.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=1
t_load
ui_init
exec </dev/null

BR="$HOME/Work/brain"
mkdir -p "$BR"
git init -q -b main "$BR"
printf 'OTHER=1\n' >"$BR/brain.conf"
git -C "$BR" add -A && git -C "$BR" commit -q -m first
config_set BRAIN_DIR "$BR"
mkdir -p "$(scratch_root)" "$BR/projects/site" "$HOME/Work/site-code"
printf 'name: Site\nrepo: x\nsummary: The site\nstatus: active\n\n# Site\nSite page.\n' >"$BR/projects/site/README.md"
git -C "$BR" add -A && git -C "$BR" commit -q -m project
git -C "$HOME/Work/site-code" init -q -b main
printf 'site\t%s\n' "$HOME/Work/site-code" >"$(projects_tsv)"
export SOA_MOUNTINFO="$T_TMP/mountinfo"
printf '1 0 8:1 / / rw - ext4 /dev/sda1 rw\n' >"$SOA_MOUNTINFO"

t_case 'settings: both rows are shown'
out="$(settings_menu 2>&1 <<<0)"
if [[ "$out" == *'How your AI talks'* ]] && [[ "$out" == *'Tidy up'* ]]; then t_ok; else t_bad 'a row is missing'; fi

t_case 'settings: V opens how your AI talks'
out="$(settings_menu 2>&1 <<<$'V0\n0')"
assert_contains "$out" 'How your AI talks'

t_case 'settings: T opens Tidy up'
out="$(settings_menu 2>&1 <<<$'T00')"
assert_contains "$out" 'Free space on this computer'

t_case 'both libraries are loaded'
declare -F talk_settings >/dev/null && declare -F tidy_menu >/dev/null && t_ok || t_bad 'a lane is missing'

t_case 'brief: a project chat carries the talk block and the test folder lines'
talk_save '' plain >/dev/null 2>&1
brief="$(project_brief site)"
if [[ "$brief" == *'How to talk to this person:'* ]] && [[ "$brief" == *'$SOA_SCRATCH'* ]] && [[ "$brief" == *'Never keep work you need in $SOA_SCRATCH'* ]]; then t_ok; else t_bad 'a block is missing'; fi

t_case 'a talk save works with TMPDIR pointing nowhere, as a chat would see it'
before="$(git -C "$BR" rev-list --count HEAD)"
TMPDIR="$T_TMP/not-there" talk_save 'my words' honest >/dev/null 2>&1
rc=$?
after="$(git -C "$BR" rev-list --count HEAD)"
if [ "$rc" -eq 0 ] && [ "$after" -gt "$before" ] && grep -q '^TALK_NOTE=my words' "$BR/brain.conf"; then t_ok; else t_bad "rc=$rc commits $before->$after"; fi

t_case 'a save after a chat is not affected, because the chat env stays in the chat'
cmd="$T_TMP/c.sh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$cmd"; chmod +x "$cmd"
SOA_CMD=("$cmd") SOA_CMD_CWD="$T_TMP/p"
session_run
tmp_after="$TMPDIR"
talk_save '' plain >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 0 ] && [ "$tmp_after" = "$T_TMP/tmp" ] && [ -z "${SOA_SCRATCH:-}" ]; then t_ok; else t_bad "rc=$rc tmp=$tmp_after"; fi

L1='- Put throwaway test folders, trial clones and downloads in $SOA_SCRATCH (set for this chat), not in /tmp or the project. It is cleared later.'
L2='- Never keep work you need in $SOA_SCRATCH. Anything you want to keep goes in the project or the brain.'
has_both() { [[ "$1" == *"$L1"* ]] && [[ "$1" == *"$L2"* ]]; }

t_case 'test folder lines: a new chat brief carries both'
has_both "$(_solo_brief claude)" && t_ok || t_bad 'missing in the new chat brief'
t_case 'test folder lines: a project chat brief carries both'
has_both "$(project_brief site)" && t_ok || t_bad 'missing in the project brief'
t_case 'test folder lines: a pair-up main chat brief carries both'
has_both "$(pair_brief claude codex)" && t_ok || t_bad 'missing in the pair-up brief'
t_case 'test folder lines: solo.md, common.md and helper.md hold the same two lines, byte for byte'
a="$(grep -F 'SOA_SCRATCH' "$SOA_ROOT/briefs/solo.md")"
b="$(grep -F 'SOA_SCRATCH' "$SOA_ROOT/briefs/common.md")"
c="$(grep -F 'SOA_SCRATCH' "$SOA_ROOT/briefs/helper.md")"
if [ -n "$a" ] && [ "$a" = "$b" ] && [ "$a" = "$c" ] && [ "$(printf '%s\n' "$a" | wc -l)" -eq 2 ]; then t_ok; else t_bad 'the lines differ'; fi

t_finish
