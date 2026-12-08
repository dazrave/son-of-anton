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
prov_gemini_about() { printf 'Gemini by Google (needs a paid Google plan or key)\n'; }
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
# so "signed in" is only claimed when real credentials are there:
#  - a saved Google sign-in: oauth_creds.json holding a refresh_token (the
#    layout was read from a real signed-in file: access_token, expiry_date,
#    id_token, refresh_token, scope, token_type; only the key names were
#    looked at), or
#  - an API key in GEMINI_API_KEY (or GOOGLE_API_KEY for Vertex express mode),
#    or one saved by the launcher, that has the plain shape of a key. Its validity cannot be checked
#    without a real request, so a made-up key would pass.
# A chosen sign-in method in settings.json is NOT enough (it can be set
# without ever signing in). Signed-out was checked with a throwaway home.
# A key saved by the launcher (lib/keys.sh), if that file is loaded.
_gemini_saved_key() { declare -F keys_get >/dev/null 2>&1 && keys_get GEMINI_API_KEY 2>/dev/null; }
_gemini_key_ok() { [ "${#1}" -ge 20 ] && [[ "$1" != *[[:space:]]* ]]; }

prov_gemini_signed_in() {
    local file
    file="$(_gemini_home)/oauth_creds.json"
    _gemini_key_ok "${GEMINI_API_KEY:-}" && return 0
    _gemini_key_ok "$(_gemini_saved_key)" && return 0
    [ "${GOOGLE_GENAI_USE_VERTEXAI:-}" = true ] && _gemini_key_ok "${GOOGLE_API_KEY:-}" && return 0
    [ -s "$file" ] || return 1
    command -v jq >/dev/null 2>&1 || return 1
    jq -e 'type == "object" and ((.refresh_token // "") | type == "string" and length > 0)' "$file" >/dev/null 2>&1 && return 0
    return 1
}

# Routes (authentication page https://geminicli.com/docs/get-started/authentication/):
#  - Google account: run `gemini`, choose "Sign in with Google". Since 18 June
#    2026 that only serves business Gemini Code Assist licences.
#  - Gemini API key from Google AI Studio, read only from GEMINI_API_KEY (the
#    signed-out start-up message names it), so the launcher saves it.
#  - Vertex AI / Google Cloud routes are not offered: they need a Cloud
#    project and gcloud, which this launcher does not set up.
# Suggested first: the key, the route that works for most people now.
prov_gemini_sign_in_methods() {
    printf '%s\n' \
        'key|Use a Gemini key|pay as you go; you get the key from Google AI Studio' \
        'account|Sign in with a Google business account|only for a paid work licence'
}

# The variable Gemini reads a key from.
prov_gemini_key_env() { printf 'GEMINI_API_KEY\n'; }

# prov_gemini_sign_in [METHOD]: key | account (default).
prov_gemini_sign_in() {
    case "${1:-account}" in
        key)
            declare -F keys_set >/dev/null 2>&1 || return 1
            printf 'Get a key from Google AI Studio (it is billed by use), then paste it here.\n'
            keys_set GEMINI_API_KEY ;;
        account)
            printf 'Gemini will open and ask how you want to sign in.\n'
            printf 'Choose a way, finish it, then type /quit to come back here.\n'
            printf 'Note: a free personal Google account no longer works with Gemini.\n'
            # Its exit status is not used: leaving with /quit may end any way,
            # and the caller checks signed_in afterwards.
            gemini
            return 0 ;;
        *) return 1 ;;
    esac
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
