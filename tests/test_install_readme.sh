#!/usr/bin/env bash
# README and the whole install: real commands only, real menu, no private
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

t_case 'README has the early-version notice above the first heading after the title'
top="${text%%$'\n## '*}"
assert_contains "$top" 'An early version.'
assert_contains "$top" 'https://github.com/dazrave/son-of-anton/issues'
assert_contains "$top" 'most of them use stand-ins for the real AI tools and for Windows'
assert_contains "$top" 'It has not been tried on a Mac at all.'
assert_not_contains "$top" 'passes its automated tests'
t_case 'README says plainly the Mac path is untested'
assert_contains "$text" 'it has not been tested on one yet'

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
assert_contains "$text" 'curl -fsSL https://raw.githubusercontent.com/dazrave/son-of-anton/stable/install.sh -o "$f"'
t_case 'Windows line uses the public raw address'
assert_contains "$text" 'https://raw.githubusercontent.com/dazrave/son-of-anton/stable/install-windows.ps1'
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

# ---- no private details in anything this install part owns -----------------------
files=("$SOA_ROOT/install.sh" "$SOA_ROOT/install-windows.ps1" "$SOA_ROOT/Setup-Windows.bat" "$SOA_ROOT/README.md"
    "$SOA_ROOT/lib/setup-shortcut.sh" "$SOA_ROOT"/windows/* "$SOA_ROOT"/linux/* "$SOA_ROOT"/tests/test_install*.sh)
scan() { grep -a -I -n -i -E -- "$1" "${files[@]}" 2>/dev/null; }
n1='dar'; n2='ren'; h1='/mnt/'; h2='v/'
t_case 'no first name of the owner'
scan "$n1$n2" >/dev/null && t_bad "$(scan "$n1$n2" | head -3)" || t_ok
t_case 'no email addresses'
scan '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}' >/dev/null && t_bad "$(scan '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}' | head -3)" || t_ok
# Only things that can be addresses: four parts, each 0 to 255, not directly after the word
# "version" and not followed by another dot-number (so a dnf version, Windows build
# numbers and five-part numbers are not addresses). The sample addresses below are built
# from parts, or this scan would find them in this very file.
OCT='(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])'
IP_RE="(version[[:space:]:=]*)?(^|[^0-9.])${OCT}\\.${OCT}\\.${OCT}\\.${OCT}([^0-9.]|\\.([^0-9]|\$)|\$)"
ip_hits() { grep -a -I -o -i -E -- "$IP_RE" | grep -a -v -i '^version' ; }
A=192; B=8
t_case 'IP scan: it matches real addresses'
assert_eq "$(printf 'host %s here\n' "$A.$B.0.1" | ip_hits | wc -l | tr -d ' ')" 1
assert_eq "$(printf '%s\n' "$B.$B.$B.$B" | ip_hits | wc -l | tr -d ' ')" 1
t_case 'IP scan: a dnf version, a Windows build and a five-part number are not addresses'
assert_eq "$(printf 'dnf5 version 5.4.6.0\n' | ip_hits)" ''
assert_eq "$(printf 'build 10.0.19041.1 ok\n' | ip_hits)" ''
assert_eq "$(printf 'x 1.2.3.4.5 y\n' | ip_hits)" ''
assert_eq "$(printf 'x 300.1.1.1 y\n' | ip_hits)" ''
t_case 'no IP addresses'
ips="$(for f in "${files[@]}"; do [ -f "$f" ] && ip_hits <"$f" | sed "s|^|${f##*/}: |"; done)"
[ -z "$ips" ] && t_ok || t_bad "$(printf '%s\n' "$ips" | head -3)"
t_case 'no private paths or machine names'
pat="${h1}${h2}|An""ton_local|/ho""me/[a-z]|C:.Users.[A-Za-z]|casc""ade|prox""mox|tail""scale"
scan "$pat" >/dev/null && t_bad "$(scan "$pat" | head -3)" || t_ok
t_case 'no tokens or keys'
pat='ghp_[A-Za-z0-9]{10}|sk-[A-Za-z0-9]{16}|AKIA[0-9A-Z]{12}|BEGIN [A-Z ]*PRIVATE KEY'
scan "$pat" >/dev/null && t_bad "$(scan "$pat" | head -3)" || t_ok

# ---- code rules ------------------------------------------------------------------
t_case 'no eval in the shell files of the installer'
grep -nE '(^|[^a-z_])eval[[:space:]]' "$SOA_ROOT/install.sh" "$SOA_ROOT/lib/setup-shortcut.sh" >/dev/null && t_bad 'eval found' || t_ok

