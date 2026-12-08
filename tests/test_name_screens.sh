#!/usr/bin/env bash
# Your own name for the assistant (A18), the screens: the setup step, the
# Settings screen, and a name full of odd characters followed through the
# saved file, the menu header, the Settings row, a warning line and a brief.
# Also the 80-column fit for a 30-character name. Everything happens inside
# this test's own temp folder.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2059,SC2319,SC2088
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=1
t_load
ui_init

BR="$HOME/Work/brain"
CONF="$BR/brain.conf"

new_brain() {
    rm -rf "$BR"
    mkdir -p "$BR"
    git init -q -b main "$BR"
    printf "$1" >"$CONF"
    printf 'x\n' >"$BR/other.txt"
    git -C "$BR" add -A && git -C "$BR" commit -q -m first
    config_set BRAIN_DIR "$BR"
    name_load
}
commits() { git -C "$BR" rev-list --count HEAD; }
dump() { cat "$CONF"; printf '<end>'; }
# Keys typed into a screen: typed KEYS FUNCTION ARGS... (KEYS goes through printf %b).
typed() { local k="$1"; shift; printf '%b' "$k" | "$@" 2>&1; }
# The same, with a name that is typed exactly as it is (never read as an escape).
typed_name() { local pre="$1" name="$2" post="$3"; shift 3; { printf '%b' "$pre"; printf '%s' "$name"; printf '%b' "$post"; } | "$@" 2>&1; }
chars() { printf 'x%.0s' $(seq 1 "$1"); }
# The widest line (in characters) of TEXT, and the set of widths of its box lines.
widest() { local l w=0; while IFS= read -r l; do [ "${#l}" -gt "$w" ] && w="${#l}"; done <<<"$1"; printf '%s' "$w"; }
box_widths() { local l; while IFS= read -r l; do case "$l" in '  ╔'*|'  ║'*|'  ╠'*|'  ╚'*) printf '%s\n' "${#l}" ;; esac; done <<<"$1" | sort -u | tr '\n' ' ' | sed 's/ $//'; }

# ---- the setup step -------------------------------------------------------------
new_brain 'A=1\n'
before="$(commits)"
out="$(typed '\n' name_setup_step)"; rc=$?
t_case 'setup: the question is asked in plain words'
assert_contains "$out" 'What would you like to call it?'
t_case 'setup: it says it can be changed later in Settings'
assert_contains "$out" 'You can change this later in Settings.'
t_case 'setup: Enter keeps the original name as the default'
assert_contains "$out" '(Enter = Son of Anton)'
t_case 'setup: the words harness and launcher are not used'
assert_eq "$(printf '%s' "$out" | grep -ci 'harness\|launcher')" '0'
typed '\n' name_setup_step >/dev/null; rc=$?
t_case 'setup: Enter on a new brain finishes the step and writes an empty NAME= (asked, default kept)'
assert_eq "$rc-$(dump)-$(commits)" "0-$(printf 'A=1\nNAME=\n<end>')-$((before + 1))"
new_brain 'A=1\n'
out="$(typed 'Jarvis\n' name_setup_step)"; rc=$?
typed 'Jarvis\n' name_setup_step >/dev/null; name_load
t_case 'setup: a typed name is saved'
assert_eq "$rc-$(grep '^NAME=' "$CONF")-$(soa_name)" '0-NAME=Jarvis-Jarvis'
t_case 'setup: and said back in one line'
assert_contains "$out" 'From now on I am called Jarvis.'
new_brain 'A=1\n'
typed 'Son of Anton\n' name_setup_step >/dev/null
t_case 'setup: typing the original name saves the default (an empty NAME=)'
assert_eq "$(grep '^NAME=' "$CONF")" 'NAME='

new_brain 'A=1\nNAME=Jarvis\n'
before="$(commits)"
out="$(typed '\n' name_setup_step)"; rc=$?
t_case 'setup: a brain that holds a name skips the question with one line'
assert_eq "$(printf '%s\n' "$out" | wc -l | tr -d ' ')-$(printf '%s' "$out" | grep -c 'Your brain calls this Jarvis\.')" '1-1'
t_case 'setup: it asked nothing, wrote nothing, and the step counts as done'
assert_eq "$rc-$(dump)-$(commits)" "0-$(printf 'A=1\nNAME=Jarvis\n<end>')-$before"
new_brain 'A=1\nNAME=\n'
before="$(commits)"
out="$(typed '\n' name_setup_step)"; rc=$?
t_case 'setup: a brain with an empty NAME= (asked before) is not asked again'
assert_eq "$rc-$(printf '%s' "$out" | grep -c 'What would you like')-$(printf '%s' "$out" | grep -c 'Your brain calls this Son of Anton\.')" '0-0-1'
t_case 'setup: and nothing is written'
assert_eq "$(dump)-$(commits)" "$(printf 'A=1\nNAME=\n<end>')-$before"

