#!/usr/bin/env bash
# Grok Build CLI (xAI's own tool). Official pages:
#   https://docs.grok.com/build/overview.md  (install, sign-in, update; the
#       address https://docs.x.ai/build/overview redirects to it)
#   https://grok.com/news/grok-build-cli     (announcement: early beta)
#
# Evidence (8 Dec 2026), each run signed out in a throwaway HOME, nothing
# installed globally, everything deleted afterwards:
#  - stock build 1.0.106 (npm @xai-official/grok, installed into a temporary
#    --prefix) and the unified build 2.0.15 "public 1.0.106" (what the
#    installer above now fetches; run with a throwaway HOME) gave identical
#    help for every flag used here: --model, --session-id, --continue,
#    --permission-mode (default|acceptEdits|auto|dontAsk|bypassPermissions|
#    plan), --always-approve, --add-dir ("Also work in this folder
#    (repeatable)"), and `grok login --device-auth`, `grok update`.
#  - `grok -c --add-dir /tmp -- x` -> "error: the argument '--continue' cannot
#    be used with '--add-dir <DIR>'  Usage: grok --continue <PROMPT>..." (both
#    builds): the prompt is a positional after the options.
#  - `grok --permission-mode default -- inspect` (a word that is also a
#    command name) -> "Error: Not signed in" (read as a prompt, not run as the
#    inspect command); likewise `-- --always-approve`, `-- -p`, and
#    `--session-id <uuid> --always-approve --add-dir /tmp -- -p`, and
#    `-- $(x);&y`. A bad `--permission-mode bogus` and an unknown `--bogus` are
#    rejected, so the probes are meaningful.
#  - `-s notauuid` -> "Invalid session ID. Must be a valid UUID."
#  - Captures of every help screen and probe above are in
#    tests/fixtures/vendor-help/grok-*.txt, and a test checks that every flag
#    this file emits appears in them.
#
# Not declared, because it could not be verified:
#  - second_opinion: the docs say --tools keeps "MCP meta-tools" and give no
#    switch that turns add-on tools off, so no verified read-only set exists.
#  - older_chats: opening a chat by id parses, but the saved-chat file layout
#    could not be checked against a real signed-in session.

prov_grok_label() { printf 'Grok\n'; }
prov_grok_about() { printf 'Grok by xAI (early test version; plan or key)\n'; }
prov_grok_caps() { printf 'new carry_on careful\n'; }
prov_grok_process_names() { printf 'grok grok-native agent-host\n'; }

# The official installer puts grok in ~/.grok/bin and only edits shell start-up
# files, so a fresh install is not on PATH yet. Add it for this session.
_grok_find() {
    command -v grok >/dev/null 2>&1 && return 0
    local bin="${GROK_BIN_DIR:-$HOME/.grok/bin}"
    [ -x "$bin/grok" ] || return 1
    PATH="$bin:$PATH"
    export PATH
}
prov_grok_installed() { _grok_find; }

# Official installer. The current setup page (https://docs.grok.com/build/overview.md,
# which https://docs.x.ai/build/overview redirects to) gives
#   curl -fsSL https://x.ai/cli/unified/install.sh | bash
# The older https://x.ai/cli/install.sh is still published but is no longer
# the one the page recommends. Downloaded to a file first so nothing is piped
# straight into a shell. Runs in a subshell so its clean-up traps never touch
# the caller's own: the file is removed on a normal end, an error, Ctrl-C,
# a hang-up or a termination, and the installer's own status is returned.
prov_grok_install() {
    (
        tmp="$(mktemp)" || exit 1
        trap 'rm -f "$tmp"' EXIT
        trap 'exit 130' INT
        trap 'exit 129' HUP
        trap 'exit 143' TERM
        curl -fsSL --max-time 120 -o "$tmp" https://x.ai/cli/unified/install.sh || exit 1
        bash "$tmp"
    ) || return $?
    _grok_find
}

