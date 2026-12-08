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
        rm -f "$T_TMP/bin/$name"
        if [ "$mode" = hang ]; then
            printf '#!/usr/bin/env bash\nsleep 40\nexit 1\n' >"$T_TMP/bin/$name"
        else
            printf '#!/usr/bin/env bash\necho broken >&2\nexit 1\n' >"$T_TMP/bin/$name"
        fi
        chmod +x "$T_TMP/bin/$name"
    done
    ln -sf "$T_JQ" "$T_TMP/bin/jq"
    # The command log: any call of a stub would leave a line here.
    : >"$T_TMP/calls"
}

t_case 'control: with the normal stubs the self-check passes'
out="$(timeout 30 "$SOA_ROOT/bin/soa" --selftest 2>&1)"
assert_contains "$out" 'Self-check passed.'

t_break_tools fail
t_case 'D2: every AI tool fails every argument: the self-check still passes'
start=$SECONDS
out="$(timeout 30 "$SOA_ROOT/bin/soa" --selftest 2>&1)"; rc=$?
assert_eq "$rc:$out" '0:Self-check passed.'

t_break_tools hang
t_case 'D2: a hanging codex does not hold the self-check up'
start=$SECONDS
out="$(timeout 30 "$SOA_ROOT/bin/soa" --selftest 2>&1)"; rc=$?
assert_eq "$rc:$out" '0:Self-check passed.'
t_case 'D2: and it did not wait for the hang'
[ $((SECONDS - start)) -lt 10 ] && t_ok || t_bad "took $((SECONDS - start)) s"

t_case 'D2: the self-check never starts any AI tool (no tool is run at all)'
for name in claude codex gemini grok agy antigravity; do
    printf '#!/usr/bin/env bash\necho "%s" >>"%s/calls"\nexit 1\n' "$name" "$T_TMP" >"$T_TMP/bin/$name"
done
out="$(timeout 30 "$SOA_ROOT/bin/soa" --selftest 2>&1)"
assert_eq "$(cat "$T_TMP/calls")" ''

t_case 'D2: without jq the self-check still passes (it does not lean on a program the person installed)'
_t_hide_jq
out="$(timeout 30 "$SOA_ROOT/bin/soa" --selftest 2>&1)"
assert_contains "$out" 'Self-check passed.'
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
t_case 'D2: a self-update goes through while every AI tool is broken'
assert_eq "$(git -C "$installed" rev-parse HEAD)" "$(git -C "$seed" rev-parse HEAD)"
t_case 'D2: and no "did not pass its self-check" line'
assert_not_contains "$T_OUT" 'self-check'
t_cleanup
