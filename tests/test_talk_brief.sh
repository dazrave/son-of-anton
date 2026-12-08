#!/usr/bin/env bash
# How your AI talks (A16), the people-facing half: the block in the opening
# briefs, the on/off screen, the Settings row and the setup step. Everything
# happens inside this test's own temp folder.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2059,SC2319
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=1
t_load
ui_init

BR="$HOME/Work/brain"
CONF="$BR/brain.conf"
nl=$'\n'

new_brain() {
    rm -rf "$BR"
    mkdir -p "$BR/projects/site"
    git init -q -b main "$BR"
    printf "$1" >"$CONF"
    printf 'name: Site\nrepo: x\nsummary: The site\nstatus: active\n\n# Site\nSite page.\n' >"$BR/projects/site/README.md"
    git -C "$BR" add -A && git -C "$BR" commit -q -m first
    config_set BRAIN_DIR "$BR"
}
commits() { git -C "$BR" rev-list --count HEAD; }
dump() { cat "$CONF"; printf '<end>'; }
set_conf() { printf "$1" >"$CONF"; }
# Keys typed into a screen: keys MODE-FUNCTION ARGS... reads the typed text from KEYS.
typed() { local k="$1"; shift; printf '%b' "$k" | "$@" 2>&1; }

proj="$HOME/Work/site-code"
mkdir -p "$proj" && git -C "$proj" init -q -b main && printf 'a\n' >"$proj/a.txt" &&
    git -C "$proj" add a.txt && git -C "$proj" commit -q -m 'fixture commit'

block_for() { # ids... : the block text the briefs should carry
    local id out='How to talk to this person:'$'\n'
    for id in "$@"; do out+="- $(talk_instruction "$id")"$'\n'; done
    printf '%s' "$out"
}
END_LINE='This is about how you talk, not what you are allowed to do.'

# ---- exact solo brief: nothing on, one on, several on, note only, both -----------
new_brain 'OTHER=1\n'
base="$(_solo_brief claude)"
t_case 'brief: nothing on and no note leaves no heading'
assert_not_contains "$base" 'How to talk'
t_case 'brief: nothing on leaves no brace behind'
assert_not_contains "$base" '{{'
t_case 'brief: nothing on leaves no extra blank line'
assert_not_contains "$base" "$nl$nl$nl"
t_case 'brief: nothing on, the working-folder line goes straight to the next paragraph'
assert_contains "$base" "Your working folder is the brain: $BR${nl}${nl}Before anything else:"
set_conf 'TALK=\n'
t_case 'brief: an empty TALK= (chose nothing) is the same as nothing on'
assert_eq "$(_solo_brief claude)" "$base"
set_conf 'TALK=bogus\nTALK_NOTE=   \n'
t_case 'brief: unknown ids and a blank note are the same as nothing on'
assert_eq "$(_solo_brief claude)" "$base"

with_block() { printf '%s' "${base/Before anything else:/$1Before anything else:}"; }

set_conf 'TALK=plain\n'
exp="$(with_block "$(block_for plain)${nl}${END_LINE}${nl}${nl}")"
t_case 'brief: one switch on, exact text'
assert_eq "$(_solo_brief claude)" "$exp"
set_conf 'TALK=honest,plain,teach\n'
exp="$(with_block "$(block_for plain teach honest)${nl}${END_LINE}${nl}${nl}")"
t_case 'brief: several on, exact text, in the shipped order'
assert_eq "$(_solo_brief claude)" "$exp"
exp="$(with_block "$(block_for plain teach honest)${nl}${END_LINE}${nl}${nl}")"
set_conf 'TALK_NOTE=Call me Sam\n'
exp="$(with_block "How to talk to this person:${nl}- In their own words: Call me Sam${nl}${END_LINE}${nl}${nl}")"
t_case 'brief: a note alone, exact text'
assert_eq "$(_solo_brief claude)" "$exp"
set_conf 'TALK=short,choices\nTALK_NOTE=Call me Sam\n'
exp="$(with_block "$(block_for short choices)${nl}- In their own words: Call me Sam${nl}${END_LINE}${nl}${nl}")"
t_case 'brief: several plus a note, exact text'
assert_eq "$(_solo_brief claude)" "$exp"
t_case 'brief: the block ends with the line about talking, not permissions'
assert_contains "$(_solo_brief claude)" "$END_LINE"

