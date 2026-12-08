#!/usr/bin/env bash
# The rules every test follows (see tests/README.md), and the helpers that make
# them easy to keep: t_stub, t_stub_in, t_wrap_tool, t_mirror_tools, the clean-up
# when a test file ends, and a static scan of the test files themselves.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"
t_sandbox

# Run a snippet in a fresh shell that has the helpers and its own sandbox; the
# output (including any "FAIL ..." line the helpers print) is returned.
child() {
    OUT="$T_TMP/outside-of-child" TESTS_DIR="$TESTS_DIR" bash -c 'source "$TESTS_DIR/helpers.sh"; t_sandbox; '"$1" 2>&1 </dev/null
}

# ---- t_sandbox: no links to real programs --------------------------------
t_case 'sandbox: jq is a small script, not a link to the real program'
[ -z "$T_JQ" ] || { [ -f "$T_TMP/bin/jq" ] && [ ! -L "$T_TMP/bin/jq" ] && t_ok || t_bad 'jq is a link or missing'; }
[ -n "$T_JQ" ] || t_ok

t_case 'sandbox: the jq wrapper really runs jq'
[ -z "$T_JQ" ] || assert_eq "$(echo '{"a":1}' | "$T_TMP/bin/jq" -r .a)" 1
[ -n "$T_JQ" ] || t_ok

t_case 'sandbox: writing over the jq wrapper cannot reach the real jq'
if [ -n "$T_JQ" ]; then
    before="$(cksum <"$T_JQ")"
    printf 'echo hi\n' | t_stub jq
    assert_eq "$(cksum <"$T_JQ")" "$before"
else t_ok; fi
[ -z "$T_JQ" ] || t_wrap_tool "$T_JQ" "$T_TMP/bin" jq

t_case 't_only_stubs: a stub AI on PATH is a wrapper script, not a link into tests/stubs'
t_only_stubs claude codex
[ -f "$T_TMP/bin/claude" ] && [ ! -L "$T_TMP/bin/claude" ] && [ -x "$T_TMP/bin/claude" ] && t_ok || t_bad 'link or missing'
t_case 't_only_stubs: the wrapper runs the checked-in stub'
assert_contains "$("$T_TMP/bin/claude" --version 2>&1)" '.'

t_case 't_wrap_tool: the wrapper is a plain executable file that runs the program'
t_wrap_tool /bin/echo "$T_TMP/bin" say
assert_eq "$("$T_TMP/bin/say" a b)" 'a b'
[ -f "$T_TMP/bin/say" ] && [ ! -L "$T_TMP/bin/say" ] && t_ok || t_bad 'link'

t_case 't_wrap_tool: replaces an existing link instead of writing through it'
mkdir -p "$T_TMP/elsewhere"; printf 'precious\n' >"$T_TMP/elsewhere/real"
ln -s "$T_TMP/elsewhere/real" "$T_TMP/bin/lnk"
t_wrap_tool /bin/echo "$T_TMP/bin" lnk
assert_eq "$(cat "$T_TMP/elsewhere/real")" 'precious'
t_case 't_wrap_tool: and the entry is now a plain file'
[ -f "$T_TMP/bin/lnk" ] && [ ! -L "$T_TMP/bin/lnk" ] && t_ok || t_bad 'still a link'

t_case 't_mirror_tools: wrappers for system programs, minus the skipped ones, no links'
mkdir -p "$T_TMP/mirror"
t_mirror_tools "$T_TMP/mirror" ls
links="$(find "$T_TMP/mirror" -type l | wc -l | tr -d ' ')"
[ -x "$T_TMP/mirror/cat" ] && [ ! -e "$T_TMP/mirror/ls" ] && [ "$links" -eq 0 ] && t_ok || t_bad "cat or ls wrong, links=$links"
t_case 't_mirror_tools: a mirrored program works'
assert_eq "$(PATH="$T_TMP/mirror" cat <<<'x')" 'x'

