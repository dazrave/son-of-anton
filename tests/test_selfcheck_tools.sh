#!/usr/bin/env bash
# The self-check judges only the launcher's own files: a broken or hanging AI
# tool on the person's computer never turns it red, never blocks a self-update
# and never makes the installer replace a healthy copy.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2317,SC2031
source "$(dirname "$0")/helpers.sh"
t_sandbox
export SOA_PROVIDERS_DIR="$SOA_ROOT/providers"

# Small stubs, written fresh: every argument fails (or the tool hangs).
t_break_tools() {
    local mode="$1" name
    for name in claude codex gemini grok agy antigravity; do
        if [ "$mode" = hang ]; then
            printf '#!/usr/bin/env bash\nsleep 40\nexit 1\n' | t_stub "$name"
        else
            printf '#!/usr/bin/env bash\necho broken >&2\nexit 1\n' | t_stub "$name"
        fi
    done
    t_wrap_tool "$T_JQ" "$T_TMP/bin" jq
    # The command log: any call of a stub would leave a line here.
    : >"$T_TMP/calls"
}

t_case 'control: with the normal stubs the self-check passes'
out="$(timeout 30 "$SOA_ROOT/bin/soa" --selftest 2>&1)"
assert_contains "$out" 'Self-check passed.'

t_break_tools fail
t_case 'every AI tool fails every argument: the self-check still passes'
start=$SECONDS
out="$(timeout 30 "$SOA_ROOT/bin/soa" --selftest 2>&1)"; rc=$?
assert_eq "$rc:$out" '0:Self-check passed.'

t_break_tools hang
t_case 'a hanging codex does not hold the self-check up'
start=$SECONDS
out="$(timeout 30 "$SOA_ROOT/bin/soa" --selftest 2>&1)"; rc=$?
assert_eq "$rc:$out" '0:Self-check passed.'
t_case 'and it did not wait for the hang'
[ $((SECONDS - start)) -lt 10 ] && t_ok || t_bad "took $((SECONDS - start)) s"

t_case 'the self-check never starts any AI tool (no tool is run at all)'
for name in claude codex gemini grok agy antigravity; do
    printf '#!/usr/bin/env bash\necho "%s" >>"%s/calls"\nexit 1\n' "$name" "$T_TMP" | t_stub "$name"
done
out="$(timeout 30 "$SOA_ROOT/bin/soa" --selftest 2>&1)"
assert_eq "$(cat "$T_TMP/calls")" ''

t_case 'without jq the self-check still passes (it does not lean on a program the person installed)'
_t_hide_jq
out="$(timeout 30 "$SOA_ROOT/bin/soa" --selftest 2>&1)"
assert_contains "$out" 'Self-check passed.'

# ---- the self-check fails when something it relies on is missing, or when it
# would start a program of the person's (tested on copies of the launcher)
mkcopy() { # mkcopy NAME: a fresh copy of the launcher files in the sandbox
    local d="$T_TMP/$1"
    mkdir -p "$d"
    cp -r "$SOA_ROOT/bin" "$SOA_ROOT/lib" "$SOA_ROOT/providers" "$SOA_ROOT/briefs" "$d/"
}
selfcheck_copy() { ( unset SOA_PROVIDERS_DIR; timeout 60 bash "$T_TMP/$1/bin/soa" --selftest 2>&1 ); }

mkcopy c1
sed -i 's/^update_wait_for() {/update_wait_for_renamed() {/' "$T_TMP/c1/lib/chats.sh"
t_case 'a function the launcher relies on is missing: the self-check fails and names it'
out="$(selfcheck_copy c1)"
assert_contains "$out" 'Self-check failed: update_wait_for is missing'

mkcopy c2
sed -i 's/_codex_mcp_off_args/_codex_addons_off/g' "$T_TMP/c2/providers/codex.sh"
t_case 'the Codex add-on probe is renamed: the self-check fails and names the missing probe'
out="$(selfcheck_copy c2)"
assert_contains "$out" 'Self-check failed: _codex_mcp_off_args is missing'

mkcopy c3
sed -i 's/^prov_gemini_command() {/prov_gemini_command() {\n    gemini --version >\/dev\/null 2>\&1/' "$T_TMP/c3/providers/gemini.sh"
t_case 'a command builder that starts an AI program: the self-check fails (the stand-in is hit, not the real one)'
out="$(selfcheck_copy c3)"
assert_contains "$out" 'it started a program that belongs to you'

mkcopy c6
sed -i 's/^prov_gemini_command() {/prov_gemini_command() {\n    npm --version >\/dev\/null 2>\&1/' "$T_TMP/c6/providers/gemini.sh"
t_case 'a command builder that runs npm is caught by the npm stand-in, and names it'
out="$(selfcheck_copy c6)"
[[ "$out" == *'belongs to you ('*npm*')'* ]] && t_ok || t_bad "not named: $out"
mkcopy c7
sed -i 's/^prov_gemini_command() {/prov_gemini_command() {\n    npx --version >\/dev\/null 2>\&1/' "$T_TMP/c7/providers/gemini.sh"
t_case 'a command builder that runs npx is caught by the npx stand-in, and names it'
out="$(selfcheck_copy c7)"
[[ "$out" == *'belongs to you ('*npx*')'* ]] && t_ok || t_bad "not named: $out"

mkcopy c8
sed -i 's/^soa_mise_ai_update() {/soa_mise_ai_update_renamed() {/' "$T_TMP/c8/lib/node.sh"
t_case 'a missing mise update helper fails the self-check and is named'
out="$(selfcheck_copy c8)"
assert_contains "$out" 'Self-check failed: soa_mise_ai_update is missing'
mkcopy c9
sed -i 's/^prov_gemini_command() {/prov_gemini_command() {\n    mise ls >\/dev\/null 2>\&1/' "$T_TMP/c9/providers/gemini.sh"
t_case 'a command builder that runs mise is caught by the mise stand-in'
out="$(selfcheck_copy c9)"
assert_contains "$out" 'it started a program that belongs to you (mise)'

mkcopy c4
t_case 'control: an untouched copy passes'
out="$(selfcheck_copy c4)"
assert_eq "$out" 'Self-check passed.'
t_cleanup
export PATH=/usr/local/bin:/usr/bin:/bin

# ---- a self-update still goes through, and the installer leaves a healthy copy alone
t_sandbox
export SOA_PROVIDERS_DIR="$SOA_ROOT/providers"
origin="$T_TMP/origin.git"; seed="$T_TMP/seed"; installed="$HOME/.local/share/son-of-anton"
mkdir -p "$seed"
cp -r "$SOA_ROOT/bin" "$SOA_ROOT/lib" "$SOA_ROOT/providers" "$SOA_ROOT/briefs" "$seed/"
git -C "$seed" init -q -b main
git -C "$seed" add -A && git -C "$seed" commit -q -m first
git clone -q --bare "$seed" "$origin"
git clone -q "$origin" "$installed"
git -C "$seed" remote add origin "$origin"
t_break_tools fail
printf '# remote tweak\n' >>"$seed/lib/remote.sh"
git -C "$seed" add -A && git -C "$seed" commit -q -m tweak && git -C "$seed" push -q origin main
T_OUT="$(printf '0' | timeout 40 "$installed/bin/soa" 2>&1)"
t_case 'a self-update goes through while every AI tool is broken'
assert_eq "$(git -C "$installed" rev-parse HEAD)" "$(git -C "$seed" rev-parse HEAD)"
t_case 'and no "did not pass its self-check" line'
assert_not_contains "$T_OUT" 'self-check'
t_finish
