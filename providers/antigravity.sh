#!/usr/bin/env bash
# Antigravity CLI, `agy` (Google). It replaced Gemini CLI for free and
# personal Google accounts. Official pages, all on antigravity.google:
#   https://antigravity.google/docs/getting-started          (install)
#   https://antigravity.google/docs/install/?tab=cli         (sign-in routes, sign out)
#   https://antigravity.google/docs/cli/reference            (flags)
#   https://antigravity.google/docs/cli/modes                (what each mode asks)
#   https://antigravity.google/docs/cli/conversations        (saved chats)
#
# Evidence (8 Dec 2026): `agy` 1.5.25 installed with the official installer
# into a throwaway HOME (never globally; deleted afterwards), run signed out
# with no browser:
#  - `agy --help` lists every flag used below: --model, --continue,
#    --prompt-interactive, --add-dir, --dangerously-skip-permissions,
#    --settings, --conversation, --mode. It is a Go program: flags are
#    `--name=value`, an unknown one is rejected ("flags provided but not
#    defined: -bogus").
#  - `agy --prompt-interactive=-hello` is accepted (reaches the terminal check,
#    "could not open TTY", because the probe has no terminal), so a value
#    glued with "=" is never read as a flag. A prompt that is exactly a flag
#    name ("--dangerously-skip-permissions", "-p") is refused by the tool
#    itself ("took ... as its prompt"), which is safe.
#  - `agy --settings={"modelProvider":"gemini"} ...` is accepted and then says
#    GEMINI_API_KEY is not set: the documented key route.
#  - `agy usage` and `agy models` signed out print "Please sign in..." and
#    exit 1 without opening a browser. That is the sign-in check.
#  - `--mode=bogus` only warns, so no mode flag is used for "ask": the
#    default mode, which the modes page says "Pauses for interactive diff
#    review before modifying or creating files, and asks before running
#    terminal commands".
#
# Not declared, because it could not be verified:
#  - second_opinion: plan mode is described as using read-only tools but the
#    page does not say writes are blocked, and there is no switch to turn off
#    add-on (MCP) tools for one session.
#  - older_chats: `--conversation ID` parses, but the saved-chat listing is
#    not tied to the folder in a way that was checked signed in.

prov_antigravity_label() { printf 'Antigravity\n'; }
prov_antigravity_about() { printf 'Antigravity by Google (free with a Google account)\n'; }
prov_antigravity_caps() { printf 'new carry_on careful\n'; }
prov_antigravity_process_names() { printf 'agy\n'; }

# The installer puts agy in ~/.local/bin; that folder may not be on PATH yet.
_agy_find() {
    command -v agy >/dev/null 2>&1 && return 0
    [ -x "$HOME/.local/bin/agy" ] || return 1
    PATH="$HOME/.local/bin:$PATH"
    export PATH
}

prov_antigravity_installed() { _agy_find; }

# Official installer (https://antigravity.google/docs/getting-started):
#   curl -fsSL https://antigravity.google/cli/install.sh | bash
# Downloaded to a file first, and run in a subshell whose own traps remove the
# file however it ends, leaving the caller's traps alone. The script checks
# the download against a checksum from the same vendor before installing.
prov_antigravity_install() {
    (
        tmp="$(mktemp)" || exit 1
        trap 'rm -f "$tmp"' EXIT
        trap 'exit 130' INT
        trap 'exit 129' HUP
        trap 'exit 143' TERM
        curl -fsSL --max-time 120 -o "$tmp" https://antigravity.google/cli/install.sh || exit 1
        bash "$tmp"
    ) || return $?
    _agy_find
}

# `agy update` (listed by `agy --help`; the installer says it also updates
# itself in the background).
prov_antigravity_update() { _agy_find; agy update; }

# A key saved by the launcher (lib/keys.sh), if that file is loaded.
_agy_saved_key() { declare -F keys_get >/dev/null 2>&1 && keys_get GEMINI_API_KEY 2>/dev/null; }
_agy_key_ok() { [ "${#1}" -ge 20 ] && [[ "$1" != *[[:space:]]* ]]; }

# Settings file named on the install page for the key route.
_agy_settings() { printf '%s/.gemini/antigravity-cli/settings.json\n' "$HOME"; }

_agy_settings_say_gemini() {
    command -v jq >/dev/null 2>&1 || return 1
    [ "$(jq -r '.modelProvider // empty' "$(_agy_settings)" 2>/dev/null)" = gemini ]
}