# Grok has no sign-in status command (the docs list none), so this says only
# that credentials for the CHOSEN route are configured, never that they work.
# Route from routes_get (none = "existing"):
#  - account: auth.json in the tool's home folder with a non-empty "key" inside
#    an entry (the tool's own text shows it read as ."<sign-in address>".key;
#    never seen from a real sign-in, so an unfamiliar layout counts as "could
#    not confirm").
#  - key: an "xai-" key in XAI_API_KEY or saved by the launcher.
#  - existing (chosen on purpose): always counts, because a per-model api_key
#    in ~/.grok/config.toml or an [auth] auth_provider_command (both named on
#    https://docs.grok.com/build/enterprise.md) are only partly visible from
#    here. Setup says so. With no route chosen at all, anything visible counts:
#    either of the two above or a saved login.
# Grok's own order is "model.api_key > model.env_key > active session token >
# XAI_API_KEY" (same page), so a saved login beats a key in the environment:
# the key route refuses to start while a login session exists (see sign_in).
# Signed-out was checked in a throwaway home: no auth.json is created.
_grok_route() { declare -F routes_get >/dev/null 2>&1 && routes_get grok; }
_grok_key_ok() { [[ "$1" == xai-* ]] && [ "${#1}" -ge 20 ] && [[ "$1" != *[[:space:]]* ]]; }
_grok_saved_key_ok() { declare -F keys_check >/dev/null 2>&1 && keys_check XAI_API_KEY '^xai-[^[:space:]]{16,}$'; }
# In a non-default sign-in set the set's folder (signin_value, lib/signin-sets.sh).
_grok_home() {
    local h
    h="$(signin_value grok GROK_HOME 2>/dev/null)" && [ -n "$h" ] || h="${GROK_HOME:-$HOME/.grok}"
    printf '%s\n' "$h"
}

_grok_session_ok() {
    local file
    file="$(_grok_home)/auth.json"
    [ -s "$file" ] || return 1
    command -v jq >/dev/null 2>&1 || return 1
    jq -e 'type == "object" and ([.[] | objects | .key? | strings | select(length > 0)] | length > 0)' "$file" >/dev/null 2>&1 && return 0
    return 1
}

# What Grok would use BEFORE the route chosen here (its order: per-model
# api_key > active session token > XAI_API_KEY). _grok_competes ROUTE: 0 = a
# competing login is there. key: a saved login or a per-model key beats
# XAI_API_KEY. account: a per-model key (api_key, or env_key naming another
# variable) beats the login. Checked at key setup
# and again at every start, so a login added later is still caught.
_grok_competes() {
    case "$1" in
        key) _grok_session_ok && return 0 ;;
        account) ;;
        *) return 1 ;;
    esac
    _grok_config_has_key
}

# Conservative on purpose: ANY line with an api_key or env_key assignment
# counts (env_key names another variable that holds a key), in any quoting or
# spacing and inside inline tables. A line is a comment ONLY when its first
# non-blank character is "#". A "#" later on a line hides nothing, so a
# trailing comment such as `model = "x"  # api_key = old` counts as competing:
# that false alarm is deliberate, a miss is not (strings are not parsed). The
# value is never read or shown. Any non-comment line with a \u or \U escape
# also counts (a quoted key can be spelled in escapes).
_grok_config_has_key() {
    local file
    file="$(_grok_home)/config.toml"
    [ -e "$file" ] || return 1
    [ -s "$file" ] || return 1
    local live
    live="$(grep -Ev '^[[:space:]]*#' "$file" 2>/dev/null)"
    # A \u or \U escape can spell a quoted key ("api_key" in escapes) without
    # the plain name appearing, and strings are not decoded here, so any such
    # line is "cannot tell" and counts as competing.
    case "$live" in *'\u'*|*'\U'*) return 0 ;; esac
    # A here-string, not "printf | grep -q": under pipefail a big $live and an early
    # match would read as a broken pipe.
    grep -Eq '(^|[^A-Za-z0-9_])["'"'"']?(api_key|env_key)["'"'"']?[[:space:]]*=' <<<"$live"

}

