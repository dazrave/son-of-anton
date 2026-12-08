#!/usr/bin/env bash
# Integration: the merged lanes are wired to the core contract. Only the
# shortcut lane (setup_shortcut_step) may still be a "coming soon" stand-in.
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
brain_save_notes brain_conf_get projects_menu projects_add pair_menu project_path'
t_case 'stubs.sh holds no stand-in for a lane that has merged'
left=''
for f in $merged; do grep -q "^$f()" "$SOA_ROOT/lib/stubs.sh" && left="$left $f"; done
assert_eq "$left" ''
t_case 'stubs.sh still holds the shortcut stand-in (lane 2d is not merged)'
grep -q '^setup_shortcut_step()' "$SOA_ROOT/lib/stubs.sh"; assert_rc $? 0
t_case 'no loaded lane function says "coming soon"'
bad=''
for f in $merged; do declare -f "$f" | grep -q 'ui_coming_soon' && bad="$bad $f"; done
assert_eq "$bad" ''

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
