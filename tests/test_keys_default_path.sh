#!/usr/bin/env bash
# The default path (no sign-in set): the launcher removes NOTHING from the
# person's environment when it starts an AI. The child's environment is the
# launcher's own plus, on a key route, the AI's own saved key. Inside a set the
# AI gets only its OWN key, login and folder variables of the other AIs removed
# (never shared cloud, proxy or GitHub names): a table, not a spot check.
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

# An AI that writes down its whole environment (sorted, names and values).
for ai in claude codex gemini grok; do
    t_stub "$ai" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in --version|-v) echo 9.9.9; exit 0 ;; esac
case "\${1:-} \${2:-}" in 'auth status'|'login status') exit 0 ;; 'mcp list') echo '[]'; exit 0 ;; esac
env | sort >"$T_TMP/envseen.$ai"
for v in $ALL; do [ -n "\${!v+x}" ] && echo "\$v"; done | sort >"$T_TMP/seen.$ai"
exit 0
EOS
done

# What the launcher itself adds to a chat's environment (not the person's).
strip_launcher() { grep -vE '^(_|SHLVL|PWD|OLDPWD|TMPDIR|SOA_SCRATCH|SOA_[A-Z_]*)=' ; }

run_with_everything() { # run_with_everything AI [extra VAR=value ...]
    local v ai="$1"
    shift
    rm -f "$T_TMP/seen.$ai" "$T_TMP/envseen.$ai" "$T_TMP/launcher.env"
    (
        for v in $ALL; do export "$v=value-of-$v"; done
        for v in "$@"; do export "${v?}"; done
        env | sort >"$T_TMP/launcher.env"
        _chat_go new "$ai" '' "$ID1" hi >/dev/null 2>&1
    )
}

for ai in claude codex gemini grok; do
    run_with_everything "$ai"
    t_case "default path, $ai: the child's whole environment is the launcher's own, nothing removed"
    assert_eq "$(strip_launcher <"$T_TMP/envseen.$ai")" "$(strip_launcher <"$T_TMP/launcher.env")"
done

t_case 'default path: a Claude chat on Vertex keeps all three Google names'
rm -f "$T_TMP/seen.claude"
( export CLAUDE_CODE_USE_VERTEX=1 ANTHROPIC_VERTEX_PROJECT_ID=v GOOGLE_APPLICATION_CREDENTIALS=/sa.json GOOGLE_CLOUD_PROJECT=p CLOUDSDK_CONFIG=/g
  _chat_go new claude '' "$ID1" hi >/dev/null 2>&1 )
assert_eq "$(grep -cE '^(GOOGLE_APPLICATION_CREDENTIALS|GOOGLE_CLOUD_PROJECT|CLOUDSDK_CONFIG)$' "$T_TMP/seen.claude")" '3'

# A key the LAUNCHER saved goes only to its own AI.
printf 'SAVED-CLAUDE-KEY-1234567890\n' | keys_set ANTHROPIC_API_KEY >/dev/null 2>&1
routes_set claude key
rm -f "$T_TMP/envseen.claude"
( unset ANTHROPIC_API_KEY; _chat_go new claude '' "$ID1" hi >/dev/null 2>&1 )
t_case 'default path: the launcher-saved Claude key reaches Claude on the key route'
assert_eq "$(grep -c '^ANTHROPIC_API_KEY=SAVED-CLAUDE-KEY-1234567890$' "$T_TMP/envseen.claude")" '1'
rm -f "$T_TMP/envseen.codex"
( unset ANTHROPIC_API_KEY; _chat_go new codex '' "$ID1" hi >/dev/null 2>&1 )
t_case 'default path: and never reaches Codex'
assert_eq "$(grep -c 'SAVED-CLAUDE-KEY' "$T_TMP/envseen.codex")" '0'
routes_clear claude; keys_remove ANTHROPIC_API_KEY >/dev/null 2>&1

# The same for a second opinion started from inside another AI's environment.
t_case 'second opinion, default path: the second AI gets the launcher environment untouched'
rm -f "$T_TMP/envseen.codex"
printf 'Q\n' >"$T_TMP/ask.txt"
( for v in $ALL; do export "$v=value-of-$v"; done; env | sort >"$T_TMP/launcher.env"
  soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" >/dev/null 2>&1 )
assert_eq "$(strip_launcher <"$T_TMP/envseen.codex")" "$(strip_launcher <"$T_TMP/launcher.env")"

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