# A per-model key or an external auth command in Grok's own settings file.
_grok_config_ok() {
    local file
    file="$(_grok_home)/config.toml"
    [ -s "$file" ] || return 1
    grep -Eq '^[[:space:]]*(api_key|auth_provider_command)[[:space:]]*=[[:space:]]*"[^"]+"' "$file"
}

# Tracing is switched off while a key or a credentials file is looked at (see
# keys_quiet in lib/keys.sh; copied so this file does not depend on it).
_grok_quiet() {
    local _x=0 _rc
    case "$-" in *x*) _x=1 ;; esac
    set +x
    "$@"
    _rc=$?
    [ "$_x" = 1 ] && set -x
    return "$_rc"
}

prov_grok_signed_in() { _grok_quiet _grok_signed_in; }
_grok_signed_in() {
    case "$(_grok_route)" in
        key)
            _grok_key_ok "${XAI_API_KEY:-}" && return 0
            _grok_saved_key_ok ;;
        account) _grok_session_ok ;;
        existing) return 0 ;;
        *)
            _grok_key_ok "${XAI_API_KEY:-}" && return 0
            _grok_session_ok && return 0
            _grok_config_ok ;;
    esac
}

# Routes (https://docs.grok.com/build/overview.md and the tool's own
# authentication guide):
#  - account: `grok login --device-auth` (a Grok plan that includes the
#    terminal tool). It prints a web address and a short code and works on every
#    setup, including the Windows Linux layer where no browser can open by itself.
#  - key: an xAI API key from console.x.ai, read from XAI_API_KEY. `grok
#    login --help` shows no way to give it a key, and the per-model api_key
#    setting needs the tool's settings file edited, so the launcher saves it.
#  - existing: a per-model key, external sign-in command or earlier login
#    already on this computer.
prov_grok_sign_in_methods() {
    printf '%s\n' \
        'account|Sign in with my account|uses your Grok plan, if it includes the terminal tool' \
        'key|Use a key|pay as you go, billed by xAI; you get the key at console.x.ai' \
        'existing|Use what is already set up on this computer|for a key or sign-in you have already added'
}

prov_grok_key_env() { printf 'XAI_API_KEY\n'; }
prov_grok_ambient_key_env() { printf 'XAI_API_KEY\n'; }

_grok_competes_say() {
    printf 'Grok would use a login it already has before this choice (a saved sign-in, or a key in its own settings).\n' >&2
    printf 'To change that, type grok logout, or remove the key from its settings, then choose how you sign in again in Add an AI. If you want Grok to use what is already set up, choose "Use what is already set up on this computer".\n' >&2
}

# prov_grok_sign_in [METHOD]: account (default) | key | existing.
prov_grok_sign_in() {
    case "${1:-account}" in
        account)
            printf 'Grok will show a web address and a short code.\n'
            printf 'Open that address on any device, type the short code, and sign in.\n'
            _grok_find
            grok login --device-auth ;;
        key)
            declare -F keys_set >/dev/null 2>&1 || return 1
            if _grok_quiet _grok_competes key; then
                _grok_competes_say
                return 1
            fi
            printf 'Get a key at console.x.ai (it is billed by use), then paste it here.\n'
            keys_set XAI_API_KEY '^xai-[^[:space:]]{16,}$' ;;
        existing)
            printf 'Grok will use what is already set up on this computer.\n' ;;
        *) return 1 ;;
    esac
}

# `grok update` (https://docs.x.ai/build/overview, "Update").
prov_grok_update() { _grok_find; soa_mise_ai_update grok @xai-official/grok grok update; }

