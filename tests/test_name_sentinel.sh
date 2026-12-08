#!/usr/bin/env bash
# Your own name for the assistant (A18, round 4): the dynamic proof that the name
# never sits in a box or a menu row. The name is set to a sentinel that cannot
# occur anywhere else; every screen and message of the launcher that can carry
# the name is rendered, and for each one:
#   (a) the sentinel never shares a line with a box or border character, and is
#       never inside a menu row ("[k]  label  note");
#   (b) in the banner, the opening screen and the Name screen, nothing but
#       optional punctuation follows it on its line;
#   (c) every screen expected to carry the name does contain it (so the test
#       cannot pass by rendering nothing).
# The list of call sites covered is checked against a grep of lib/ and bin/, so
# a new call site forces someone to add it here. Inside this test's own temp
# folder only.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2059,SC2319,SC2088
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=1
t_load
ui_init

SENT=ZQXJARVISQXZ
BR="$HOME/Work/brain"
CONF="$BR/brain.conf"
rm -rf "$BR"; mkdir -p "$BR"; git init -q -b main "$BR"
printf 'A=1\nNAME=%s\n' "$SENT" >"$CONF"
git -C "$BR" add -A && git -C "$BR" commit -q -m first
config_set BRAIN_DIR "$BR"
name_load
SHOTS="$T_TMP/shots"; mkdir -p "$SHOTS"
INTRO_H=23 INTRO_W=79

# ---- render every screen that may carry the name -----------------------------------
# Each shot: ID -> file. "Bx" = box rule (b) also applies (the name is last on its line).
shot() { local id="$1"; shift; "$@" >"$SHOTS/$id.txt" 2>&1 </dev/null; }
shot_in() { local id="$1" keys="$2"; shift 2; printf '%b' "$keys" | "$@" >"$SHOTS/$id.txt" 2>&1; }

shot header        menu_header
shot banner        ui_banner 'my brain'
shot opening       _intro_reveal
shot_in settings   '0' settings_menu
shot_in namescreen 'n00' settings_menu
shot_in setupstep  '' name_setup_step
# Asking, saving, and going back to the original name.
shot_in ask        '\n' _name_ask
printf 'A=1\n' >"$CONF"; git -C "$BR" commit -qam clear; name_load
shot_in saved      'n1'"$SENT"'\n00' settings_menu
shot_in original   'n2\n00' settings_menu
printf 'A=1\nNAME=%s\n' "$SENT" >"$CONF"; git -C "$BR" commit -qam again; name_load
TMPDIR="$T_TMP/tmp" tidy_report >"$SHOTS/tidy.txt" 2>&1 </dev/null
helpers_connect_text messages >"$SHOTS/connect.txt" 2>&1
SOA_PLATFORM=linux SOA_TERMINAL_LIST=nosuchterm setup_shortcut_step >"$SHOTS/shortcut-noterm.txt" 2>&1 </dev/null
printf 'foreign\n' >"$HOME/foreign.desktop"
printf 'n' | shortcut_write "$HOME/foreign.desktop" 'new content' >"$SHOTS/shortcut-foreign.txt" 2>&1
SOA_INPUT='' "$SOA_ROOT/bin/soa" --no-update >"$SHOTS/ready.txt" 2>&1 </dev/null
# The node messages, with the installing steps standing in.
mkdir -p "$HOME/.local/bin"; printf '#!/bin/sh\n' >"$HOME/.local/bin/zzfake"
soa_npm_ai_install zzfake pkg Zed >"$SHOTS/node-foreign.txt" 2>&1
(
    soa_need_node() { return 0; }; soa_npm_install() { return 0; }
    soa_npm_ai_install zzabsent pkg Zed >"$SHOTS/node-window.txt" 2>&1
)
(
    soa_need_node() { return 0; }
    npm() { :; }
    soa_npm_is_ours() { [ ! -e "$T_TMP/not-ours" ]; }
    soa_npm_install() { : >"$T_TMP/not-ours"; }
    mkdir -p "$T_TMP/fakebin"; printf '#!/bin/sh\n' >"$T_TMP/fakebin/zzupd"; chmod +x "$T_TMP/fakebin/zzupd"
    PATH="$T_TMP/fakebin:$PATH" soa_npm_ai_update zzupd pkg Zed >"$SHOTS/node-update.txt" 2>&1
)
# The brain-send messages: a destination that has newer notes (the state line,
# and a real refused push).
(BRAIN_DEST_STATE=ahead _brain_explain_state >"$SHOTS/send-state.txt" 2>&1)
BARE="$T_TMP/bare.git"; git init -q --bare -b main "$BARE"
git clone -q "$BARE" "$T_TMP/other" 2>/dev/null
( cd "$T_TMP/other" && git checkout -q -b main 2>/dev/null; printf 'x\n' >f; git add f; git -c user.name=t -c user.email=t@t commit -q -m other; git push -q origin main 2>/dev/null )
sha="$(git -C "$BR" rev-parse HEAD)"
_brain_push_exact "$BR" "$BARE" main "$sha" origin main >"$SHOTS/send-push.txt" 2>&1 </dev/null

