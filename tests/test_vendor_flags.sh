#!/usr/bin/env bash
# Every option the Gemini, Grok and Antigravity providers put on a command line
# must appear in the captured official `--help` of the release they were
# checked against (tests/fixtures/vendor-help/). The captures hold no secrets
# and no personal paths. Anything not in a capture is refused by the provider.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
cp "$SOA_ROOT/providers/"{gemini,grok,antigravity}.sh "$T_TMP/providers/"
unset SOA_EXTRA_LIB GEMINI_API_KEY XAI_API_KEY
t_load
FX="$TESTS_DIR/fixtures/vendor-help"

# in_capture FILE OPTION: the option is a word in the capture.
in_capture() { grep -Eq -- "(^|[^A-Za-z0-9_-])${2//-/\\-}([^A-Za-z0-9_-]|\$)" "$FX/$1"; }

# Every option name a command contains (the part before "=" for glued values).
flags_of() {
    local el
    for el in "$@"; do
        case "$el" in
            --) ;;
            --*=*) printf '%s\n' "${el%%=*}" ;;
            --*|-?) printf '%s\n' "$el" ;;
        esac
    done
}

# Commands, with every folder, model and chat shape the providers allow.
gather() {
    local ai="$1" action careful dir="$T_TMP"
    mkdir -p "$dir/extra"
    for action in new carry_on; do
        for careful in ask go; do
            provider_call "$ai" command "$action" "$careful" '' "$dir" '' 'hi' >/dev/null 2>&1 \
                && printf '%s\n' "${SOA_CMD[@]}"
            provider_call "$ai" command "$action" "$careful" '' "$dir" '' 'hi' "$dir/extra" >/dev/null 2>&1 \
                && printf '%s\n' "${SOA_CMD[@]}"
        done
    done
    provider_call "$ai" command new ask '' "$dir" 11111111-2222-4333-8444-555555555555 'hi' >/dev/null 2>&1 \
        && printf '%s\n' "${SOA_CMD[@]}"
    while IFS='|' read -r id _; do
        [ -n "$id" ] || continue
        provider_call "$ai" command new ask "$id" "$dir" '' 'hi' >/dev/null 2>&1 && printf '%s\n' "${SOA_CMD[@]}"
    done < <(provider_call "$ai" models)
}

# Stop the key route from adding to the checked sets by hand: also gather with
# a saved key and the key route (adds --settings for Antigravity).
printf 'AIzaSyDUMMYDUMMYDUMMYDUMMYDUMMY12345\n' | keys_set GEMINI_API_KEY >/dev/null 2>&1
routes_set antigravity key

check() { # AI CAPTUREFILE...
    local ai="$1" f flag missing='' all
    shift
    mapfile -t all < <(gather "$ai")
    while IFS= read -r flag; do
        [ -n "$flag" ] || continue
        local found=0
        for f in "$@"; do in_capture "$f" "$flag" && { found=1; break; }; done
        [ "$found" = 1 ] || missing+="$flag "
    done < <(flags_of "${all[@]}" | sort -u)
    printf '%s' "$missing"
}

t_case 'captures exist for every tool and carry the version in the file name'
ok=1
for f in gemini-0.72.1-help.txt grok-2.0.15-unified-help.txt grok-1.0.106-help.txt agy-1.5.25-help.txt grok-2.0.15-unified-login-help.txt; do [ -s "$FX/$f" ] || ok=0; done
[ "$ok" = 1 ] && t_ok || t_bad 'a capture is missing'
t_case 'no capture holds a personal path, an address or a key'
bad="$(grep -lE '/home/|/mnt/|@[a-z0-9-]+\.[a-z]|AIza|xai-[A-Za-z0-9]{16}' "$FX"/* 2>/dev/null | tr '\n' ' ')"
assert_eq "$bad" ''
t_case 'git diff --check is clean for every capture (no trailing space, no extra blank lines)'
bad=''
for f in "$FX"/*; do [ -z "$(git diff --no-index --check /dev/null "$f" 2>&1)" ] || bad+="$f "; done
assert_eq "$bad" ''
t_case 'gemini: every flag it emits is in the captured help'
assert_eq "$(check gemini gemini-0.72.1-help.txt)" ''
t_case 'grok: every flag it emits is in the captured help (stock and unified builds)'
assert_eq "$(check grok grok-2.0.15-unified-help.txt grok-1.0.106-help.txt)" ''
t_case 'antigravity: every flag it emits is in the captured help'
assert_eq "$(check antigravity agy-1.5.25-help.txt)" ''
t_case 'the flag finder really finds flags (it is not passing on an empty set)'
mapfile -t sample < <(gather antigravity)
[ "$(flags_of "${sample[@]}" | sort -u | wc -l)" -ge 3 ] && t_ok || t_bad 'too few flags found'
t_case 'and it would catch a flag that is not in the capture'
in_capture agy-1.5.25-help.txt --not-a-real-flag; assert_rc $? 1

# The behaviour the providers rely on that help text alone cannot show is held
# as probe captures, run on the real tools signed out with a throwaway home.
t_case 'grok: --continue with --add-dir is refused by the tool (so the provider refuses it)'
grep -q "cannot be used with '--add-dir" "$FX/grok-2.0.15-unified-probes.txt"; assert_rc $? 0
t_case 'grok: the prompt after -- is read as a prompt (reaches the sign-in check)'
grep -q -- '-- --always-approve' "$FX/grok-2.0.15-unified-probes.txt" && grep -q 'Not signed in' "$FX/grok-2.0.15-unified-probes.txt"; assert_rc $? 0
t_case 'antigravity: --settings is documented in its help'
grep -q -- '--settings' "$FX/agy-1.5.25-help.txt"; assert_rc $? 0
t_case 'antigravity: an inline --settings JSON is read by the tool'
grep -q 'modelProvider is set to "gemini"' "$FX/agy-1.5.25-probes.txt"; assert_rc $? 0
t_case 'antigravity: a prompt that is exactly a flag is refused by the tool'
grep -q 'took "--dangerously-skip-permissions" as its prompt' "$FX/agy-1.5.25-probes.txt"; assert_rc $? 0
t_case 'gemini: an unknown flag is refused by the tool, so the layout was really parsed'
grep -q 'Unknown arguments' "$FX/gemini-0.72.1-probes.txt"; assert_rc $? 0

t_finish