# Every switch's own instruction reaches the brief.
for id in $(talk_ids); do
    set_conf "TALK=$id\\n"
    t_case "brief: $id's instruction is in the brief"
    assert_contains "$(_solo_brief claude)" "- $(talk_instruction "$id")"
done

# ---- the project and pair briefs ------------------------------------------------
_project_record site "$proj"
set_conf 'OTHER=1\n'
norm() { printf '%s' "$1" | sed -E 's/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/MARK/g'; }
pbase="$(norm "$(project_brief site)")"; xbase="$(pair_brief claude codex)"; xpbase="$(norm "$(pair_brief claude codex site)")"
t_case 'project brief: nothing on has no heading, brace or triple blank line'
assert_eq "$(printf '%s' "$pbase" | grep -c 'How to talk\|{{')$(case "$pbase" in *"$nl$nl$nl"*) echo gap ;; esac)" '0'
t_case 'pair brief: nothing on has no heading, brace or triple blank line'
assert_eq "$(printf '%s' "$xbase" | grep -c 'How to talk\|{{')$(case "$xbase" in *"$nl$nl$nl"*) echo gap ;; esac)" '0'
set_conf 'TALK=plain,summary\nTALK_NOTE=Be kind\n'
exp="$(block_for plain summary)${nl}- In their own words: Be kind${nl}${END_LINE}"
t_case 'project brief: carries the block, before the common rules'
pb="$(project_brief site)"
assert_contains "$pb" "$exp${nl}${nl}Before anything else:"
t_case 'project brief: otherwise unchanged'
assert_eq "$(norm "${pb/"$exp$nl$nl"/}")" "$pbase"
t_case 'pair brief (no project): carries the block, before the common rules'
xb="$(pair_brief claude codex)"
assert_contains "$xb" "$exp${nl}${nl}Before anything else:"
t_case 'pair brief (no project): otherwise unchanged'
assert_eq "${xb/"$exp$nl$nl"/}" "$xbase"
t_case 'pair brief (with a project): carries the block'
xpb="$(pair_brief claude codex site)"
assert_contains "$xpb" "$exp"
t_case 'pair brief (with a project): otherwise unchanged'
assert_eq "$(norm "${xpb/"$exp$nl$nl"/}")" "$xpbase"

# ---- the second AI never gets it -------------------------------------------------
set_conf 'TALK=plain,teach\nTALK_NOTE=Be kind\n'
printf 'Please check my plan\n' >"$T_TMP/ask.md"
: >"$STUB_LOG"
soa_opinion_main --ai codex --ask "$T_TMP/ask.md" >"$T_TMP/op.out" 2>&1
t_case 'second AI: the stand-in was really asked'
assert_contains "$(t_stub_log)" 'BIN=codex'
t_case 'second AI: nothing of the block reached it, in its words or its answer'
assert_eq "$(cat "$STUB_LOG" "$T_TMP/op.out" | grep -c 'How to talk\|Be kind\|plain English')" '0'
t_case 'second AI: its working files in the brain do not carry the block either'
assert_eq "$(grep -rl 'How to talk to this person' "$BR/handoff" 2>/dev/null | wc -l | tr -d ' ')" '0'

# ---- note characters, through the screen into the brief ----------------------------
for sample in 'a=b' 'x # y' 'cost $5 and $(id)' 'back`tick`' 'say "hi" and '"'"'bye'"'"'' '{{BRAIN_NAME}}' '{{TALK}} }} {{' '}} and }}' '{{' 'C:\path\to'; do
    new_brain 'A=1\n'
    { printf '8'; printf '%s' "$sample"; printf '\n\n'; } | talk_screen settings >/dev/null 2>&1
    t_case "note through the screen: [$sample] is saved as typed"
    talk_read; assert_eq "$TALK_NOTE_TEXT" "$sample"
    t_case "note through the screen: [$sample] comes out in the brief unchanged"
    assert_contains "$(_solo_brief claude)" "- In their own words: $sample${nl}${END_LINE}"
    t_case "note through the screen: [$sample] is in all the briefs, once each"
    assert_eq "$(printf '%s\n%s\n' "$(project_brief site)" "$(pair_brief claude codex)" | grep -cF -- "- In their own words: $sample")" '2'