# ---- t_stub: what it makes, and what it refuses -------------------------
t_case 't_stub: writes an executable file from standard input'
printf '#!/bin/sh\necho stubbed\n' | t_stub fakeprog
assert_eq "$("$T_TMP/bin/fakeprog")" 'stubbed'

t_case 't_stub: a link already at the target is replaced, never written through'
printf 'untouched\n' >"$T_TMP/elsewhere/victim"
ln -sf "$T_TMP/elsewhere/victim" "$T_TMP/bin/victim"
printf '#!/bin/sh\necho new\n' | t_stub victim
assert_eq "$(cat "$T_TMP/elsewhere/victim")" 'untouched'
t_case 't_stub: and the new stub is a plain executable file'
[ -f "$T_TMP/bin/victim" ] && [ ! -L "$T_TMP/bin/victim" ] && [ -x "$T_TMP/bin/victim" ] && t_ok || t_bad 'not a plain executable'

t_case 't_stub: refuses when T_TMP is empty, and writes nothing'
out="$(child 'T_TMP=""; echo x | t_stub oops; echo "after:$?"')"
assert_contains "$out" 'FAIL'
assert_contains "$out" 'T_TMP is not set'
t_case 't_stub: refuses when T_TMP is unset'
out="$(child 'unset T_TMP; echo x | t_stub oops')"
assert_contains "$out" 'FAIL'
t_case 't_stub: refuses when T_TMP is not an existing folder'
out="$(child 'T_TMP=/nonexistent/folder; echo x | t_stub oops')"
assert_contains "$out" 'T_TMP is not set to an existing folder'
t_case 't_stub: refuses when the bin folder resolves outside T_TMP (bin is a link)'
out="$(child 'mkdir -p "$T_TMP/other"; rm -rf "$T_TMP/bin"; ln -s "$T_TMP/other" "$T_TMP/bin"; echo x | t_stub oops; [ ! -e "$T_TMP/other/oops" ] && echo NOTHING-WRITTEN')"
assert_contains "$out" 'resolves outside the sandbox'
assert_contains "$out" 'NOTHING-WRITTEN'
t_case 't_stub: refuses when the bin folder is missing'
out="$(child 'rm -rf "$T_TMP/bin"; echo x | t_stub oops')"
assert_contains "$out" 'sandbox bin folder is missing'
t_case 't_stub: refuses a name with a slash or dots, and nothing is written'
out="$(child 'echo x | t_stub ../escape; echo x | t_stub a/b; echo x | t_stub ""; ls "$T_TMP" | grep -c escape')"
assert_contains "$out" 'bad name [../escape]'
assert_contains "$out" 'bad name [a/b]'
assert_contains "$out" 'bad name []'
case "$out" in *$'\n0') t_ok ;; *) t_bad "$out" ;; esac

t_case 't_stub_in: writes into a folder inside the sandbox'
mkdir -p "$T_TMP/inner"
printf '#!/bin/sh\necho inner\n' | t_stub_in "$T_TMP/inner" prog
assert_eq "$("$T_TMP/inner/prog")" 'inner'
t_case 't_stub_in: refuses a folder outside the sandbox'
out="$(child 'echo x | t_stub_in /tmp oops')"
assert_contains "$out" 'is not an existing folder inside the sandbox'
t_case 't_stub_in: refuses a folder inside the sandbox that is a link to the outside'
mkdir -p "$T_TMP/outside-of-child"
out="$(child 'ln -s "$OUT" "$T_TMP/lnkdir"; echo x | t_stub_in "$T_TMP/lnkdir" oops; [ ! -e "$OUT/oops" ] && echo NOTHING-WRITTEN')"
assert_contains "$out" 'is not an existing folder inside the sandbox'
assert_contains "$out" 'NOTHING-WRITTEN'
t_case 't_stub_in: refuses the checked-in stubs folder'
out="$(child 'echo x | t_stub_in "$TESTS_DIR/stubs" oops; [ ! -e "$TESTS_DIR/stubs/oops" ] && echo NOTHING-WRITTEN')"
assert_contains "$out" 'is not an existing folder inside the sandbox'
assert_contains "$out" 'NOTHING-WRITTEN'
t_case 't_stub_in: refuses a folder that does not exist'
out="$(child 'echo x | t_stub_in "$T_TMP/nope" oops')"
assert_contains "$out" 'FAIL'
t_case 'a refused stub in a pipeline still counts as a failed check in the file'
out="$(child 'echo x | t_stub_in /tmp oops; echo "failures=$T_FAIL"')"
assert_contains "$out" 'failures=1'

