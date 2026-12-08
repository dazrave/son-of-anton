#!/usr/bin/env bash
# Your own name for the assistant (A18), the logic half: cleaning and the
# checks, reading NAME from the brain (with the fallbacks), saving it through
# the shared brain.conf writer, and that writer's own rules. The screens are in
# test_name_screens.sh, the briefs in test_name_briefs.sh and the list of places
# that show the name in test_name_places.sh. Everything happens inside this
# test's own temp folder.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2059,SC2319,SC2088
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=1
t_load
ui_init

BR="$HOME/Work/brain"
CONF="$BR/brain.conf"
MARKS="$T_TMP/hook-marks"

new_brain() {
    rm -rf "$BR" "$MARKS"
    mkdir -p "$BR"
    git init -q -b main "$BR"
    printf "$1" >"$CONF"
    printf 'x\n' >"$BR/other.txt"
    git -C "$BR" add -A && git -C "$BR" commit -q -m first
    config_set BRAIN_DIR "$BR"
}
commits() { git -C "$BR" rev-list --count HEAD; }
dump() { cat "$CONF"; printf '<end>'; }
set_conf() { printf "$1" >"$CONF"; }
# why TEXT: the refusal for TEXT after cleaning, or nothing when it is fine.
why() { _name_clean_into "$1"; _name_why; printf '%s' "$NAME_WHY"; }
cleaned() { _name_clean_into "$1"; printf '%s' "$NAME_CLEAN"; }
chars() { printf 'x%.0s' $(seq 1 "$1"); }

# ---- cleaning ------------------------------------------------------------------
t_case 'clean: control characters are removed (tab, bell, escape, delete)'
assert_eq "$(cleaned $'Ja\x01rv\ti\x07s\x1b\x7f')" 'Jarvis'
t_case 'clean: spaces at both ends are trimmed'
assert_eq "$(cleaned '   Jarvis   ')" 'Jarvis'
t_case 'clean: runs of spaces become one'
assert_eq "$(cleaned 'Big      Jarvis   the   Third')" 'Big Jarvis the Third'
t_case 'clean: a line break cannot get through (it is a control character)'
assert_eq "$(cleaned $'Jar\nvis')" 'Jarvis'
t_case 'clean: the public wrapper prints the same'
assert_eq "$(name_clean '  Sam   B ')" 'Sam B'
for s in 'a=b' 'x # y' 'cost $5 and $(id)' 'back`tick`' 'say "hi" and '"'"'bye'"'"'' '{{BRAIN_NAME}}' '{{TALK}} }} {{' '100%s%d' 'C:\path\to' 'a|b|' '*a' 'x *.md' '~/y' 'a;b&c' '-n' '--help'; do
    t_case "clean: [$s] keeps every character it was typed with"
    assert_eq "$(cleaned "$s")" "$s"
done

# ---- the checks, in the order the planner gave: clean, then length, then letters
t_case 'check: a name of exactly 30 characters is fine'
assert_eq "$(why "$(chars 30)")" ''
t_case 'check: 31 characters is too long, and the line says 30'
assert_eq "$(why "$(chars 31)")" 'That name is too long. Please use 30 characters or fewer.'
t_case 'check: 30 characters plus spaces at the ends is fine (spaces are trimmed first)'
assert_eq "$(why "   $(chars 30)   ")" ''
t_case 'check: 30 characters plus control characters is fine (they are removed first)'
assert_eq "$(why "$(chars 30)"$'\x01\x02\x03\x04\x05')" ''
t_case 'check: 32 typed characters that collapse to 30 are fine (runs of spaces first)'
assert_eq "$(why 'xxxxxxxxxxxxxxx   xxxxxxxxxxxxxx')" ''
t_case 'check: nothing is refused as "please type a name"'
assert_eq "$(why '')" 'Please type a name.'
t_case 'check: only spaces is refused the same way'
assert_eq "$(why '     ')" 'Please type a name.'
t_case 'check: only control characters is refused the same way'
assert_eq "$(why $'\x01\x02\t')" 'Please type a name.'
for s in '!!!' '---' '...' '(  )' '{{}}' '$$'; do
    t_case "check: [$s] has no letter or number and is refused"
    assert_eq "$(why "$s")" 'A name needs at least one letter or number.'