done
new_brain 'A=1\n'
set_conf 'TALK=plain\nTALK_NOTE=I am {{AI_NAME}} on {{TODAY}}\n'
t_case 'placeholders: a note naming real placeholders comes out literally (solo)'
assert_contains "$(_solo_brief claude)" '- In their own words: I am {{AI_NAME}} on {{TODAY}}'
t_case 'placeholders: and in the project brief'
assert_contains "$(project_brief site)" '- In their own words: I am {{AI_NAME}} on {{TODAY}}'
t_case 'placeholders: and in the pair brief'
assert_contains "$(pair_brief claude codex)" '- In their own words: I am {{AI_NAME}} on {{TODAY}}'
# A switch file that holds a placeholder: a copy of the briefs in this test's folder.
mkdir -p "$T_TMP/root" && cp -r "$SOA_ROOT/briefs" "$T_TMP/root/briefs"
printf 'Say hello to {{AI_NAME}} on {{TODAY}}.\n' >"$T_TMP/root/briefs/talk/plain.md"
set_conf 'TALK=plain\n'
out="$(SOA_ROOT="$T_TMP/root" _solo_brief claude)"
t_case 'placeholders: a switch file naming real placeholders comes out literally'
assert_contains "$out" '- Say hello to {{AI_NAME}} on {{TODAY}}.'
t_case 'placeholders: the shipped switch files were not touched'
assert_not_contains "$(cat "$SOA_ROOT/briefs/talk/plain.md")" '{{'

# ---- the on/off screen -------------------------------------------------------------
new_brain 'A=1\n'; talk_read
before="$(commits)"
out="$(typed '3\n' talk_screen settings)"
t_case 'screen: a number flips a row and Enter saves it'
assert_eq "$(dump)" "$(printf 'A=1\nTALK=summary\n<end>')"
t_case 'screen: Done is a single commit'
assert_eq "$(commits)" "$((before + 1))"
t_case 'screen: it says what it saved'
assert_contains "$out" 'Saved. Your AI will talk this way from your next new chat.'
t_case 'screen: every switch is listed with its label'
for id in $(talk_ids); do assert_contains "$out" "$(talk_label "$id")"; done
t_case 'screen: Done and Back are shown'
assert_contains "$out" 'Done'
t_case 'screen: settings says a change shows from the next new chat, in one line'
assert_contains "$out" 'A change shows in your next new chat. A chat you carry on keeps what it had.'
t_case 'screen: settings has the In my own words row'
assert_contains "$out" 'In my own words'
out="$(typed '1' talk_screen settings)"
t_case 'screen: a row that is on is marked, one that is off is not'
assert_contains "$out" '[ ] Plain English'
set_conf 'TALK=plain\n'
talk_read
out="$(typed '\n' talk_screen settings)"
t_case 'screen: a row that is on shows its mark'
assert_contains "$out" '[x] Plain English'
set_conf 'A=1\nTALK=summary\n'; git -C "$BR" commit -qam c >/dev/null 2>&1; talk_read
before="$(commits)"
out="$(typed '2\n' talk_screen settings)"
t_case 'screen: turning on detail turns summary off and says so'
assert_contains "$out" 'Turning on Extra detail turned off Just get on with it'
t_case 'screen: and the file has detail only'
assert_eq "$(grep '^TALK=' "$CONF")" 'TALK=detail'
git -C "$BR" commit -qam d >/dev/null 2>&1; talk_read
before="$(commits)"
out="$(typed '3' talk_screen settings)"; rc=$?
t_case 'screen: end of input before Done saves nothing'
assert_eq "$(grep '^TALK=' "$CONF")-$(commits)" "TALK=detail-$before"
out="$(typed '30' talk_screen settings)"
t_case 'screen: 0 goes back and saves nothing'
assert_eq "$(grep '^TALK=' "$CONF")-$(commits)" "TALK=detail-$before"
t_case 'screen: 0 says nothing was changed'
assert_contains "$out" 'Nothing was changed.'
out="$(typed '\x1b' talk_screen settings)"
t_case 'screen: Esc goes back too'
assert_eq "$(commits)" "$before"