new_brain 'A=1\n'
before="$(commits)"
typed '0\n' name_setup_step >/dev/null; rc=$?
t_case 'setup: typing 0 is a name like any other: it is saved and the step is done'
assert_eq "$rc-$(grep '^NAME=' "$CONF")" '0-NAME=0'
new_brain 'A=1\n'
typed '\x1b' name_setup_step >/dev/null; rc=$?
t_case 'setup: Esc goes back (status 10)'
assert_rc "$rc" 10
t_case 'setup: nothing is written until the person answers (typing but never pressing Enter)'
typed 'Jarvi' name_setup_step >/dev/null
assert_eq "$(dump)-$(commits)" "$(printf 'A=1\n<end>')-$before"
typed '' name_setup_step >/dev/null; rc=$?
t_case 'setup: end of input skips the step (status 1), it never goes back'
assert_rc "$rc" 1
t_case 'setup: and writes nothing'
assert_eq "$(dump)-$(commits)" "$(printf 'A=1\n<end>')-$before"
run_limited 10 name_setup_step >/dev/null 2>&1; rc=$?
t_case 'setup: end of input on the question does not loop (it ends at once)'
assert_rc "$rc" 1
out="$(typed '!!!\n' name_setup_step)"; rc=$?
t_case 'setup: a refused name asks again, and input ending after it is skipped without a loop'
assert_eq "$rc-$(printf '%s' "$out" | grep -c 'A name needs at least one letter or number\.')-$(dump)" "1-1-$(printf 'A=1\n<end>')"
out="$(typed '!!!\n   \nJarvis\n' name_setup_step)"; rc=$?
t_case 'setup: refused names are asked about again until a good one comes'
assert_eq "$rc-$(printf '%s' "$out" | grep -c 'A name needs at least one letter or number\.')-$(printf '%s' "$out" | grep -c 'Please type a name\.')" '0-1-1'
t_case 'setup: and only the good one is written'
assert_eq "$(grep -c '^NAME=' "$CONF")-$(grep '^NAME=' "$CONF")" '1-NAME=Jarvis'
new_brain 'A=1\n'
out="$(typed "$(chars 31)\n" name_setup_step)"
t_case 'setup: a name over 30 characters is refused with the limit in the line'
assert_contains "$out" 'That name is too long. Please use 30 characters or fewer.'
t_case 'setup: and nothing is written for it'
assert_eq "$(dump)" "$(printf 'A=1\n<end>')"
rm -f "$CONF"; printf 'A=1\n' >"$T_TMP/real.conf"; ln -s "$T_TMP/real.conf" "$CONF"
out="$(typed 'Jarvis\n' name_setup_step)"; rc=$?
t_case 'setup: when the brain cannot be written the step is skipped, with the reason'
assert_eq "$rc-$(printf '%s' "$out" | grep -c 'is a link, so I will not change it')" '1-1'
t_case 'setup: and the file the link points to is untouched'
assert_eq "$(cat "$T_TMP/real.conf")" 'A=1'
config_set BRAIN_DIR "$T_TMP/not-yet"
out="$(typed '\n' name_setup_step)"; rc=$?
t_case 'setup: with no brain the step waits and says so, and makes nothing'
assert_eq "$rc-$(printf '%s' "$out" | grep -c 'Your brain is not set up yet')-$([ -e "$T_TMP/not-yet" ] && echo made)" '1-1-'
config_set BRAIN_DIR "$BR"

t_case 'wizard: the name step sits right after the brain step and before how your AI talks'
assert_eq "$(printf '%s\n' "${SOA_WIZARD_STEPS[@]}" | cut -d'|' -f1 | tr '\n' ' ')" 'setup_git_name_step setup_github_step brain_link_step name_setup_step talk_setup_step setup_wizard_ai_step setup_shortcut_step '
setup_git_name_step() { return 0; }
setup_github_step() { return 0; }
brain_link_step() { return 0; }
setup_wizard_ai_step() { return 0; }
setup_shortcut_step() { return 0; }
new_brain 'A=1\n'
out="$(run_limited 15 setup_wizard 2>&1 </dev/null)"; rc=$?
t_case 'wizard: input that ends on the name step does not loop (it stops: the stopped line, exit 1, not marked done)'
assert_rc "$rc" 1
assert_contains "$out" 'Setup was stopped before it finished.'
assert_not_contains "$out" 'All set.'
assert_eq "$(config_get SETUP_DONE)" 'no'
t_case 'wizard: the step is shown once and the question is asked once'
assert_eq "$(printf '%s' "$out" | grep -c 'What to call it')-$(printf '%s' "$out" | grep -c 'What would you like to call it?')" '1-1'
t_case 'wizard: nothing was written for the name'
assert_eq "$(dump)" "$(printf 'A=1\n<end>')"
out="$(printf '\n\n\n\n\n' | setup_wizard 2>&1)"; rc=$?
t_case 'wizard: the step is numbered 4 of 7'
assert_contains "$out" 'Step 4 of 7'