done
for s in '7' '0' 'é' 'J!' '!J' 'Robo 🤖' 'Ünï' '2001' '界' '🙂' '🤖🤖'; do
    t_case "check: [$s] has a letter or number and is fine"
    assert_eq "$(why "$s")" ''
done
t_case 'check: 30 accented letters (60 bytes) are 30 characters, so fine'
acc="$(printf 'é%.0s' $(seq 1 30))"
assert_eq "$(why "$acc")" ''
t_case 'check: 31 accented letters are too long'
assert_eq "$(why "${acc}é")" 'That name is too long. Please use 30 characters or fewer.'
t_case 'check: 29 letters and one emoji are 30 characters, so fine'
assert_eq "$(why "$(chars 29)🤖")" ''
t_case 'check: 30 letters and one emoji are 31 characters, so too long'
assert_eq "$(why "$(chars 30)🤖")" 'That name is too long. Please use 30 characters or fewer.'

# ---- reading, and the fallbacks ---------------------------------------------------
new_brain 'A=1\nNAME=Jarvis\n'
name_load
t_case 'read: a saved name is used'
assert_eq "$(soa_name)" 'Jarvis'
t_case 'read: it counts as a name of the person'"'"'s own'
name_is_custom; assert_rc $? 0
t_case 'read: and has a choice'
name_has_choice; assert_rc $? 0
confs=('A=1\n' 'NAME=\n' 'NAME=   \n' '# NAME=Jarvis\n' 'NAME=!!!\n' "NAME=$(chars 31)\n" 'NAME=\x01\x02\n' 'NAME=Son of Anton\n' ' NAME=Jarvis\n' 'NAMES=Jarvis\n' 'name=Jarvis\n')
for conf in "${confs[@]}"; do
    new_brain 'A=1\n'
    set_conf "$conf"
    name_load
    t_case "read: [${conf:0:20}] falls back to the original name, silently"
    assert_eq "$(soa_name 2>&1)" 'Son of Anton'
    t_case "read: [${conf:0:20}] is not a name of the person's own"
    name_is_custom; assert_rc $? 1
done
set_conf 'NAME=\n'
t_case 'read: an empty NAME= still counts as a choice (asked, kept the default)'
name_has_choice; assert_rc $? 0
set_conf 'A=1\n'
t_case 'read: no NAME line is "never asked"'
name_has_choice; assert_rc $? 1
set_conf '# NAME=Jarvis\n'
t_case 'read: a commented-out NAME line is not a choice either'
name_has_choice; assert_rc $? 1
set_conf 'NAME=  Big    Jarvis  \n'; name_load
t_case 'read: a hand-edited name gets the same cleaning (trim, one space)'
assert_eq "$(soa_name)" 'Big Jarvis'
set_conf 'NAME=Jarvis\nNAME=Friday\n'; name_load
t_case 'read: the first NAME line wins'
assert_eq "$(soa_name)" 'Jarvis'
set_conf 'NAME=Jarvis\r\n'; name_load
t_case 'read: a Windows line ending does not spoil the name'
assert_eq "$(soa_name)" 'Jarvis'
set_conf 'NAME=a=b # "q" $x `y` {{N}} }}\n'; name_load
t_case 'read: = # quotes $ backticks and braces are kept as written'
assert_eq "$(soa_name)" 'a=b # "q" $x `y` {{N}} }}'
printf 'NAME=Linked\n' >"$T_TMP/elsewhere.conf"
rm -f "$CONF"; ln -s "$T_TMP/elsewhere.conf" "$CONF"; name_load
t_case 'read: a brain.conf that is a link is not read'
assert_eq "$(soa_name)" 'Son of Anton'
t_case 'read: and does not count as a choice'
name_has_choice; assert_rc $? 1
rm -f "$CONF"; name_load
t_case 'read: no brain.conf at all is the original name'
assert_eq "$(soa_name)" 'Son of Anton'
if [ "$(id -u)" -ne 0 ]; then
    set_conf 'NAME=Jarvis\n'; chmod a-r "$CONF"; name_load
    t_case 'read: a brain.conf that cannot be read is the original name'
    assert_eq "$(soa_name 2>&1)" 'Son of Anton'
    chmod u+r "$CONF"
