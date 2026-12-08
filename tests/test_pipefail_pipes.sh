#!/usr/bin/env bash
# Under "set -o pipefail" a pipeline whose reader stops early ("grep -q", "grep -m",
# "head", "sed q", "awk exit", "read", "jq first(...)") can report failure (SIGPIPE,
# status 141) when the producer still has output to write: a correct "yes" turns
# into "no", depending on timing. Found on Fedora 45, where
#   dnf --version | head -1 | grep -qi dnf5
# said "not dnf5". The cure is one rule: read the producer's output into a variable,
# then test the variable (a [[ pattern ]] or a here-string).
#
# This test fails when such a pipeline is written without an explicit marker
#   # pipe-ok: why it is safe
# on the same line or the line above.
#
# How it detects: for install.sh, bin/soa, lib/*.sh, providers/*.sh and linux/*, it joins
# a line to the next one when it ends in a single "|", skips comment lines, and looks for
# "| <early reader>" (not "||"). What it cannot see: a pipeline built through eval or
# a function ("producer | my_reader" where my_reader stops early), early readers it does
# not list (tail with a closed pipe, xargs, custom programs), pipelines inside strings
# that are run elsewhere, and whether the pipeline's status is actually used (it flags
# all of them; mark the harmless ones).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"

Q="'"; DQ='"'
# Any grep whose flags include q or m in ANY position or group (-q -qi -iq -qF -Fxq -m1 -m 1),
# or --quiet/--silent/--max-count; "|" and "|&"; sed with a quit command (1q, '1p;1q', '/x/q', q).
GREP_FLAGS="(-[A-Za-z0-9]*[qm][A-Za-z0-9]*|--quiet|--silent|--max-count)"
SED_Q="sed[[:space:]]+([^|]*[[:space:]${Q}${DQ};{/0-9\$])?q([[:space:]${Q}${DQ};}]|\$)"
export RE="(^|[^|])\\|&?[[:space:]]*(grep[[:space:]]+([^|]*[[:space:]])?${GREP_FLAGS}([[:space:]=]|\$)|head([[:space:]]|\$)|${SED_Q}|awk[[:space:]].*[^A-Za-z]exit([^A-Za-z]|\$)|read([[:space:]]|\$)|jq[[:space:]].*(first|limit)[(])"

scan() {
    local f
    for f in "$SOA_ROOT/install.sh" "$SOA_ROOT/bin/soa" "$SOA_ROOT"/lib/*.sh "$SOA_ROOT"/providers/*.sh "$SOA_ROOT"/linux/* "$SOA_ROOT"/scripts/*.sh; do
        [ -f "$f" ] || continue
        awk -v F="${f#"$SOA_ROOT"/}" '
            { line = $0; n = NR }
            joined != "" { line = joined " " $0; n = start; joined = "" }
            line ~ /^[[:space:]]*#/ { prev = $0; next }
            line ~ /[^|]\|[[:space:]]*$/ { joined = line; start = n; prev = $0; next }
            line ~ ENVIRON["RE"] && line !~ /pipe-ok:/ && prev !~ /pipe-ok:/ { printf "%s:%d: %s\n", F, n, line }
            { prev = $0 }
        ' "$f"
    done
}

t_case 'no unmarked early-reader pipeline (grep -q, head, sed q, awk exit, read, jq first) in the code'
bad="$(scan)"
if [ -z "$bad" ]; then t_ok; else t_bad "$(printf 'put the output in a variable, or add "# pipe-ok: why":\n%s' "$bad")"; fi

# The detector itself: it must flag the known-bad shapes and accept a marker.
t_case 'the detector flags the pattern that failed on Fedora and accepts a marker'
mk() { printf '%s\n' "$1" | awk '$0 ~ /^[[:space:]]*#/ {p=$0; next} $0 ~ ENVIRON["RE"] && $0 !~ /pipe-ok:/ && p !~ /pipe-ok:/ {print "HIT"} {p=$0}'; }
assert_eq "$(mk $'# pipe-ok: tiny\ncmd | grep -q foo')" ''

# Every shape of the reviewer's probe list must be flagged; the safe ones must not.
for line in \
    'dnf --version | grep -qi dnf5 && x=1' 'cmd | grep -qF foo' 'cmd | grep -qx foo' 'cmd | grep -qE a' \
    'cmd | grep -iq foo' 'cmd | grep -Fxq foo' 'cmd | grep -qaiE foo' 'cmd | grep -m1 foo' 'cmd | grep -m 1 foo' \
    'cmd | grep --quiet foo' 'cmd | grep --silent foo' 'cmd | grep --max-count=1 foo' 'cmd |& grep -q foo' \
    'cmd | grep -E x | grep -q y' 'if cmd | grep -q foo; then' 'cmd | head -1' 'cmd | head -n 1 | grep -q x' \
    'cmd | sed 1q' "cmd | sed -n '1p;1q'" "cmd | sed '/x/q'" 'cmd | sed q' 'cmd | read -r x' 'cmd | awk "{print; exit}"' \
    "cmd | jq -n 'first(inputs)'"; do
    t_case "detector flags: $line"
    assert_eq "$(mk "$line")" 'HIT'
done
for line in \
    'cmd | grep -c foo' 'cmd | grep -i foo' 'cmd | grep -E "a|b"' 'grep -q foo < <(cmd)' 'grep -q foo <<<"$x"' \
    'a || head -1 x' "cmd | sed 's/a/b/'" "cmd | sed -n '1p'" 'cmd | tr a b' 'cmd | grep -n foo'; do
    t_case "detector accepts: $line"
    assert_eq "$(mk "$line")" ''
done

t_finish