# ---- In my own words ------------------------------------------------------------------
git -C "$BR" commit -qam e >/dev/null 2>&1; talk_read
before="$(commits)"
typed '8Call me Sam\n\n' talk_screen settings >/dev/null
t_case 'own words: typed, then Done, saves the note'
assert_contains "$(cat "$CONF")" 'TALK_NOTE=Call me Sam'
talk_read; git -C "$BR" commit -qam f >/dev/null 2>&1
out="$(typed '8\n\n' talk_screen settings)"
t_case 'own words: Enter on its own keeps what was there'
assert_eq "$(grep -c '^TALK_NOTE=Call me Sam$' "$CONF")" '1'
typed '8-\n\n' talk_screen settings >/dev/null
t_case 'own words: a single dash clears it'
assert_contains "$(dump)" $'\nTALK_NOTE=\n'
talk_read
long="$(printf 'y%.0s' $(seq 1 260))"
typed "8$long\n\n" talk_screen settings >/dev/null
t_case 'own words: more than 200 characters is cut to 200'
talk_read; assert_eq "${#TALK_NOTE_TEXT}" '200'
out="$(typed "8$long\n0" talk_screen settings)"
t_case 'own words: it says when it was cut'
assert_contains "$out" 'That was cut to 200 characters.'
talk_read
before_note="$TALK_NOTE_TEXT"
typed '8zzz\x1b0' talk_screen settings >/dev/null
t_case 'own words: Esc while typing keeps the old note'
talk_read; assert_eq "$TALK_NOTE_TEXT" "$before_note"
typed '8never saved\n0' talk_screen settings >/dev/null
t_case 'own words: backing out of the screen afterwards saves nothing'
talk_read; assert_eq "$TALK_NOTE_TEXT" "$before_note"

# ---- the Settings screen -----------------------------------------------------------------
new_brain 'A=1\n'
out="$(typed '0' settings_menu)"
t_case 'settings: the row is there'
assert_contains "$out" 'How your AI talks'
t_case 'settings: nothing chosen is shown when nothing is'
assert_contains "$out" 'nothing chosen'
before="$(commits)"
out="$(typed 'v1\n0' settings_menu)"
t_case 'settings: V opens the screen, a number flips a row, Enter saves'
assert_eq "$(grep '^TALK=' "$CONF")-$(commits)" "TALK=plain-$((before + 1))"
t_case 'settings: the row then shows what is on'
assert_contains "$out" 'Plain English'
out="$(typed 'v2\n0' settings_menu)"
t_case 'settings: flipping a second row keeps the first'
assert_eq "$(grep '^TALK=' "$CONF")" 'TALK=plain,detail'
out="$(typed 'v3\n0' settings_menu)"
t_case 'settings: opposites are switched off from the Settings screen too'
assert_eq "$(grep '^TALK=' "$CONF")" 'TALK=plain,summary'
t_case 'settings: and it says so'
assert_contains "$out" 'turned off Extra detail'
out="$(typed 'v1\n0' settings_menu)"
t_case 'settings: flipping a row that is on turns it off'
assert_eq "$(grep '^TALK=' "$CONF")" 'TALK=summary'
out="$(typed 'v1' settings_menu)"
t_case 'settings: leaving without Done changes nothing'
assert_eq "$(grep '^TALK=' "$CONF")" 'TALK=summary'
no_brain="$T_TMP/none"; config_set BRAIN_DIR "$no_brain"
out="$(typed 'v0' settings_menu)"
t_case 'settings: with no brain it says so and changes nothing'
assert_eq "$([ -e "$no_brain" ] && echo made)-$(printf '%s' "$out" | grep -c 'Your brain is not set up yet')" '-1'
config_set BRAIN_DIR "$BR"

# ---- a file that clashes, opened in Settings, then Done (round 2, item 3)
new_brain 'A=1\nTALK=detail,summary\n'
out="$(typed '\n' talk_settings)"
t_case 'settings: a clashing file opens as the resolved set'
assert_contains "$out" '[x] Just get on with it'
t_case 'settings: and the screen shows detail off'
assert_contains "$out" '[ ] Extra detail'
t_case 'settings: Done saves the resolved set'
assert_eq "$(grep '^TALK=' "$CONF")" 'TALK=summary'
new_brain 'A=1\nTALK=detail,short\n'
t_case 'brief: a clashing file gives no detail bullet'
assert_not_contains "$(_solo_brief claude)" "$(talk_instruction detail)"