# Signed in only when something real says so:
#  - a key saved by the launcher (the launcher then starts agy in key mode), or
#  - a key in the environment AND settings.json choosing the gemini provider
#    (the documented key route), or
#  - `agy usage`, which signed out exits 1 with "Please sign in" and never
#    opens a browser. It asks Google's servers for account quota, so it is
#    limited to 10 seconds. Signed-in output was not seen (no account).
prov_antigravity_signed_in() {
    _agy_key_ok "$(_agy_saved_key)" && return 0
    _agy_key_ok "${GEMINI_API_KEY:-}" && _agy_settings_say_gemini && return 0
    _agy_find || return 1
    if declare -F run_limited >/dev/null 2>&1; then
        run_limited 10 agy usage >/dev/null 2>&1 </dev/null
    else
        timeout 10 agy usage >/dev/null 2>&1 </dev/null
    fi
}

# Routes (install page, "Sign-in"): a personal Google account (free, Pro or
# Ultra) with "Google OAuth"; Gemini Enterprise or Google Cloud billing with
# "Use a Google Cloud project" on the same first screen; a Gemini API key from
# Google AI Studio read from GEMINI_API_KEY. The Application Default
# Credentials route needs gcloud and is not offered.
prov_antigravity_sign_in_methods() {
    printf '%s\n' \
        'account|Sign in with my Google account|free, or a paid Pro or Ultra plan' \
        'key|Use a Gemini key|pay as you go; you get the key from Google AI Studio'
}

prov_antigravity_key_env() { printf 'GEMINI_API_KEY\n'; }

# prov_antigravity_sign_in [METHOD]: account (default) | key.
prov_antigravity_sign_in() {
    case "${1:-account}" in
        account)
            printf 'Antigravity will open and ask how to sign in.\n'
            printf 'Choose the personal Google account option. Work accounts choose the\n'
            printf 'Google Cloud project option. When you are in, type /quit to come back.\n'
            _agy_find
            # Its exit status is not used: leaving may end any way, and the
            # caller checks signed_in afterwards.
            agy
            return 0 ;;
        key)
            declare -F keys_set >/dev/null 2>&1 || return 1
            printf 'Get a key from Google AI Studio (it is billed by use), then paste it here.\n'
            keys_set GEMINI_API_KEY ;;
        *) return 1 ;;
    esac
}

# Only the usual model: `agy models` needs a sign-in, so no id could be checked.
prov_antigravity_models() { printf '%s\n' '|Usual|your Antigravity default'; }
prov_antigravity_opinion_model() { printf '\n'; }

# Default mode asks (see the evidence above); --dangerously-skip-permissions
# is listed by `agy --help` as "Auto-approve all tool permission requests".
prov_antigravity_careful_args() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) SOA_ARGS=() ;;
        go:new|go:resume|go:carry_on) SOA_ARGS=(--dangerously-skip-permissions) ;;
        *) SOA_ARGS=(); return 1 ;;
    esac
}

prov_antigravity_careful_note() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) printf '%s\n' 'Antigravity shows you each change to a file and asks before it runs a command, except for things you have already told it to always allow.' ;;
        go:new|go:resume|go:carry_on) printf '%s\n' 'Antigravity acts without asking: it can change any file your account can reach and run any command.' ;;
        *) return 1 ;;
    esac
}

# prov_antigravity_command ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]
# Every value is glued to its flag with "=", the form probed above. No folder
# flag exists: callers run it from SOA_CMD_CWD. Whether --add-dir can be used
# with --continue could not be checked, so that is refused, never dropped.
# With a saved key the launcher asks for key mode for this run only
# (--settings, "never saved") and the key itself travels in the environment.
prov_antigravity_command() {
    local action="$1" careful="$2" model="$3" cwd="$4" chat_id="$5" prompt="$6" dir
    shift 6
    provider_check_command antigravity "$action" "$careful" "$model" "$cwd" "$chat_id" "$prompt" "$@" || return 1
    if [ "$action" = carry_on ]; then
        for dir in "$@"; do
            [ -z "$dir" ] || { _bad 'Antigravity cannot add a folder when it picks up an earlier chat. Start a new chat instead.'; return 1; }
        done
    fi
    prov_antigravity_careful_args "$careful" "$action" || return 1
    _agy_find
    SOA_CMD=(agy)
    [ "$action" = carry_on ] && SOA_CMD+=(--continue)
    [ -n "$model" ] && SOA_CMD+=("--model=$model")
    SOA_CMD+=("${SOA_ARGS[@]}")
    _agy_key_ok "$(_agy_saved_key)" && SOA_CMD+=('--settings={"modelProvider":"gemini"}')
    for dir in "$@"; do [ -n "$dir" ] && SOA_CMD+=("--add-dir=$dir"); done
    SOA_CMD+=("${SOA_EXTRA_OPTS[@]}")
    [ -n "$prompt" ] && SOA_CMD+=("--prompt-interactive=$prompt")
    SOA_CMD_CWD="$cwd"
}

# The tool picks its own chat id and no listing was verified.
prov_antigravity_new_chat_id() { printf '\n'; }
prov_antigravity_list_chats() { return 0; }
prov_antigravity_chat_since() { return 0; }