fi
set_conf 'NAME=Jarvis\n'
config_set BRAIN_DIR "$T_TMP/no-such-folder"; name_load
t_case 'read: a brain folder that is missing is the original name, and nothing is made'
assert_eq "$(soa_name 2>&1)-$([ -e "$T_TMP/no-such-folder" ] && echo made)" 'Son of Anton-'
config_set BRAIN_DIR "$BR"

# Reading is cheap: the file is read when it is loaded, not on every call.
set_conf 'NAME=Jarvis\n'; name_load
set_conf 'NAME=Friday\n'
t_case 'cheap: a changed file is not read again by soa_name (only name_load reads it)'
assert_eq "$(soa_name)" 'Jarvis'
name_load
t_case 'cheap: name_load picks the change up'
assert_eq "$(soa_name)" 'Friday'
SOA_NAME_LOADED=0
set_conf 'NAME=Jarvis\n'
t_case 'cheap: a name not loaded yet is loaded by the first soa_name'
assert_eq "$(soa_name)" 'Jarvis'

# ---- saving ---------------------------------------------------------------------------
new_brain '# my settings\n\nNOTES_DIR=notes/daily\n# NAME=old\nOTHER=a=b # not a comment\n  \n'
before="$(commits)"
name_save 'Jarvis' >/dev/null; rc=$?
t_case 'save: a missing NAME line is added at the end, every other byte stays'
assert_eq "$rc-$(dump)" "$(printf '0-# my settings\n\nNOTES_DIR=notes/daily\n# NAME=old\nOTHER=a=b # not a comment\n  \nNAME=Jarvis\n<end>')"
t_case 'save: one new commit'
assert_eq "$(commits)" "$((before + 1))"
t_case 'save: it holds exactly brain.conf'
assert_eq "$(git -C "$BR" show --name-only --format= HEAD)" 'brain.conf'
t_case 'save: the commit message is the plain one'
assert_eq "$(git -C "$BR" log -1 --format=%s)" 'Change what I call my assistant'
t_case 'save: no trailers in the message'
assert_eq "$(git -C "$BR" log -1 --format=%B | grep -c '^[A-Za-z-]*: ')" '0'
t_case 'save: the name on screen is already the new one'
assert_eq "$(soa_name)" 'Jarvis'
t_case 'save: the working file matches the commit'
git -C "$BR" diff --quiet HEAD -- brain.conf; assert_rc $? 0
t_case 'save: no temporary file is left behind'
assert_eq "$(find "$BR" -maxdepth 1 -name '.brain.conf.*' | wc -l | tr -d ' ')" '0'
name_save 'Friday' >/dev/null
t_case 'save: an existing NAME line is replaced in its own place'
assert_eq "$(grep -c '^NAME=' "$CONF")-$(grep '^NAME=' "$CONF")-$(grep -c '^# NAME=old$' "$CONF")" '1-NAME=Friday-1'
before="$(commits)"
name_save 'Friday' >/dev/null; rc=$?
t_case 'save: saving the same name again changes nothing and commits nothing'
assert_eq "$rc-$(commits)" "0-$before"
name_save '  Big    Jarvis ' >/dev/null
t_case 'save: the name is cleaned before it is saved'
assert_eq "$(grep '^NAME=' "$CONF")" 'NAME=Big Jarvis'
name_save 'Son of Anton' >/dev/null; rc=$?
t_case 'save: the original name is saved as an empty NAME= (asked, kept the default)'
assert_eq "$rc-$(grep '^NAME=' "$CONF")-$(soa_name)" '0-NAME=-Son of Anton'
for s in 'a=b' 'x # y' 'cost $5 and $(id)' 'back`tick`' 'say "hi"' '{{BRAIN_NAME}}' 'x}}' '100%s' 'C:\path' 'a|b|' 'x *.md' '\n\t' 'a&b' 'a;b' '-n'; do
    name_save "$s" >/dev/null
    t_case "save: [$s] is written as typed, and read back as typed"
    assert_eq "$(grep -c '^NAME=' "$CONF")-$(grep '^NAME=' "$CONF")-$(soa_name)" "1-NAME=$s-$s"
