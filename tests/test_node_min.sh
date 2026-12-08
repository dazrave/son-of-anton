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
for _d in /usr/local/bin /usr/bin /bin; do
    for _f in "$_d"/*; do
        case "${_f##*/}" in node|npm|nodejs) continue ;; esac
        [ -L "$T_TMP/nonode/${_f##*/}" ] || ln -s "$_f" "$T_TMP/nonode/${_f##*/}"
    done
done
SAVE_PATH="$PATH"

set_node() { # set_node OUTPUT-OR-"missing"
    rm -f "$T_TMP/bin/node" "$T_TMP/bin/npm"
    export PATH="$SAVE_PATH"
    [ "$1" = missing ] && { export PATH="$T_TMP/bin:$HOME/.local/bin:$T_TMP/nonode"; return 0; }
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s"\n' "$1" >"$T_TMP/bin/node"
    chmod +x "$T_TMP/bin/node"
    printf '#!/usr/bin/env bash\nexit 0\n' >"$T_TMP/bin/npm"; chmod +x "$T_TMP/bin/npm"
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
export PATH="$HOME/.local/bin:$PATH"; SAVE_PATH="$PATH"

set_node v18.19.0
t_case 'our Gemini with Node 18: not counted as installed'
prov_gemini_installed && t_bad 'installed' || t_ok
t_case 'our Gemini with Node 18: provider_state is not set_up'
assert_eq "$(provider_state gemini)" not_installed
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
rm -f "$HOME/.local/bin/gemini"; printf '#!/usr/bin/env bash\nexit 0\n' >"$T_TMP/bin/gemini"; chmod +x "$T_TMP/bin/gemini"
prov_gemini_installed && t_ok || t_bad 'refused'
rm -f "$T_TMP/bin/gemini"; ln -sf "$lib/gemini" "$HOME/.local/bin/gemini"

# ---- the offer: says so plainly, uses the existing route with the minimum
mkdir -p "$T_TMP/root"
printf '#!/usr/bin/env bash\necho "$*" >>"%s/install.log"\nexit "${INSTALL_RC:-0}"\n' "$T_TMP" >"$T_TMP/root/install.sh"
export SOA_ROOT_SAVE="$SOA_ROOT"
set_node v18.19.0
t_case 'too-old Node: plain words, asks, runs the installer with --min'
out="$(SOA_ROOT="$T_TMP/root"; printf y | soa_need_node 20 2>&1)"
assert_contains "$out" 'needs Node 20 or newer, and this computer has Node 18'
t_case 'too-old Node: the installer was asked for the minimum'
assert_eq "$(cat "$T_TMP/install.log")" '--only node --min 20 --yes'
t_case 'too-old Node and the installer left it old: returns 1'
(SOA_ROOT="$T_TMP/root"; printf y | soa_need_node 20 >/dev/null 2>&1) && t_bad 'ok' || t_ok
t_case 'too-old Node, answer no: nothing run, returns 1'
: >"$T_TMP/install.log"
(SOA_ROOT="$T_TMP/root"; printf n | soa_need_node 20 >/dev/null 2>&1) && t_bad 'ok' || assert_eq "$(cat "$T_TMP/install.log")" ''
t_case 'long enough Node: no question, no installer'
set_node v22.0.0
(SOA_ROOT="$T_TMP/root"; soa_need_node 20 </dev/null >/dev/null 2>&1) && assert_eq "$(cat "$T_TMP/install.log")" '' || t_bad 'refused'
t_case 'an update of our Gemini with Node 18 is refused in plain words, no npm run'
set_node v18.19.0
printf '#!/usr/bin/env bash\necho npm-ran >>"%s/npm.log"\n' "$T_TMP" >"$T_TMP/bin/npm"; chmod +x "$T_TMP/bin/npm"
out="$(prov_gemini_update 2>&1)"; rc=$?
assert_eq "$rc:$([ -e "$T_TMP/npm.log" ] && echo ran || echo clean)" '1:clean'
t_case 'the refusal says Node'
assert_contains "$out" 'newer Node'
t_cleanup
