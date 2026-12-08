#!/usr/bin/env bash
# Each AI that runs on Node declares the least Node it needs; the launcher
# checks it, says so plainly, and never counts such an AI as set up.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2317,SC2031,SC2030
source "$(dirname "$0")/helpers.sh"
t_sandbox
export SOA_PROVIDERS_DIR="$SOA_ROOT/providers"
t_load
providers_load

# A PATH with every system tool except node and npm.
mkdir -p "$T_TMP/nonode"
t_mirror_tools "$T_TMP/nonode" node npm nodejs
SAVE_PATH="$HOME/.local/bin:$PATH"

set_node() { # set_node OUTPUT-OR-"missing"
    soa_node_forget
    export PATH="$SAVE_PATH"
    [ "$1" = missing ] && { export PATH="$HOME/.local/bin:$T_TMP/nonode"; return 0; }
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s"\n' "$1" | t_stub node
    printf '#!/usr/bin/env bash\nexit 0\n' | t_stub npm
}

t_case 'declared minimums: Codex 16, Gemini 20 (npm engines field)'
assert_eq "$(prov_codex_node_min) $(prov_gemini_node_min)" '16 20'

t_case 'a provider that does not run on Node declares none'
assert_eq "$(declare -F prov_claude_node_min prov_grok_node_min prov_antigravity_node_min | wc -l | tr -d ' ')" 0

for row in 'v18.19.0|20|no' 'v20.0.0|20|yes' 'v22.4.1|20|yes' 'garbage|20|no' '|20|no' 'v19.9.9|20|no' 'v20|20|no'; do
    IFS='|' read -r out min want <<<"$row"
    set_node "$out"
    t_case "soa_node_fits $min with node saying [$out]: $want"
    soa_node_fits "$min" && got=yes || got=no
    assert_eq "$got" "$want"
done

set_node missing
t_case 'soa_node_fits with no node: no'
soa_node_fits 16 && t_bad 'fits' || t_ok
t_case 'no minimum means any node counts'
soa_node_fits '' && t_ok || t_bad 'refused'

# ---- the launcher's own npm copy of Gemini, with an old Node
lib="$HOME/.local/lib/node_modules/@google/gemini-cli/bin"
mkdir -p "$lib" "$HOME/.local/bin"
printf '#!/usr/bin/env bash\nexit 0\n' >"$lib/gemini"; chmod +x "$lib/gemini"
ln -sf "$lib/gemini" "$HOME/.local/bin/gemini"

set_node v18.19.0
t_case 'our Gemini with Node 18: not counted as installed'
prov_gemini_installed && t_bad 'installed' || t_ok
t_case 'our Gemini with Node 18: its own state, needs_node (never not_installed)'
assert_eq "$(provider_state gemini)" needs_node
set_node v20.0.0
t_case 'our Gemini with exactly Node 20: installed'
prov_gemini_installed && t_ok || t_bad 'not installed'
set_node garbage
t_case 'our Gemini with a garbage node answer: not installed'
prov_gemini_installed && t_bad 'installed' || t_ok
set_node missing
t_case 'our Gemini with no node: not installed'
prov_gemini_installed && t_bad 'installed' || t_ok
set_node v18.19.0
t_case 'a Gemini installed another way is not judged by launcher Node'
mkdir -p "$T_TMP/foreign"; printf '#!/usr/bin/env bash\nexit 0\n' | t_stub_in "$T_TMP/foreign" gemini
ln -sf "$T_TMP/foreign/gemini" "$HOME/.local/bin/gemini"
prov_gemini_installed && t_ok || t_bad 'refused'
ln -sf "$lib/gemini" "$HOME/.local/bin/gemini"

# ---- the offer: says so plainly, uses the existing route with the minimum
mkdir -p "$T_TMP/root"
printf '#!/usr/bin/env bash\necho "$*" >>"%s/install.log"\nexit "${INSTALL_RC:-0}"\n' "$T_TMP" >"$T_TMP/root/install.sh"
export SOA_ROOT_SAVE="$SOA_ROOT"
set_node v18.19.0
t_case 'too-old Node: plain words, asks, runs the installer with --min'
out="$(SOA_ROOT="$T_TMP/root"; printf y | soa_need_node 20 2>&1)"
assert_contains "$out" 'needs Node 20 or newer, and this computer has Node 18'
t_case 'too-old Node: the installer was asked for the minimum'
assert_eq "$(cat "$T_TMP/install.log")" '--only node --min 20 --can-help
--only node --min 20 --yes'
t_case 'too-old Node and the installer left it old: returns 1'
(SOA_ROOT="$T_TMP/root"; printf y | soa_need_node 20 >/dev/null 2>&1) && t_bad 'ok' || t_ok
t_case 'too-old Node, answer no: nothing run, returns 1'
: >"$T_TMP/install.log"
(SOA_ROOT="$T_TMP/root"; printf n | soa_need_node 20 >/dev/null 2>&1) && t_bad 'ok' || assert_eq "$(cat "$T_TMP/install.log")" '--only node --min 20 --can-help'
t_case 'long enough Node: no question, no installer'
set_node v22.0.0
: >"$T_TMP/install.log"
(SOA_ROOT="$T_TMP/root"; soa_need_node 20 </dev/null >/dev/null 2>&1) && assert_eq "$(cat "$T_TMP/install.log")" '' || t_bad 'refused'
t_case 'an update of our Gemini with Node 18 is refused in plain words, no npm run'
set_node v18.19.0
printf '#!/usr/bin/env bash\necho npm-ran >>"%s/npm.log"\n' "$T_TMP" | t_stub npm
out="$(prov_gemini_update 2>&1)"; rc=$?
assert_eq "$rc:$([ -e "$T_TMP/npm.log" ] && echo ran || echo clean)" '1:clean'
t_case 'the refusal says Node'
assert_contains "$out" 'newer Node'