# ---- the setup step -----------------------------------------------------------------------
new_brain 'A=1\n'
before="$(commits)"
out="$(typed '' talk_setup_step)"; rc=$?
t_case 'setup: end of input on the screen skips the step (status 1), it never goes back'
assert_rc "$rc" 1
t_case 'setup: and nothing was written'
assert_eq "$(dump)-$(commits)" "$(printf 'A=1\n<end>')-$before"
t_case 'setup: the screen opens with Plain English on'
assert_contains "$out" '[x] Plain English'
t_case 'setup: the screen has no In my own words row'
assert_not_contains "$out" 'In my own words'
typed '0' talk_setup_step >/dev/null; rc=$?
t_case 'setup: 0 goes back (status 10)'
assert_rc "$rc" 10
t_case 'setup: 0 writes nothing'
assert_eq "$(dump)-$(commits)" "$(printf 'A=1\n<end>')-$before"
typed '4' talk_setup_step >/dev/null
t_case 'setup: a row flipped but not confirmed writes nothing'
assert_eq "$(dump)-$(commits)" "$(printf 'A=1\n<end>')-$before"
typed '\n' talk_setup_step >/dev/null; rc=$?
t_case 'setup: Enter saves Plain English and the step is done'
assert_eq "$rc-$(grep '^TALK=' "$CONF")-$(commits)" "0-TALK=plain-$((before + 1))"
new_brain 'A=1\nTALK_NOTE=Call me Sam\n'
out="$(typed '\n' talk_setup_step)"; rc=$?
t_case 'setup: an existing note with no TALK line is kept, and TALK=plain is added'
assert_eq "$rc-$(dump)" "$(printf '0-A=1\nTALK_NOTE=Call me Sam\nTALK=plain\n<end>')"
new_brain 'A=1\n'
typed '14\n' talk_setup_step >/dev/null
t_case 'setup: turning Plain English off and another on, then Done'
assert_eq "$(grep '^TALK=' "$CONF")" 'TALK=short'
new_brain 'A=1\n'
typed '1\n' talk_setup_step >/dev/null; rc=$?
t_case 'setup: choosing nothing at all is saved as an empty TALK='
assert_eq "$rc-$(grep '^TALK=' "$CONF")" '0-TALK='

for existing in 'TALK=plain,teach' 'TALK='; do
    new_brain "A=1\\n$existing\\n"
    before="$(commits)"
    out="$(typed '\n' talk_setup_step)"; rc=$?
    t_case "setup: a brain that already holds [$existing] skips the step with one line"
    assert_eq "$(printf '%s\n' "$out" | wc -l | tr -d ' ')-$(printf '%s' "$out" | grep -c 'Your brain already knows how you like to be spoken to\.')" '1-1'
    t_case "setup: [$existing]: nothing is asked, nothing written"
    assert_eq "$rc-$(grep '^TALK=' "$CONF")-$(commits)" "0-$existing-$before"
done

new_brain 'A=1\n'
rm -f "$CONF"; printf 'A=1\n' >"$T_TMP/real.conf"; ln -s "$T_TMP/real.conf" "$CONF"
out="$(typed '\n' talk_setup_step)"; rc=$?
t_case 'setup: when the brain cannot be written the step is skipped, with the reason'
assert_eq "$rc-$(printf '%s' "$out" | grep -c 'is a link, so I will not change it')" '1-1'
t_case 'setup: and the file the link points to is untouched'
assert_eq "$(cat "$T_TMP/real.conf")" 'A=1'

config_set BRAIN_DIR "$T_TMP/not-yet"
out="$(typed '\n' talk_setup_step)"; rc=$?
t_case 'setup: with no brain the step waits and says so'
assert_eq "$rc-$(printf '%s' "$out" | grep -c 'Your brain is not set up yet')" '1-1'

# The wizard runs it straight after the brain step, and the real step is the one in the list.
t_case 'wizard: the step sits right after the name step, which follows the brain step'
assert_eq "$(printf '%s\n' "${SOA_WIZARD_STEPS[@]}" | sed -n 3,5p | cut -d'|' -f1 | tr '\n' ' ')" 'brain_link_step name_setup_step talk_setup_step '

# Input that ends while the step is showing must not trap the wizard in a loop.
setup_git_name_step() { return 0; }
setup_github_step() { return 0; }
brain_link_step() { return 0; }
setup_wizard_ai_step() { return 0; }
setup_shortcut_step() { return 0; }
name_setup_step() { return 0; }
config_set BRAIN_DIR "$BR"
new_brain 'A=1\n'
out="$(run_limited 15 setup_wizard 2>&1 </dev/null)"; rc=$?
t_case 'wizard: input that ends on this step does not loop (it stops: exit 1, the stopped line)'
assert_rc "$rc" 1
assert_contains "$out" 'Setup was stopped before it finished.'
t_case 'wizard: and it shows this step once'
assert_eq "$(printf '%s' "$out" | grep -c 'How your AI talks')" '1'
t_case 'wizard: nothing was written for the brain'
assert_eq "$(dump)" "$(printf 'A=1\n<end>')"

t_finish
