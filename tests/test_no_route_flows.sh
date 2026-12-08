#!/usr/bin/env bash
# BACKWARD COMPATIBILITY (hard requirement). A person who already uses Claude or
# Codex with the launcher has NO route recorded. In every flow that starts or
# lists AIs nothing new may happen: no route question, no refusal, no note about
# settings, no change to the command. The ONE place such a person may be asked
# is explicit: Add an AI, after picking an AI that is already set up, "Change
# how you sign in?" with the default No. No, Enter, or Yes and then backing out
# change nothing and record no route.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB ANTHROPIC_API_KEY OPENAI_API_KEY CODEX_API_KEY
mkdir -p "$HOME/.config/son-of-anton" "$HOME/Work/brain" "$HOME/Work/siteproj"
printf 'SETUP_DONE=yes\n' >"$HOME/.config/son-of-anton/config"
t_load
ui_init
ROUTES="$XDG_CONFIG_HOME/son-of-anton/routes"

# Stand-ins that answer the sign-in check, take standard input and print an answer.
mkai() {
    local name="$1" check="$2"
    cat >"$T_TMP/bin/$name" <<EOS
#!/usr/bin/env bash
case "\${1:-}" in
    --version) echo 9.9.9; exit 0 ;;
    $check) exit 0 ;;
    mcp) [ "\${2:-}" = list ] && { echo '[]'; exit 0; }; exit 2 ;;
esac
{ echo "BIN=$name"; for a in "\$@"; do printf 'ARG=%s\n' "\$a"; done; echo END; } >>"\$STUB_LOG"
cat >/dev/null
echo 'ANSWER FROM $name'
exit 0
EOS
    chmod +x "$T_TMP/bin/$name"
}
mkai claude 'auth'
mkai codex 'login'
hash -r

mkdir -p "$HOME/Work/brain/projects/site"
printf 'name: Site\nrepo: x\nsummary: The site\nstatus: active\n\n# Site\n' >"$HOME/Work/brain/projects/site/README.md"
git -C "$HOME/Work/siteproj" init -q -b main
_project_record site "$HOME/Work/siteproj"
printf 'a question\n' >"$T_TMP/q.md"

NEW_THINGS=('How do you want to sign in' 'Change how you sign in' 'those settings still apply' 'different way' 'sign in again')
clean() { # OUTPUT: none of the new wording appears
    local w
    for w in "${NEW_THINGS[@]}"; do case "$1" in *"$w"*) printf 'found [%s]' "$w"; return 1 ;; esac; done
    return 0
}
check_flow() { # NAME OUTPUT [expected BIN]
    t_case "$1: nothing new is asked, said or refused"
    local why; why="$(clean "$2")" && t_ok || t_bad "$why"
    t_case "$1: no route was recorded"
    [ ! -e "$ROUTES" ] && t_ok || t_bad "$(cat "$ROUTES")"
    if [ -n "${3:-}" ]; then
        t_case "$1: the AI really started"
        assert_contains "$(t_stub_log)" "BIN=$3"
    fi
}