t_case 'the checked-in stubs are unchanged by all of the above'
git_state() { [ -d "$SOA_ROOT/.git" ] || [ -f "$SOA_ROOT/.git" ] && git -C "$SOA_ROOT" status --porcelain -- tests/stubs; }
assert_eq "$(git_state)" ''

# ---- every sandbox is removed when the test file ends ---------------------
given="$T_TMP/given"; mkdir -p "$given"
t_case 'a test file that never calls t_cleanup still leaves nothing behind'
TMPDIR="$given" bash -c 'source "$1/helpers.sh"; t_sandbox; t_sandbox; echo x >"$T_TMP/f"; exit 0' _ "$TESTS_DIR" >/dev/null 2>&1
assert_eq "$(find "$given" -mindepth 1 | wc -l | tr -d ' ')" 0
t_case 'a test file that fails midway (exit 1) leaves nothing behind'
TMPDIR="$given" bash -c 'source "$1/helpers.sh"; t_sandbox; exit 1' _ "$TESTS_DIR" >/dev/null 2>&1
assert_eq "$(find "$given" -mindepth 1 | wc -l | tr -d ' ')" 0
t_case 'a test file stopped by TERM leaves nothing behind'
TMPDIR="$given" bash -c 'source "$1/helpers.sh"; t_sandbox; echo ready >"$2/ready"; sleep 30' _ "$TESTS_DIR" "$T_TMP" >/dev/null 2>&1 &
pid=$!
t_wait_for test -s "$T_TMP/ready"
kill -TERM "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
assert_eq "$(find "$given" -mindepth 1 | wc -l | tr -d ' ')" 0
t_case 'a test file run on its own (bash tests/test_x.sh) cleans up after itself'
printf '#!/usr/bin/env bash\nsource "%s/helpers.sh"\nt_sandbox\nt_case x\nt_ok\nt_finish\n' "$TESTS_DIR" >"$T_TMP/test_direct.sh"
TMPDIR="$given" bash "$T_TMP/test_direct.sh" >/dev/null 2>&1
assert_eq "$(find "$given" -mindepth 1 | wc -l | tr -d ' ')" 0
t_case 'the clean-up only removes folders named soa-test.*'
mkdir -p "$T_TMP/not-a-sandbox/keep"
child '_t_rm_sandbox "$T_TMP/../not-a-sandbox"; _t_rm_sandbox /; _t_rm_sandbox ""' >/dev/null
assert_file "$T_TMP/not-a-sandbox/keep"

# ---- the sandbox root itself cannot be steered ---------------------------------
mkdir -p "$T_TMP/outside-of-child"
decoy="$T_TMP/outside-of-child"
nothing_in_decoy() { [ -z "$(find "$decoy" -mindepth 1 \( -type f -o -type l \) | head -1)" ]; }

