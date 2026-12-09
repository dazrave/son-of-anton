#!/usr/bin/env bash
# The grill-me skill: page, AGENTS.md line, per-AI wrappers, existing brains.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1
t_load
ui_init

TPL="$SOA_ROOT/template/brain"
PAGE="$TPL/skills/grill-me.md"
WRAPPERS=(.claude/skills/grill-me/SKILL.md .agents/skills/grill-me/SKILL.md
    .grok/skills/grill-me/SKILL.md .gemini/commands/grill-me.toml)

BR="$HOME/Work/new brain"
mkdir -p "$BR"
config_set BRAIN_DIR "$BR"
brain_scaffold_locked

t_case 'grill: a new brain gets the skill page'
assert_file "$BR/skills/grill-me.md"
t_case 'grill: a new brain gets the credit notice'
assert_file "$BR/skills/grill-me.NOTICE.md"
t_case 'grill: a new brain gets AGENTS.md with the skill line'
assert_contains "$(cat "$BR/AGENTS.md")" '$grill-me), follow `skills/grill-me.md`.'
t_case 'grill: the AGENTS.md line names the phrase and the slash command'
assert_contains "$(cat "$BR/AGENTS.md")" '"grill me" or types /grill-me (in Codex,'
t_case 'grill: CLAUDE.md and GEMINI.md still point at AGENTS.md'
ok=1
grep -q '^@AGENTS.md$' "$TPL/CLAUDE.md" || ok=0
grep -q '^@./AGENTS.md$' "$TPL/GEMINI.md" || ok=0
assert_eq "$ok" 1
for w in "${WRAPPERS[@]}"; do
    t_case "grill: a new brain gets $w"
    assert_file "$BR/$w"
    t_case "grill: $w points at the page"
    assert_contains "$(cat "$BR/$w")" 'skills/grill-me.md'
    t_case "grill: $w holds no copy of the page text"
    # no line of the page (longer than 25 characters) appears in the wrapper
    dup=0
    while IFS= read -r line; do
        [ "${#line}" -gt 25 ] || continue
        grep -qF -- "$line" "$BR/$w" && dup=1
    done <"$PAGE"
    assert_eq "$dup" 0
    t_case "grill: $w is short"
    [ "$(wc -l <"$BR/$w")" -le 12 ] && t_ok || t_bad 'too long'
done

t_case 'grill: the page is under 60 lines'
[ "$(wc -l <"$PAGE")" -lt 60 ] && t_ok || t_bad 'too long'
t_case 'grill: the page saves with soa save'
page="$(cat "$PAGE")"
assert_contains "$page" 'soa save "what was decided"'
t_case 'grill: the page treats status 7 as read again, redo, save again'
assert_contains "$page" '(status 7), read the named notes again, redo your change and save'
assert_contains "$page" 'Never work around it.'
t_case 'grill: the page forbids running git commit, push and pull'
assert_contains "$page" 'Do not run `git commit`, `git push` or `git pull` yourself.'
t_case 'grill: the page does not point at the launcher save button'
assert_not_contains "$page" 'Save my notes'
t_case 'grill: the skill files carry no internal labels'
labels="$(grep -rniE '\blane\b|review [0-9]|\bA[0-9]{2}\b|amendment|contracts?\.md|planner|tier [abc]' "$TPL/skills" "$TPL/.claude" "$TPL/.agents" "$TPL/.grok" "$TPL/.gemini" || true)"
assert_eq "$labels" ''
t_case 'grill: the page refers to the house rules for saving'
assert_contains "$page" 'house rules in `AGENTS.md`'
t_case 'grill: the page asks one question at a time'
assert_contains "$page" 'ONE question at a time'
t_case 'grill: the page gives 2 to 4 choices with a recommended first'
assert_contains "$page" '2 to 4 concrete choices'
assert_contains "$page" '(recommended)'
t_case 'grill: the page looks things up before asking'
assert_contains "$page" 'Never ask what you can read'
t_case 'grill: the page does no work until the person says go'
assert_contains "$page" 'Do no work on'
t_case 'grill: the page pushes back and does not flatter'
assert_contains "$page" 'Do not flatter'
t_case 'grill: the page works in dependency order'
assert_contains "$page" 'dependency order'

# An existing brain: edited AGENTS.md, no skill files yet.
OLD="$HOME/Work/old brain"
mkdir -p "$OLD"
config_set BRAIN_DIR "$OLD"
brain_scaffold_locked
rm -rf "$OLD/skills" "$OLD/.claude" "$OLD/.agents" "$OLD/.grok" "$OLD/.gemini"
printf 'my own rules\n' >"$OLD/AGENTS.md"

t_case 'grill: an existing brain is offered the missing files and a no keeps it unchanged'
out="$(printf 'n' | brain_check_folders)"
assert_contains "$out" 'skills/grill-me.md'
[ -e "$OLD/skills/grill-me.md" ] && t_bad 'added after no' || t_ok
t_case 'grill: yes adds the new files'
printf 'y' | brain_check_folders >/dev/null
ok=1
for w in skills/grill-me.md "${WRAPPERS[@]}"; do [ -f "$OLD/$w" ] || ok=0; done
assert_eq "$ok" 1
t_case 'grill: yes never touches an edited AGENTS.md'
assert_eq "$(cat "$OLD/AGENTS.md")" 'my own rules'
t_case 'grill: nothing more is offered once they are there'
assert_not_contains "$(brain_check_folders)" 'missing these starter files'

# The paragraph for an edited AGENTS.md (read only).
t_case 'grill: an edited AGENTS.md gets a plain paragraph with the exact line'
out="$(brain_check_folders)"
assert_contains "$out" 'I have not changed your file'
assert_contains "$out" 'When the person says "grill me" or types /grill-me (in Codex, $grill-me), follow `skills/grill-me.md`.'
t_case 'grill: the paragraph is shown once per check'
assert_eq "$(printf '%s\n' "$out" | grep -c 'has no line about skills')" 1
t_case 'grill: the file is byte-identical after the check'
cp "$OLD/AGENTS.md" "$T_TMP/agents.before"
brain_check_folders >/dev/null
assert_eq "$(cmp "$T_TMP/agents.before" "$OLD/AGENTS.md" && echo same)" same
t_case 'grill: not shown when AGENTS.md already mentions skills'
printf 'my rules\nuse skills/grill-me.md\n' >"$OLD/AGENTS.md"
assert_not_contains "$(brain_check_folders)" 'has no line about skills'
t_case 'grill: not shown on a fresh brain'
config_set BRAIN_DIR "$BR"
assert_not_contains "$(brain_check_folders)" 'has no line about skills'

t_finish