done
new_brain 'A=1\nTALK=plain\nTALK_NOTE=Call me Sam\n'
name_save 'Jarvis' >/dev/null
t_case 'save: the tone lines are not touched'
assert_eq "$(dump)" "$(printf 'A=1\nTALK=plain\nTALK_NOTE=Call me Sam\nNAME=Jarvis\n<end>')"
talk_save 'Call me Pat' teach >/dev/null
t_case 'save: and a tone change does not touch the name line'
assert_eq "$(dump)" "$(printf 'A=1\nTALK=teach\nTALK_NOTE=Call me Pat\nNAME=Jarvis\n<end>')"
new_brain 'A=1\r\nNAME=Old\r\nB=2\r\n'
name_save 'Jarvis' >/dev/null
t_case 'save: Windows line endings are kept on every line, including the replaced one'
assert_eq "$(dump | od -c | tr -s ' ' | head -3 | tr -d '\n')" "$(printf 'A=1\r\nNAME=Jarvis\r\nB=2\r\n<end>' | od -c | tr -s ' ' | head -3 | tr -d '\n')"
new_brain 'A=1\nB=2'
name_save 'Jarvis' >/dev/null
t_case 'save: a file with no final newline gets one before the added line'
assert_eq "$(dump)" "$(printf 'A=1\nB=2\nNAME=Jarvis\n<end>')"
new_brain 'A=1\nNAME=One\nNAME=Two\n'
name_save 'Jarvis' >/dev/null
t_case 'save: only the first of two NAME lines is changed'
assert_eq "$(dump)" "$(printf 'A=1\nNAME=Jarvis\nNAME=Two\n<end>')"
rm -rf "$BR" "$MARKS"; mkdir -p "$BR"; git init -q -b main "$BR"; printf 'x\n' >"$BR/other.txt"
git -C "$BR" add -A && git -C "$BR" commit -q -m first
before="$(commits)"
name_save 'Jarvis' >/dev/null; rc=$?
t_case 'save: a brain with no brain.conf at all gets one, holding only the NAME line'
assert_eq "$rc-$(dump)-$(commits)-$(git -C "$BR" show --name-only --format= HEAD)" "0-$(printf 'NAME=Jarvis\n<end>')-$((before + 1))-brain.conf"

# ---- refusals: nothing is written when the name is not good ----------------------------
new_brain 'A=1\nNAME=Jarvis\n'
before="$(commits)"
for s in '' '   ' '!!!' "$(chars 31)" $'\x01'; do
    out="$(name_save "$s" 2>&1)"; rc=$?
    t_case "refuse: [$(printf '%s' "$s" | head -c 12 | tr -d '\001')] is refused with a plain line and 'Nothing was changed'"
    assert_eq "$rc-$(printf '%s' "$out" | grep -c 'Nothing was changed\.')" '1-1'
    t_case 'refuse: the file and the history are untouched'
    assert_eq "$(dump)-$(commits)" "$(printf 'A=1\nNAME=Jarvis\n<end>')-$before"
done

# ---- the commit: one file, hooks off, no push ----------------------------------------------
new_brain '# conf\nNOTES_DIR=notes\n'
mkdir -p "$BR/.git/hooks"
for hook in pre-commit commit-msg post-commit prepare-commit-msg; do
    printf '#!/bin/sh\necho %s >>"%s"\n' "$hook" "$MARKS" >"$BR/.git/hooks/$hook"
    chmod +x "$BR/.git/hooks/$hook"