t_case 'root: a sandbox root replaced by a link to another folder is refused by t_stub, decoy untouched'
rm -rf "${decoy:?}"/*; mkdir -p "$decoy/bin"
out="$(child 'mv "$T_TMP" "$T_TMP.real"; ln -s "$OUT" "$T_TMP"; echo x | t_stub oops; echo x | t_stub_in "$T_TMP/bin" oops2; t_wrap_tool /bin/echo "$T_TMP/bin" oops3')"
assert_contains "$out" 'is not the sandbox folder this test made'
nothing_in_decoy && t_ok || t_bad "decoy has $(find "$decoy" -type f)"
t_case 'root: ...and t_mirror_tools refuses it too'
out="$(child 'mv "$T_TMP" "$T_TMP.real"; mkdir -p "$OUT/m"; ln -s "$OUT" "$T_TMP"; t_mirror_tools "$T_TMP/m"')"
assert_contains "$out" 'is not the sandbox folder this test made'
nothing_in_decoy && t_ok || t_bad 'decoy was written'
t_case 'root: a sandbox root replaced by a different real folder is refused'
out="$(child 'mv "$T_TMP" "$T_TMP.real"; mkdir -p "$T_TMP/bin"; echo x | t_stub oops; [ ! -e "$T_TMP/bin/oops" ] && echo NOTHING-WRITTEN')"
assert_contains "$out" 'is not the sandbox folder this test made'
assert_contains "$out" 'NOTHING-WRITTEN'
t_case 'root: a bin folder that is a link to a decoy is refused, decoy untouched'
out="$(child 'rm -rf "$T_TMP/bin"; ln -s "$OUT" "$T_TMP/bin"; echo x | t_stub oops')"
assert_contains "$out" 'resolves outside the sandbox'
nothing_in_decoy && t_ok || t_bad 'decoy was written'
t_case 'root: the removal at the end does not follow a swapped root either'
mkdir -p "$decoy/keepme"
child 'mv "$T_TMP" "$T_TMP.real"; ln -s "$OUT" "$T_TMP"; _t_rm_sandbox "$T_TMP"' >/dev/null 2>&1
assert_file "$decoy/keepme"
rmdir "$decoy/keepme"
t_case 'root: an ancestor link retargeted to a decoy holding a same-named folder: the decoy survives'
base2="$T_TMP/base2"; mkdir -p "$base2"
T_BASE_TMP="$base2" child 'N="${T_TMP##*/}"; mkdir -p "$OUT/anc/$N/keep"; mv "$T_BASE_TMP" "$T_BASE_TMP.real"; ln -s "$OUT/anc" "$T_BASE_TMP"; _t_rm_sandbox "$T_TMP"; _t_rm_sandbox "$OUT/anc/$N"' >/dev/null 2>&1
[ -d "$(find "$decoy/anc" -mindepth 2 -maxdepth 2 -name keep | head -1)" ] && t_ok || t_bad 'decoy folder was removed'

# ---- bin as a leftover link to a real tools folder ---------------------------------
tools="$T_TMP/outside-of-child/tools"; mkdir -p "$tools"
for n in claude codex jq; do printf 'real %s\n' "$n" >"$tools/$n"; chmod 755 "$tools/$n"; done
tools_sum="$(cd "$tools" && cksum claude codex jq; stat -c %a claude codex jq)"
t_case 'bin link: t_only_stubs refuses a bin that is a link to a real tools folder, and the tools are untouched'
out="$(child 'rm -rf "$T_TMP/bin"; ln -s "$OUT/tools" "$T_TMP/bin"; t_only_stubs claude codex; echo "rc=$?"')"
assert_contains "$out" 'could not clear'
t_case 'bin link: ...the tools folder is byte for byte the same'
assert_eq "$(cd "$tools" && cksum claude codex jq; stat -c %a claude codex jq)" "$tools_sum"
t_case 'bin link: _t_hide_jq refuses it too, and the tools are untouched'
out="$(child 'rm -rf "$T_TMP/bin"; ln -s "$OUT/tools" "$T_TMP/bin"; _t_hide_jq; echo "rc=$?"')"
assert_contains "$out" 'could not clear'
assert_eq "$(cd "$tools" && cksum claude codex jq; stat -c %a claude codex jq)" "$tools_sum"
t_case 'bin link: t_stub_in on a link folder inside the sandbox is refused as well'
out="$(child 'ln -s "$OUT/tools" "$T_TMP/linkdir"; echo x | t_stub_in "$T_TMP/linkdir" claude')"
assert_contains "$out" 'is not an existing folder inside the sandbox'
assert_eq "$(cd "$tools" && cksum claude codex jq; stat -c %a claude codex jq)" "$tools_sum"