# ---- the Settings screen ------------------------------------------------------------
new_brain 'A=1\n'
out="$(typed '0' settings_menu)"
t_case 'settings: the Name row is there, with fixed text and no name in it'
assert_contains "$out" '[N]  Name                    what you call it'
t_case 'settings: the name is not on any row, the Name screen shows it on its own line'
assert_not_contains "$out" 'Son of Anton'
out2="$(typed 'n00' settings_menu)"
assert_contains "$out2" $'\n  It is called: Son of Anton\n'
before="$(commits)"
out="$(typed 'n1Jarvis\n00' settings_menu)"
t_case 'settings: N, change it, type a name: saved as one commit'
assert_eq "$(grep '^NAME=' "$CONF")-$(commits)" "NAME=Jarvis-$((before + 1))"
t_case 'settings: the Name screen then shows the new name on a line of its own, last on the line'
out2="$(typed 'n00' settings_menu)"
assert_contains "$out2" $'\n  It is called: Jarvis\n'
t_case 'settings: and the screen says so'
assert_contains "$out" 'From now on I am called Jarvis.'
t_case 'settings: the Back to Son of Anton choice is offered now'
assert_contains "$out" 'Back to Son of Anton'
before="$(commits)"
out="$(typed 'n1\n00' settings_menu)"
t_case 'settings: Enter at the question keeps the current name and commits nothing'
assert_eq "$(grep '^NAME=' "$CONF")-$(commits)" "NAME=Jarvis-$before"
out="$(typed 'n1\x1b00' settings_menu)"
t_case 'settings: Esc at the question changes nothing and says so'
assert_eq "$(grep '^NAME=' "$CONF")-$(commits)-$(printf '%s' "$out" | grep -c 'Nothing was changed\.')" "NAME=Jarvis-$before-1"
out="$(typed 'n10\n00' settings_menu)"
t_case 'settings: typing 0 at the question is a name like any other'
assert_eq "$(grep '^NAME=' "$CONF")" 'NAME=0'
typed 'n1Jarvis\n00' settings_menu >/dev/null; before="$(commits)"; name_load
out="$(typed 'n1Fri' settings_menu)"
t_case 'settings: input ending half way changes nothing'
assert_eq "$(grep '^NAME=' "$CONF")-$(commits)" "NAME=Jarvis-$before"
out="$(typed 'n1!!!\nFriday\n00' settings_menu)"
t_case 'settings: a refused name asks again, then the good one is saved'
assert_eq "$(grep '^NAME=' "$CONF")-$(printf '%s' "$out" | grep -c 'A name needs at least one letter or number\.')" 'NAME=Friday-1'
name_load
out="$(typed 'n2\n00' settings_menu)"; name_load
t_case 'settings: Back to Son of Anton saves an empty NAME= and the screen shows it again'
assert_eq "$(grep '^NAME=' "$CONF")-$(soa_name)-$(printf '%s' "$out" | grep -c 'It is called: Son of Anton$' | sed 's/^2$/1/')" 'NAME=-Son of Anton-1'
t_case 'settings: the Back to Son of Anton choice is not offered for the original name'
out="$(typed 'n00' settings_menu)"
assert_not_contains "$out" 'Back to Son of Anton'
t_case 'settings: with no brain it says so and changes nothing'
config_set BRAIN_DIR "$T_TMP/none"
out="$(typed 'n0' settings_menu)"
assert_eq "$([ -e "$T_TMP/none" ] && echo made)-$(printf '%s' "$out" | grep -c 'Your brain is not set up yet')" '-1'
config_set BRAIN_DIR "$BR"

# The main menu reads the name again each time it is drawn, so a brain switched
# or edited elsewhere shows at once (nothing here calls name_load).
new_brain 'A=1\n'
printf 'NAME=Friday\n' >"$CONF"
t_case 'header: a name that changed in the brain since the last draw shows in the next main menu'
assert_contains "$(menu_header)" 'Friday'
printf 'A=1\n' >"$CONF"
t_case 'header: and goes back to the original name when the brain no longer holds one'
assert_contains "$(menu_header)" 'son of anton'

