#!/usr/bin/env bash
# More than one brain (lane 2i, A19): --brain, SOA_BRAIN inherited by a chat's
# `soa msg` and `soa second-opinion`, and what is refused.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2154
source "$(dirname "$0")/helpers.sh"
t_sandbox
source "$(dirname "$0")/msg_world.sh"
source "$(dirname "$0")/brains_lib.sh"
t_load
ui_init
soa="$SOA_ROOT/bin/soa"

# Two brains with two different online copies: A = $BR (origin), B = $BR3 (origin3).
new_world
ORIGIN3="$T_TMP/origin3.git"; BR3="$HOME/Work/brain three"
git init -q --bare "$ORIGIN3"; git -C "$ORIGIN3" symbolic-ref HEAD refs/heads/main
git clone -q "$ORIGIN3" "$T_TMP/seed3" 2>/dev/null; git -C "$T_TMP/seed3" symbolic-ref HEAD refs/heads/main
mkdir -p "$T_TMP/seed3/notes"; printf 'x\n' >"$T_TMP/seed3/notes/a.md"
git -C "$T_TMP/seed3" add -A && git -C "$T_TMP/seed3" commit -q -m first && git -C "$T_TMP/seed3" push -q -u origin main
git clone -q "$ORIGIN3" "$BR3" 2>/dev/null
printf 'a\t%s\tOffice\nb\t%s\tHome\n' "$BR" "$BR3" >"$CFG1/brains.tsv"
printf 'BRAIN_DIR=%s\nBRAIN_NAME=Home\nSETUP_DONE=yes\n' "$BR3" >"$CFG1/config"   # the usual brain is B
export SOA_CONFIG_DIR="$CFG1"
online3() { git -C "$ORIGIN3" ls-tree --name-only refs/heads/main -- messages/ 2>/dev/null; }

# ---- soa msg in a chat belongs to the chat's brain -----------------------------------
t_case 'msg: a message sent from a chat in brain A lands in A even though the usual brain is now B'
printf 'hello from a\n' | SOA_BRAIN=a "$soa" msg send --as voice --to network-engineer >/dev/null 2>&1
assert_eq "$(online_files | grep -c '\.md$')|$(online3 | grep -c '\.md$')" '1|0'
t_case 'msg: with no SOA_BRAIN it is the usual brain (B), as before'
printf 'hello from b\n' | env -u SOA_BRAIN "$soa" msg send --as voice --to network-engineer >/dev/null 2>&1
assert_eq "$(online_files | grep -c '\.md$')|$(online3 | grep -c '\.md$')" '1|1'
t_case 'msg: SOA_BRAIN names a brain that is not on the list: refused, plain line, non-zero'
out="$(printf 'lost\n' | SOA_BRAIN=gone "$soa" msg send --as voice --to network-engineer 2>&1)"; rc=$?
assert_eq "$([ "$rc" -ne 0 ] && echo bad || echo ok)" bad
assert_contains "$out" "not on this computer's list"
t_case 'msg: and it did not fall back to either brain'
assert_eq "$(online_files | grep -c '\.md$')|$(online3 | grep -c '\.md$')" '1|1'
t_case 'msg: a SOA_BRAIN that is not even a safe word is refused the same way'
out="$(printf 'x\n' | SOA_BRAIN='../a' "$soa" msg list 2>&1)"; rc=$?
assert_eq "$([ "$rc" -ne 0 ] && echo refused)" refused
t_case 'msg: and the refusal line is the plain one'
assert_contains "$out" "not on this computer's list"
ida="$(online_files | grep '\.md$' | head -1)"; ida="${ida##*/}"; ida="${ida%.md}"
idb="$(online3 | grep '\.md$' | head -1)"; idb="${idb##*/}"; idb="${idb%.md}"
t_case 'msg: the two brains hold different messages (so the list check below can tell them apart)'
assert_eq "$([ -n "$ida" ] && [ -n "$idb" ] && [ "$ida" != "$idb" ] && echo different)" different
lista="$(SOA_BRAIN=a "$soa" msg list 2>&1)"; listb="$(SOA_BRAIN=b "$soa" msg list 2>&1)"
t_case 'msg: list reads the brain the chat is in (a sees only its own message)'
assert_contains "$lista" "$ida"
assert_not_contains "$lista" "$idb"
t_case 'msg: list reads the brain the chat is in (b sees only its own message)'
assert_contains "$listb" "$idb"
assert_not_contains "$listb" "$ida"
t_case 'second opinion: SOA_BRAIN not on the list is refused too, and nothing starts'
: >"$STUB_LOG"
out="$(SOA_BRAIN=gone "$soa" second-opinion --ai claude --ask "$T_TMP/q.md" 2>&1)"; rc=$?
assert_eq "$([ "$rc" -ne 0 ] && echo refused)|$(t_stub_log)" 'refused|'
assert_contains "$out" "not on this computer's list"

# ---- a chat started from a window carries its brain -----------------------------------
export ENV_LOG="$T_TMP/env.log"
t_stub claude <<'EOS'
#!/bin/sh
case "${1:-}" in
    --version) echo '9.9.9 (Claude Code)'; exit 0 ;;
    auth) echo '{"loggedIn": true}'; exit 0 ;;