# Only the usual model is offered. `grok models` in a signed-out copy listed
# grok-4.6 and grok-4.5 for the stock build 1.0.106 but only "default" for the
# unified build 2.0.15 that the installer now fetches, and the vendor's model
# page names display names (4.7 is its flagship) without command ids, so no
# id could be verified for the supported release.
prov_grok_models() { printf '%s\n' '|Usual|your Grok default'; }
prov_grok_opinion_model() { printf '\n'; }

# User guide, "Permissions and safety": `default` (ask) runs read-only tools
# and read-only shell commands without asking and prompts for every edit and
# other command. `--always-approve` skips the prompts (deny rules and hooks
# still apply). Both flags appear in `grok --help`; both parse.
prov_grok_careful_args() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) SOA_ARGS=(--permission-mode default) ;;
        go:new|go:resume|go:carry_on) SOA_ARGS=(--always-approve) ;;
        *) SOA_ARGS=(); return 1 ;;
    esac
}

prov_grok_careful_note() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) printf '%s\n' 'Grok can read files and run commands that only read without asking, but asks before it changes a file or runs any other command, except for things you have already told it to always allow.' ;;
        go:new|go:resume|go:carry_on) printf '%s\n' 'Grok acts without asking: it can change any file your account can reach and run any command.' ;;
        *) return 1 ;;
    esac
}

# prov_grok_command ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]
# Options first, then "--", then the opening prompt (the headless guide
# documents "--" before prompt words; probed: "-- --always-approve" is read
# as a prompt, an unknown option before it is rejected). Grok refuses
# --add-dir together with --continue, so extra folders with carry_on are
# refused (never dropped silently).
prov_grok_command() {
    local action="$1" careful="$2" model="$3" cwd="$4" chat_id="$5" prompt="$6" dir
    shift 6
    provider_check_command grok "$action" "$careful" "$model" "$cwd" "$chat_id" "$prompt" "$@" || return 1
    prov_grok_careful_args "$careful" "$action" || return 1
    if [ "$action" = carry_on ]; then
        for dir in "$@"; do
            [ -z "$dir" ] || { _bad 'Grok cannot add a folder when it picks up an earlier chat. Start a new chat instead.'; return 1; }
        done
    fi
    if _grok_quiet _grok_competes "$(_grok_route)"; then
        _grok_competes_say
        return 1
    fi
    _grok_find
    SOA_CMD=(grok)
    [ -n "$model" ] && SOA_CMD+=(--model "$model")
    [ "$action" = carry_on ] && SOA_CMD+=(--continue)
    [ "$action" = new ] && [ -n "$chat_id" ] && SOA_CMD+=(--session-id "$chat_id")
    SOA_CMD+=("${SOA_ARGS[@]}")
    for dir in "$@"; do [ -n "$dir" ] && SOA_CMD+=(--add-dir "$dir"); done
    SOA_CMD+=("${SOA_EXTRA_OPTS[@]}")
    [ -n "$prompt" ] && SOA_CMD+=(-- "$prompt")
    SOA_CMD_CWD="$cwd"
}

# The launcher does not choose the id: a saved id makes core reopen with
# "resume by id", which this provider does not declare. With no id core uses
# the tool's own --continue. (--session-id still works if a caller passes one.)
prov_grok_new_chat_id() { printf '\n'; }
prov_grok_list_chats() { return 0; }
prov_grok_chat_since() { return 0; }

# Sign-in sets (docs/SIGNIN-SETS.md): Grok keeps its config, sign-in and chats in this folder.
# signin_vars is the only variable the launcher will let signin_env set;
# signin_clear are the variables removed in a set so no other account comes in.
prov_grok_signin_vars() { printf '%s\n' GROK_HOME; }
prov_grok_signin_env() { abs_path_ok "${1:-}" && printf 'GROK_HOME=%s\n' "$1"; }
prov_grok_signin_status() { printf 'unproven Meant to be separate. Grok has never been run on this computer, so this is not proven.\n'; }
prov_grok_signin_clear() { prov_grok_ambient_key_env; }
