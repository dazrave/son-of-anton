#!/usr/bin/env bash
# More than one brain (lane 2i, A19), section 7: two computers share one brain
# on GitHub (a local bare repository stands in for it). This pins what a person
# sees when (a) only the other computer saved, (b) both saved different
# notes, (c) both changed the same note. Since A22 (lane 2l) the launcher
# brings different notes together by itself and sends them when asked; the
# same note changed in two places is named, nothing is changed, and a chat
# is asked to bring them together.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2154
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_NET_TIMEOUT=3
t_load
ui_init

ORIGIN="$T_TMP/origin.git"
BR="$HOME/Work/my brain"
OTHER="$T_TMP/other"
new_world() {
    rm -rf "$ORIGIN" "$BR" "$OTHER"
    git init -q --bare "$ORIGIN"; git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
    git clone -q "$ORIGIN" "$OTHER" 2>/dev/null
    git -C "$OTHER" symbolic-ref HEAD refs/heads/main
    mkdir -p "$OTHER/notes/daily"
    printf 'one\n' >"$OTHER/notes/daily/a.md"
    git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m first && git -C "$OTHER" push -q -u origin main
    git clone -q "$ORIGIN" "$BR" 2>/dev/null
    config_set BRAIN_DIR "$BR"
}
other_saves() { printf '%s\n' "$2" >"$OTHER/$1"; git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m other && git -C "$OTHER" push -q origin HEAD; }
here_saves() { printf '%s\n' "$2" >"$BR/$1"; git -C "$BR" add -A && git -C "$BR" commit -q -m here; }
LINE_BEHIND='Brain brought up to date (1 new update(s) from GitHub).'
LINE_JOINED='Brain brought up to date: 1 update(s) from GitHub joined with 1 of yours.'
LINE_SAME='The same note was changed here and on GitHub:'
LINE_ASK='Start a chat and say: bring my notes together.'

# (a) only the other computer saved
new_world; other_saves notes/daily/b.md theirs
out="$(brain_update_at_launch 2>&1)"
t_case 'share (a): opening the launcher brings their note in, with one tick line and nothing else'
assert_eq "$(printf '%s' "$out" | tr -s ' ' | sed 's/^ *//')" "✓ $LINE_BEHIND"
t_case 'share (a): their note is here afterwards'
assert_eq "$(cat "$BR/notes/daily/b.md")" 'theirs'
new_world; other_saves notes/daily/b.md theirs; printf 'mine\n' >"$BR/notes/daily/c.md"
out="$(printf 'yy' | brain_save_notes 2>&1)"
t_case 'share (a): Save my notes now (before reopening) saves here, brings their note in, and sends both'
assert_contains "$out" 'Saved 1 file(s) on this computer. Nothing has been sent to GitHub yet.'
assert_contains "$out" "$LINE_JOINED"
assert_eq "$(git -C "$ORIGIN" rev-parse main)|$(git -C "$ORIGIN" show main:notes/daily/b.md)|$(git -C "$ORIGIN" show main:notes/daily/c.md)" "$(git -C "$BR" rev-parse HEAD)|theirs|mine"

# (b) both saved different notes
new_world; other_saves notes/daily/b.md theirs; here_saves notes/daily/c.md mine
out="$(brain_update_at_launch 2>&1)"
t_case 'share (b): opening the launcher brings their note in with mine, and counts what is not sent yet'
assert_contains "$out" "$LINE_JOINED"
assert_contains "$out" '2 saved update(s) have not been sent to GitHub yet.'
t_case 'share (b): both notes are here (theirs added, mine still there)'
assert_eq "$(cat "$BR/notes/daily/b.md")|$(cat "$BR/notes/daily/c.md")" 'theirs|mine'
out="$(printf 'n' | brain_save_notes 2>&1)"
t_case 'share (b): Save my notes now says nothing new to save and asks before sending both saves'
assert_contains "$out" 'Nothing new to save.'
assert_contains "$out" 'Send everything listed above (2 save(s))?'
t_case 'share (b): the person said no, so nothing was sent'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$OTHER" rev-parse HEAD)"
t_case 'share (b): reopening the launcher joins nothing twice: it only counts what is not sent'
out="$(brain_update_at_launch 2>&1)"
assert_eq "$(printf '%s' "$out" | tr -s ' ' | sed 's/^ *//')" '! 2 saved update(s) have not been sent to GitHub yet.'

# (c) both changed the same note
new_world; other_saves notes/daily/a.md theirs; here_saves notes/daily/a.md mine
out="$(brain_update_at_launch 2>&1)"
t_case 'share (c): opening the launcher names the note changed in both places, asks for a chat, and counts the unsent save'
assert_contains "$out" "$LINE_SAME"
assert_contains "$out" 'notes/daily/a.md'
assert_contains "$out" "$LINE_ASK"
assert_contains "$out" '1 saved update(s) have not been sent to GitHub yet.'
t_case 'share (c): my version of the note is untouched'
assert_eq "$(cat "$BR/notes/daily/a.md")" 'mine'
new_world; other_saves notes/daily/a.md theirs; printf 'mine\n' >"$BR/notes/daily/a.md"
out="$(printf 'yy' | brain_save_notes 2>&1)"
t_case 'share (c): Save my notes now saves here, names the note changed in both places, and sends nothing'
assert_contains "$out" 'Saved 1 file(s) on this computer.'
assert_contains "$out" "$LINE_SAME"
assert_contains "$out" "$LINE_ASK"
assert_eq "$(git -C "$ORIGIN" rev-parse main)|$(cat "$BR/notes/daily/a.md")" "$(git -C "$OTHER" rev-parse HEAD)|mine"

t_finish
