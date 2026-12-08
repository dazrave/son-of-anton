#!/usr/bin/env bash
# Your own name for the assistant (A18): where the name shows and where the
# original name stays on purpose. Two explicit lists, so a new "Son of Anton"
# in the code forces a decision:
#   USES_NAME  lines that must call soa_name (and must not hold the literal)
#   KEEPS_NAME lines that keep the original name, each with its reason
# A static test then checks every literal "Son of Anton" in lib/, bin/soa,
# briefs/ and template/ against KEEPS_NAME, and the screens are run with a
# custom name to see the lines in USES_NAME really show it. Everything happens
# inside this test's own temp folder.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2059,SC2319
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=1
t_load
ui_init

# file|text that is on the line|how many lines
USES_NAME=(
    'lib/node.sh|that $(soa_name) did not install, so I will not replace it|1'
    'lib/node.sh|Close $(soa_name) and open it again.|1'
    'lib/node.sh|is still not the one $(soa_name) manages.|1'
    'lib/tidy.sh|$(soa_name) never deletes any of these.|1'
    'lib/setup-shortcut.sh|and $(soa_name) did not make it.|1'
    'lib/setup-shortcut.sh|a terminal program to start $(soa_name) from a shortcut.|1'
    'lib/brain-send.sh|open $(soa_name) again to download them|2'
    'lib/helpers-menu.sh|$(soa_name) cannot give it that access|1'
    'lib/setup.sh|Close and open $(soa_name) to finish the update.|1'
    'bin/soa|is ready. Open it in a terminal window to see the menu.|1'
    'lib/ui.sh|"$UI_MID" "$SOA_NAME_CUSTOM"|1'
    'lib/ui-intro.sh|"$UI_HOT" "$SOA_NAME_CUSTOM"|1'
)

# file|text that is on the line|how many lines|why the original name stays
KEEPS_NAME=(
    'bin/soa|Son of Anton needs a newer bash|1|printed before the libraries are loaded'
    'bin/soa|Son of Anton: opens a calm menu|1|--help names the product'
    'bin/soa|Part of Son of Anton is missing. Please run the Son of Anton installer again.|2|printed before the libraries are loaded, and points at the installer'
    'bin/soa|Son of Anton could not load its files.|1|printed before the libraries are loaded'
    'lib/load.sh|Part of Son of Anton is missing. Please run the Son of Anton installer again.|1|printed while the libraries are being loaded, and points at the installer'
    'lib/providers.sh|Please run the Son of Anton installer again.|1|points the person at the installer'
    'lib/setup-github.sh|Run the Son of Anton installer again, then try here.|1|points the person at the installer'
    'lib/self-update.sh|Please run the Son of Anton installer again.|3|points the person at the installer'
    'lib/self-update.sh|son of anton %s|2|--version names the product and its version'
    'lib/name.sh|SOA_NAME_DEFAULT='"'"'Son of Anton'"'"'|1|this is where the original name is defined'
    'lib/ui.sh|'"'"'son of anton'"'"'|1|the title of the original name, in small letters as it always was (byte for byte as on main)'
    'lib/ui-intro.sh|local word='"'"'son of anton'"'"'|1|the opening title of the original name, as it always was'
    'template/brain/messages/README.md|Son of Anton cannot give it that access; you set it up in the app. In Son of|1|a document in the brain template, read by AIs and by the brain'"'"'s owner'
    'template/brain/AGENTS.md|brain. Son of Anton ignores any setting that breaks these rules and uses the|1|a document in the brain template, read by AIs'
)

# ---- the static check: every literal is accounted for ----------------------------
all_lines() { # file text -> number of lines of FILE holding the fixed TEXT
    grep -cF -- "$2" "$SOA_ROOT/$1"
}
t_case 'places: every USES_NAME entry is found, the expected number of times'
bad=''
for e in "${USES_NAME[@]}"; do
    IFS='|' read -r f text n <<<"$e"
    [ "$(all_lines "$f" "$text")" = "$n" ] || bad+=" [$f:$text]"
done
assert_eq "$bad" ''
t_case 'places: and none of those lines holds the literal original name (any case)'
bad=''
for e in "${USES_NAME[@]}"; do
    IFS='|' read -r f text n <<<"$e"
    grep -F -- "$text" "$SOA_ROOT/$f" | grep -qi 'son of anton' && bad+=" [$f:$text]"
done
assert_eq "$bad" ''
t_case 'places: every KEEPS_NAME entry is found, the expected number of times'
bad=''
for e in "${KEEPS_NAME[@]}"; do
    IFS='|' read -r f text n why <<<"$e"
    [ "$(all_lines "$f" "$text")" = "$n" ] || bad+=" [$f:$text]"
    [ -n "$why" ] || bad+=" [no reason: $f]"
done
assert_eq "$bad" ''

# Every literal in the code (comments excluded) must be on a KEEPS_NAME line.
literals="$(cd "$SOA_ROOT" && grep -rniE 'son of anton' bin/soa lib briefs template providers 2>/dev/null |
    grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | grep -v '^lib/selftest.sh:' || true)"
