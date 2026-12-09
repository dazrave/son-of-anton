#!/usr/bin/env bash
# Sign-in sets (A20): only what is known is called separate (S2), and Gemini's
# key files on the way up from the working folder are caught (S3).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2034
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/signin_world.sh"
signin_world
root="$HOME/.config/son-of-anton/sign-ins"
ID1='11111111-1111-4111-8111-111111111111'
SECRET='SECRET-VALUE-do-not-print-123'

# ---- S2: creating a set says what is known, per AI --------------------------------
out="$(signin_set_create work Work 2>&1)"
t_case 'create: Claude rests on the documentation, nothing is said to be checked here'
assert_contains "$out" 'Claude: meant to be separate, not proven on this computer. Anthropic documents'
t_case 'create: nothing in the lines claims a check on this computer'
assert_not_contains "$out" 'Checked on this computer'
t_case 'create: Claude says a Console sign-in without a key is shared'
assert_contains "$out" 'Console sign-in without a saved key is shared'
t_case 'create: Codex is called separate, because the file setting was written'
assert_contains "$out" 'Codex: separate sign-in.'
t_case 'create: the Codex folder holds the documented setting'
assert_eq "$(cat "$root/work/codex/config.toml")" 'cli_auth_credentials_store = "file"'
t_case 'create: and the settings file is private'
assert_eq "$(stat -c %a "$root/work/codex/config.toml")" '600'
t_case 'create: Gemini is only "meant to be separate" (version unknown or newer)'
assert_contains "$out" 'Gemini: meant to be separate, not proven on this computer.'
t_case 'create: Grok is only "meant to be separate", never run'
assert_contains "$out" 'Grok: meant to be separate, not proven on this computer. Meant to be separate. Grok has never been run'
t_case 'create: Antigravity says what it really does with a Gemini key'
assert_contains "$out" 'Antigravity: the same sign-in in every set. A Gemini key it uses is the one saved for the set it is started in.'
t_case 'create: GitHub is the same in every set'
assert_contains "$out" 'GitHub: the same sign-in in every set.'
t_case 'create: no claim of "own sign-in" the research could not back'
assert_not_contains "$out" 'has its own sign-in'

t_case 'gemini 0.29.5 (the version checked) is called separate'
signin_set_select work
out="$(STUB_VERSION=0.29.5 signin_ai_lines)"
assert_contains "$out" 'Gemini: separate sign-in. Checked in the source of Gemini 0.29.5'
for v in 0.30.0 0.29.4 0.20.0 0.29.50 weird; do
    t_case "gemini $v (not the version whose source was read) is not called separate"
    out="$(STUB_VERSION=$v signin_ai_lines)"
    assert_contains "$out" 'Gemini: meant to be separate, not proven on this computer.'
done
t_case 'gemini whose version check hangs: unproven, and quickly'
start=$SECONDS
out="$(STUB_VERSION=0.29.5 STUB_VERSION_SLEEP=30 signin_ai_lines)"
assert_contains "$out" 'Gemini: meant to be separate, not proven on this computer.'
[ $((SECONDS - start)) -le 12 ] && t_ok || t_bad "took $((SECONDS - start)) s"

t_case 'a Codex settings file the person already had is never overwritten, and then Codex is not called separate'
signin_set_create mine Mine >/dev/null 2>&1
rm -rf "$root/mine/codex"; mkdir -p "$root/mine/codex"
printf '# mine\nmodel = "x"\n' >"$root/mine/codex/config.toml"
signin_ai_dir mine codex >/dev/null
assert_eq "$(cat "$root/mine/codex/config.toml")" "$(printf '# mine\nmodel = "x"')"
signin_set_select mine
assert_contains "$(signin_ai_lines)" 'Codex: meant to be separate, not proven on this computer.'
t_case 'the keyring reason is said'
assert_contains "$(signin_ai_lines)" 'system keyring'
t_case 'Codex: the setting under a [profiles.x] table does not count'
printf '[profiles.x]\ncli_auth_credentials_store = "file"\n' >"$root/mine/codex/config.toml"
assert_contains "$(signin_ai_lines)" 'Codex: meant to be separate, not proven on this computer.'
t_case 'Codex: after a table header it does not count either'
printf 'model = "x"\n[tui]\ncli_auth_credentials_store = "file"\n' >"$root/mine/codex/config.toml"
assert_contains "$(signin_ai_lines)" 'Codex: meant to be separate, not proven on this computer.'
t_case 'Codex: at the top, before any table, it counts'
printf 'model = "x"\ncli_auth_credentials_store = "file"\n[tui]\nx = 1\n' >"$root/mine/codex/config.toml"
assert_contains "$(signin_ai_lines)" 'Codex: separate sign-in.'
t_case 'Codex: a file that says keyring is plainly NOT separate'
printf 'cli_auth_credentials_store = "keyring"\n' >"$root/mine/codex/config.toml"
assert_contains "$(signin_ai_lines)" 'Codex: not separate. '
assert_contains "$(signin_ai_lines)" 'shared'
signin_set_select default
t_case 'in the default set no such line is made'
assert_eq "$(signin_ai_lines)" ''

