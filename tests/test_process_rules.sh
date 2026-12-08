#!/usr/bin/env bash
# An AI that runs inside Node names its process with a command-line rule, so
# an unrelated Node program in the brain is not counted as an AI.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2317,SC2031,SC2030
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
export SOA_PROVIDERS_DIR="$SOA_ROOT/providers"
t_load

TAB=$'\t'
t_case 'Gemini declares only its own name plus command-line rules for node'
assert_eq "$(prov_gemini_process_names)|$(prov_gemini_process_rules | tr '\t' '~' | tr '\n' ' ')" 'gemini|node~/bin/gemini node~/gemini-cli/ '

t_case 'providers_load keeps the rules'
assert_contains "${SOA_AI_PROCESS_RULES[*]}" "node${TAB}/bin/gemini"

# ---- the matcher (provider_rule_matches)
cmd() { printf '%s\0' "$@" >"$T_TMP/cmdline"; }
cmd node /home/u/.local/bin/gemini --prompt hi
t_case 'node running the npm Gemini program counts'
provider_rule_matches node "$T_TMP/cmdline" && t_ok || t_bad 'no'
cmd node /home/u/.local/lib/node_modules/@google/gemini-cli/dist/index.js
t_case 'node running the package folder counts'
provider_rule_matches node "$T_TMP/cmdline" && t_ok || t_bad 'no'
cmd node ./docs-preview/server.js
t_case 'an unrelated Node program does not count'
provider_rule_matches node "$T_TMP/cmdline" && t_bad 'counted' || t_ok
cmd node /home/u/Work/brain/tools/bin/geminize.js
t_case 'a name that only starts like it does not count'
provider_rule_matches node "$T_TMP/cmdline" && t_bad 'counted' || t_ok
cmd python /x/bin/gemini
t_case 'a rule for node does not apply to another process name'
provider_rule_matches python "$T_TMP/cmdline" && t_bad 'counted' || t_ok
t_case 'an unreadable command line does not count'
provider_rule_matches node "$T_TMP/none" && t_bad 'counted' || t_ok

# ---- end to end with real processes (a copy of bash called node)
brain="$HOME/Work/brain"; mkdir -p "$brain" "$T_TMP/nodebin"
cp "$(command -v bash)" "$T_TMP/nodebin/node"
spawn_node() { # spawn_node ARG0-ish-text: a "node" process in the brain
    ( cd "$brain" && exec "$T_TMP/nodebin/node" -c 'sleep 8; :' "$1" ) &
    SPAWNED=$!
    t_wait_for grep -q "^node$" "/proc/$SPAWNED/comm"
}
reap() { kill "$SPAWNED" 2>/dev/null; wait "$SPAWNED" 2>/dev/null; return 0; }

t_case 'with the current state.sh: any node in the brain still counts (bare name kept, nothing weakened)'
spawn_node /srv/docs/server.js
ai_active_in "$brain" && t_ok || t_bad 'not seen'
reap

# The same libraries with the proposed state.sh patch applied.
copy="$T_TMP/copy"; mkdir -p "$copy"
cp -r "$SOA_ROOT/bin" "$SOA_ROOT/lib" "$SOA_ROOT/providers" "$SOA_ROOT/briefs" "$copy/"
git -C "$copy" apply "$SOA_ROOT/docs/patches/ai-active-cmdline.patch" 2>&1 && t_case 'the patch applies' && t_ok || { t_case 'the patch applies'; t_bad 'does not apply'; }

probe() { # probe TEXT: 0 when ai_active_in sees a node process given TEXT as an argument
    (
        SOA_ROOT="$copy"; SOA_PROVIDERS_DIR="$copy/providers"
        # shellcheck source=/dev/null
        source "$copy/lib/load.sh"; soa_load_libs
        spawn_node "$1"
        ai_active_in "$brain"; rc=$?
        reap
        exit "$rc"
    )
}
t_case 'patched: a node docs server in the brain does not block'
probe /srv/docs/server.js && t_bad 'blocked' || t_ok
t_case 'patched: node running the Gemini program in the brain does block'
probe /home/u/.local/bin/gemini && t_ok || t_bad 'not seen'
t_case 'patched: node running the Gemini package folder does block'
probe /x/node_modules/@google/gemini-cli/dist/index.js && t_ok || t_bad 'not seen'
t_cleanup
