#!/usr/bin/env bash
# D6: an AI process gets only its OWN key and sign-in variables. When the
# launcher is started from inside another AI (a second opinion is run by the
# main AI), the other AIs' key and sign-in folder variables are removed.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2034
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/signin_world.sh"
signin_world
root="$HOME/.config/son-of-anton/sign-ins"
export STUB_AWARE=1
ID1='11111111-1111-4111-8111-111111111111'
printf 'Question\n' >"$T_TMP/ask.txt"
ALL_OTHERS='ANTHROPIC_API_KEY CLAUDE_CONFIG_DIR GEMINI_API_KEY XAI_API_KEY GROK_HOME GEMINI_CLI_HOME'

# The environment of a main AI (Claude on the key route) that runs `soa`.
main_env() {
    ANTHROPIC_API_KEY=main-claude-key CLAUDE_CONFIG_DIR=/main/claude \
    GEMINI_API_KEY=g-key XAI_API_KEY=x-key GROK_HOME=/main/grok GEMINI_CLI_HOME=/main/gemini "$@"
}
opinion() { : >"$STUB_LOG"; ( main_env soa_opinion_main --ai "$1" --ask "$T_TMP/ask.txt" >/dev/null 2>&1 ); }
saw() { grep -c "^ENV_$1=" "$STUB_LOG"; }

# ---- default set: a second opinion from inside another AI's environment ----
STUB_ANSWER=fine opinion codex
t_case 'default: the second AI (Codex) started'
assert_contains "$(t_stub_log)" 'BIN=codex'
for v in $ALL_OTHERS; do
    t_case "default: Codex never sees $v (not in the chat, not in a sign-in check)"
    assert_eq "$(saw "$v")" '0'
done
t_case 'default: its own variable from the person shell is untouched'
: >"$STUB_LOG"
( OPENAI_API_KEY=mine STUB_ANSWER=fine main_env soa_opinion_main --ai codex --ask "$T_TMP/ask.txt" >/dev/null 2>&1 )
assert_contains "$(signin_seen_lines)" 'ENV_OPENAI_API_KEY=set'

# ---- the other direction, and ordinary chats --------------------------------
: >"$STUB_LOG"
OPENAI_API_KEY=o-key CODEX_HOME=/main/codex ANTHROPIC_API_KEY=mine _chat_go new claude '' "$ID1" hi >/dev/null 2>&1
t_case 'chat: Claude keeps its own key'
assert_eq "$(saw ANTHROPIC_API_KEY)" '1'
t_case 'chat: Claude never sees the Codex key or folder'
assert_eq "$(saw OPENAI_API_KEY)$(saw CODEX_HOME)" '00'
: >"$STUB_LOG"
GEMINI_API_KEY=g XAI_API_KEY=x ANTHROPIC_API_KEY=a OPENAI_API_KEY=o _chat_go new gemini '' "$ID1" hi >/dev/null 2>&1
t_case 'chat: Gemini sees only its own key'
assert_eq "$(signin_seen_lines)" 'ENV_GEMINI_API_KEY=set'
: >"$STUB_LOG"
ANTHROPIC_API_KEY=a CLAUDE_CONFIG_DIR=/x session_build resume codex '' "$ID1" '' >/dev/null 2>&1 &&
    ANTHROPIC_API_KEY=a CLAUDE_CONFIG_DIR=/x session_run >/dev/null 2>&1
t_case 'resume: Codex sees nothing of Claude'
assert_eq "$(saw ANTHROPIC_API_KEY)$(saw CLAUDE_CONFIG_DIR)" '00'
: >"$STUB_LOG"
( ANTHROPIC_API_KEY=a printf '\n\n\n\n' | _helper_launch Scout codex 'Look' >/dev/null 2>&1 )
t_case 'helper: Codex sees nothing of Claude'
assert_eq "$(saw ANTHROPIC_API_KEY)" '0'

# ---- the same under a non-default set --------------------------------------
signin_set_create work 'Work' 2>/dev/null
signin_set_select work
for ai in claude codex gemini grok; do : >"$(signin_ai_dir work "$ai")/signed-in"; done
STUB_ANSWER=fine opinion codex
t_case 'set: Codex started'
assert_contains "$(t_stub_log)" 'BIN=codex'
t_case 'set: Codex sees only its own set folder'
assert_eq "$(signin_seen_lines)" "ENV_CODEX_HOME=$root/work/codex"
t_case 'set: and nothing of the main AI, not even in a sign-in check'
assert_eq "$(for v in $ALL_OTHERS; do saw "$v"; done | tr -d '\n')" '000000'
: >"$STUB_LOG"
ANTHROPIC_API_KEY=a CODEX_HOME=/main/codex OPENAI_API_KEY=o _chat_go new claude '' "$ID1" hi >/dev/null 2>&1
t_case 'set: a Claude chat sees only its own set folder'
assert_eq "$(signin_seen_lines)" "ENV_CLAUDE_CONFIG_DIR=$root/work/claude"
signin_set_select default

# ---- the launcher's own shell is not changed by any of it ----------------------
export OPENAI_API_KEY=keep-me
: >"$STUB_LOG"; _chat_go new claude '' "$ID1" hi >/dev/null 2>&1
t_case 'shell: a variable of another AI in the launcher own shell is still there after a chat'
assert_eq "$OPENAI_API_KEY" 'keep-me'
unset OPENAI_API_KEY

t_finish
