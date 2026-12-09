#!/usr/bin/env bash
# Gemini CLI (Google). Evidence, by version (8 Dec 2026):
#  - `gemini --help` of 0.72.1 (latest on npm, installed into a throwaway
#    prefix) is captured in tests/fixtures/vendor-help/gemini-0.72.1-help.txt;
#    a test checks every flag used here against it. The signed-out probes in
#    gemini-0.72.1-probes.txt only show that these layouts parse and that an
#    unknown flag is rejected.
#  - How the value after --prompt-interactive= is read (always one string,
#    never a flag), that a prompt after "--" is dropped, and the sign-in type
#    names (oauth-personal, gemini-api-key, ...) and /auth command were checked
#    on 0.29.5 only (the installed copy and its source). They were NOT
#    re-captured on 0.72.1.
#  - official docs:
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
prov_gemini_about() { printf 'Gemini by Google (business licence or paid key)\n'; }
prov_gemini_caps() { printf 'new carry_on careful\n'; }
# The tool runs inside node, so its process shows as "node". A bare "node"
# would count every Node program in the brain (a docs server, an editor's
# helper) as an AI, so node counts only when one word of its command line ENDS
# with one of these (a folder name alone never matches):
#   /bin/gemini  the program npm, nvm, linuxbrew or the launcher put on PATH
#                ("node /.../bin/gemini"); every package version.
#   /@google/gemini-cli/dist/index.js     the entry file of the older packages
#                (seen in an install from Feb 2026), when started through a shim
#                that runs the real file (volta, pnpm) instead of the link.
#   /@google/gemini-cli/bundle/gemini.js  the entry file now ("bin" of
#                @google/gemini-cli 0.72.1 per `npm view @google/gemini-cli bin`).
# One rule per line: NAME, a tab, then the ending.
prov_gemini_process_names() { printf 'gemini\n'; }
prov_gemini_process_rules() { printf 'node\t/bin/gemini\nnode\t/@google/gemini-cli/dist/index.js\nnode\t/@google/gemini-cli/bundle/gemini.js\n'; }

# The least Node this AI runs on, from the engines field the package publishes
# (npm view @google/gemini-cli engines, read 8 Dec 2026): node >=20.
prov_gemini_node_min() { printf '20\n'; }

# Installed = found, and when it is the launcher's own npm copy, Node is new
# enough for it: an AI whose Node is too old is never counted as set up.
prov_gemini_installed() { command -v gemini >/dev/null 2>&1 && soa_npm_ai_node_ok gemini @google/gemini-cli; }
# Status 0 = the launcher's own copy is there but its Node is too old or missing:
# its own state ("installed, needs a newer Node"), not "not installed".
prov_gemini_node_problem() { command -v gemini >/dev/null 2>&1 && ! soa_npm_ai_node_ok gemini @google/gemini-cli; }

# Official npm package (https://github.com/google-gemini/gemini-cli README):
#   npm install -g @google/gemini-cli
# "@latest" is the stable channel named on the same page. Needs Node, through
# the launcher's own helpers (lib/node.sh), installed under ~/.local so no
# administrator rights are needed. Updating is installing the "latest" tag
# again, but only for the copy that runs: Gemini has no update command of its
# own, so a copy installed another way is left alone and said so plainly.
prov_gemini_install() { soa_npm_ai_install gemini @google/gemini-cli@latest Gemini; }
prov_gemini_update() { soa_npm_ai_update gemini @google/gemini-cli@latest Gemini; }

# In a non-default sign-in set the set's folder (signin_value, lib/signin-sets.sh).
_gemini_home() {
    local h
    h="$(signin_value gemini GEMINI_CLI_HOME 2>/dev/null)" && [ -n "$h" ] || h="${GEMINI_CLI_HOME:-$HOME}"
    printf '%s/.gemini\n' "$h"
}

