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
assert_contains "$text" 'curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/main/install.sh -o "$f"'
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
done < <(grep -o -- '--\(dry-run\|yes\|no-start\|only\|setup-only\)' "$README" | sort -u)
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
    # Core is shortening the Pair up note; accept the new wording for it.
    [ "$label" = 'Pair up' ] && note='a second AI checks the work'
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

# ---- review fixes ---------------------------------------------------------------
t_case 'no pipe straight into bash (a cut-off download could run)'
if grep -E '\| *bash' "$README" | grep -qv 'bash -s'; then t_bad 'found'; else t_ok; fi
t_case 'no predictable temp file name'
assert_not_contains "$text" '/tmp/soa-install.sh'
t_case 'the Windows route does not write a fixed file name in TEMP'
assert_not_contains "$text" 'soa-setup.ps1"'
t_case 'every download route checks the file before running it'
assert_contains "$text" 'bash -n "$f" && bash "$f"'
t_case 'the PowerShell route parses the file before running it'
assert_contains "$text" 'Parser]::ParseFile'
t_case 'no --with-node advice'
assert_not_contains "$text" 'with-node'
t_case 'it says Son of Anton offers to install Node when needed'
assert_contains "$text" 'offers to install Node'
t_case 'no promise that nothing is ever lost'
assert_not_contains "$text" 'nothing is ever lost'
t_case 'the online copy only has what was sent'
assert_contains "$text" 'only has what you have sent'
t_case 'the password check is described as incomplete'
assert_contains "$text" 'cannot catch everything'
t_case 'sign-in choices: account'
assert_contains "$text" 'Sign in with my account'
t_case 'sign-in choices: pay as you go key'
assert_contains "$text" 'Use a key'
t_case 'keys are typed in a hidden box'
assert_contains "$text" 'hidden box'
t_case 'the key file location is stated'
# shellcheck disable=SC2088  # a literal path as written in the README
assert_contains "$text" '~/.config/son-of-anton/keys'
t_case 'Remove a saved key is explained'
assert_contains "$text" 'Remove a saved key'
for ai in Claude Codex Gemini Grok Antigravity; do
    t_case "the AI table lists $ai"
    assert_contains "$text" "| $ai |"
done
t_case 'Gemini needs a paid key or business licence'
assert_contains "$text" 'paid Google key, or a business licence'
t_case 'Antigravity is for free and personal accounts'
assert_contains "$text" "Google's tool for free and personal Google accounts"

t_case 'the helper section keeps the installer file when it fails'
assert_contains "$text" '--yes --no-start && rm -f "$SOA_INSTALLER"'
t_case 'it tells the helper to repeat the download after a restart'
assert_contains "$text" 'repeat the download step'
t_case 'Arch is described as community-maintained, not GitHub-owned'
assert_contains "$text" "Arch's community-maintained package"
t_case 'the Windows shortcut is described as made after first-time setup'
assert_contains "$text" 'after this first-time setup finishes'
t_case 'the old wrong claim is gone'
assert_not_contains "$text" 'On Windows the setup made it already'
t_case 'the GitHub helper claim is only: follows the official instructions, never changes an existing set-up'
assert_contains "$text" "follows GitHub's own instructions"
assert_contains "$text" 'never changes a set-up that is already there'
t_case 'any trace at all is left alone, with no promise to resume it'
assert_contains "$text" 'any trace of one at all'
assert_not_contains "$text" 'resum'
t_case 'no stronger promise about where the GitHub package comes from'
assert_not_contains "$text" 'checks that the package really comes'
assert_not_contains "$text" "comes from GitHub's own package source"
t_case 'the README says the normal health check writes and removes temporary files'
assert_contains "$text" 'writes and removes a few temporary files'
t_case '--help says the same'
bash "$SOA_ROOT/install.sh" --help --installer-complete | grep -q 'writes and removes' && t_ok || t_bad 'help lacks it'
t_case 'the health check command is documented and real'
assert_contains "$text" 'install.sh --check'
grep -q -- '--check' "$SOA_ROOT/install.sh" && t_ok || t_bad 'install.sh has no --check'

t_finish