# ---- S3: Gemini reads .env files on the way up -------------------------------------
signin_set_select work
export STUB_ANSWER=''
: >"$STUB_LOG"
mkdir -p "$HOME/.gemini"
printf 'GEMINI_API_KEY=%s\n' "$SECRET" >"$HOME/.gemini/.env"
t_case 'S3: a key file in the home folder (above the brain) marks Gemini not separate, with its path'
out="$(signin_ai_lines)"
assert_contains "$out" "Gemini: not separate. Gemini also reads a key from $HOME/.gemini/.env"
t_case 'S3: the key value is never printed'
assert_not_contains "$out" "$SECRET"
t_case 'S3: starting Gemini in the set says so, and with nobody to ask nothing starts'
: >"$STUB_LOG"
out="$(SOA_INPUT=none _chat_go new gemini '' "$ID1" hi </dev/null 2>&1)"
assert_contains "$out" "$HOME/.gemini/.env"
assert_contains "$out" 'nothing was started'
t_case 'S3: ... Gemini was not started'
assert_eq "$(grep -c '^BIN=gemini' "$STUB_LOG")" '0'
t_case 'S3: the value is not in what was said'
assert_not_contains "$out" "$SECRET"
t_case 'S3: asked, and the answer is no: nothing starts'
: >"$STUB_LOG"
out="$(printf 'n' | SOA_INPUT=pipe _chat_go new gemini '' "$ID1" hi 2>&1)"
assert_eq "$(grep -c '^BIN=gemini' "$STUB_LOG")" '0'
t_case 'S3: asked, and the answer is yes: it starts'
: >"$STUB_LOG"
out="$(printf 'y' | SOA_INPUT=pipe _chat_go new gemini '' "$ID1" hi 2>&1)"
assert_eq "$(grep -c '^BIN=gemini' "$STUB_LOG")" '1'
t_case 'S3: a file with no key name in it is no problem'
printf 'SOMETHING_ELSE=1\n' >"$HOME/.gemini/.env"
assert_not_contains "$(signin_ai_lines)" 'Gemini: not separate'
t_case 'S3: a plain .env with a Google key name, nearer to the brain, is caught'
printf 'export GOOGLE_API_KEY = %s\n' "$SECRET" >"$HOME/Work/.env"
assert_contains "$(signin_ai_lines)" "Gemini also reads a key from $HOME/Work/.env"
t_case 'N1: a NAME: value line is caught'
printf 'GEMINI_API_KEY: %s\n' "$SECRET" >"$HOME/Work/.env"
assert_contains "$(signin_ai_lines)" "Gemini also reads a key from $HOME/Work/.env"
t_case 'N1: GOOGLE_CLOUD_PROJECT and GOOGLE_GENAI_USE_VERTEXAI in the file are caught too'
printf 'GOOGLE_CLOUD_PROJECT=p\n' >"$HOME/Work/.env"
assert_contains "$(signin_ai_lines)" "Gemini also reads a key from $HOME/Work/.env"
printf 'GOOGLE_GENAI_USE_VERTEXAI=true\n' >"$HOME/Work/.env"
assert_contains "$(signin_ai_lines)" "Gemini also reads a key from $HOME/Work/.env"
t_case 'N1: a file that cannot be read means "cannot tell", never clean'
printf 'GEMINI_API_KEY=%s\n' "$SECRET" >"$HOME/Work/.env"; chmod 000 "$HOME/Work/.env"
assert_contains "$(signin_ai_lines)" "Gemini: not separate. I cannot read $HOME/Work/.env"
t_case 'N1: ... and starting Gemini asks, and refuses when nobody can be asked'
: >"$STUB_LOG"
out="$(SOA_INPUT=none _chat_go new gemini '' "$ID1" hi </dev/null 2>&1)"
assert_contains "$out" "I cannot read $HOME/Work/.env"
assert_eq "$(grep -c '^BIN=gemini' "$STUB_LOG")" '0'
chmod 600 "$HOME/Work/.env"; rm -f "$HOME/Work/.env"
printf 'GOOGLE_API_KEY = %s\n' "$SECRET" >"$HOME/Work/.env"
t_case 'S3: other AIs are not asked about it'
: >"$STUB_LOG"
out="$(_chat_go new codex '' "$ID1" hi </dev/null 2>&1)"
assert_eq "$(grep -c '^BIN=codex' "$STUB_LOG")" '1'
t_case 'S3: the default set is not asked about it either'
signin_set_select default
: >"$STUB_LOG"
_chat_go new gemini '' "$ID1" hi </dev/null >/dev/null 2>&1
assert_eq "$(grep -c '^BIN=gemini' "$STUB_LOG")" '1'

t_finish