# Gemini has no sign-in status command (the authentication page lists none),
# so this says only that credentials for the CHOSEN route are configured, never
# that they work: a made-up key passes, and only a real request can tell. The
# route comes from the launcher's own memory (routes_get; none = "existing"):
#  - key: GEMINI_API_KEY in the environment, or a key saved by the launcher
#    (lib/keys.sh), with the plain shape of a key.
#  - account: oauth_creds.json holding a refresh_token (layout read from a real
#    signed-in file; only key names were looked at).
#  - existing (chosen on purpose): always counts, because what Gemini finds
#    (its own key store, a cloud login, Vertex express mode) cannot be seen from
#    here. Setup says so. With no route chosen at all, anything visible counts:
#    an environment key, Vertex express mode (GOOGLE_API_KEY with
#    GOOGLE_GENAI_USE_VERTEXAI=true), or a saved Google sign-in. The launcher
#    hands nothing over and removes nothing on this route.
# A key typed into Gemini's own screen lives in the system keychain, which is
# not readable from here, so it is not recognised by any route; Gemini says so
# itself at start-up.
_gemini_route() { declare -F routes_get >/dev/null 2>&1 && routes_get gemini; }
_gemini_key_ok() { [ "${#1}" -ge 20 ] && [[ "$1" != *[[:space:]]* ]]; }
_gemini_saved_key_ok() { declare -F keys_check >/dev/null 2>&1 && keys_check GEMINI_API_KEY '^[^[:space:]]{20,}$'; }

_gemini_account_ok() {
    local file
    file="$(_gemini_home)/oauth_creds.json"
    [ -s "$file" ] || return 1
    command -v jq >/dev/null 2>&1 || return 1
    jq -e 'type == "object" and ((.refresh_token // "") | type == "string" and length > 0)' "$file" >/dev/null 2>&1 && return 0
    return 1
}

# Tracing is switched off while a key or a credentials file is looked at
# (the same helper idea as keys_quiet in lib/keys.sh, copied so this file does
# not depend on it being loaded).
_gemini_quiet() {
    local _x=0 _rc
    case "$-" in *x*) _x=1 ;; esac
    set +x
    "$@"
    _rc=$?
    [ "$_x" = 1 ] && set -x
    return "$_rc"
}

prov_gemini_signed_in() { _gemini_quiet _gemini_signed_in; }
_gemini_signed_in() {
    case "$(_gemini_route)" in
        key)
            _gemini_key_ok "${GEMINI_API_KEY:-}" && return 0
            _gemini_saved_key_ok ;;
        account) _gemini_account_ok ;;
        existing) return 0 ;;
        *)
            _gemini_key_ok "${GEMINI_API_KEY:-}" && return 0
            [ "${GOOGLE_GENAI_USE_VERTEXAI:-}" = true ] && _gemini_key_ok "${GOOGLE_API_KEY:-}" && return 0
            _gemini_account_ok ;;
    esac
}

# Gemini keeps its chosen sign-in type in its settings
# (security.auth.selectedType; values seen in the 0.29.5 source: oauth-personal,
# gemini-api-key, vertex-ai, compute-default-credentials). No secret is in it.
# Gemini merges settings in layers, lowest priority first
# (https://geminicli.com/docs/reference/configuration/): system defaults file,
# user file (~/.gemini/settings.json), project file (<project>/.gemini/
# settings.json), system settings file. Default paths of the two system files:
# /etc/gemini-cli/{system-defaults,settings}.json on Linux and
# /Library/Application Support/GeminiCli/{system-defaults,settings}.json on
# macOS (Windows is not handled); GEMINI_CLI_SYSTEM_DEFAULTS_PATH and
# GEMINI_CLI_SYSTEM_SETTINGS_PATH move them. The project folder is taken as the
# folder the chat starts in. Environment variables and flags rank higher still,
# but none of them selects the type (GEMINI_DEFAULT_AUTH_TYPE only pre-selects
# its menu).
# The EFFECTIVE value is the one from the highest layer that sets it. The chosen
# route decides which is right: account = oauth-personal, key = gemini-api-key.
# Where the tool has no per-start way to pick the type, a disagreement is
# refused at start. A layer that exists but cannot be read, is not valid JSON
# (Gemini allows comments, which jq does not) or cannot be read for lack of jq
# means "cannot tell", and that is refused too, never guessed.
_gemini_system_dir() {
    case "$(uname -s 2>/dev/null)" in
        Darwin) printf '/Library/Application Support/GeminiCli\n' ;;
        *) printf '/etc/gemini-cli\n' ;;
    esac
}
_gemini_system_settings() { printf '%s\n' "${GEMINI_CLI_SYSTEM_SETTINGS_PATH:-$(_gemini_system_dir)/settings.json}"; }
_gemini_system_defaults() {
    if [ -n "${GEMINI_CLI_SYSTEM_DEFAULTS_PATH:-}" ]; then printf '%s\n' "$GEMINI_CLI_SYSTEM_DEFAULTS_PATH"
    else printf '%s/system-defaults.json\n' "$(dirname "$(_gemini_system_settings)")"; fi
}

