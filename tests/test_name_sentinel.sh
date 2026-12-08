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
    mkdir -p "$T_TMP/fakebin"; printf '#!/bin/sh\n' | t_stub_in "$T_TMP/fakebin" zzupd
    PATH="$T_TMP/fakebin:$PATH" soa_npm_ai_update zzupd pkg Zed >"$SHOTS/node-update.txt" 2>&1
)
# Settings, Update now, after an update with no way to restart: it asks the
# person to close and open the launcher by its name.
(
    selfupdate_launcher() { return "$SOA_UPDATE_RESTART"; }
    soa_update_whats_new() { return 1; }
    tools_update_now() { :; }
    unset SOA_ORIGINAL_ARGS
    settings_update_now >"$SHOTS/update-close.txt" 2>&1 </dev/null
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
      node-foreign node-window node-update send-state send-push update-close)
BOXED=(header banner namescreen)    # screens that draw a box next to where the name goes
LAST=(banner opening namescreen)    # screens where (b) applies: nothing after the name

strip() { sed $'s/\033\\[[0-9;]*[A-Za-z]//g' "$1"; }
for id in "${MUST[@]}"; do
    t_case "sentinel [$id]: the screen was rendered and does carry the name"
    grep -aq "$SENT" "$SHOTS/$id.txt"; assert_rc $? 0
done
t_case 'sentinel [update-close]: the name is whole, on a plain line of its own sentence'
assert_eq "$(strip "$SHOTS/update-close.txt" | grep -a "$SENT" | sed -E "s/^ +[^ ]+ //")" "Close and open $SENT to finish the update."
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