# ---- odd characters, followed everywhere ------------------------------------------------
# A name made of quotes, braces, $, backticks, %, backslashes and pipes must come
# out exactly as typed in: the saved file, the menu header, the Settings row, a
# warning line that uses the name, and a rendered brief.
mkdir -p "$HOME/.local/bin"; printf '#!/bin/sh\n' >"$HOME/.local/bin/zzfake"
proj="$HOME/Work/site-code"
for s in 'a{{x}}b' 'a}}b' '$HOME' '$(id)' 'x`id`y' 'say "hi"' "it's" '100%s%d' 'C:\path' 'a=b' 'a # b' 'a|b' 'a|b|' 'x *.md' '*a' '~/y' 'a;b&c' '-n' '--help' 'é ü ñ' 'Robo 🤖'; do
    new_brain 'A=1\n'
    typed_name 'n1' "$s" '\n00' settings_menu >"$T_TMP/settings.out"; name_load
    t_case "odd [$s]: saved exactly as typed, one line"
    assert_eq "$(grep -c '^NAME=' "$CONF")-$(grep '^NAME=' "$CONF")" "1-NAME=$s"
    t_case "odd [$s]: the Name screen shows it whole on its own line"
    typed 'n00' settings_menu >"$T_TMP/settings2.out"
    grep -qxF -- "  It is called: $s" "$T_TMP/settings2.out"; assert_rc $? 0
    out="$(menu_header)"
    t_case "odd [$s]: the menu header shows it as the title, whole"
    case "$out" in *"$s"*) t_ok ;; *) t_bad "header lacks the name" ;; esac
    out="$(helpers_connect_text messages)"
    t_case "odd [$s]: a sentence of the launcher that uses the name shows it whole"
    case "$out" in *"$s cannot give it that access"*) t_ok ;; *) t_bad "sentence lacks the name" ;; esac
    out="$(soa_npm_ai_install zzfake pkg Zed 2>&1)"
    t_case "odd [$s]: a warning line shows it whole"
    case "$out" in *"in .local/bin that $s did not install, so I will not replace it."*) t_ok ;; *) t_bad "warning lacks the name: $out" ;; esac
    out="$(_solo_brief claude)"
    t_case "odd [$s]: the brief tells the AI the name exactly, in one line"
    case "$out" in *$'\n''The person calls this assistant "'"$s"'". Answer to that name.'$'\n'*) t_ok ;; *) t_bad "brief lacks the line" ;; esac
done

# ---- 80 columns -----------------------------------------------------------------------
new_brain 'A=1\n'
long30="$(chars 29)W"
for n30 in "$long30" 'éééééééééééééééééééééééééééééé' "$(printf '{%.0s' $(seq 1 27))x}}"; do
    typed_name 'n1' "$n30" '\n00' settings_menu >"$T_TMP/fit.out"; name_load
    out="$(menu_header; typed '0' settings_menu; typed 'n00' settings_menu)"
    t_case "fit [${n30:0:12}...]: it was saved (30 characters)"
    assert_eq "${#n30}-$(grep '^NAME=' "$CONF")" "30-NAME=$n30"
    t_case "fit [${n30:0:12}...]: no line of the header or the screens is wider than 80 columns"
    assert_eq "$(widest "$out")" '68'
    t_case "fit [${n30:0:12}...]: every box line is the same width, so no row spills past the right edge"
    assert_eq "$(box_widths "$out")" '68'
    # The opening reveal puts the name in the middle of the window.
    INTRO_H=23 INTRO_W=79
    clr=$'\033[2J'
    reveal="$(_intro_reveal </dev/null 2>&1)"
    last="${reveal##*"$clr"}"
    pos="${last#$'\033['}"; col="${pos#*;}"; col="${col%%H*}"
    shown="${pos#*H}"
    t_case "fit [${n30:0:12}...]: the opening title is the name and starts inside the window"
    assert_eq "$shown" "$n30"
    t_case "fit [${n30:0:12}...]: the opening title ends before column 80"
    [ "$col" -ge 1 ] && [ $((col + ${#shown} - 1)) -le 80 ]; assert_rc $? 0
done
new_brain 'A=1\n'
INTRO_H=23 INTRO_W=79
reveal="$(_intro_reveal </dev/null 2>&1)"
t_case 'fit: the original name still opens as son of anton, as it always did'
assert_eq "${reveal##*$'\033[2J'}" "$(printf '\033[%s;%sH%s' 11 33 'son of anton')"

t_finish
