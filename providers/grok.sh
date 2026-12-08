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
#
# Not declared, because it could not be verified:
#  - second_opinion: the docs say --tools keeps "MCP meta-tools" and give no
#    switch that turns add-on tools off, so no verified read-only set exists.
#  - older_chats: opening a chat by id parses, but the saved-chat file layout
#    could not be checked against a real signed-in session.

prov_grok_label() { printf 'Grok\n'; }
prov_grok_about() { printf 'Grok by xAI (early test version; needs a paid plan)\n'; }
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

# Grok has no sign-in status command (the docs list none), so "signed in" is
# only claimed for real credentials:
#  - auth.json in the tool's home folder with a non-empty "key" inside an
#    entry (the tool's own text shows it read as ."<sign-in address>".key;
#    never seen from a real sign-in, so an unfamiliar layout counts as "could
#    not confirm"), or
#  - an API key in XAI_API_KEY that starts "xai-" as the docs show.
# Signed-out was checked in a throwaway home: no auth.json is created.
# A key saved by the launcher (lib/keys.sh), if that file is loaded.
_grok_saved_key() { declare -F keys_get >/dev/null 2>&1 && keys_get XAI_API_KEY 2>/dev/null; }
_grok_key_ok() { [[ "$1" == xai-* ]] && [ "${#1}" -ge 20 ] && [[ "$1" != *[[:space:]]* ]]; }

prov_grok_signed_in() {
    local file="${GROK_HOME:-$HOME/.grok}/auth.json"
    _grok_key_ok "${XAI_API_KEY:-}" && return 0
    _grok_key_ok "$(_grok_saved_key)" && return 0
    [ -s "$file" ] || return 1
    command -v jq >/dev/null 2>&1 || return 1
    jq -e 'type == "object" and ([.[] | objects | .key? | strings | select(length > 0)] | length > 0)' "$file" >/dev/null 2>&1 && return 0
    return 1
}

# Routes (https://docs.grok.com/build/overview.md and the tool's own
# authentication guide):
#  - account: `grok login --device-auth` (SuperGrok or X Premium Plus plan).
#    It prints a web address and a short code and works on every setup,
#    including the Windows Linux layer where no browser can open by itself.
#  - key: an xAI API key from console.x.ai, read from XAI_API_KEY. `grok
#    login --help` shows no way to give it a key, so the launcher saves it.
prov_grok_sign_in_methods() {
    printf '%s\n' \
        'account|Sign in with my account|for a SuperGrok or X Premium Plus plan (paid)' \
        'key|Use a key|pay as you go; you get the key at console.x.ai'
}

prov_grok_key_env() { printf 'XAI_API_KEY\n'; }

# prov_grok_sign_in [METHOD]: account (default) | key.
prov_grok_sign_in() {
    case "${1:-account}" in
        account)
            printf 'Grok will show a web address and a short code.\n'
            printf 'Open that address on any device, type the short code, and sign in.\n'
            _grok_find
            grok login --device-auth ;;
        key)
            declare -F keys_set >/dev/null 2>&1 || return 1
            printf 'Get a key at console.x.ai (it is billed by use), then paste it here.\n'
            keys_set XAI_API_KEY ;;
        *) return 1 ;;
    esac
}

# `grok update` (https://docs.x.ai/build/overview, "Update").
prov_grok_update() { _grok_find; grok update; }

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
