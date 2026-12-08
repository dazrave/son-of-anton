#!/usr/bin/env bash
# Your own name for the assistant (A18), the briefs: a custom name adds one
# line to the new chat, project, pair-up main and helper briefs, and the
# original name leaves every brief exactly as it was. The second AI never
# gets the line. Everything happens inside this test's own temp folder.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2059,SC2319
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=1
t_load
ui_init

BR="$HOME/Work/brain"
CONF="$BR/brain.conf"
nl=$'\n'

new_brain() {
    rm -rf "$BR"
    mkdir -p "$BR/projects/site"
    git init -q -b main "$BR"
    printf "$1" >"$CONF"
    printf 'name: Site\nrepo: x\nsummary: The site\nstatus: active\n\n# Site\nSite page.\n' >"$BR/projects/site/README.md"
    git -C "$BR" add -A && git -C "$BR" commit -q -m first
    config_set BRAIN_DIR "$BR"
}
set_conf() { printf "$1" >"$CONF"; }
proj="$HOME/Work/site-code"
mkdir -p "$proj" && git -C "$proj" init -q -b main && printf 'a\n' >"$proj/a.txt" &&
    git -C "$proj" add a.txt && git -C "$proj" commit -q -m 'fixture commit'
norm() { printf '%s' "$1" | sed -E 's/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/MARK/g'; }

# Every brief this lane touches, by name. Each runs against SOA_ROOT as it is
# set in the call, so the same code can be run on a copy of briefs/ with the
# name line taken out (the lane's code "switched off").
all_briefs() {
    printf '%s\n' "solo:$(_solo_brief claude)"
    printf '%s\n' "project:$(norm "$(project_brief site)")"
    printf '%s\n' "pair:$(pair_brief claude codex)"
    printf '%s\n' "pairproj:$(norm "$(pair_brief claude codex site)")"
    printf '%s\n' "helper:$(_helper_brief voice claude 'Reads the news.')"
}
_project_record site "$proj"

# A copy of the briefs with {{NAME_LINE}} removed: what the briefs were before.
mkdir -p "$T_TMP/root"
cp -r "$SOA_ROOT/briefs" "$T_TMP/root/briefs"
for f in "$T_TMP/root/briefs"/*.md; do
    body="$(<"$f")"
    printf '%s\n' "${body//'{{NAME_LINE}}'/}" >"$f"
done
t_case 'before: the copy has no name line left, and the shipped briefs each have exactly one'
assert_eq "$(grep -c 'NAME_LINE' "$T_TMP"/root/briefs/*.md | grep -vc ':0$')-$(grep -c '{{NAME_LINE}}' "$SOA_ROOT"/briefs/solo.md "$SOA_ROOT"/briefs/project.md "$SOA_ROOT"/briefs/pair.md "$SOA_ROOT"/briefs/helper.md | tr '\n' ' ')" "0-$SOA_ROOT/briefs/solo.md:1 $SOA_ROOT/briefs/project.md:1 $SOA_ROOT/briefs/pair.md:1 $SOA_ROOT/briefs/helper.md:1 "
t_case 'before: no other brief file carries the name line (the second AI and the shared parts never do)'
assert_eq "$(grep -l 'NAME_LINE' "$SOA_ROOT"/briefs/*.md "$SOA_ROOT"/briefs/talk/*.md | sed 's|.*/||' | tr '\n' ' ')" 'helper.md pair.md project.md solo.md '

# ---- the original name: byte for byte what the briefs were -----------------------
for conf in 'A=1\n' 'NAME=\n' 'NAME=Son of Anton\n' 'NAME=!!!\n' '# NAME=Jarvis\n' "NAME=$(printf 'x%.0s' $(seq 1 31))\n" 'NAME=   \n'; do
    new_brain "$conf"
    now="$(all_briefs)"
    before="$(SOA_ROOT="$T_TMP/root" all_briefs)"
    t_case "default [${conf:0:24}]: every brief is byte for byte what it is with the name line switched off"
    assert_eq "$now" "$before"
done
new_brain 'TALK=plain,teach\nTALK_NOTE=Call me Sam\n'
t_case 'default: still identical with the tone block on'
assert_eq "$(all_briefs)" "$(SOA_ROOT="$T_TMP/root" all_briefs)"
new_brain 'A=1\n'
t_case 'default: the solo brief still goes from the working folder straight to the next paragraph'
assert_contains "$(_solo_brief claude)" "Your working folder is the brain: $BR${nl}${nl}Before anything else:"
t_case 'default: no brief mentions a name line, a brace or a stray blank run'
now="$(all_briefs)"
assert_eq "$(printf '%s' "$now" | grep -c '{{\|The person calls')$(case "$now" in *"$nl$nl$nl"*) echo gap ;; esac)" '0'
name_block_load
t_case 'default: the block is empty'
assert_eq "[$NAME_BLOCK]" '[]'

# ---- a name of your own: one line, in the four briefs ------------------------------
new_brain 'NAME=Jarvis\n'
LINE='The person calls this assistant "Jarvis". Answer to that name.'
t_case 'custom: the block is the line and a blank line, nothing else'
name_block_load
assert_eq "$NAME_BLOCK" "$LINE$nl$nl"
t_case 'custom: solo brief: the line sits between the working folder and the rules, with blank lines around it'
assert_contains "$(_solo_brief claude)" "Your working folder is the brain: $BR${nl}${nl}$LINE${nl}${nl}Before anything else:"
t_case 'custom: project brief: the line sits before the common rules'
assert_contains "$(project_brief site)" "Your working folder is the brain: $BR${nl}${nl}$LINE${nl}${nl}"
t_case 'custom: pair brief: the line is there, once, after the paragraph about the second AI'
xb="$(pair_brief claude codex)"
assert_contains "$xb" "The second AI only gives opinions. It can read files but it never changes anything.${nl}${nl}$LINE${nl}${nl}"
t_case 'custom: pair brief with a project: the line is there'
assert_contains "$(pair_brief claude codex site)" "$LINE"
t_case 'custom: helper brief: the line is there'
assert_contains "$(_helper_brief voice claude 'Reads the news.')" "$LINE"
brief_of() {
    case "$1" in
        solo) _solo_brief claude ;;
        project) project_brief site ;;
        pair) pair_brief claude codex ;;
        pairproj) pair_brief claude codex site ;;
        helper) _helper_brief voice claude 'Reads the news.' ;;
    esac
}
for b in solo project pair pairproj helper; do
    t_case "custom: $b: the line is there exactly once"
    assert_eq "$(brief_of "$b" | grep -cF -- "$LINE")" '1'
