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
#  - `--mode=bogus` only warns, and has no value for the default (ask) mode.
#    `--settings` is in `agy --help` and the inline JSON was read (the
#    modelProvider probe above), but no probe shows that it makes agy ask, so
#    `careful` is not declared (see careful_args).
#  - Captures of `agy --help` and these probes are in
#    tests/fixtures/vendor-help/agy-1.5.25-*.txt, and a test checks that every
#    flag this file emits appears in them.
#
# Not declared, because it could not be verified:
#  - second_opinion: plan mode is described as using read-only tools but the
#    page does not say writes are blocked, and there is no switch to turn off
#    add-on (MCP) tools for one session.
#  - older_chats: `--conversation ID` parses, but the saved-chat listing is
#    not tied to the folder in a way that was checked signed in.

prov_antigravity_label() { printf 'Antigravity\n'; }
prov_antigravity_about() { printf 'Antigravity by Google (free with a Google account)\n'; }
# `careful` is NOT declared: nothing committed shows that --settings makes it
# ask, and Google documents command permissions as a separate saved setting,
# so the launcher cannot promise it (careful_ok warns instead).
prov_antigravity_caps() { printf 'new carry_on\n'; }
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

_agy_route() { declare -F routes_get >/dev/null 2>&1 && routes_get antigravity; }
_agy_key_ok() { [ "${#1}" -ge 20 ] && [[ "$1" != *[[:space:]]* ]]; }
_agy_saved_key_ok() { declare -F keys_check >/dev/null 2>&1 && keys_check GEMINI_API_KEY '^[^[:space:]]{20,}$'; }

# Settings file named on the install page for the key route.
_agy_settings() { printf '%s/.gemini/antigravity-cli/settings.json\n' "$HOME"; }

_agy_settings_say_gemini() {
    command -v jq >/dev/null 2>&1 || return 1
    [ "$(jq -r '.modelProvider // empty' "$(_agy_settings)" 2>/dev/null)" = gemini ]
}

# The account check. `agy usage` asks Google's servers, so it is never run
# while a menu is drawn. agy_refresh_signin runs it once (10 second limit) and
# keeps the answer for ten minutes in the state folder: "in", "out" (it said
# "please sign in") or "unknown" (it timed out or failed for another reason,
# for example no network). Setup calls it when "Add an AI" opens and after a
# sign-in; signed_in only reads the answer.
_agy_cache_file() { printf '%s/antigravity-signin\n' "$(state_dir)"; }

_agy_cache_write() {
    local file tmp
    file="$(_agy_cache_file)"
    mkdir -p "$(dirname "$file")" || return 1
    tmp="$(mktemp "$file.XXXXXX")" || return 1
    if printf '%s %s\n' "$(date +%s)" "$1" >"$tmp" && mv -f "$tmp" "$file"; then return 0; fi
    rm -f "$tmp"
    return 1
}

# in | out | unknown, and the cache entry is stale after 600 seconds.
_agy_cache_read() {
    local stamp result now
    { read -r stamp result <"$(_agy_cache_file)"; } 2>/dev/null || { printf 'unknown\n'; return 0; }
    now="$(date +%s)"
    if [[ "$stamp" =~ ^[0-9]+$ ]] && [ $((now - stamp)) -lt 600 ] && [ "$now" -ge "$stamp" ]; then
        case "$result" in in|out) printf '%s\n' "$result"; return 0 ;; esac
    fi
    printf 'unknown\n'
}

agy_refresh_signin() { prov_antigravity_refresh_signin; }
prov_antigravity_refresh_signin() {
    local out rc
    _agy_find || { _agy_cache_write unknown; return 0; }
    out="$(run_limited 10 agy usage 2>&1 </dev/null)"
    rc=$?
    if [ "$rc" -eq 0 ]; then _agy_cache_write in
    elif [ "$rc" -ne 124 ] && [[ "$out" == *[Pp]lease\ sign\ in* ]]; then _agy_cache_write out
    else _agy_cache_write unknown; fi
    return 0
}

