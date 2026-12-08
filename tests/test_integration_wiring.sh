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
setup_shortcut_step'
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
setup_wizard_ai_step() { return 0; }
config_set BRAIN_NAME 'Wiring notes'
out="$(SOA_PLATFORM=linux SOA_TERMINAL_LIST=xterm XDG_DATA_HOME="$HOME/.local/share" setup_wizard 2>&1 <<<y)"
assert_contains "$out" 'Shortcut "Wiring notes" is in your apps menu.'
assert_not_contains "$out" 'coming soon'
t_case 'the entry is in the temporary home and names the brain'
assert_contains "$(cat "$HOME/.local/share/applications/son-of-anton.desktop")" 'Name=Wiring notes'
t_case 'a missing lane file does not stop the libraries loading'
mkdir -p "$T_TMP/copy"
cp -r "$SOA_ROOT/lib" "$SOA_ROOT/providers" "$T_TMP/copy/"
rm "$T_TMP/copy/lib/setup-shortcut.sh"
SOA_ROOT="$T_TMP/copy" bash -c 'source "$SOA_ROOT/lib/load.sh"; soa_load_libs' >/dev/null 2>&1
assert_rc $? 0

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
