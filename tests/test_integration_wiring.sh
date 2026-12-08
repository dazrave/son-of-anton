#!/usr/bin/env bash
# Integration: the merged lanes are wired to the core contract. No "coming
# soon" stand-in is left anywhere (lib/stubs.sh is gone).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
cp "$SOA_ROOT"/providers/*.sh "$T_TMP/providers/"
mkdir -p "$HOME/.config/son-of-anton" "$HOME/Work/brain"
printf 'SETUP_DONE=yes\n' >"$HOME/.config/son-of-anton/config"
# Never the real GitHub tool.
ln -sf "$TESTS_DIR/stubs/gh" "$T_TMP/bin/gh"
t_load
ui_init

# ---- a: no stand-in left for a merged lane --------------------------------
merged='setup_ai_add setup_ai_first_run setup_git_name_step setup_github_step
setup_github_settings brain_link_step brain_settings brain_update_at_launch
brain_save_notes brain_conf_get projects_menu projects_add pair_menu project_path
setup_shortcut_step talk_setup_step'
t_case 'there is no stubs.sh and nothing loads it'
[ ! -e "$SOA_ROOT/lib/stubs.sh" ] && ! grep -q 'stubs.sh' "$SOA_ROOT/lib/load.sh"; assert_rc $? 0
t_case 'every lane function is defined by its own lane file'
missing=''
for f in $merged; do
    grep -qE "^$f\(\)" "$SOA_ROOT"/lib/*.sh || missing="$missing $f"
done
assert_eq "$missing" ''
t_case 'no loaded lane function says "coming soon"'
bad=''
for f in $merged; do declare -f "$f" | grep -q 'ui_coming_soon' && bad="$bad $f"; done
assert_eq "$bad" ''

# The real shortcut step runs inside the real first-time setup (nothing else
# is faked except the other four steps), and makes the entry.
t_case 'setup runs the real shortcut step and makes the apps-menu entry'
printf '#!/bin/sh\nexit 0\n' >"$T_TMP/bin/xterm"; chmod +x "$T_TMP/bin/xterm"
setup_git_name_step() { return 0; }
setup_github_step() { return 0; }
brain_link_step() { return 0; }
name_setup_step() { return 0; }
talk_setup_step() { return 0; }
setup_wizard_ai_step() { return 0; }
careful_setup_step() { return 0; }
config_set BRAIN_NAME 'Wiring notes'
mkdir -p "$HOME/Desktop"
out="$(SOA_PLATFORM=linux SOA_TERMINAL_LIST=xterm XDG_DATA_HOME="$HOME/.local/share" XDG_DESKTOP_DIR="$HOME/Desktop" setup_wizard 2>&1 <<<y)"
assert_contains "$out" 'Shortcut "Wiring notes" is in your apps menu.'
assert_not_contains "$out" 'coming soon'
t_case 'the entry is in the temporary home and names the brain'
assert_contains "$(cat "$HOME/.local/share/applications/son-of-anton.desktop")" 'Name=Wiring notes'
t_case 'the Desktop copy went to the temporary home too'
assert_file "$HOME/Desktop/son-of-anton.desktop"

# A machine may name a real Desktop, apps folder and session bus in its own
# settings. A fresh sandbox must reset all three: here they are decoys, and
# the real shortcut step runs in a child process that starts from them.
decoy="$T_TMP/decoy"
mkdir -p "$decoy/desktop" "$decoy/data"
child_out="$(env XDG_DESKTOP_DIR="$decoy/desktop" XDG_DATA_HOME="$decoy/data" DBUS_SESSION_BUS_ADDRESS="unix:path=$decoy/no-bus" \
    TMPDIR="$T_TMP/tmp" bash -c '
    source "$SOA_ROOT/tests/helpers.sh"; t_sandbox; unset SOA_EXTRA_LIB; t_load; ui_init
    config_set BRAIN_NAME Decoy
    mkdir -p "$HOME/Desktop"; printf "#!/bin/sh\n" >"$T_TMP/bin/xterm"; chmod +x "$T_TMP/bin/xterm"
    SOA_PLATFORM=linux SOA_TERMINAL_LIST=xterm setup_shortcut_step <<<y 2>&1
    [ -f "$HOME/Desktop/son-of-anton.desktop" ] && echo CHILD-DESKTOP-OK
    t_cleanup' 2>&1)"
t_case 'a shortcut made from inherited decoy settings still lands in the sandbox'
assert_contains "$child_out" 'CHILD-DESKTOP-OK'
t_case 'nothing was written to the inherited Desktop or apps folder'
assert_eq "$(find "$decoy/desktop" "$decoy/data" -mindepth 1 | wc -l | tr -d ' ')" '0'

# Every library named in load.sh is required. Each one is taken away in turn
# from a COPY (never the checkout): loading refuses with one plain line, and
# so does the launcher itself (so `soa --selftest` cannot pass either).
mkdir -p "$T_TMP/copy"
cp -r "$SOA_ROOT/bin" "$SOA_ROOT/lib" "$SOA_ROOT/providers" "$T_TMP/copy/"
want='Part of Son of Anton is missing. Please run the Son of Anton installer again.'
bad=''; badsoa=''; badmsg=''
names="$(bash -c 'source "$SOA_ROOT/lib/load.sh"; printf "%s\n" "${SOA_CORE_LIBS[@]}" "${SOA_LANE_LIBS[@]}"')"
count=0
while IFS= read -r name; do
    [ -n "$name" ] || continue
    count=$((count + 1))
    mv "$T_TMP/copy/lib/$name.sh" "$T_TMP/copy/$name.away"
    got="$(SOA_ROOT="$T_TMP/copy" bash -c 'source "$SOA_ROOT/lib/load.sh"; soa_load_libs' 2>&1 >/dev/null)"; rc=$?
    [ "$got" = "$want" ] && [ "$rc" -ne 0 ] || bad+=" $name"
    got="$(env TMPDIR="$T_TMP/tmp" SOA_INPUT=pipe bash "$T_TMP/copy/bin/soa" --selftest 2>&1 >/dev/null)"; rc=$?
    [ "$got" = "$want" ] && [ "$rc" -ne 0 ] || badsoa+=" $name"
    got="$(env TMPDIR="$T_TMP/tmp" SOA_INPUT=pipe bash "$T_TMP/copy/bin/soa" msg check 2>&1 </dev/null)"; rc=$?
    [ "$got" = "$want" ] && [ "$rc" -ne 0 ] || badmsg+=" $name"
    mv "$T_TMP/copy/$name.away" "$T_TMP/copy/lib/$name.sh"
done <<<"$names"
t_case 'every named library is required: loading stops with the plain line'
assert_eq "$bad" ''
t_case 'every named library is required: soa --selftest fails with the same line'
assert_eq "$badsoa" ''
# The AI files the launcher expects, and the two files bin/soa loads itself.
badprov=''
for name in $(bash -c 'source "$SOA_ROOT/lib/load.sh"; printf "%s\n" "${SOA_PROVIDER_FILES[@]}"'); do
    mv "$T_TMP/copy/providers/$name.sh" "$T_TMP/copy/$name.away"
    got="$(env TMPDIR="$T_TMP/tmp" SOA_INPUT=pipe bash "$T_TMP/copy/bin/soa" --selftest 2>&1 >/dev/null)"; rc=$?
    [ "$got" = "$want" ] && [ "$rc" -ne 0 ] || badprov+=" $name"
    mv "$T_TMP/copy/$name.away" "$T_TMP/copy/providers/$name.sh"
done
t_case 'every AI file the launcher expects is required: soa --selftest fails with the same line'
assert_eq "$badprov" ''
badbin=''
for name in load selftest; do
    mv "$T_TMP/copy/lib/$name.sh" "$T_TMP/copy/$name.away"
    got="$(env TMPDIR="$T_TMP/tmp" SOA_INPUT=pipe bash "$T_TMP/copy/bin/soa" --selftest 2>&1)"; rc=$?
    [ "$got" = "$want" ] && [ "$rc" -ne 0 ] || badbin+=" ${name}:${got}"
    mv "$T_TMP/copy/$name.away" "$T_TMP/copy/lib/$name.sh"
done
t_case 'load.sh and selftest.sh missing: exactly the one plain line, no "No such file", non-zero'
assert_eq "$badbin" ''
t_case 'brain-send.sh (loaded indirectly) is in the required list'
bash -c 'source "$SOA_ROOT/lib/load.sh"; printf "%s\n" "${SOA_LANE_LIBS[@]}"' | grep -qx brain-send; assert_rc $? 0

# A file added to lib/ later cannot be forgotten: each one is required by the
# lists in load.sh, loaded by bin/soa itself (load, selftest), or named in the
# allow-list below. The allow-list is for files that are deliberately optional;
# it is expected to stay empty.
OPTIONAL_LIBS=()
listed=" $(bash -c 'source "$SOA_ROOT/lib/load.sh"; echo "${SOA_CORE_LIBS[@]} ${SOA_LANE_LIBS[@]}"') load selftest ${OPTIONAL_LIBS[*]:-} "
unlisted=''
for f in "$SOA_ROOT"/lib/*.sh; do
    n="$(basename "$f" .sh)"
    case "$listed" in *" $n "*) ;; *) unlisted+=" $n" ;; esac
done
t_case 'every file in lib/ is required by load.sh, loaded by bin/soa, or on the (empty) optional list'
assert_eq "$unlisted" ''
t_case 'the optional list is empty'
assert_eq "${#OPTIONAL_LIBS[@]}" 0

t_case 'every named library is required: soa msg check prints only the same line and fails'
assert_eq "$badmsg" ''
t_case 'the loop really covered the libraries (not an empty list)'
[ "$count" -ge 20 ] && t_ok || t_bad "only $count"
t_case 'with nothing missing the copy loads and passes its self-check'
env TMPDIR="$T_TMP/tmp" bash "$T_TMP/copy/bin/soa" --selftest >/dev/null 2>&1; assert_rc $? 0

# Screens the launcher can reach without a real AI: none says "coming soon".
t_only_stubs claude
for keys in '40' '50' 's10' 's20' 's30' 's70' 's90'; do
    t_run_keys "${keys}00"
    t_case "screen $keys does not say coming soon"
    assert_not_contains "$T_OUT" 'coming soon'
done

# ---- g: one single-pass renderer, no wrapper around it ---------------------
t_case 'no second brief renderer (core brief_render is already single pass)'
declare -F _brief_fill >/dev/null; assert_rc $? 1
printf 'a={{A}} b={{B}}\n' >"$T_TMP/tpl.md"
t_case 'brief_render never rescans a value that looks like another key'
assert_eq "$(brief_render "$T_TMP/tpl.md" 'A={{B}}' 'B=ok')" 'a={{B}} b=ok'
t_case 'brief_render leaves an empty or odd placeholder as written'
printf 'x {{}} {{@}} {{odd {{A}}}}\n' >"$T_TMP/tpl2.md"
assert_eq "$(brief_render "$T_TMP/tpl2.md" 'A=1')" 'x {{}} {{@}} {{odd {{A}}}}'

t_finish
