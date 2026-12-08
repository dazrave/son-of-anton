#!/usr/bin/env bash
# The default path (no sign-in set): an AI gets the person's whole environment
# except the OTHER AIs' own key and config-folder variables. Shared cloud names
# (Google, AWS, Azure, proxies, GitHub tokens) are the person's own and always
# pass through, for every AI. A table, not a spot check.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2034
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/signin_world.sh"
signin_world
ID1='11111111-1111-4111-8111-111111111111'

SHARED='GOOGLE_APPLICATION_CREDENTIALS GOOGLE_CLOUD_PROJECT GOOGLE_CLOUD_LOCATION GOOGLE_CLOUD_REGION CLOUDSDK_CONFIG CLOUDSDK_CORE_PROJECT AWS_PROFILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AZURE_CLIENT_ID AZURE_TENANT_ID HTTPS_PROXY HTTP_PROXY NO_PROXY https_proxy GH_TOKEN GITHUB_TOKEN ANTHROPIC_BASE_URL ANTHROPIC_CUSTOM_HEADERS ANTHROPIC_VERTEX_PROJECT_ID OPENAI_BASE_URL OPENAI_ORG_ID OPENAI_PROJECT GEMINI_FORCE_ENCRYPTED_FILE_STORAGE EDITOR MY_OWN_SETTING'
declare -A OWN=(
  [claude]='ANTHROPIC_API_KEY CLAUDE_CONFIG_DIR CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CODE_USE_VERTEX'
  [codex]='OPENAI_API_KEY CODEX_HOME CODEX_API_KEY'
  [gemini]='GEMINI_API_KEY GEMINI_CLI_HOME GOOGLE_API_KEY'
  [grok]='XAI_API_KEY GROK_HOME')
ALL="$SHARED ${OWN[claude]} ${OWN[codex]} ${OWN[gemini]} ${OWN[grok]}"

# An AI that writes down the NAMES it can see (never values) among the ones we set.
for ai in claude codex gemini grok; do
    t_stub "$ai" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version|-v) echo 9.9.9; exit 0 ;; esac
case "\${1:-} \${2:-}" in 'auth status'|'login status') exit 0 ;; 'mcp list') echo '[]'; exit 0 ;; esac
for v in $ALL; do [ -n "\${!v+x}" ] && echo "\$v"; done | sort >"$T_TMP/seen.$ai"
exit 0
EOS
done

run_with_everything() { # run_with_everything AI
    local v
    rm -f "$T_TMP/seen.$1"
    (
        for v in $ALL; do export "$v=x"; done
        _chat_go new "$1" '' "$ID1" hi >/dev/null 2>&1
    )
}

for ai in claude codex gemini grok; do
    run_with_everything "$ai"
    want="$(tr ' ' '\n' <<<"$SHARED ${OWN[$ai]}" | sort)"
    t_case "default path, $ai: sees the shared names and its own, and nothing of the other AIs"
    assert_eq "$(cat "$T_TMP/seen.$ai" 2>/dev/null)" "$want"
done

t_case 'default path: a Claude chat on Vertex keeps all three Google names'
rm -f "$T_TMP/seen.claude"
( export CLAUDE_CODE_USE_VERTEX=1 ANTHROPIC_VERTEX_PROJECT_ID=v GOOGLE_APPLICATION_CREDENTIALS=/sa.json GOOGLE_CLOUD_PROJECT=p CLOUDSDK_CONFIG=/g
  _chat_go new claude '' "$ID1" hi >/dev/null 2>&1 )
assert_eq "$(grep -cE '^(GOOGLE_APPLICATION_CREDENTIALS|GOOGLE_CLOUD_PROJECT|CLOUDSDK_CONFIG)$' "$T_TMP/seen.claude")" '3'

# The same for a second opinion started from inside another AI's environment.
t_case 'second opinion: shared names reach the second AI as well'
rm -f "$T_TMP/seen.codex"
printf 'Q\n' >"$T_TMP/ask.txt"
( for v in $ALL; do export "$v=x"; done; STUB_ANSWER=fine soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" >/dev/null 2>&1 )
want="$(tr ' ' '\n' <<<"$SHARED ${OWN[codex]}" | sort)"
assert_eq "$(cat "$T_TMP/seen.codex" 2>/dev/null)" "$want"

# ---- inside a set: the shared cloud names still pass through, for every AI -----------
signin_set_create work Work >/dev/null 2>&1
signin_set_select work
KEEP='CLOUDSDK_CONFIG CLOUDSDK_CORE_PROJECT AWS_PROFILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AZURE_CLIENT_ID AZURE_TENANT_ID HTTPS_PROXY HTTP_PROXY NO_PROXY https_proxy GH_TOKEN GITHUB_TOKEN EDITOR MY_OWN_SETTING'
for ai in claude codex gemini grok; do
    run_with_everything "$ai"
    t_case "in a set, $ai: the shared cloud, proxy and GitHub names pass through"
    missing=''
    for v in $KEEP; do grep -qx "$v" "$T_TMP/seen.$ai" 2>/dev/null || missing="$missing $v"; done
    assert_eq "$missing" ''
    t_case "in a set, $ai: nothing of the other AIs' own variables"
    others=''
    for o in claude codex gemini grok; do [ "$o" = "$ai" ] || others="$others ${OWN[$o]}"; done
    leaked=''
    for v in $others; do case " ${OWN[$ai]} " in *" $v "*) continue ;; esac; grep -qx "$v" "$T_TMP/seen.$ai" 2>/dev/null && leaked="$leaked $v"; done
    assert_eq "$leaked" ''
done
signin_set_select default

t_finish