# ---- the package manager cannot help: nothing is asked, nothing is run
printf '#!/usr/bin/env bash\necho "$*" >>"%s/install.log"\ncase "$*" in *--can-help*) echo "Your package manager only has Node 18, and this AI needs Node 20 or newer."; exit 1 ;; esac\nexit 0\n' "$T_TMP" | t_stub_in "$T_TMP/root" install.sh
: >"$T_TMP/install.log"
set_node v18.19.0
t_case 'the package manager only has an older Node: the line is shown, no question, no install'
out="$(SOA_ROOT="$T_TMP/root"; printf y | soa_need_node 20 Gemini 2>&1)"; rc=$?
assert_contains "$out" 'Gemini is installed, but it needs Node 20 or newer and this computer has Node 18.'
assert_contains "$out" 'only has Node 18'
t_case 'the package manager only has an older Node: status 1, only the question was put'
assert_eq "$rc|$(cat "$T_TMP/install.log")" '1|--only node --min 20 --can-help'
assert_not_contains "$out" 'Go ahead'

# ---- Add an AI: the state is its own, in plain words
ui_init
t_case 'Add an AI list: Gemini with Node 18 is "installed - needs a newer Node"'
assert_eq "$(_setup_ai_state gemini)|$(_setup_ai_state_text needs_node)" 'needs_node|installed - needs a newer Node'
t_case 'picking it says what is true, and never "not on this computer yet" or "not installed yet"'
: >"$T_TMP/install.log"
out="$(SOA_ROOT="$T_TMP/root"; printf 'y\n' | _setup_ai_pick gemini 2>&1 </dev/null)"
assert_contains "$out" 'Gemini is installed, but it needs Node 20 or newer and this computer has Node 18.'
assert_not_contains "$out" 'not on this computer yet'
assert_not_contains "$out" 'not installed yet'
assert_not_contains "$out" 'could not be installed'
assert_not_contains "$out" 'try again from this list'
t_case 'picking it: the package manager is not run when it cannot help'
assert_eq "$(cat "$T_TMP/install.log")" '--only node --min 20 --can-help'

# ---- N5: a fresh Gemini on a too-old Node that the package manager cannot fix:
# Node is looked at FIRST, so nobody is asked to install what cannot work.
rm -f "$HOME/.local/bin/gemini" "$lib/gemini"
# A PATH with Node 18 and no Gemini at all.
mkdir -p "$T_TMP/n18"
printf '#!/usr/bin/env bash\necho v18.19.0\n' | t_stub_in "$T_TMP/n18" node
printf '#!/usr/bin/env bash\nexit 0\n' | t_stub_in "$T_TMP/n18" npm
soa_node_forget
export PATH="$HOME/.local/bin:$T_TMP/n18:$T_TMP/nonode"
command -v gemini >/dev/null 2>&1 && t_bad "a gemini is still on PATH: $(command -v gemini)"
: >"$T_TMP/install.log"; rm -f "$T_TMP/npm.log"
t_case 'N5: fresh Gemini, Node 18, package manager cannot help: the plain Node line, nothing else'
out="$(SOA_ROOT="$T_TMP/root"; printf 'y\ny\n' | _setup_ai_pick gemini 2>&1 </dev/null)"
assert_contains "$out" 'only has Node 18'
t_case 'N5: no "Go ahead?", no "Installing", no "not on this computer yet", no "try again from this list"'
bad=''
for w in 'Go ahead' 'Installing' 'not on this computer yet' 'try again from this list' 'could not be installed'; do
    case "$out" in *"$w"*) bad="$bad [$w]" ;; esac
done
[ -z "$bad" ] && t_ok || t_bad "said:$bad"
t_case 'N5: the installer was only asked the question, and npm never ran'
assert_eq "$(cat "$T_TMP/install.log")|$([ -e "$T_TMP/npm.log" ] && echo ran || echo clean)" '--only node --min 20 --can-help|clean'

# ---- the Node check: kept per process, bounded
printf '#!/usr/bin/env bash\necho x >>"%s/node.calls"\necho v22.0.0\n' "$T_TMP" | t_stub node
printf '#!/usr/bin/env bash\nexit 0\n' | t_stub npm
export PATH="$SAVE_PATH"; soa_node_forget; rm -f "$T_TMP/node.calls"
soa_node_fits 20; soa_node_fits 20; prov_gemini_installed; soa_node_fits 16
t_case 'node is asked once for many checks on one screen'
assert_eq "$(wc -l <"$T_TMP/node.calls" | tr -d ' ')" 1
soa_node_forget; soa_node_fits 20
t_case 'and again after soa_node_forget'
assert_eq "$(wc -l <"$T_TMP/node.calls" | tr -d ' ')" 2

printf '#!/usr/bin/env bash\nsleep 40\n' | t_stub node
soa_node_forget
t0=$SECONDS
soa_node_fits 20 && got=fits || got=no
t_case 'a node that hangs is cut off after 10 seconds and counts as no version'
[ "$got" = no ] && [ $((SECONDS - t0)) -le 14 ] && t_ok || t_bad "$got after $((SECONDS - t0)) s"
t_cleanup