# ---- a failed removal never turns into a write through a link ----------------
t_case 'write: a link that cannot be removed (read-only bin) is refused and the decoy is untouched'
if [ "$(id -u)" = 0 ]; then echo 'note: running as root, so the read-only folder case is skipped'; t_ok; else
    printf 'precious\n' >"$decoy/victim"; sum="$(cksum <"$decoy/victim")"
    out="$(child 'ln -s "$OUT/victim" "$T_TMP/bin/v"; chmod 555 "$T_TMP/bin"; echo hacked | t_stub v; chmod 755 "$T_TMP/bin"')"
    assert_contains "$out" 'could not remove'
    t_case 'write: ...and the decoy file is byte for byte the same'
    assert_eq "$(cksum <"$decoy/victim")" "$sum"
fi
t_case 'write: the exclusive writer refuses to write through an existing link'
printf 'precious\n' >"$decoy/victim2"; sum="$(cksum <"$decoy/victim2")"
out="$(child 'ln -s "$OUT/victim2" "$T_TMP/bin/w"; echo hacked | _t_write_new "$T_TMP/bin/w"; echo "rc=$?"')"
assert_contains "$out" 'rc=1'
t_case 'write: ...and a dangling link too, and the decoy is unchanged'
out="$(child 'ln -s "$OUT/not-yet" "$T_TMP/bin/d"; echo hacked | _t_write_new "$T_TMP/bin/d"; echo "rc=$?"')"
[[ "$out" == *'rc=1'* ]] && [ ! -e "$decoy/not-yet" ] && [ "$(cksum <"$decoy/victim2")" = "$sum" ] && t_ok || t_bad "$out"

# ---- mirroring never changes the mode of something it did not make -----------
t_case 'mirror: a pre-existing link to a mode-600 file is left alone and the file stays 600'
printf 'private\n' >"$decoy/private"; chmod 600 "$decoy/private"
out="$(child 'mkdir -p "$T_TMP/m"; ln -s "$OUT/private" "$T_TMP/m/cat"; t_mirror_tools "$T_TMP/m" ls; [ -x "$T_TMP/m/grep" ] && echo OTHERS-EXEC')"
assert_contains "$out" 'OTHERS-EXEC'
assert_eq "$(stat -c %a "$decoy/private")" 600

# ---- a scan of the test files ---------------------------------------------
# scan_file FILE: print "file:line: text" for each line that breaks a rule.
# What it catches: a redirect, tee, rm, chmod, touch, cp, mv, install or ln that
# names tests/stubs (or $TESTS_DIR/stubs) as the target; a redirect or
# tee into $T_TMP/bin/ (use t_stub); a cp, mv or install into $T_TMP/bin/ with
# no rm -f first; a link (ln -s) whose source is a real program ($T_JQ,
# $(command -v ...), /usr, /bin, $TESTS_DIR/stubs, $SOA_ROOT).
# What it does not catch: a path hidden in another variable (stubs="$TESTS_DIR/stubs"
# then ... >"$stubs/x"), a write built with eval or inside a generated script,
# or a target on a line split with a backslash.
scan_file() {
    local f="$1" q="[\"']" pat
    local -a rules=(
        ">>?\\s*${q}?[^ \"'|;&)]*stubs(/|[\"' ]|\$)"
        "\\b(tee|rm|chmod|touch|truncate|chown)\\b[^;&|]*stubs(/|[\"' ]|\$)"
        "\\b(cp|mv|install|ln)\\b[^;&|]*stubs[^ ;&|]*${q}?\\s*(\$|[;&|)])"
        "sed\\s+-i[^;&|]*stubs"
        "t_stub(_in)?\\b[^;&|]*stubs"
        ">>?\\s*${q}?\\\$T_TMP/bin/"
        "\\btee\\b[^;&|]*\\\$T_TMP/bin/"
        "^(?!.*\\brm -f\\b).*\\b(cp|mv|install)\\b[^;&|]*\\\$T_TMP/bin/"
        "\\bln\\s+-[sfn]+\\s+${q}?(\\\$T_JQ|\\\$\\(command -v|\\\${?T_JQ|/usr|/bin|\\\$TESTS_DIR/stubs|\\\${TESTS_DIR}/stubs|\\\$SOA_ROOT)"
    )
    pat="$(IFS='|'; printf '%s' "${rules[*]}")"
    grep -nP -- "$pat" "$f" | sed "s|^|${f##*/}:|"
}