# _gemini_effective_type [CWD] -> prints the effective type (empty = none set).
# Status 2 = cannot tell.
_gemini_effective_type() {
    local f type='' got
    for f in "$(_gemini_system_defaults)" "$(_gemini_home)/settings.json" \
             "${1:+$1/.gemini/settings.json}" "$(_gemini_system_settings)"; do
        [ -n "$f" ] && [ -e "$f" ] || continue
        command -v jq >/dev/null 2>&1 || return 2
        # Exactly one JSON value, and it must be an object, before reading.
        jq -e -s 'length == 1 and (.[0] | type == "object")' "$f" >/dev/null 2>&1 || return 2
        got="$(jq -r 'if type == "object" then (.security.auth.selectedType // "" | if type == "string" then . else "?" end) else "?" end' "$f" 2>/dev/null)" || return 2
        [ -n "$got" ] || { [ -s "$f" ] || return 2; continue; }
        [ "$got" = '?' ] && return 2
        type="$got"
    done
    printf '%s\n' "$type"
}

# _gemini_saved_type_disagrees ROUTE [CWD]: 0 = it disagrees or cannot be told.
_gemini_saved_type_disagrees() {
    local want type rc
    case "$1" in account) want=oauth-personal ;; key) want=gemini-api-key ;; *) return 1 ;; esac
    type="$(_gemini_effective_type "${2:-}")"; rc=$?
    [ "$rc" -eq 0 ] || return 0
    [ -n "$type" ] && [ "$type" != "$want" ]
}

# Routes (authentication page https://geminicli.com/docs/get-started/authentication/):
#  - key: a Gemini API key from Google AI Studio (pay as you go).
#  - account: "Sign in with Google". Since 18 June 2026 that only serves
#    business Gemini Code Assist licences.
#  - existing: use what is already set up (Vertex AI / Google Cloud login,
#    a key in the environment, an earlier sign-in). The launcher does not set
#    up Google Cloud; it only recognises and starts with what is there.
# Suggested first: the key, the route that works for most people now.
prov_gemini_sign_in_methods() {
    printf '%s\n' \
        'key|Use a Gemini key|pay as you go, billed by Google; you get the key from Google AI Studio' \
        'account|Sign in with a Google business account|only for a business licence or paid key from work' \
        'existing|Use what is already set up on this computer|for a Google Cloud setup or a key you have already added'
}

# The variable Gemini reads a key from. (GOOGLE_API_KEY, used only with Vertex
# express mode, is recognised on the "existing" route and never handed over.)
prov_gemini_key_env() { printf 'GEMINI_API_KEY\n'; }
# Every variable that can make Gemini use a different login than the route
# chosen (removed from its environment on the account and key routes).
prov_gemini_ambient_key_env() { printf '%s\n' GEMINI_API_KEY GOOGLE_API_KEY GOOGLE_GENAI_USE_VERTEXAI; }

# prov_gemini_sign_in [METHOD]: key | account (default) | existing.
# A failed account sign-in keeps its status: only a clean exit (0) counts.
prov_gemini_sign_in() {
    case "${1:-account}" in
        key)
            declare -F keys_set >/dev/null 2>&1 || return 1
            printf 'Get a key from Google AI Studio (it is billed by use), then paste it here.\n'
            keys_set GEMINI_API_KEY '^[^[:space:]]{20,}$' || return $?
            if _gemini_saved_type_disagrees key; then
                printf 'Gemini itself is set to sign in a different way. Open Gemini on its own, type /auth and choose the key option.\n'
            fi ;;
        account)
            printf 'Gemini will open and ask how you want to sign in.\n'
            printf 'Choose a way, finish it, then type /quit to come back here.\n'
            printf 'Note: a free personal Google account no longer works with Gemini.\n'
            gemini
            return $? ;;
        existing)
            printf 'Gemini will use what is already set up on this computer.\n' ;;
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
    if _gemini_saved_type_disagrees "$(_gemini_route)" "$cwd"; then
        _bad 'Gemini is set to sign in a different way. Open Gemini on its own and type /auth to change it, or open Add an AI and choose how you want to sign in.'
        return 1
    fi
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

