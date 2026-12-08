#!/usr/bin/env bash
# README (A11) and the whole lane: real commands only, real menu, no private
# details anywhere, no commit trailers.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"
t_sandbox
export LC_ALL=C.UTF-8

README="$SOA_ROOT/README.md"
text="$(cat "$README")"
before_helper="${text%%## Setting this up with an AI helper*}"

t_case 'README has the two-sentence introduction at the top'
assert_contains "$(head -5 "$README")" 'friendly menu for AI helpers'

for heading in 'Install in 3 steps' 'On Windows' 'On Linux' 'What each menu item does' 'Adding an AI' \
    'Your brain' 'Adding a project' 'Pair up: a second opinion' 'Careful mode, honestly' \
    'If something goes wrong' 'Setting this up with an AI helper'; do
    t_case "README has the section: $heading"
    assert_contains "$text" "## $heading"
done

t_case 'Windows install has Step 1, Step 2 and Step 3'
win="${text#*### On Windows}"
win="${win%%### On Linux*}"
[[ "$win" == *'**Step 1.'* && "$win" == *'**Step 2.'* && "$win" == *'**Step 3.'* ]] && t_ok || t_bad 'steps missing'
t_case 'Linux install has Step 1, Step 2 and Step 3'
lin="${text#*### On Linux}"
lin="${lin%%### On a Mac*}"
[[ "$lin" == *'**Step 1.'* && "$lin" == *'**Step 2.'* && "$lin" == *'**Step 3.'* ]] && t_ok || t_bad 'steps missing'

t_case 'install lines use the public raw address'
assert_contains "$text" 'curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/main/install.sh | bash'
t_case 'Windows line uses the public raw address'
assert_contains "$text" 'https://raw.githubusercontent.com/dazrave/son-of-anton/main/install-windows.ps1'
t_case 'README links the public project page'
assert_contains "$text" 'https://github.com/dazrave/son-of-anton'

# Every "soa <thing>" command written in the README is one bin/soa knows.
t_case 'every soa option in the README exists in bin/soa'
bad=''
while IFS= read -r opt; do
    case "$opt" in
        second-opinion) grep -q 'second-opinion' "$SOA_ROOT/bin/soa" || bad+=" $opt" ;;
        --*) grep -q -- "$opt" "$SOA_ROOT/bin/soa" || bad+=" $opt" ;;
    esac
done < <(grep -o 'soa \(--[a-z-]*\|second-opinion\)' "$README" | sed 's/^soa //' | sort -u)
[ -z "$bad" ] && t_ok || t_bad "unknown:$bad"

t_case 'second-opinion example uses the documented options only'
line="$(grep -m1 'soa second-opinion' "$README")"
[[ "$line" == *'--ai '* && "$line" == *'--ask '* ]] && t_ok || t_bad "$line"

t_case 'every installer option in the README exists in install.sh'
bad=''
while IFS= read -r opt; do
    grep -q -- "$opt" "$SOA_ROOT/install.sh" || bad+=" $opt"
done < <(grep -o -- '--\(dry-run\|yes\|no-start\|with-node\)' "$README" | sort -u)
[ -z "$bad" ] && t_ok || t_bad "unknown:$bad"

t_case 'every PowerShell switch in the README exists in install-windows.ps1'
bad=''
while IFS= read -r opt; do
    grep -qi -- "\$${opt#-}" "$SOA_ROOT/install-windows.ps1" || bad+=" $opt"
done < <(grep -o -- ' -\(DryRun\|Reset\)' "$README" | tr -d ' ' | sort -u)
[ -z "$bad" ] && t_ok || t_bad "unknown:$bad"

t_case 'files named in the README exist'
bad=''
for f in Setup-Windows.bat windows/make-icon.py docs/CONTRACTS.md tests/run.sh; do
    [ -e "$SOA_ROOT/$f" ] || bad+=" $f"
done
[ -z "$bad" ] && t_ok || t_bad "missing:$bad"

# The menu in the README is the real one.
while IFS='|' read -r _ label note; do
    t_case "menu mock-up shows: $label"
    assert_contains "$text" "$label"
    [ -n "$note" ] && { t_case "menu mock-up shows the note for $label"; assert_contains "$text" "$note"; }
done < <(sed -n "/ui_menu 'What would you like to do?'/,/'0|Close|'/p" "$SOA_ROOT/lib/menu.sh" | grep -o "'[0-9S]|[^']*'" | tr -d "'")

t_case 'menu mock-up boxes are straight (every row the same width)'
widths="$(grep -E '^  [╔║╠╚]' "$README" | while IFS= read -r l; do printf '%s\n' "${#l}"; done | sort -u | tr '\n' ' ')"
assert_eq "$widths" '68 '

t_case 'plain words: no "repo", "CLI" or "auth" before the AI helper section'
if printf '%s' "$before_helper" | grep -qiE '\brepos?\b|\bCLI\b|\bauth\b|repository'; then t_bad 'jargon found'; else t_ok; fi

t_case 'README does not promise things that are not built (no TODO or coming soon)'
if printf '%s' "$text" | grep -qiE 'TODO|coming soon|not yet built'; then t_bad 'found'; else t_ok; fi

# ---- no private details in anything this lane owns -----------------------
files=("$SOA_ROOT/install.sh" "$SOA_ROOT/install-windows.ps1" "$SOA_ROOT/Setup-Windows.bat" "$SOA_ROOT/README.md"
    "$SOA_ROOT/lib/setup-shortcut.sh" "$SOA_ROOT"/windows/* "$SOA_ROOT"/linux/* "$SOA_ROOT"/tests/test_install*.sh)
scan() { grep -a -I -n -i -E -- "$1" "${files[@]}" 2>/dev/null; }
n1='dar'; n2='ren'; h1='/mnt/'; h2='v/'
t_case 'no first name of the owner'
scan "$n1$n2" >/dev/null && t_bad "$(scan "$n1$n2" | head -3)" || t_ok
t_case 'no email addresses'
scan '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}' >/dev/null && t_bad "$(scan '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}' | head -3)" || t_ok
t_case 'no IP addresses'
scan '\b[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\b' >/dev/null && t_bad "$(scan '\b[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\b' | head -3)" || t_ok
t_case 'no private paths or machine names'
pat="${h1}${h2}|An""ton_local|/ho""me/[a-z]|C:.Users.[A-Za-z]|casc""ade|prox""mox|tail""scale"
scan "$pat" >/dev/null && t_bad "$(scan "$pat" | head -3)" || t_ok
t_case 'no tokens or keys'
pat='ghp_[A-Za-z0-9]{10}|sk-[A-Za-z0-9]{16}|AKIA[0-9A-Z]{12}|BEGIN [A-Z ]*PRIVATE KEY'
scan "$pat" >/dev/null && t_bad "$(scan "$pat" | head -3)" || t_ok

# ---- code rules ------------------------------------------------------------------
t_case 'no eval in the shell files of this lane'
grep -nE '(^|[^a-z_])eval[[:space:]]' "$SOA_ROOT/install.sh" "$SOA_ROOT/lib/setup-shortcut.sh" >/dev/null && t_bad 'eval found' || t_ok

t_case 'no commit in this repository carries a trailer or session link'
if git -C "$SOA_ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    if git -C "$SOA_ROOT" log --format=%B | grep -qiE 'Co-Authored-By|Claude-Session|claude\.ai/code'; then t_bad 'trailer found'; else t_ok; fi
else t_ok; fi

t_finish