# "Signed in" means credentials for the CHOSEN route are configured, never that
# they work (only a real request can tell). Route from routes_get (none =
# "existing"):
#  - key: a key saved by the launcher (GEMINI_API_KEY handed over for this run
#    only), or a key in the environment with settings.json choosing the gemini
#    provider (the documented key route).
#  - account: the last cached `agy usage` answer. Only a definite "out"
#    counts as signed out; unknown (never checked, no network) is not treated
#    as signed out, because agy asks for a sign-in itself when it starts.
#  - existing (chosen on purpose): always counts. A Google Cloud login or other
#    set-up cannot be seen from here; setup says so. With no route chosen the
#    environment key with settings.json, or the account answer, count.
# Tracing is switched off while a key or a credentials file is looked at (see
# keys_quiet in lib/keys.sh; copied so this file does not depend on it).
_agy_quiet() {
    local _x=0 _rc
    case "$-" in *x*) _x=1 ;; esac
    set +x
    "$@"
    _rc=$?
    [ "$_x" = 1 ] && set -x
    return "$_rc"
}

prov_antigravity_signed_in() { _agy_quiet _agy_signed_in; }
_agy_signed_in() {
    case "$(_agy_route)" in
        key)
            _agy_saved_key_ok && return 0
            _agy_key_ok "${GEMINI_API_KEY:-}" && _agy_settings_say_gemini ;;
        account) _agy_find && [ "$(_agy_cache_read)" != out ] ;;
        existing) return 0 ;;
        *)
            _agy_key_ok "${GEMINI_API_KEY:-}" && _agy_settings_say_gemini && return 0
            _agy_find && [ "$(_agy_cache_read)" != out ] ;;
    esac
}

# Core asks this (only after signed_in said yes) so a screen can say "not
# checked yet" instead of "set up": 0 when the only reason signed_in said yes is
# that the account check is unknown. A key or "existing" route is never unknown.
prov_antigravity_signin_status() { printf 'shared A Gemini key it uses is the one saved for the set it is started in.\n'; }
prov_antigravity_signin_unchecked() { _agy_quiet _agy_signin_unchecked; }
_agy_signin_unchecked() {
    case "$(_agy_route)" in
        key|existing) return 1 ;;
        *) _agy_key_ok "${GEMINI_API_KEY:-}" && _agy_settings_say_gemini && return 1 ;;
    esac
    [ "$(_agy_cache_read)" = unknown ]
}

# Routes (install page, "Sign-in"): a personal Google account (free, Pro or
# Ultra) with "Google OAuth"; Gemini Enterprise or Google Cloud billing with
# "Use a Google Cloud project" on the same first screen; a Gemini API key from
# Google AI Studio read from GEMINI_API_KEY. The Application Default
# Credentials route is only reachable as "use what is already set up".
prov_antigravity_sign_in_methods() {
    printf '%s\n' \
        'account|Sign in with my Google account|free, or a paid Pro or Ultra plan' \
        'key|Use a Gemini key|pay as you go, billed by Google; you get the key from Google AI Studio' \
        'existing|Use what is already set up on this computer|for a Google Cloud setup or a key you have already added'
}

prov_antigravity_key_env() { printf 'GEMINI_API_KEY\n'; }
prov_antigravity_ambient_key_env() { printf 'GEMINI_API_KEY\n'; }

# prov_antigravity_sign_in [METHOD]: account (default) | key | existing.
# A failed sign-in keeps its status: only a clean exit (0) counts.
prov_antigravity_sign_in() {
    local rc
    case "${1:-account}" in
        account)
            printf 'Antigravity will open and ask how to sign in.\n'
            printf 'Choose the personal Google account option. Work accounts choose the\n'
            printf 'Google Cloud project option. When you are in, type /quit to come back.\n'
            _agy_find
            agy
            rc=$?
            [ "$rc" -eq 0 ] && prov_antigravity_refresh_signin
            return "$rc" ;;
        key)
            declare -F keys_set >/dev/null 2>&1 || return 1
            printf 'Get a key from Google AI Studio (it is billed by use), then paste it here.\n'
            keys_set GEMINI_API_KEY '^[^[:space:]]{20,}$' ;;
        existing)
            printf 'Antigravity will use what is already set up on this computer.\n'
            prov_antigravity_refresh_signin ;;
        *) return 1 ;;
    esac
}