# ---- the covered call sites equal the occurrences found in lib/ and bin/ -------------------
# One entry per call of the name: file|what it is|the shot that renders it|mode.
# mode "must": the shot contains the sentinel; "default": the call is in the
# default-name branch, so its shot must show Son of Anton and no sentinel after it.
COVERED=(
    'bin/soa|is ready line|ready|must'
    'lib/brain-send.sh|push refused, newer notes|send-push|must'
    'lib/brain-send.sh|destination state, newer notes|send-state|must'
    'lib/helpers-menu.sh|Connect another app text|connect|must'
    'lib/name.sh|the question hint (the current name)|ask|must'
    'lib/name.sh|saved: From now on I am called|saved|must'
    'lib/name.sh|saved: I will keep the name (default branch)|original|default'
    'lib/name.sh|the Name screen line|namescreen|must'
    'lib/name.sh|setup step: Your brain calls this|setupstep|must'
    'lib/node.sh|a file that is not ours|node-foreign|must'
    'lib/node.sh|this window cannot see it|node-window|must'
    'lib/node.sh|not the copy the launcher manages|node-update|must'
    'lib/setup.sh|Update now: close and open it again|update-close|must'
    'lib/setup-shortcut.sh|a file this setup did not make|shortcut-foreign|must'
    'lib/setup-shortcut.sh|no terminal program found|shortcut-noterm|must'
    'lib/tidy.sh|never deletes any of these|tidy|must'
    'lib/ui-intro.sh|the opening screen|opening|must'
    'lib/ui.sh|the line under the banner|banner|must'
)
# calls_in FILE: how many times the name is called in FILE (comments left out):
# every $(soa_name) plus every $SOA_NAME_CUSTOM (name.sh keeps its own state in
# SOA_NAME_CUSTOM, so there only $(soa_name) is a call). Occurrences, not lines.
calls_in() {
    local body a b
    body="$(grep -vE '^[[:space:]]*#' "$1")"
    a="$(printf '%s\n' "$body" | grep -o '\$(soa_name)' | wc -l)"
    b="$(printf '%s\n' "$body" | grep -o '\$SOA_NAME_CUSTOM' | wc -l)"
    case "$1" in */lib/name.sh) b=0 ;; esac
    printf '%s' "$((a + b))"
}
# declared_in LABEL: how many entries of COVERED name this file.
declared_in() { local c n=0; for c in "${COVERED[@]}"; do [ "${c%%|*}" = "$1" ] && n=$((n + 1)); done; printf '%s' "$n"; }
# coverage_gaps: the files whose number of calls differs from the number declared.
coverage_gaps() {
    local f rel bad=''
    for f in "$SOA_ROOT"/lib/*.sh "$SOA_ROOT"/bin/soa; do
        rel="${f#"$SOA_ROOT"/}"
        [ "$(calls_in "$f")" = "$(declared_in "$rel")" ] || bad+=" $rel"
    done
    printf '%s' "$bad"
}
t_case 'sentinel: the number of calls of the name in each file equals the number of covered entries (add a new one here)'
assert_eq "$(coverage_gaps)" ''
t_case 'sentinel: no entry names a file that is not there or has no call'
bad=''
for c in "${COVERED[@]}"; do f="${c%%|*}"; [ -f "$SOA_ROOT/$f" ] && [ "$(calls_in "$SOA_ROOT/$f")" -gt 0 ] || bad+=" $f"; done
assert_eq "$bad" ''
# Every entry's shot was rendered, and shows what the entry says.
for c in "${COVERED[@]}"; do
    IFS='|' read -r f what shot mode <<<"$c"
    t_case "covered [$f: $what]: its shot [$shot] was rendered"
    [ -s "$SHOTS/$shot.txt" ]; assert_rc $? 0
    if [ "$mode" = must ]; then
        t_case "covered [$f: $what]: and it contains the sentinel"
        grep -aq "$SENT" "$SHOTS/$shot.txt"; assert_rc $? 0
    else
        t_case "covered [$f: $what]: and it shows the original name, no sentinel after it"
        out="$(strip "$SHOTS/$shot.txt")"; after="${out#*I will keep the name Son of Anton.}"
        [ "$after" != "$out" ]; assert_rc $? 0
        case "$after" in *"$SENT"*) t_bad 'name shown' ;; *) t_ok ;; esac
    fi
done
# No rendered shot that is not covered by an entry (or listed as a screen of its own).
OWN_SCREENS=(header settings namescreen setupstep ask saved original)
t_case 'covered: every rendered shot is covered by an entry or is a named screen of its own'
bad=''
for f in "$SHOTS"/*.txt; do
    id="$(basename "$f" .txt)"; ok=0
    for c in "${COVERED[@]}"; do IFS='|' read -r _ _ sh _ <<<"$c"; [ "$sh" = "$id" ] && ok=1; done
    for sh in "${OWN_SCREENS[@]}"; do [ "$sh" = "$id" ] && ok=1; done
    [ "$ok" = 1 ] || bad+=" $id"
done
assert_eq "$bad" ''

# Regression: two calls joined on one line plus one new call nobody renders must
# be seen. The fixture is a copy of a covered file in this test's own folder.
FXR="$T_TMP/fxroot"; mkdir -p "$FXR/lib"
cp "$SOA_ROOT/lib/tidy.sh" "$FXR/lib/tidy.sh"
t_case 'regression: the copy of tidy.sh counts the same as the real file'
assert_eq "$(calls_in "$FXR/lib/tidy.sh")" "$(calls_in "$SOA_ROOT/lib/tidy.sh")"
printf '%s\n' 'extra() { ui_note "$(soa_name) and $(soa_name) on one line"; }' 'more() { ui_note "$(soa_name)"; }' >>"$FXR/lib/tidy.sh"
t_case 'regression: two calls joined on one line plus one new call add three occurrences, not two lines'
assert_eq "$(( $(calls_in "$FXR/lib/tidy.sh") - $(calls_in "$SOA_ROOT/lib/tidy.sh") ))" '3'
t_case 'regression: so the accounting no longer matches the declared entries (it would fail)'
[ "$(calls_in "$FXR/lib/tidy.sh")" != "$(declared_in lib/tidy.sh)" ]; assert_rc $? 0

t_finish
