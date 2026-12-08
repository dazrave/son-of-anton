#!/usr/bin/env bash
# Shared set-up for tests/test_signin_*.sh: a sandbox with all five providers
# and small stub AIs that write down which sign-in variables they can see.
# The stubs are made fresh here (never links to real tools).
# shellcheck disable=SC2154,SC2016

SIGNIN_SEEN='CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME ANTHROPIC_API_KEY OPENAI_API_KEY GEMINI_API_KEY XAI_API_KEY ANTHROPIC_CUSTOM_HEADERS ANTHROPIC_BASE_URL OPENAI_ORG_ID OPENAI_PROJECT OPENAI_BASE_URL GEMINI_FORCE_ENCRYPTED_FILE_STORAGE GOOGLE_CLOUD_PROJECT GOOGLE_CLOUD_LOCATION GOOGLE_APPLICATION_CREDENTIALS GOOGLE_CLOUD_REGION GOOGLE_GEMINI_BASE_URL GOOGLE_VERTEX_BASE_URL GEMINI_DEFAULT_AUTH_TYPE GEMINI_CLI_USE_COMPUTE_ADC'

# signin_stub NAME: a stub AI. It logs BIN, CWD, args and every sign-in
# variable it sees (names and folder values; a *_KEY only as "set"). It counts
# as signed in, when STUB_AWARE=1 and it was given a folder, only when that
# folder holds a sign-in file (no folder = this computer's sign-in), so a check that forgets the set is visible.
signin_stub() {
    local name="$1"
    t_stub "$name" <<EOS
#!/usr/bin/env bash
seen() {
    local v
    for v in $SIGNIN_SEEN; do
        [ -n "\${!v+x}" ] || continue
        case "\$v" in *_KEY) echo "ENV_\$v=set" ;; *) echo "ENV_\$v=\${!v}" ;; esac
    done
}
folder() {
    case "$name" in
        claude) printf '%s\n' "\${CLAUDE_CONFIG_DIR:-}" ;;
        codex) printf '%s\n' "\${CODEX_HOME:-}" ;;
        gemini) printf '%s\n' "\${GEMINI_CLI_HOME:-}" ;;
        grok) printf '%s\n' "\${GROK_HOME:-}" ;;
    esac
}
aware_in() { [ "\${STUB_AWARE:-0}" != 1 ] || { d="\$(folder)"; [ -z "\$d" ] || [ -e "\$d/signed-in" ]; }; }
case "\${1:-}" in
    --version|-v) [ -z "\${STUB_VERSION_SLEEP:-}" ] || sleep "\$STUB_VERSION_SLEEP"; echo "\${STUB_VERSION:-9.9.9}"; exit 0 ;;
esac
case "\${1:-} \${2:-}" in
    'auth status') { echo "CHECK=$name"; seen; } >>"\$STUB_LOG"
        aware_in && { echo '{"loggedIn": true}'; exit 0; }; echo '{"loggedIn": false}'; exit 1 ;;
    'mcp list') { echo "CHECK=mcp"; seen; } >>"\$STUB_LOG"; echo '[]'; exit 0 ;;
    'login status') { echo "CHECK=$name"; seen; } >>"\$STUB_LOG"
        aware_in && exit 0; echo 'Not logged in'; exit 1 ;;
esac
{
    echo "BIN=$name"
    echo "CWD=\$PWD"
    for a in "\$@"; do printf 'ARG=%s\n' "\$a"; done
    seen
    echo "END"
} >>"\$STUB_LOG"
[ -z "\${STUB_ANSWER:-}" ] || { cat >/dev/null; printf '%s\n' "\$STUB_ANSWER"; }
exit 0
EOS
}

# signin_world: the sandbox, the stubs, all providers, one brain.
signin_world() {
    t_sandbox
    # shellcheck disable=SC2086
    unset SOA_EXTRA_LIB SOA_SIGNIN_SET $SIGNIN_SEEN ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN GOOGLE_API_KEY
    cp "$SOA_ROOT"/providers/*.sh "$T_TMP/providers/"
    t_only_stubs
    local n
    for n in claude codex gemini grok; do signin_stub "$n"; done
    mkdir -p "$HOME/.config/son-of-anton" "$HOME/Work/brain/handoff"
    printf 'SETUP_DONE=yes\nBRAIN_DIR=%s\n' "$HOME/Work/brain" >"$HOME/.config/son-of-anton/config"
    t_load
    ui_init
}

# The lines of the stub log that name a sign-in variable (each once, in order:
# a check and a chat in one run say the same thing).
signin_seen_lines() { grep '^ENV_' "$STUB_LOG" | awk '!seen[$0]++' || true; }