# Only the usual model: `agy models` needs a sign-in, so no id could be checked.
prov_antigravity_models() { printf '%s\n' '|Usual|your Antigravity default'; }
prov_antigravity_opinion_model() { printf '\n'; }

# NOT promised: since 1.5.7 agy starts in "auto" mode where it is available
# (https://antigravity.google/docs/cli/modes), and command permissions follow a
# separate saved setting. For ask the launcher still passes the documented
# per-session setting {"agentMode":""} (default mode) because it is harmless,
# but nothing here depends on it and `careful` is not declared, so the launcher
# warns before starting. go uses --dangerously-skip-permissions, "Auto-approve
# all tool permission requests without prompting" in `agy --help`.
prov_antigravity_careful_args() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) SOA_ARGS=(); _AGY_ASK=1 ;;
        go:new|go:resume|go:carry_on) SOA_ARGS=(--dangerously-skip-permissions); _AGY_ASK=0 ;;
        *) SOA_ARGS=(); return 1 ;;
    esac
}

prov_antigravity_careful_note() {
    case "$1:$2" in
        ask:new|ask:resume|ask:carry_on) printf '%s\n' 'Antigravity decides for itself when to ask before it changes a file or runs a command, and this launcher cannot force it to ask.' ;;
        go:new|go:resume|go:carry_on) printf '%s\n' 'Antigravity acts without asking: it can change any file your account can reach and run any command.' ;;
        *) return 1 ;;
    esac
}

# prov_antigravity_command ACTION CAREFUL MODEL CWD CHAT_ID PROMPT [EXTRA_DIR...]
# Every value is glued to its flag with "=", the form probed above. No folder
# flag exists: callers run it from SOA_CMD_CWD. Whether --add-dir can be used
# with --continue could not be checked, so that is refused, never dropped.
# Key mode is asked for per run (--settings, "never saved") only on the key
# route; the key itself travels in the environment (keys_run_with).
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
    if [ "$(_agy_route)" = account ] && _agy_settings_say_gemini; then
        _bad 'Antigravity is set to use a key, not your Google account. Open Add an AI and choose how you want to sign in, or remove "modelProvider" from its settings.'
        return 1
    fi
    _agy_find
    SOA_CMD=(agy)
    [ "$action" = carry_on ] && SOA_CMD+=(--continue)
    [ -n "$model" ] && SOA_CMD+=("--model=$model")
    SOA_CMD+=("${SOA_ARGS[@]}")
    _agy_settings_arg
    for dir in "$@"; do [ -n "$dir" ] && SOA_CMD+=("--add-dir=$dir"); done
    SOA_CMD+=("${SOA_EXTRA_OPTS[@]}")
    [ -n "$prompt" ] && SOA_CMD+=("--prompt-interactive=$prompt")
    SOA_CMD_CWD="$cwd"
}

# One --settings value for this run only (never saved): ask mode, and the
# gemini provider when the person chose the key route and a key is saved.
_agy_settings_arg() {
    local json=''
    [ "${_AGY_ASK:-0}" = 1 ] && json='"agentMode":""'
    if [ "$(_agy_route)" = key ] && _agy_saved_key_ok; then
        json+="${json:+,}\"modelProvider\":\"gemini\""
    fi
    [ -z "$json" ] || SOA_CMD+=("--settings={$json}")
}

# The tool picks its own chat id and no listing was verified.
prov_antigravity_new_chat_id() { printf '\n'; }
prov_antigravity_list_chats() { return 0; }
prov_antigravity_chat_since() { return 0; }