done
printf 'staged\n' >"$BR/staged.txt"; git -C "$BR" add staged.txt
printf 'dirty\n' >"$BR/other.txt"
before="$(commits)"
name_save 'Jarvis' >/dev/null; rc=$?
t_case 'commit: one new commit holding brain.conf only'
assert_eq "$rc-$(commits)-$(git -C "$BR" show --name-only --format= HEAD)" "0-$((before + 1))-brain.conf"
t_case 'commit: no hook ran (all four would have left a mark)'
[ ! -e "$MARKS" ]; assert_rc $? 0
t_case 'commit: a file someone else had staged is still staged, not committed'
assert_eq "$(git -C "$BR" diff --cached --name-only)" 'staged.txt'
t_case 'commit: a changed file is left as it was'
assert_eq "$(git -C "$BR" status --porcelain | grep -v staged.txt | tr -d '\n')" ' M other.txt'

# ---- a failed commit puts the file back -------------------------------------------------------
new_brain '# keep\nNAME=Old\nZ=1\n'
git -C "$BR" rev-parse HEAD >"$BR/.git/MERGE_HEAD"
before="$(commits)"
name_save 'Jarvis' >"$T_TMP/out" 2>&1; rc=$?; out="$(<"$T_TMP/out")"
t_case 'failed commit: reports failure and says nothing was changed'
assert_eq "$rc-$(printf '%s' "$out" | grep -c 'Nothing was changed')" '1-1'
t_case 'failed commit: brain.conf is back exactly as it was'
assert_eq "$(dump)" "$(printf '# keep\nNAME=Old\nZ=1\n<end>')"
t_case 'failed commit: no commit, nothing staged, no temporary file'
assert_eq "$(commits)-$(git -C "$BR" diff --cached --name-only | wc -l | tr -d ' ')-$(find "$BR" -maxdepth 1 -name '.brain.conf.*' | wc -l | tr -d ' ')" "$before-0-0"
t_case 'failed commit: the name on screen is still the old one'
assert_eq "$(soa_name)" 'Old'

# ---- the writer's other refusals ----------------------------------------------------------------
new_brain 'NAME=Old\n'
printf 'NAME=Old\n' >"$T_TMP/real.conf"
rm -f "$CONF"; ln -s "$T_TMP/real.conf" "$CONF"
out="$(name_save 'Jarvis' 2>&1)"; rc=$?
t_case 'refuse: a brain.conf that is a link is not changed'
assert_eq "$rc-$(cat "$T_TMP/real.conf")-$([ -L "$CONF" ] && echo link)" '1-NAME=Old-link'
t_case 'refuse: and the line says so'
assert_contains "$out" 'is a link, so I will not change it. Nothing was changed.'
if [ "$(id -u)" -ne 0 ]; then
    new_brain 'NAME=Old\n'; chmod a-w "$CONF"
    out="$(name_save 'Jarvis' 2>&1)"; rc=$?
    chmod u+w "$CONF"
    t_case 'refuse: a brain.conf that cannot be written is not changed'
    assert_eq "$rc-$(cat "$CONF")" '1-NAME=Old'
    t_case 'refuse: and the line says so'
    assert_contains "$out" 'cannot be written to. Nothing was changed.'
fi
new_brain 'NAME=Old\n'
rm -rf "$BR/.git"
out="$(name_save 'Jarvis' 2>&1)"; rc=$?
t_case 'refuse: a folder that is not a git brain is not changed'
assert_eq "$rc-$(cat "$CONF")" '1-NAME=Old'
t_case 'refuse: and the line says the brain is not ready for saving'
assert_contains "$out" 'Your brain is not ready for saving yet. Nothing was changed.'
config_set BRAIN_DIR "$T_TMP/no-such-folder"
out="$(name_save 'Jarvis' 2>&1)"; rc=$?
t_case 'refuse: a missing brain folder says so and makes nothing'
assert_eq "$rc-$([ -e "$T_TMP/no-such-folder" ] && echo made)-$(printf '%s' "$out" | grep -c 'I cannot find your brain folder. Nothing was changed.')" '1--1'
config_set BRAIN_DIR "$BR"

