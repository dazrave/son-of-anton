#!/usr/bin/env bash
# An AI that runs inside Node names its process with a command-line rule, so
# an unrelated Node program in the brain is not counted as an AI. Tested on the
# real lib/state.sh and lib/providers.sh.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2317,SC2031,SC2030
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
export SOA_PROVIDERS_DIR="$SOA_ROOT/providers"
t_load

TAB=$'\t'
t_case 'Gemini declares only its own name plus command-line rules for node'
assert_eq "$(prov_gemini_process_names)|$(prov_gemini_process_rules | tr '\t' '~' | tr '\n' ' ')" 'gemini|node~/bin/gemini node~/@google/gemini-cli/dist/index.js node~/@google/gemini-cli/bundle/gemini.js '

t_case 'providers_load keeps the rules and does not add a bare node name'
assert_contains "${SOA_AI_PROCESS_RULES[*]}" "node${TAB}/bin/gemini"
case " ${SOA_AI_PROCESS_NAMES[*]} " in *" node "*) t_bad 'bare node is listed' ;; *) t_ok ;; esac

# ---- the matcher (provider_rule_matches), on command-line files
cmd() { printf '%s\0' "$@" >"$T_TMP/cmdline"; }
matches() { provider_rule_matches "$1" "$T_TMP/cmdline"; }
cmd node /home/u/.local/bin/gemini --prompt hi
t_case 'node running the npm Gemini program counts'
matches node && t_ok || t_bad 'no'
cmd node /home/u/.local/lib/node_modules/@google/gemini-cli/bundle/gemini.js
t_case 'node running the package entry file counts'
matches node && t_ok || t_bad 'no'
for p in ./docs-preview/server.js /home/gemini-fan/app.js /srv/gemini-cli-docs/server.js \
    /home/u/gemini-cli/app.js /home/u/Work/brain/tools/bin/geminize.js /opt/gemini/bin/gemini-helper; do
    cmd node "$p"
    t_case "an unrelated Node program does not count: $p"
    matches node && t_bad 'counted' || t_ok
done
cmd node /usr/bin/other --note /x/bin/gemini
t_case 'a later word that ends with the program counts (the rule is per word)'
matches node && t_ok || t_bad 'no'
cmd node
t_case 'node with no script does not count'
matches node && t_bad 'counted' || t_ok
cmd python /x/bin/gemini
t_case 'a rule for node does not apply to another process name'
matches python && t_bad 'counted' || t_ok
t_case 'a command line that cannot be read is skipped without a word'
out="$(provider_rule_matches node "$T_TMP/none" 2>&1)"; rc=$?
assert_eq "$rc|$out" '1|'

# ---- end to end through ai_active_in, with real processes (a copy of bash called node)
brain="$HOME/Work/brain"; mkdir -p "$brain" "$T_TMP/nodebin"
cp "$(command -v bash)" "$T_TMP/nodebin/node"
spawn_node() { # spawn_node ARG: a "node" process in the brain with ARG as its script
    ( cd "$brain" && exec "$T_TMP/nodebin/node" -c 'sleep 8; :' "$1" ) &
    SPAWNED=$!
    t_wait_for grep -q "^node$" "/proc/$SPAWNED/comm"
}
reap() { kill "$SPAWNED" 2>/dev/null; wait "$SPAWNED" 2>/dev/null; return 0; }

t_case 'a node docs server in the brain does not block'
spawn_node /srv/docs/server.js
ai_active_in "$brain" && t_bad 'blocked' || t_ok
reap
t_case 'a node program in a folder named for Gemini does not block'
spawn_node /home/gemini-fan/app.js
ai_active_in "$brain" && t_bad 'blocked' || t_ok
reap
t_case 'node running the Gemini program in the brain does block'
spawn_node /home/u/.local/bin/gemini
ai_active_in "$brain" && t_ok || t_bad 'not seen'
reap
t_case 'node running the Gemini package entry file in the brain does block'
spawn_node /x/node_modules/@google/gemini-cli/bundle/gemini.js
ai_active_in "$brain" && t_ok || t_bad 'not seen'
reap
t_case 'N7: node running the older package entry file (dist/index.js) does block'
spawn_node /x/node_modules/@google/gemini-cli/dist/index.js
ai_active_in "$brain" && t_ok || t_bad 'not seen'
reap
t_case 'N7: a folder named gemini-cli with another file does not block'
spawn_node /x/node_modules/@google/gemini-cli/dist/other.js
ai_active_in "$brain" && t_bad 'blocked' || t_ok
reap
t_case 'the same Gemini program outside the brain does not block it'
spawn_node /home/u/.local/bin/gemini
( cd "$T_TMP" && ai_active_in "$T_TMP/elsewhere" ) && t_bad 'blocked' || t_ok
reap
t_cleanup
