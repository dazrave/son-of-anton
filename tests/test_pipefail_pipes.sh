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

Q="'"
export RE="(^|[^|])\\|[[:space:]]*(grep[[:space:]].*(-[A-Za-z]*[qm]([[:space:]]|\$)|--quiet|--max-count)|head([[:space:]]|\$)|sed[[:space:]].*${Q}[^${Q}]*[^A-Za-z]q([^A-Za-z]|\$)|awk[[:space:]].*[^A-Za-z]exit([^A-Za-z]|\$)|read([[:space:]]|\$)|jq[[:space:]].*(first|limit)[(])"

scan() {
    local f
    for f in "$SOA_ROOT/install.sh" "$SOA_ROOT/bin/soa" "$SOA_ROOT"/lib/*.sh "$SOA_ROOT"/providers/*.sh "$SOA_ROOT"/linux/*; do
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
assert_eq "$(mk 'dnf --version | head -1 | grep -qi dnf5 && x=1')" 'HIT'
assert_eq "$(mk 'cmd 2>&1 | grep -q foo')" 'HIT'
assert_eq "$(mk 'cmd | grep -c foo')" ''
assert_eq "$(mk 'a || head -1 x')" ''
assert_eq "$(mk $'# pipe-ok: tiny\ncmd | grep -q foo')" ''

t_finish