unlisted=''
while IFS= read -r line; do
    [ -n "$line" ] || continue
    file="${line%%:*}"; rest="${line#*:}"; rest="${rest#*:}"
    found=0
    for e in "${KEEPS_NAME[@]}"; do
        IFS='|' read -r f text _ <<<"$e"
        [ "$f" = "$file" ] && [[ "$rest" == *"$text"* ]] && { found=1; break; }
    done
    [ "$found" = 1 ] || unlisted+="$line"$'\n'
done <<<"$literals"
t_case 'places: every literal Son of Anton in the code is on the KEEPS_NAME list (add a new one to a list, with a reason)'
assert_eq "$unlisted" ''
t_case 'places: the number of literal lines matches the lists (no entry covers a line that is gone)'
want=0
for e in "${KEEPS_NAME[@]}"; do IFS='|' read -r _ _ n _ <<<"$e"; want=$((want + n)); done
assert_eq "$(printf '%s\n' "$literals" | grep -c .)" "$want"
t_case 'places: the briefs never hold the literal name'
assert_eq "$(grep -ric 'son of anton' "$SOA_ROOT/briefs" | grep -vc ':0$')" '0'
t_case 'places: the contract document lists the same keepers (every KEEPS_NAME file is named in section 21)'
sec="$(sed -n '/^## 21\./,$p' "$SOA_ROOT/docs/CONTRACTS.md")"
bad=''
for e in "${KEEPS_NAME[@]}"; do IFS='|' read -r f _ <<<"$e"; case "$sec" in *"$f"*) ;; *) bad+=" $f" ;; esac; done
assert_eq "$bad" ''

# ---- the lines in USES_NAME really show a custom name ----------------------------------
BR="$HOME/Work/brain"
mkdir -p "$BR"; git init -q -b main "$BR"
printf 'NAME=Jarvis\n' >"$BR/brain.conf"; git -C "$BR" add -A; git -C "$BR" commit -q -m first
config_set BRAIN_DIR "$BR"; name_load

out="$(menu_header)"
t_case 'shows: the title under the brain name is the custom name'
assert_contains "$out" 'Jarvis'
t_case 'shows: and no longer son of anton'
assert_not_contains "$out" 'son of anton'
INTRO_H=23 INTRO_W=79
t_case 'shows: the opening title is the custom name'
assert_contains "$(_intro_reveal </dev/null 2>&1)" 'Jarvis'
out="$(helpers_connect_text messages)"
t_case 'shows: the Connect another app screen says who cannot give access'
assert_contains "$out" 'Jarvis cannot give it that access'
mkdir -p "$HOME/.local/bin"; printf '#!/bin/sh\n' >"$HOME/.local/bin/zzfake"
t_case 'shows: the foreign-file warning uses the name'
assert_contains "$(soa_npm_ai_install zzfake pkg Zed 2>&1)" 'that Jarvis did not install'
t_case 'shows: the tidy report ends with the name'
out="$(TMPDIR="$T_TMP/tmp" tidy_report </dev/null 2>&1)"
assert_contains "$out" 'Jarvis never deletes any of these.'
t_case 'shows: no terminal for the shortcut names it'
assert_contains "$(SOA_PLATFORM=linux SOA_TERMINAL_LIST=nosuchterm setup_shortcut_step </dev/null 2>&1)" 'to start Jarvis from a shortcut.'
printf 'foreign\n' >"$HOME/foreign.desktop"
t_case 'shows: a shortcut file this setup did not make names it'
assert_contains "$(printf 'n' | shortcut_write "$HOME/foreign.desktop" 'new content' 2>&1)" 'and Jarvis did not make it.'
t_case 'shows: the foreign file was not replaced'
assert_eq "$(cat "$HOME/foreign.desktop")" 'foreign'
out="$(SOA_INPUT='' "$SOA_ROOT/bin/soa" --no-update </dev/null 2>&1)"
t_case 'shows: the not-a-terminal line of the command names it'
assert_contains "$out" 'Jarvis is ready. Open it in a terminal window to see the menu.'

# ... and the original name is what shows when none is chosen.
printf 'A=1\n' >"$BR/brain.conf"; name_load
out="$(menu_header)"
t_case 'original: the title is son of anton, in small letters as always'
assert_contains "$out" 'son of anton'
t_case 'original: the tidy report and the command say Son of Anton'
assert_contains "$(TMPDIR="$T_TMP/tmp" tidy_report </dev/null 2>&1)" 'Son of Anton never deletes any of these.'
assert_contains "$(SOA_INPUT='' "$SOA_ROOT/bin/soa" --no-update </dev/null 2>&1)" 'Son of Anton is ready.'
t_case 'original: the places that keep the name show it even with a custom name'
printf 'NAME=Jarvis\n' >"$BR/brain.conf"; name_load
out="$("$SOA_ROOT/bin/soa" --help 2>&1; "$SOA_ROOT/bin/soa" --version 2>&1)"
assert_contains "$out" 'Son of Anton: opens a calm menu'
t_case 'original: --version too'
assert_contains "$out" 'son of anton '
t_case 'original: and the --help text does not mention the custom name'
assert_not_contains "$out" 'Jarvis'

t_finish