fx="$T_TMP/scanfix"; mkdir -p "$fx"
bad_lines=(
    'cat >"$TESTS_DIR/stubs/claude" <<EOF'
    'printf x >> "$SOA_ROOT/tests/stubs/gh"'
    'echo x | tee "$TESTS_DIR/stubs/agy"'
    'rm -f "$TESTS_DIR/stubs/grok"'
    'chmod +x "$TESTS_DIR/stubs/codex"'
    'cp "$T_TMP/x" "$TESTS_DIR/stubs/gemini"'
    'mv "$T_TMP/x" tests/stubs/gemini'
    'sed -i s/a/b/ "$TESTS_DIR/stubs/gh"'
    'echo hi | t_stub_in "$TESTS_DIR/stubs" gh'
    'cat >"$T_TMP/bin/claude" <<EOS'
    'printf "#!/bin/sh\n" >"$T_TMP/bin/codex"'
    'echo x | tee "$T_TMP/bin/codex"'
    'cp "$real" "$T_TMP/bin/claude"'
    'ln -sf "$T_JQ" "$T_TMP/bin/jq"'
    'ln -s "$(command -v git)" "$T_TMP/bin/git"'
    'ln -s /usr/bin/git "$T_TMP/bin/git"'
    'ln -sf "$TESTS_DIR/stubs/gh" "$T_TMP/bin/gh"'
    'ln -s "$SOA_ROOT/bin/soa" "$T_TMP/bin/soa"'
)
good_lines=(
    'printf x | t_stub codex'
    't_stub_in "$T_TMP/real" curl <<EOS'
    't_wrap_tool "$TESTS_DIR/stubs/gh" "$T_TMP/bin" gh'
    'rm -f "$T_TMP/bin/claude"; cp "$(command -v bash)" "$T_TMP/bin/claude"'
    'ln -s "$T_TMP/elsewhere" "$HOME/Work/lnk"'
    'ln -s "$T_TMP/real.conf" "$CONF"'
    'out="$(cat "$TESTS_DIR/stubs/claude")"'
    'cp "$TESTS_DIR/stubs/claude" "$T_TMP/copy"'
    'PATH="$T_TMP/bin:$TESTS_DIR/stubs:/usr/bin"'
    'ls "$T_TMP/bin" >"$T_TMP/listing"'
    'bash "$TESTS_DIR/stubs/claude" --version >"$T_TMP/out"'
)
n=0
for line in "${bad_lines[@]}"; do
    n=$((n + 1)); printf '%s\n' "$line" >"$fx/bad$n.sh"
    t_case "scan catches: $line"
    [ -n "$(scan_file "$fx/bad$n.sh")" ] && t_ok || t_bad 'not flagged'
done
n=0
for line in "${good_lines[@]}"; do
    n=$((n + 1)); printf '%s\n' "$line" >"$fx/good$n.sh"
    t_case "scan allows: $line"
    [ -z "$(scan_file "$fx/good$n.sh")" ] && t_ok || t_bad "flagged: $(scan_file "$fx/good$n.sh")"
done

for f in "$TESTS_DIR"/test_*.sh "$TESTS_DIR/helpers.sh" "$TESTS_DIR/msg_world.sh" "$TESTS_DIR/run.sh"; do
    [ -f "$f" ] || continue
    [ "$f" = "$TESTS_DIR/test_sandbox_rules.sh" ] && continue
    t_case "rules: ${f##*/} writes nothing to tests/stubs, makes stubs only through the helper, links no real program"
    hits="$(scan_file "$f")"
    [ -z "$hits" ] && t_ok || t_bad "$(printf '%s' "$hits" | head -3)"
done

t_finish