t_case 'no commit in this repository carries a trailer or session link'
if git -C "$SOA_ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    if git -C "$SOA_ROOT" log --format=%B | grep -qiE 'Co-Authored-By|Claude-Session|claude\.ai/code'; then t_bad 'trailer found'; else t_ok; fi
else t_ok; fi

# ---- fixes ---------------------------------------------------------------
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
# ---- the AI table is generated from the providers, so they cannot drift ----
# Each row is rebuilt from what the provider files say (label, sign-in routes,
# capabilities) and must appear in the README word for word.
export SOA_PROVIDERS_DIR="$SOA_ROOT/providers"
unset SOA_EXTRA_LIB
t_load
yn() { case " $2 " in *" $1 "*) printf 'Yes' ;; *) printf 'No' ;; esac; }
routes_words() {
    local ids="$1" out='' r
    for r in account key existing; do
        case " $ids " in *" $r "*) out+="${out:+, }$r" ;; esac
    done
    out="${out/existing/already set up}"
    printf '%s' "$(tr '[:lower:]' '[:upper:]' <<<"${out:0:1}")${out:1}"
}
ai_row() {   # ID -> the part of the README row the providers decide
    local id="$1" caps ids
    caps="$("prov_${id}_caps")"
    ids="$("prov_${id}_sign_in_methods" | cut -d'|' -f1 | tr '\n' ' ')"
    printf '| %s | ' "$("prov_${id}_label")"
    printf '%s | %s | %s | %s |' "$(routes_words "$ids")" "$(yn second_opinion "$caps")" "$(yn older_chats "$caps")" "$(yn careful "$caps")"
}
table="$(sed -n '/^| AI | Made by/,/^$/p' "$README")"
for id in claude codex gemini grok antigravity; do
    want="$(ai_row "$id")"
    # The row ends with these cells; the cost cell sits between the first two
    # and the rest, so cut it out before comparing.
    row="$(grep -m1 "^| $("prov_${id}_label") |" <<<"$table")"
    have="$(awk -F'|' '{ printf "|%s|%s|%s|%s|%s|", $2, $5, $6, $7, $8 }' <<<"$row" | sed 's/ *| */ | /g; s/^ | /| /; s/ | $/ |/')"
    t_case "the AI table row for $id matches its provider file (routes, pair up, older chats, careful)"
    assert_eq "$have" "$want"
done
t_case 'the table has one row per provider file, no more'
rows="$(grep -c '^| [A-Za-z]* | [A-Za-z]* | ' <<<"$table")"
nfiles="$(find "$SOA_ROOT/providers" -name '*.sh' | wc -l)"
assert_eq "$((rows))" "$((nfiles))"
t_case 'the table says what each AI costs only as free account, paid plan or pay as you go'
bad=''
while IFS='|' read -r _ name _ cost _; do
    case "$name" in *AI*|*---*) continue ;; esac
    rest="$(tr '[:upper:]' '[:lower:]' <<<"$cost")"
    for ok in 'paid business plan' 'free account' 'paid plan' 'pay as you go' 'with a key'; do rest="${rest//$ok/}"; done
    rest="$(sed -E 's/(,| or )//g' <<<"$rest" | tr -d ' ')"
    [ -z "$rest" ] || bad+=" [$name:$cost]"
done <<<"$table"
[ -z "$bad" ] && t_ok || t_bad "unexpected cost words:$bad"
t_case 'no price or currency anywhere in the README'
if grep -qE '[$£€][0-9]|[0-9] ?(USD|GBP|EUR)|per month|/month' "$README"; then t_bad 'a price'; else t_ok; fi
t_case 'only an AI whose own sign-in text says it is free is called a free account'
bad=''
for id in claude codex gemini grok antigravity; do
    label="$("prov_${id}_label")"
    cost="$(grep -m1 "^| $label |" <<<"$table" | cut -d'|' -f4)"
    case "$cost" in *'Free account'*) "prov_${id}_sign_in_methods" | grep -qi 'free' || bad+=" $label" ;; esac
done
[ -z "$bad" ] && t_ok || t_bad "free but the provider does not say so:$bad"
t_case 'the README names the three ways to sign in the way the providers do'
assert_contains "$text" 'Sign in with my account'
assert_contains "$text" 'Use a key'
assert_contains "$text" 'Use what is already set up on this computer'
for id in claude codex gemini grok antigravity; do
    t_case "$id offers the account, key and already-set-up routes the README describes"
    ids="$("prov_${id}_sign_in_methods" | cut -d'|' -f1 | sort | tr '\n' ' ')"
    assert_eq "$ids" 'account existing key '