# ---- expected: which shots carry the name --------------------------------------------
MUST=(header banner opening namescreen setupstep ask saved tidy connect shortcut-noterm shortcut-foreign ready \
      node-foreign node-window node-update send-state send-push)
BOXED=(header banner namescreen)    # screens that draw a box next to where the name goes
LAST=(banner opening namescreen)    # screens where (b) applies: nothing after the name

strip() { sed $'s/\033\\[[0-9;]*[A-Za-z]//g' "$1"; }
for id in "${MUST[@]}"; do
    t_case "sentinel [$id]: the screen was rendered and does carry the name"
    grep -aq "$SENT" "$SHOTS/$id.txt"; assert_rc $? 0
done
t_case 'sentinel [original]: going back to the original name shows Son of Anton and no sentinel'
out="$(strip "$SHOTS/original.txt")"
case "$out" in *"I will keep the name Son of Anton."*) ;; *) t_bad 'no keep line' ;; esac
after="${out#*I will keep the name Son of Anton.}"
case "$after" in *"$SENT"*) t_bad 'name still shown after going back' ;; *) t_ok ;; esac

# (a) on every shot, whatever its name
for f in "$SHOTS"/*.txt; do
    id="$(basename "$f" .txt)"
    t_case "sentinel [$id]: never on a line with a box or border character"
    assert_eq "$(strip "$f" | grep -a "$SENT" | grep -ac '[║╔╗╚╝╠╣═│┌┐└┘─]')" '0'
    t_case "sentinel [$id]: never inside a menu row"
    assert_eq "$(strip "$f" | grep -a "$SENT" | grep -acE '\[[A-Z0-9]\]  ')" '0'
done
# (b) the plain-line screens: nothing but punctuation after the name
for id in "${LAST[@]}"; do
    t_case "sentinel [$id]: on its line nothing but optional punctuation follows the name"
    assert_eq "$(strip "$SHOTS/$id.txt" | grep -a "$SENT" | grep -acv "${SENT}[[:punct:]]*[[:space:]]*\$")" '0'
done
t_case 'sentinel: and the opening screen is exactly one plain name'
assert_eq "$(strip "$SHOTS/opening.txt" | tr -d '\n')" "$SENT"

# ---- the covered call sites equal the grep of lib/ and bin/ ----------------------------
# file|how many lines call the name there (a comment is not a call). name.sh
# counts $(soa_name) only: its other mentions of the stored name are not screens.
COVERED=(
    'bin/soa|1|ready'
    'lib/brain-send.sh|2|send-push, send-state'
    'lib/helpers-menu.sh|1|connect'
    'lib/name.sh|5|ask, saved, original (default branch), namescreen, setupstep'
    'lib/node.sh|3|node-foreign, node-window, node-update'
    'lib/setup-shortcut.sh|2|shortcut-noterm, shortcut-foreign'
    'lib/tidy.sh|1|tidy'
    'lib/ui-intro.sh|1|opening'
    'lib/ui.sh|1|banner, header'
)
found=''
while IFS= read -r f; do
    rel="${f#"$SOA_ROOT"/}"
    case "$rel" in lib/name.sh) pat='\$\(soa_name\)' ;; *) pat='\$\(soa_name\)|SOA_NAME_CUSTOM' ;; esac
    n="$(grep -vE '^[[:space:]]*#' "$f" | grep -cE "$pat")"
    [ "$n" = 0 ] || found+="$rel|$n"$'\n'
done < <(ls "$SOA_ROOT"/lib/*.sh "$SOA_ROOT"/bin/soa)
declared=''
for c in "${COVERED[@]}"; do IFS='|' read -r f n _ <<<"$c"; declared+="$f|$n"$'\n'; done
t_case 'sentinel: the call sites this test covers are exactly the ones grep finds (add a new one here)'
assert_eq "$(printf '%s' "$found" | sort)" "$(printf '%s' "$declared" | sort)"

t_finish
