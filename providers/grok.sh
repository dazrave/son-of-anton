#!/usr/bin/env bash
# Grok Build CLI (xAI's own tool). Checked against `grok --help`, `grok login
# --help`, `grok update --help` 1.0.106 (npm package @xai-official/grok,
# installed into a throwaway folder, signed out, then removed), parser probes
# run through the real parser, the user guide the tool ships (permissions,
# headless, sessions, authentication) and the official pages:
#   https://docs.x.ai/build/overview        (install, sign-in, update)
#   https://x.ai/cli/install.sh             (the official installer)
#   https://grok.com/news/grok-build-cli    (announcement: early beta, 25 May 2026)
#
# Not declared, because it could not be verified:
#  - second_opinion: the docs say --tools keeps "MCP meta-tools" and give no
#    switch that turns add-on tools off, so no verified read-only set exists.
#  - older_chats: opening a chat by id parses, but the saved-chat file layout
#    could not be checked against a real signed-in session.

prov_grok_label() { printf 'Grok\n'; }
prov_grok_about() { printf 'Grok Build by xAI (early beta; needs a SuperGrok or X Premium Plus plan)\n'; }
prov_grok_caps() { printf 'new carry_on careful\n'; }
prov_grok_process_names() { printf 'grok grok-native\n'; }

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

# Official installer (https://x.ai/cli/install.sh, also in the tool's own
# getting-started guide). Downloaded to a file first so nothing is piped
# straight into a shell.
prov_grok_install() {
    local tmp rc
    tmp="$(mktemp)" || return 1
    if ! curl -fsSL --max-time 120 -o "$tmp" https://x.ai/cli/install.sh; then
        rm -f "$tmp"
        return 1
    fi
    bash "$tmp"
    rc=$?
    rm -f "$tmp"
    [ "$rc" -eq 0 ] || return "$rc"
    _grok_find
}

# Grok has no sign-in status command (the docs list none). The tool keeps
# its sign-in in auth.json inside its home folder and also accepts an API key
# in XAI_API_KEY (authentication guide). Signed-out was checked in a
# throwaway home: no auth.json is created before sign-in.
prov_grok_signed_in() {
    [ -s "${GROK_HOME:-$HOME/.grok}/auth.json" ] && return 0
    [ -n "${XAI_API_KEY:-}" ]
}

# `grok login --device-auth` (docs: sign-in for SSH and remote machines)
# prints a web address and a short code; it works on every setup, including
# the Windows Linux layer where no browser can open by itself.
prov_grok_sign_in() {
    printf 'Grok will show a web address and a short code.\n'
    printf 'Open that address on any device, type the short code, and sign in.\n'
    printf 'You need a SuperGrok or X Premium Plus plan.\n'
    _grok_find
    grok login --device-auth
}

# `grok update` (https://docs.x.ai/build/overview, "Update").
prov_grok_update() { _grok_find; grok update; }

# Ids are the ones `grok models` listed; the first line is the tool's default.
prov_grok_models() {
    printf '%s\n' \
        '|Usual|your Grok default' \
        'grok-4.6|Grok 4.6|newest' \
        'grok-4.5|Grok 4.5|previous'
}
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
# --add-dir together with --continue, so a carried-on chat keeps the folders
# it was started with and extra folders are not passed.
prov_grok_command() {
    local action="$1" careful="$2" model="$3" cwd="$4" chat_id="$5" prompt="$6" dir
    shift 6
    provider_check_command grok "$action" "$careful" "$model" "$cwd" "$chat_id" "$prompt" "$@" || return 1
    prov_grok_careful_args "$careful" "$action" || return 1
    _grok_find
    SOA_CMD=(grok)
    [ -n "$model" ] && SOA_CMD+=(--model "$model")
    [ "$action" = carry_on ] && SOA_CMD+=(--continue)
    [ "$action" = new ] && [ -n "$chat_id" ] && SOA_CMD+=(--session-id "$chat_id")
    SOA_CMD+=("${SOA_ARGS[@]}")
    if [ "$action" = new ]; then
        for dir in "$@"; do [ -n "$dir" ] && SOA_CMD+=(--add-dir "$dir"); done
    fi
    SOA_CMD+=("${SOA_EXTRA_OPTS[@]}")
    [ -n "$prompt" ] && SOA_CMD+=(-- "$prompt")
    SOA_CMD_CWD="$cwd"
}

# `--session-id UUID` starts a new chat under an id the launcher chooses
# (the tool rejects anything that is not a UUID, checked).
prov_grok_new_chat_id() { new_uuid; }
prov_grok_list_chats() { return 0; }
prov_grok_chat_since() { return 0; }