# ---- the brain lock ------------------------------------------------------------------------------
new_brain 'NAME=Old\n'
rm -f "$T_TMP/held" "$T_TMP/release"
holder() { : >"$T_TMP/held"; while [ ! -e "$T_TMP/release" ]; do sleep 0.1; done; }
( soa_with_lock brain 10 holder ) &
holder_pid=$!
t_wait_for test -e "$T_TMP/held"
before="$(commits)"
out="$(name_save 'Jarvis' 2>&1)"; rc=$?
: >"$T_TMP/release"; wait "$holder_pid"
t_case 'lock: while the brain is busy the save gives up with status 75'
assert_rc "$rc" 75
t_case 'lock: and says the usual line'
assert_contains "$out" 'Your brain is being updated just now. Please try again in a moment.'
t_case 'lock: nothing was written and nothing committed'
assert_eq "$(cat "$CONF")-$(commits)" "NAME=Old-$before"
name_save 'Jarvis' >/dev/null; rc=$?
t_case 'lock: once it is free the same save works'
assert_rc "$rc" 0

# ---- the shared writer itself -----------------------------------------------------------------------
new_brain 'A=1\n'
brain_conf_put 'Two at once' 'ONE=1' 'TWO=2' >/dev/null
t_case 'writer: several keys in one commit, added in the order given'
assert_eq "$(dump)-$(git -C "$BR" log -1 --format=%s)" "$(printf 'A=1\nONE=1\nTWO=2\n<end>')-Two at once"
brain_conf_put 'opt' '?LATER=' 'ONE=uno' >/dev/null
t_case 'writer: an optional key with an empty value is not added, the other is changed'
assert_eq "$(dump)" "$(printf 'A=1\nONE=uno\nTWO=2\n<end>')"
brain_conf_put 'opt' '?TWO=' >/dev/null
t_case 'writer: an optional key that is already there is emptied, not removed'
assert_eq "$(dump)" "$(printf 'A=1\nONE=uno\nTWO=\n<end>')"
for bad in 'lower=1' '1X=1' 'A B=1' 'NOEQUALS' '=x' '?=x' '?' '?=' '??A=x' 'A]=1' 'A=line'$'\n'two $'A\nB=1' '?A B=1'; do
    before="$(commits)"
    out="$(brain_conf_put 'bad' "$bad" 2>&1)"; rc=$?
    t_case "writer: the pair [$(printf '%s' "$bad" | tr '\n' '~')] is refused with status 1 and nothing changes"
    assert_eq "$rc-$(commits)-$(dump)" "1-$before-$(printf 'A=1\nONE=uno\nTWO=\n<end>')"
    t_case "writer: and no bash error is printed, and the brain lock is free straight after ([$(printf '%s' "$bad" | tr '\n' '~')])"
    soa_with_lock brain 1 true; lrc=$?
    assert_eq "$lrc-$(printf '%s' "$out" | grep -c 'bad array subscript')" '0-0'
done
out="$(brain_conf_put 'dup' 'X=1' 'X=2' 2>&1)"; rc=$?
t_case 'writer: the same key twice is refused'
assert_eq "$rc-$(dump)" "1-$(printf 'A=1\nONE=uno\nTWO=\n<end>')"
out="$(brain_conf_put 'none' 2>&1)"; rc=$?
t_case 'writer: no pairs at all is refused'
assert_rc "$rc" 1
t_case 'writer: a value is never read as a path (a value naming a real file stays text)'
brain_conf_put 'path' "ONE=$T_TMP/real.conf" >/dev/null
assert_eq "$(brain_value_get ONE)" "$T_TMP/real.conf"
t_case 'writer: and a value like ../x is just text'
brain_conf_put 'path' 'ONE=../x' >/dev/null
assert_eq "$(brain_value_get ONE)" '../x'

t_finish
