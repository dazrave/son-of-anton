#!/usr/bin/env bash
# Gemini CLI (Google). Checked against `gemini --help` 0.29.5 (installed
# copy), parser probes run through the tool's own argument parser, and the
# official docs:
#   https://github.com/google-gemini/gemini-cli                     (install)
#   https://geminicli.com/docs/get-started/authentication/          (sign-in)
#   https://geminicli.com/docs/cli/cli-reference/                   (flags)
#   https://developers.googleblog.com/en/an-important-update-transitioning-gemini-cli-to-antigravity-cli/
# That last page: from 18 June 2026 Gemini CLI no longer serves free or
# Google AI Pro/Ultra accounts; it stays open to paid Gemini API keys and
# Gemini Code Assist business licences. `about` says so.
#
# Not declared, because it could not be verified: older_chats (listing and
# opening a chat by id) and second_opinion (no read-only set that also
# switches off add-on tools and web access).
#
# Every value is glued to its option with "=" (--model=pro): Gemini has no
# working "--" terminator for its opening prompt (a prompt after "--" is
# dropped), so the prompt goes in --prompt-interactive=TEXT instead, which
# can never be read as a flag (checked with the tool's own parser).

prov_gemini_label() { printf 'Gemini\n'; }
prov_gemini_about() { printf 'Gemini CLI by Google (needs a paid Gemini key or business plan)\n'; }
prov_gemini_caps() { printf 'new carry_on careful\n'; }
# The tool runs inside node, so its process shows as "node".
prov_gemini_process_names() { printf 'gemini node\n'; }

prov_gemini_installed() { command -v gemini >/dev/null 2>&1; }

# Official npm package (https://github.com/google-gemini/gemini-cli README):
#   npm install -g @google/gemini-cli
# "@latest" is the stable channel named on the same page. Needs Node.
_gemini_npm() {
    if ! command -v npm >/dev/null 2>&1; then
        printf 'Gemini needs a helper called Node, which is missing. Please run the Son of Anton installer again.\n' >&2
        return 1
    fi
    npm install -g @google/gemini-cli@latest
}
prov_gemini_install() { _gemini_npm; }
# Same page: updating is installing the "latest" tag again.
prov_gemini_update() { _gemini_npm; }

_gemini_home() { printf '%s/.gemini\n' "${GEMINI_CLI_HOME:-$HOME}"; }

# Gemini has no sign-in status command (the authentication page lists none),
# so this looks for what its own start-up check looks for: an API key in the
# environment, a saved Google sign-in, or a sign-in method chosen in settings.
# Signed-out was checked with a throwaway home (it stops and asks for one).
prov_gemini_signed_in() {
    local dir
    dir="$(_gemini_home)"
    [ -n "${GEMINI_API_KEY:-}" ] && return 0
    [ -n "${GOOGLE_API_KEY:-}" ] && [ "${GOOGLE_GENAI_USE_VERTEXAI:-}" = true ] && return 0
    [ -s "$dir/oauth_creds.json" ] && return 0
    command -v jq >/dev/null 2>&1 || return 1
    [ -n "$(jq -r '.security.auth.selectedType // empty' "$dir/settings.json" 2>/dev/null)" ]
}

# Sign-in happens inside Gemini's own first screen (docs: run `gemini`, then
# pick a sign-in method). Output is plain words for the person.
prov_gemini_sign_in() {
    printf 'Gemini will open and ask how you want to sign in.\n'
    printf 'Choose a way, finish it, then type /quit to come back here.\n'
    printf 'Note: Gemini now works with a paid Gemini key or a business plan, not a free personal account.\n'
    gemini
}

# id|Label|note. Aliases from the CLI reference page (--model).
prov_gemini_models() {
    printf '%s\n' \
        '|Usual|Gemini picks for you' \
        'pro|Pro|most capable, slower' \
        'flash|Flash|fast and balanced' \
        'flash-lite|Flash Lite|quickest and cheapest'
}
prov_gemini_opinion_model() { printf '\n'; }

# "default" is documented in `gemini --help`: "prompt for approval". "yolo"
# approves every tool. Both parse (checked with the tool's own parser).
prov_gemini_careful_args() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) SOA_ARGS=(--approval-mode=default) ;;
        go:new|go:resume|go:carry_on) SOA_ARGS=(--approval-mode=yolo) ;;
        *) SOA_ARGS=(); return 1 ;;
    esac
}

prov_gemini_careful_note() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) printf '%s\n' 'Gemini asks before it changes a file or runs a command, except for things you have already told it to always allow.' ;;
        go:new|go:resume|go:carry_on) printf '%s\n' 'Gemini acts without asking: it can change any file your account can reach and run any command.' ;;
        *) return 1 ;;
    esac
}

# prov_gemini_command ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]
# Gemini has no folder flag: callers run it from SOA_CMD_CWD. Extra folders
# use --include-directories, which splits on commas, so such a folder is
# refused rather than silently cut in two.
prov_gemini_command() {
    local action="$1" careful="$2" model="$3" cwd="$4" chat_id="$5" prompt="$6" dir
    shift 6
    provider_check_command gemini "$action" "$careful" "$model" "$cwd" "$chat_id" "$prompt" "$@" || return 1
    for dir in "$@"; do
        case "$dir" in *,*) _bad 'Gemini cannot use a folder with a comma in its name.'; return 1 ;; esac
    done
    prov_gemini_careful_args "$careful" "$action" || return 1
    SOA_CMD=(gemini)
    [ -n "$model" ] && SOA_CMD+=("--model=$model")
    SOA_CMD+=("${SOA_ARGS[@]}")
    [ "$action" = carry_on ] && SOA_CMD+=(--resume=latest)
    for dir in "$@"; do [ -n "$dir" ] && SOA_CMD+=("--include-directories=$dir"); done
    SOA_CMD+=("${SOA_EXTRA_OPTS[@]}")
    [ -n "$prompt" ] && SOA_CMD+=("--prompt-interactive=$prompt")
    SOA_CMD_CWD="$cwd"
}

# Gemini picks its own chat id and no listing was verified.
prov_gemini_new_chat_id() { printf '\n'; }
prov_gemini_list_chats() { return 0; }
prov_gemini_chat_since() { return 0; }