# Sign-in sets (docs/SIGNIN-SETS.md): Gemini makes a .gemini folder inside this one for its sign-in, settings and chats.
# signin_vars is the only variable the launcher will let signin_env set;
# signin_clear are the variables removed in a set so no other account comes in.
prov_gemini_signin_vars() { printf '%s\n' GEMINI_CLI_HOME; }
prov_gemini_signin_env() { abs_path_ok "${1:-}" && printf 'GEMINI_CLI_HOME=%s\n' "$1"; }
# What also picks an account, a project or an endpoint is removed in a set too.
# Gemini walks up from the working folder and reads the first .gemini/.env or
# .env it finds. If that file names a Gemini or Google key or account setting,
# it can come back into a set. Only names are looked at, never values. Prints
# "key PATH" (the first file holds such a name), "unreadable PATH" (the first
# file cannot be read, so nobody can tell) or nothing.
_gemini_env_file_with_key() {
    local d="${1:-}" f
    abs_path_ok "$d" || return 1
    while :; do
        for f in "$d/.gemini/.env" "$d/.env"; do
            [ -e "$f" ] || [ -L "$f" ] || continue
            if [ ! -r "$f" ] || [ ! -f "$f" ]; then printf 'unreadable %s\n' "$f"; return 0; fi
            grep -qE '^[[:space:]]*(export[[:space:]]+)?(GEMINI_API_KEY|GOOGLE_API_KEY|GOOGLE_APPLICATION_CREDENTIALS|GOOGLE_CLOUD_PROJECT|GOOGLE_CLOUD_LOCATION|GOOGLE_GENAI_USE_VERTEXAI|GOOGLE_GENAI_USE_GCA)[[:space:]]*[=:]' "$f" 2>/dev/null && printf 'key %s\n' "$f"
            return 0
        done
        [ "$d" = / ] && return 1
        d="$(dirname -- "$d")"
    done
}
# The one version whose source was read for the sign-in files.
SOA_GEMINI_CHECKED_VERSION=0.29.5
# Version of the installed Gemini (digits and dots only), under a short time
# limit: it starts the real tool, which must never hold a screen up.
_gemini_version() {
    local v
    v="$(run_limited 5 gemini --version 2>/dev/null)" || return 1
    v="${v%%$'\n'*}"
    [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] && printf '%s\n' "$v"
}
prov_gemini_signin_status() {
    local f v kind root
    root="$(brain_root 2>/dev/null)" || root=''
    f="$(_gemini_env_file_with_key "$root")"
    kind="${f%% *}"
    if [ "$kind" = key ]; then
        printf 'notsep Gemini also reads a key from %s, so this set does not keep it apart.\n' "${f#* }"
    elif [ "$kind" = unreadable ]; then
        printf 'notsep I cannot read %s, which Gemini would read, so I cannot tell if it holds a key.\n' "${f#* }"
    elif v="$(_gemini_version)" && [ "$v" = "$SOA_GEMINI_CHECKED_VERSION" ]; then
        printf 'separate Checked in the source of Gemini %s: its sign-in is a file inside this set.\n' "$v"
    else
        printf 'unproven Meant to be separate. Only Gemini %s was checked; other versions may keep the sign-in somewhere shared.\n' "$SOA_GEMINI_CHECKED_VERSION"
    fi
}
# Said once before Gemini starts in a set: prints a plain line when the folder
# it will work in has such a file on its way up.
prov_gemini_signin_start_warn() {
    local f kind
    f="$(_gemini_env_file_with_key "${1:-}")"
    kind="${f%% *}"
    if [ "$kind" = key ]; then
        printf 'Gemini would also read a key from %s, so this set may not keep the sign-in apart from your other sign-ins.\n' "${f#* }"
    elif [ "$kind" = unreadable ]; then
        printf 'I cannot read %s, which Gemini would read, so I cannot tell if it holds a key from your other sign-ins.\n' "${f#* }"
    fi
}
prov_gemini_signin_clear() { prov_gemini_ambient_key_env; printf '%s\n' GEMINI_FORCE_ENCRYPTED_FILE_STORAGE GOOGLE_CLOUD_PROJECT GOOGLE_CLOUD_LOCATION GOOGLE_APPLICATION_CREDENTIALS GOOGLE_CLOUD_REGION GOOGLE_GEMINI_BASE_URL GOOGLE_VERTEX_BASE_URL GEMINI_DEFAULT_AUTH_TYPE GEMINI_CLI_USE_COMPUTE_ADC; }