esac
printf 'BRAIN=%s IN=%s\n' "$SOA_BRAIN" "$(pwd -P)" >>"$ENV_LOG"
EOS
config_set CAREFUL ask
t_case 'window: a chat started from a window sees that window brain in SOA_BRAIN'
printf '121x0' | "$soa" --no-update --brain a >/dev/null 2>&1
assert_eq "$(cat "$T_TMP/env.log" 2>/dev/null)" "BRAIN=a IN=$(cd -P "$BR" && pwd -P)"
t_case 'window: and that start left the usual brain alone'
assert_eq "$(config_get BRAIN_NAME)" 'Home'
rm -f "$T_TMP/env.log"

# A chat started after a switch in the same window runs in the NEW brain's folder.
printf 'a\t%s\tOffice\nb\t%s\tHome\n' "$BR" "$BR3" >"$CFG1/brains.tsv"
last_chat() { tail -1 "$T_TMP/env.log" 2>/dev/null; }
reset_usual() { printf 'BRAIN_DIR=%s\nBRAIN_NAME=Home\nSETUP_DONE=yes\nCAREFUL=ask\n' "$BR3" >"$CFG1/config"; : >"$T_TMP/env.log"; }
reset_usual
printf 'B1121x0' | "$soa" --no-update --brain a >/dev/null 2>&1
t_case 'switch then chat (B row): the stub AI ran in the NEW brain folder with the NEW SOA_BRAIN'
assert_eq "$(last_chat)" "BRAIN=b IN=$(cd -P "$BR3" && pwd -P)"
reset_usual
printf '\t121x0' | "$soa" --no-update --brain a >/dev/null 2>&1
t_case 'switch then chat (Tab): the stub AI ran in the NEW brain folder with the NEW SOA_BRAIN'
assert_eq "$(last_chat)" "BRAIN=b IN=$(cd -P "$BR3" && pwd -P)"

# Two windows: window 2 switches (and so makes its brain the usual one), then
# window 1 starts a chat. It runs in window 1's ORIGINAL brain folder.
BR5="$HOME/Work/brain five"; mkdir -p "$BR5"
printf 'a\t%s\tOffice\nb\t%s\tHome\nc\t%s\tFive\n' "$BR" "$BR3" "$BR5" >"$CFG1/brains.tsv"
reset_usual
fifo="$T_TMP/w1.fifo"; mkfifo "$fifo"
"$soa" --no-update --brain a <"$fifo" >"$T_TMP/w1.out" 2>&1 &
w1=$!
exec 7>"$fifo"
t_wait_for grep -q 'son of anton' "$T_TMP/w1.out"
printf 'B2x0' | "$soa" --no-update >/dev/null 2>&1      # window 2 starts in Home (b), goes to Five (c)
t_case 'two windows: window 2 made Five the usual brain'
assert_eq "$(config_get BRAIN_NAME)" Five
: >"$T_TMP/env.log"
printf '121x0' >&7
exec 7>&-
wait "$w1"
t_case 'two windows: window 1 chat ran in window 1 own brain folder, with its own SOA_BRAIN'
assert_eq "$(last_chat)" "BRAIN=a IN=$(cd -P "$BR" && pwd -P)"

# ---- --brain ------------------------------------------------------------------------------
printf 'BRAIN_DIR=%s\nBRAIN_NAME=Home\nSETUP_DONE=yes\n' "$BR3" >"$CFG1/config"   # the usual brain is B again
cfg_before="$(cat "$CFG1/config")"
t_run_keys '0' --brain a
t_case '--brain ID: opens in that brain'
assert_contains "$T_OUT" 'Office'
assert_rc "$T_RC" 0
t_case '--brain ID: the usual brain is NOT changed'
assert_eq "$(cat "$CFG1/config")" "$cfg_before"
t_run_keys '0' --brain office
t_case '--brain NAME: an exact name works, ASCII case ignored'
assert_contains "$T_OUT" 'Office'
t_run_keys '0' --brain nope
t_case '--brain: an unknown brain is refused, listing the brains by name, exit 1'
assert_rc "$T_RC" 1
assert_contains "$T_OUT" 'I do not know a brain called nope'
assert_contains "$T_OUT" 'Office'
assert_contains "$T_OUT" 'Home'
t_case '--brain: a brain name that more than one brain has is not guessed'
printf 'a\t%s\tTwin\nb\t%s\tTwin\n' "$BR" "$BR3" >"$CFG1/brains.tsv"
t_run_keys '0' --brain twin
assert_rc "$T_RC" 1
t_case '--brain: but its id still works'
t_run_keys '0' --brain b
assert_rc "$T_RC" 0
t_case '--brain with nothing after it is refused'
t_run_keys '0' --brain
assert_rc "$T_RC" 2
t_case '--brain is in --help'
assert_contains "$("$soa" --help)" '--brain'
printf 'a\t%s\tOffice\nb\t%s\tHome\n' "$BR" "$BR3" >"$CFG1/brains.tsv"
t_case 'inherited SOA_BRAIN: a normal start uses it'
T_OUT="$(printf '0' | SOA_BRAIN=a "$soa" --no-update 2>&1)"
assert_contains "$T_OUT" 'Office'
t_case 'inherited SOA_BRAIN: a bad one is ignored with one plain line and the usual brain opens'
T_OUT="$(printf '0' | SOA_BRAIN=zzz "$soa" --no-update 2>&1)"; rc=$?
assert_eq "$rc" 0
assert_contains "$T_OUT" 'is not on the list, so I opened your usual brain'
assert_contains "$T_OUT" 'Home'
t_case '--brain wins over an inherited SOA_BRAIN'
T_OUT="$(printf '0' | SOA_BRAIN=b "$soa" --no-update --brain a 2>&1)"
assert_contains "$T_OUT" 'Office'

t_finish