done
t_case 'Pair up names the AIs that can be the second one, and only them'
second=''
for id in claude codex gemini grok antigravity; do
    case " $("prov_${id}_caps") " in *' second_opinion '*) second+="$("prov_${id}_label") " ;; esac
done
assert_eq "$second" 'Claude Codex '
assert_contains "$text" 'Today that is Claude and Codex'
t_case 'Careful mode text names the AI that cannot ask first'
none=''
for id in claude codex gemini grok antigravity; do
    case " $("prov_${id}_caps") " in *' careful '*) ;; *) none+="$("prov_${id}_label") " ;; esac
done
assert_eq "$none" 'Antigravity '
assert_contains "$text" 'cannot do "ask first" at all (Antigravity'

# ---- "run the installer again": one place, one wording ---------------------
t_case 'every "installer again" message in the launcher uses the README wording'
bad=''
while IFS= read -r line; do
    case "$line" in *'Son of Anton installer again'*) ;; *) bad+=" [$line]" ;; esac
done < <(grep -rn 'installer again' "$SOA_ROOT/lib" "$SOA_ROOT/providers" "$SOA_ROOT/bin" | grep -v '^[^:]*:[0-9]*:[[:space:]]*#')
[ -z "$bad" ] && t_ok || t_bad "$bad"
t_case 'there is at least one such message (so the check above is not empty)'
grep -rq 'Son of Anton installer again' "$SOA_ROOT/lib"; assert_rc $? 0
t_case 'the README has one section called Running the installer again'
assert_eq "$(grep -c '^## Running the installer again$' "$README")" 1
again="${text#*## Running the installer again}"
again="${again%%## The first time you open it*}"
t_case 'that section uses the same words as the messages'
assert_contains "$again" 'run the Son of Anton installer again'
t_case 'that section says how on Linux and how on Windows'
assert_contains "$again" '**On Linux:**'
assert_contains "$again" '**On Windows:**'
assert_contains "$again" '#on-linux'
assert_contains "$again" '#on-windows'
t_case 'the README shows the install lines that section points to'
assert_contains "$text" 'install.sh -o "$f"'
assert_contains "$text" 'install-windows.ps1'
t_case 'every README line that says to run the installer again says it the same way'
bad=''
while IFS= read -r line; do
    case "$line" in *'Son of Anton installer again'*|*'run the installer again'*|*'Run the installer again'*|*'Running the installer again'*) ;; *) bad+=" [$line]" ;; esac
done < <(grep -i 'installer again' "$README")
[ -z "$bad" ] && t_ok || t_bad "$bad"

t_case 'the helper section keeps the installer file when it fails'
assert_contains "$text" '--yes --no-start && rm -f "$SOA_INSTALLER"'
t_case 'it tells the helper to repeat the download after a restart'
assert_contains "$text" 'repeat the download step'
t_case 'Arch is described as community-supported, not GitHub-owned'
assert_contains "$text" "Arch's community-supported package"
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

# ---- 0.1 README: sign-in sets, kept copies and the Windows limits ------------------
t_case 'the sign-in set limit is worded exactly as agreed'
assert_contains "$text" 'Without a sign-in set, programs you start from the launcher get your terminal settings exactly as you have them, including keys you exported yourself. Only keys the launcher saved are kept to their own AI. Inside a sign-in set, the other AIs'"'"' own keys and sign-in folders are kept out.'
t_case 'the "Nothing was saved" message is explained as normal, with the exact words the code prints'
grep -q 'Read it again, make your change again' "$SOA_ROOT/lib/brain-guard.sh" && assert_contains "$text" 'Read it again, make your change again.' && assert_contains "$text" 'It is normal and safe'
t_case 'the Known limits section lists the Windows cases not yet proved on a real PC'
for phrase in 'standard user' 'Fast Startup' 'private temporary folder' 'An empty download of WSL' 'retry when Ubuntu first starts' 'one-line Windows download'; do
    assert_contains "$text" "$phrase"
done
t_case 'the sign-in sets doc points at the section that exists in CONTRACTS'
grep -q '^## 24\. Sign-in sets' "$SOA_ROOT/docs/CONTRACTS.md" && ! grep -q 'CONTRACTS.md 22\.1' "$SOA_ROOT/docs/SIGNIN-SETS.md" && t_ok || t_bad 'stale section number'

t_finish