done
t_case 'custom: nothing else in any brief changed (take the line out and it is the original)'
cust="$(all_briefs)"
assert_eq "${cust//"$LINE$nl$nl"/}" "$(SOA_ROOT="$T_TMP/root" all_briefs)"
t_case 'custom: no brace is left over'
assert_not_contains "$cust" '{{NAME_LINE}}'
set_conf 'TALK=plain\nTALK_NOTE=Be kind\nNAME=Jarvis\n'
sb="$(_solo_brief claude)"
t_case 'custom: with the tone block on, the name line comes first and the tone block follows it'
assert_contains "$sb" "$LINE${nl}${nl}How to talk to this person:"
t_case 'custom: and the rules still follow the tone block'
assert_contains "$sb" "This is about how you talk, not what you are allowed to do.${nl}${nl}Before anything else:"
set_conf 'NAME=Son of Anton\n'
t_case 'custom: the original name typed by hand in the brain adds no line'
assert_not_contains "$(_solo_brief claude)" 'The person calls'
set_conf 'NAME=Jarvis\n'
t_case 'custom: the line is read from the brain each time a brief is built (no stale name)'
_solo_brief claude >/dev/null
set_conf 'NAME=Friday\n'
assert_contains "$(_solo_brief claude)" 'The person calls this assistant "Friday". Answer to that name.'

# ---- the name is never expanded --------------------------------------------------------
for s in '{{TODAY}}' '{{BRAIN_NAME}} }}' '{{NAME_LINE}}' '$HOME' '$(id)' 'x`id`y' 'say "hi"' '100%s%d' 'C:\path' 'a|b|' '*a' 'a=b # c'; do
    set_conf "NAME=$(printf '%s' "$s" | sed 's/\\/\\\\/g; s/%/%%/g')\\n"
    t_case "odd [$s]: it is in the solo brief exactly as typed, once"
    sb="$(_solo_brief claude)"
    assert_eq "$(printf '%s' "$sb" | grep -cF -- "The person calls this assistant \"$s\". Answer to that name.")" '1'
    t_case "odd [$s]: and in the project, pair and helper briefs"
    assert_eq "$(printf '%s\n%s\n%s\n' "$(project_brief site)" "$(pair_brief claude codex)" "$(_helper_brief voice claude 'x')" | grep -cF -- "The person calls this assistant \"$s\". Answer to that name.")" '3'
    t_case "odd [$s]: the rest of the brief was filled in as usual (today and the brain name are real)"
    assert_contains "$sb" "Today is $(date +%Y-%m-%d)."
done

# ---- the second AI never gets it ------------------------------------------------------
set_conf 'NAME=Zelda\nTALK=plain\n'
printf 'Please check my plan\n' >"$T_TMP/ask.md"
: >"$STUB_LOG"
# A second-AI stand-in of this test's own (in its own folder, first on PATH): it
# saves what it is given on standard input, then behaves like the shared stub.
mkdir -p "$T_TMP/own-bin"
[ ! -e "$T_TMP/own-bin/codex" ] || { printf 'refusing to overwrite a stub\n' >&2; exit 1; }
cat >"$T_TMP/own-bin/codex" <<STUB
#!/usr/bin/env bash
if [ ! -t 0 ]; then cat >>"\${STUB_STDIN:-/dev/null}"; fi
exec "$TESTS_DIR/stubs/codex" "\$@"
STUB
chmod +x "$T_TMP/own-bin/codex"
export STUB_STDIN="$T_TMP/second-stdin.txt"; : >"$STUB_STDIN"
OLD_PATH="$PATH"; export PATH="$T_TMP/own-bin:$PATH"
soa_opinion_main --ai codex --ask "$T_TMP/ask.md" >"$T_TMP/op.out" 2>&1
export PATH="$OLD_PATH"
t_case 'second AI: what it was given on standard input was recorded and holds the question'
assert_contains "$(cat "$STUB_STDIN")" 'Please check my plan'
t_case 'second AI: and the name line and the name are not in it'
assert_eq "$(grep -c 'Zelda\|The person calls\|Answer to that name' "$STUB_STDIN")" '0'
t_case 'second AI: the stand-in was really asked'
assert_contains "$(t_stub_log)" 'BIN=codex'
t_case 'second AI: the name and the line did not reach it, in its words or its answer'
assert_eq "$(cat "$STUB_LOG" "$T_TMP/op.out" | grep -c 'Zelda\|The person calls')" '0'
t_case 'second AI: its working files in the brain do not carry the name either'
assert_eq "$(grep -rl 'Zelda\|The person calls' "$BR/handoff" 2>/dev/null | wc -l | tr -d ' ')" '0'
t_case 'second AI: nothing in lib/opinion.sh or the second AI path builds a brief'
assert_eq "$(grep -c 'brief_render\|name_block_load\|NAME_LINE' "$SOA_ROOT/lib/opinion.sh")" '0'

t_finish