for ai in claude codex; do
    other=codex; [ "$ai" = codex ] && other=claude
    idx=1; oidx=2; [ "$ai" = codex ] && { idx=2; oidx=1; }
    config_set DEFAULT_AI "$ai"; config_set CAREFUL ask
    rm -f "$ROUTES" "$HOME/.local/state/son-of-anton/history.tsv"

    t_only_stubs; mkai "$ai" "$([ "$ai" = claude ] && echo auth || echo login)"; hash -r
    : >"$STUB_LOG"; t_run_keys '1\n\nx0'
    check_flow "$ai new chat" "$T_OUT" "$ai"
    : >"$STUB_LOG"; t_run_keys '2yx0'
    check_flow "$ai carry on" "$T_OUT" "$ai"
    : >"$STUB_LOG"; t_run_keys '0'
    check_flow "$ai main menu" "$T_OUT"
    : >"$STUB_LOG"; t_run_keys '41\n\n\n0'
    check_flow "$ai project chat" "$T_OUT" "$ai"
    : >"$STUB_LOG"
    out="$(soa_opinion_main --ai "$ai" --ask "$T_TMP/q.md" 2>&1 </dev/null)"; rc=$?
    check_flow "$ai second opinion" "$out" "$ai"
    t_case "$ai second opinion: exit 0 and the answer is shown"
    [ "$rc" = 0 ] && assert_contains "$out" "ANSWER FROM $ai" || t_bad "rc $rc"
    : >"$STUB_LOG"; t_run_keys 's1000x0'
    check_flow "$ai Settings, Add an AI list" "$T_OUT"
    t_case "$ai first run: the wizard step shows it as set up with no question"
    out="$(setup_wizard_ai_step 2>&1 </dev/null)"
    check_flow "$ai first run" "$out"

    # Pair up: this AI with the other as second.
    t_only_stubs; mkai claude auth; mkai codex login; hash -r
    : >"$STUB_LOG"; t_run_keys "5${idx}${oidx}11y\\n0"
    check_flow "$ai pair up as the main AI, $other as the second" "$T_OUT" "$ai"

    # Add an AI: the ONE allowed question.
    t_only_stubs; mkai claude auth; mkai codex login; hash -r
    : >"$STUB_LOG"; t_run_keys "s1${idx}\\n00x0"
    t_case "$ai Add an AI: picking a set-up AI asks only 'Change how you sign in?'"
    assert_contains "$T_OUT" 'Change how you sign in?'
    assert_not_contains "$T_OUT" 'How do you want to sign in'
    t_case "$ai Add an AI: Enter means No, and no route is recorded"
    [ ! -e "$ROUTES" ] && t_ok || t_bad "$(cat "$ROUTES")"
    t_run_keys "s1${idx}n00x0"
    t_case "$ai Add an AI: No records no route and shows nothing more"
    [ ! -e "$ROUTES" ] && assert_not_contains "$T_OUT" 'How do you want to sign in' || t_bad "$(cat "$ROUTES" 2>/dev/null)"
    t_run_keys "s1${idx}y00x0"
    t_case "$ai Add an AI: Yes then backing out records no route"
    [ ! -e "$ROUTES" ] && assert_contains "$T_OUT" 'How do you want to sign in' || t_bad "$(cat "$ROUTES" 2>/dev/null)"
    t_case "$ai Add an AI: and backing out says nothing was signed in or changed"
    assert_not_contains "$T_OUT" 'now signed out'
done

# ---- Signed OUT: the rule protects people who are already signed in. A person
# whose Claude or Codex is installed but signed out, and who starts a sign-in
# (first run or Add an AI), IS asked "How do you want to sign in?" - that is the
# feature. Choosing the account route runs the SAME vendor sign-in command as
# before routes existed (claude: `claude auth login`; codex: `codex login`).
t_only_stubs claude codex
export STUB_CLAUDE_SIGNED_IN=0 STUB_CODEX_SIGNED_IN=0
for ai in claude codex; do
    idx=1; want='ARG=auth ARG=login '; [ "$ai" = codex ] && { idx=2; want='ARG=login '; }
    rm -f "$ROUTES"
    : >"$STUB_LOG"
    out="$(printf '%b' "${idx}1" | setup_ai_first_run 2>&1)"
    t_case "$ai signed out, first run: the person IS asked how to sign in"
    assert_contains "$out" 'How do you want to sign in?'
    t_case "$ai signed out, first run: choosing the account route runs the same vendor sign-in as before"
    assert_eq "$(grep '^ARG=' "$STUB_LOG" | tr '\n' ' ')" "$want"
    rm -f "$ROUTES"; : >"$STUB_LOG"
    out="$(printf '%b' "${idx}1" | setup_ai_add 2>&1)"
    t_case "$ai signed out, Add an AI: the person IS asked how to sign in"
    assert_contains "$out" 'How do you want to sign in?'
    t_case "$ai signed out, Add an AI: the account route runs the same vendor sign-in as before"
    assert_eq "$(grep '^ARG=' "$STUB_LOG" | tr '\n' ' ')" "$want"
    t_case "$ai signed out: it was a choice made at the question, so nothing else is asked first"
    assert_not_contains "$out" 'Change how you sign in'
done
unset STUB_CLAUDE_SIGNED_IN STUB_CODEX_SIGNED_IN

t_finish
