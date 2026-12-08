#!/usr/bin/env bash
# README facts rebuilt from the code: the setup steps, the menus, the tone
# switches, the tidy-up numbers and the message timings. Each README check
# comes with a "drift" case that shows the check fails when the README (or the
# code's answer) is changed to disagree. Reads the repository only.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"
t_sandbox
export LC_ALL=C.UTF-8
export SOA_PROVIDERS_DIR="$SOA_ROOT/providers"
unset SOA_EXTRA_LIB SOA_MSG_WAIT_INTERVAL_MS SOA_MSG_WAIT_TOTAL_MS SCRATCH_CAP_GB SOA_SCRATCH_BIG_KB
t_load

README="$SOA_ROOT/README.md"
text="$(cat "$README")"

# ---- small tools ---------------------------------------------------------------

# section TEXT HEADING: the lines under "## HEADING" up to the next "## ".
section() { awk -v h="## $2" '$0 == h { f = 1; next } /^## / { f = 0 } f' <<<"$1"; }

# table_rows TEXT: "key|Name" for every "| `K` | Name | ..." row.
table_rows() { sed -nE 's/^\| `(.)` \| ([^|]*[^| ]) \|.*/\1|\2/p' <<<"$1"; }

# first_cells TEXT: the first cell of every table row except the header rows.
first_cells() {
    sed -nE 's/^\| ([^|]*[^| ]) \|.*/\1/p' <<<"$1" | grep -vE '^(Switch|Key|---*)$'
}

# same_lines A B: status 0 when both hold the same lines (order ignored).
same_lines() { [ "$(sort <<<"$1")" = "$(sort <<<"$2")" ]; }

# drop_first LINES: everything but the first line.
drop_first() { tail -n +2 <<<"$1"; }

# code_rows COMMAND...: "key|label|note" for every row a menu draws, read from
# the menu's real output (a "0" is typed to close it).
code_rows() {
    local line key rest label note
    while IFS= read -r line; do
        [[ "$line" =~ ^[[:space:]]*\[(.)\][[:space:]]+(.*)$ ]] || continue
        key="${BASH_REMATCH[1]}" rest="${BASH_REMATCH[2]}"
        rest="${rest%"${rest##*[![:space:]]}"}"
        label="${rest%%  *}"
        note="${rest#"$label"}"
        note="${note#"${note%%[![:space:]]*}"}"
        printf '%s|%s|%s\n' "$key" "$label" "$note"
    done < <(printf '0' | "$@" 2>&1)
}
keys_labels() { cut -d'|' -f1,2 <<<"$1"; }

# nums_ok TEXT UNIT ALLOWED...: status 0 when every "N UNIT" in TEXT has N in ALLOWED.
nums_ok() {
    local body="$1" unit="$2" n a ok
    shift 2
    while IFS= read -r n; do
        [ -n "$n" ] || continue
        ok=1
        for a in "$@"; do [ "$n" = "$a" ] && ok=0; done
        [ "$ok" = 0 ] || return 1
    done < <(grep -oE "[0-9]+ $unit" <<<"$body" | cut -d' ' -f1)
    return 0
}

# has_all TEXT PHRASE...: status 0 when every phrase is in TEXT.
has_all() {
    local body="$1" p
    shift
    for p in "$@"; do [[ "$body" == *"$p"* ]] || return 1; done
}

# plain_text TEXT: TEXT without code blocks, inline code and the words
# "Phone remote" (a screen label), for the word checks.
plain_text() {
    awk '/^```/ { f = !f; next } !f' <<<"$1" | sed -E 's/`[^`]*`//g; s/Phone remote//g'
}
bad_words='scratch|workspace|pushed|push|remote|repo|repos|repository|CLI|auth|stdin|standard input'
words_clean() { ! plain_text "$1" | grep -qiE "\\b($bad_words)\\b"; }
no_em_dash() { [[ "$1" != *$'\xe2\x80\x94'* ]]; }

# ---- 1. the setup steps -----------------------------------------------------------

numwords=(zero one two three four five six seven eight nine ten)
cap_word() { local w="${numwords[$1]}"; printf '%s%s' "$(tr '[:lower:]' '[:upper:]' <<<"${w:0:1}")" "${w:1}"; }
step_labels="$(printf '%s\n' "${SOA_WIZARD_STEPS[@]}" | cut -d'|' -f2)"
step_count="${#SOA_WIZARD_STEPS[@]}"
first_time="$(section "$text" 'The first time you open it')"

# steps_ok TEXT COUNT LABELS: the count in words, "Step 1 of N", and the list match.
steps_ok() {
    local body="$1" n="$2" labels="$3" listed
    has_all "$body" "$(cap_word "$n") short steps" "\`Step 1 of $n\`" || return 1
    listed="$(sed -nE 's/^[0-9]+\. \*\*(.*)\.\*\* .*/\1/p' <<<"$body")"
    [ "$listed" = "$labels" ]
}
t_case 'README: the setup step count and list match SOA_WIZARD_STEPS'
steps_ok "$first_time" "$step_count" "$step_labels" && t_ok || t_bad "README does not list: $(tr '\n' ',' <<<"$step_labels")"
t_case 'README drift: a wrong step count is caught'
! steps_ok "$first_time" $((step_count + 1)) "$step_labels" && t_ok || t_bad 'not caught'
t_case 'README drift: a missing or renamed step is caught'
! steps_ok "${first_time//\*\*Your name.\*\*/**Your nickname.**}" "$step_count" "$step_labels" && t_ok || t_bad 'not caught'
t_case 'README drift: a step added in the code is caught'
! steps_ok "$first_time" "$step_count" "$step_labels"$'\n''A new step' && t_ok || t_bad 'not caught'
t_case 'README: does not claim that every setup step can be skipped'
assert_not_contains "$first_time" 'Each one can be skipped'
t_case 'README: states the real controls of each step (read from the step code)'
ok=1
grep -q 'return "\$SOA_BACK"' "$SOA_ROOT/lib/talk-ui.sh" || ok=0   # 0 on the tone step goes back
grep -q "'2|Not now|" "$SOA_ROOT/lib/setup-github.sh" || ok=0          # GitHub and brain: Not now
grep -q "'3|Not now|" "$SOA_ROOT/lib/setup-github.sh" || ok=0
grep -q 'Esc = back' "$SOA_ROOT/lib/ui-input.sh" || ok=0
has_all "$first_time" 'Esc skips it' '`Not now`' 'Enter saves what is shown and carries on' 'It has no skip choice' 'press `0` to say not now' 'Enter says yes' || ok=0
[ "$ok" = 1 ] && t_ok || t_bad 'README controls and code differ'
claims_all_skippable() { [[ "$1" == *'Each one can be skipped'* || "$1" == *'Every step can be skipped'* ]]; }
t_case 'README drift: a README that says every step can be skipped is caught'
claims_all_skippable "${first_time/Most can be skipped/Each one can be skipped}" && ! claims_all_skippable "$first_time" && t_ok || t_bad 'not caught'
t_case 'README says "five" nowhere about the setup'
assert_not_contains "$first_time" 'Five short'

# ---- 2. the menus ------------------------------------------------------------------

main_code="$(code_rows menu_show)"
settings_code="$(code_rows settings_menu)"
menu_section="$(section "$text" 'What each menu item does')"
main_part="${menu_section%%\*\*Settings\*\**}"
settings_part="${menu_section#*\*\*Settings\*\*}"
main_readme="$(table_rows "$main_part")"
settings_readme="$(table_rows "$settings_part")"

t_case 'menus: the code really drew a main menu and a Settings menu'
[ "$(wc -l <<<"$main_code")" -ge 8 ] && [ "$(wc -l <<<"$settings_code")" -ge 12 ] && t_ok || t_bad 'menu not read'
t_case 'README: every main menu row has the same key and label as the code, and no other rows'
same_lines "$main_readme" "$(keys_labels "$main_code")" && t_ok || t_bad "README: [$(tr '\n' ',' <<<"$main_readme")] code: [$(keys_labels "$main_code" | tr '\n' ',')]"
t_case 'README drift: a missing main menu row is caught'
! same_lines "$(drop_first "$main_readme")" "$(keys_labels "$main_code")" && t_ok || t_bad 'not caught'
t_case 'README drift: a row that does not exist is caught'
! same_lines "$main_readme"$'\n''7|Teleport' "$(keys_labels "$main_code")" && t_ok || t_bad 'not caught'
t_case 'README: every Settings row has the same key and label as the code, and no other rows'
same_lines "$settings_readme" "$(keys_labels "$settings_code")" && t_ok || t_bad "README: [$(tr '\n' ',' <<<"$settings_readme")] code: [$(keys_labels "$settings_code" | tr '\n' ',')]"
t_case 'README drift: a changed Settings label is caught'
! same_lines "${settings_readme//Tidy up/Clean up}" "$(keys_labels "$settings_code")" && t_ok || t_bad 'not caught'
t_case 'README drift: a Settings row added in the code is caught'
! same_lines "$settings_readme" "$(keys_labels "$settings_code")"$'\n''X|New row' && t_ok || t_bad 'not caught'

# The mock-up near the top shows every main menu row with its note.
mockup="$(grep -E '^  ║' "$README")"
mock_ok() {
    local rows="$1" body="$2" key label note
    while IFS='|' read -r key label note; do
        [ -n "$key" ] || continue
        grep -F "[$key]  $label" <<<"$body" | grep -qF -- "$note" || return 1
    done <<<"$rows"
}
t_case 'README: the mock-up shows every main menu row with its note'
mock_ok "$main_code" "$mockup" && t_ok || t_bad 'a row is missing from the mock-up'
t_case 'README drift: a mock-up without the Helpers row is caught'
! mock_ok "$main_code" "$(grep -v 'Helpers' <<<"$mockup")" && t_ok || t_bad 'not caught'

# The Helpers menu has its own table.
helpers_src="$(sed -n "/ui_menu 'Helpers'/,/return 0/p" "$SOA_ROOT/lib/helpers-menu.sh" | grep -oE "'[0-9]\|[^|']*\|" | tr -d "'" | sed -E 's/\|$//')"
helpers_readme="$(table_rows "$(section "$text" 'Helpers and messages')")"
t_case 'README: every Helpers menu row matches the code, and no other rows'
[ "$(wc -l <<<"$helpers_src")" -ge 5 ] && same_lines "$helpers_readme" "$helpers_src" && t_ok || t_bad "README: [$(tr '\n' ',' <<<"$helpers_readme")] code: [$(tr '\n' ',' <<<"$helpers_src")]"
t_case 'README drift: a Helpers row with another name is caught'
! same_lines "${helpers_readme//Messages/Mail}" "$helpers_src" && t_ok || t_bad 'not caught'

# ---- 3. how your AI talks ---------------------------------------------------------

talk_section="$(section "$text" 'How your AI talks')"
talk_code=''
for row in "${SOA_TALK_SWITCHES[@]}"; do talk_code+="${row#*|}"$'\n'; done
talk_labels="$(cut -d'|' -f1 <<<"${talk_code%$'\n'}")"
talk_readme="$(first_cells "$talk_section" | grep -vE '^`')"
t_case 'README: the tone switch labels are exactly the shipped ones'
same_lines "$talk_readme" "$talk_labels" && t_ok || t_bad "README: [$(tr '\n' ',' <<<"$talk_readme")] code: [$(tr '\n' ',' <<<"$talk_labels")]"
t_case 'README drift: a renamed tone switch is caught'
! same_lines "${talk_readme//Keep it short/Be brief}" "$talk_labels" && t_ok || t_bad 'not caught'
t_case 'README drift: an extra tone switch is caught'
! same_lines "$talk_readme"$'\n''Be funny' "$talk_labels" && t_ok || t_bad 'not caught'
t_case 'README: each tone switch is followed by the screen note for it'
bad=''
while IFS='|' read -r id label note; do
    grep -qF "| $label | $note |" <<<"$talk_section" || bad+=" $label"
done < <(printf '%s\n' "${SOA_TALK_SWITCHES[@]}")
[ -z "$bad" ] && t_ok || t_bad "notes differ:$bad"
# opposites_in SECTION_TEXT: every pair listed under "Some switches are opposites".
opposites_in() {
    awk '/^Some switches are opposites/ { f = 1; next } f && /^- / { sub(/^- /, ""); print; next } f && NF { f = 0 }' <<<"$1"
}
opp_code=''
for pair in "${SOA_TALK_OPPOSITES[@]}"; do
    opp_code+="$(talk_label "${pair%%|*}") and $(talk_label "${pair##*|}")"$'\n'
done
opp_code="${opp_code%$'\n'}"
t_case 'README: the opposite pairs it lists are exactly the code pairs'
[ -n "$(opposites_in "$talk_section")" ] && same_lines "$(opposites_in "$talk_section")" "$opp_code" && t_ok || t_bad "README: [$(opposites_in "$talk_section")] code: [$opp_code]"
t_case 'README drift: a false pair added to the section is caught'
mut="${talk_section/- Extra detail and Keep it short/- Extra detail and Keep it short
- Keep it short and Teach me as I go}"
! same_lines "$(opposites_in "$mut")" "$opp_code" && t_ok || t_bad 'not caught'
t_case 'README drift: a missing pair in the section is caught'
mut="${talk_section/- Extra detail and Keep it short/}"
! same_lines "$(opposites_in "$mut")" "$opp_code" && t_ok || t_bad 'not caught'
t_case 'README: says "In my own words", the length limit, and the next new chat rule'
has_all "$talk_section" 'In my own words' "up to $SOA_TALK_NOTE_MAX characters" 'A change shows from your next new chat' && t_ok || t_bad 'missing'
t_case 'README drift: a different note length is caught'
! has_all "$talk_section" "up to $((SOA_TALK_NOTE_MAX + 1)) characters" && t_ok || t_bad 'not caught'

# ---- 4. keeping the computer tidy: the numbers -----------------------------------

tidy_section="$(section "$text" 'Keeping your computer tidy')"
gb() { printf '%s' $(($1 / 1048576)); }
low_gb="$(gb "$SPACE_LOW_KB")"
cap_gb="$(gb "$(space_cap_kb)")"
old_big_gb="$(gb "$SPACE_OLD_BIG_KB")"
big_kb="$(grep -oE 'SOA_SCRATCH_BIG_KB:-[0-9]+' "$SOA_ROOT/lib/scratch.sh" | head -1 | cut -d- -f2)"
big_gb="$(gb "${big_kb:-0}")"
tmp_days="$(grep -oE -- '-mtime \+[0-9]+' "$SOA_ROOT/lib/tidy.sh" | head -1 | tr -dc '0-9')"

# tidy_ok TEXT LOW_GB LOW_PCT CAP_GB OLD_BIG_GB OLD_DAYS BIG_GB TMP_DAYS
tidy_ok() {
    local body="$1" low="$2" pct="$3" cap="$4" oldbig="$5" days="$6" big="$7" tmpd="$8"
    has_all "$body" "less than $low GB is free" "less than $pct percent" \
        "come to more than $cap GB" "more than $oldbig GB of them ended over $days days ago" \
        "chats that ended over $days days ago" "still over $cap GB" \
        "If it holds more than $big GB" "over $tmpd days old" || return 1
    nums_ok "$body" GB "$low" "$cap" "$oldbig" "$big" || return 1
    nums_ok "$body" percent "$pct" || return 1
    nums_ok "$body" days "$days" "$tmpd" || return 1
}
t_case 'tidy: the code constants were found'
[ "$low_gb" -gt 0 ] && [ "$cap_gb" -gt 0 ] && [ "$old_big_gb" -gt 0 ] && [ "$big_gb" -gt 0 ] && [ "$SPACE_LOW_PCT" -gt 0 ] && [ "$SPACE_OLD_DAYS" -gt 0 ] && [ -n "$tmp_days" ] && t_ok || t_bad "low=$low_gb cap=$cap_gb oldbig=$old_big_gb big=$big_gb tmp=$tmp_days"
t_case 'README: the tidy section states exactly the thresholds in the code'
tidy_ok "$tidy_section" "$low_gb" "$SPACE_LOW_PCT" "$cap_gb" "$old_big_gb" "$SPACE_OLD_DAYS" "$big_gb" "$tmp_days" && t_ok || t_bad 'a number differs'
t_case 'README drift: a changed low-space size is caught'
! tidy_ok "$tidy_section" $((low_gb + 1)) "$SPACE_LOW_PCT" "$cap_gb" "$old_big_gb" "$SPACE_OLD_DAYS" "$big_gb" "$tmp_days" && t_ok || t_bad 'not caught'
t_case 'README drift: a changed low-space percent is caught'
! tidy_ok "$tidy_section" "$low_gb" $((SPACE_LOW_PCT + 1)) "$cap_gb" "$old_big_gb" "$SPACE_OLD_DAYS" "$big_gb" "$tmp_days" && t_ok || t_bad 'not caught'
t_case 'README drift: a changed age in days is caught'
! tidy_ok "$tidy_section" "$low_gb" "$SPACE_LOW_PCT" "$cap_gb" "$old_big_gb" $((SPACE_OLD_DAYS + 1)) "$big_gb" "$tmp_days" && t_ok || t_bad 'not caught'
t_case 'README drift: a README number the code does not have is caught'
! tidy_ok "$tidy_section and also 12 GB" "$low_gb" "$SPACE_LOW_PCT" "$cap_gb" "$old_big_gb" "$SPACE_OLD_DAYS" "$big_gb" "$tmp_days" && t_ok || t_bad 'not caught'
t_case 'README: the Tidy up screen wording (row note and the three choices) is quoted from the code'
row_note="$(sed -nE "s/.*'1\|Clear old test folders\|([^']*)'.*/\1/p" "$SOA_ROOT/lib/tidy.sh")"
choices_ok="$(for c in 'Ask me first' 'Do it for me' 'Off (nothing is cleared)'; do grep -qF "label='$c'" "$SOA_ROOT/lib/tidy.sh" && printf y; done)"
[ -n "$row_note" ] && [ "$choices_ok" = yyy ] && has_all "$tidy_section" "\"$row_note\"" 'Ask me first' 'Do it for me' 'Off (nothing is cleared)' && t_ok || t_bad "note=[$row_note] choices=[$choices_ok]"
t_case 'README drift: a changed Tidy up row note is caught'
! has_all "$tidy_section" '"a week old, or never"' && t_ok || t_bad 'not caught'
# The once-a-day behaviour itself is tested in test_space.sh ("launch: asks at most
# once a day" and "asks again the next day", using SOA_NOW as the clock).
t_case 'README: says the question is asked at most once a day'
assert_contains "$tidy_section" 'at most once a day'
t_case 'README: says Off never asks, never clears a folder with files, and still removes an empty one'
has_all "$tidy_section" 'With Off it never asks and never clears a test folder that has anything in it' 'An empty one is still removed when its chat ends' && t_ok || t_bad 'missing'
t_case 'README: says what "in use" really means and does not claim more'
has_all "$tidy_section" 'no program of yours is running from inside it' 'merely has a file open' && t_ok || t_bad 'missing'
t_case 'README drift: the old claim "nothing in use is touched" is not there'
assert_not_contains "$tidy_section" 'Nothing in use is touched'

# ---- 5. helpers and messages: the timings -----------------------------------------

msg_section="$(section "$text" 'Helpers and messages')"
declare -gA MSG_OPT=()
_msg_wait_times
interval_ms="$MSG_INTERVAL_MS" total_min=$((MSG_TOTAL_MS / 60000))
interval_phrase='every '$((interval_ms / 1000))' seconds'
[ "$interval_ms" = 60000 ] && interval_phrase='once a minute'
# msg_ok TEXT INTERVAL_PHRASE TOTAL_MINUTES ARCHIVE_DAYS
msg_ok() {
    local body="$1" ip="$2" tm="$3" ad="$4"
    has_all "$body" "looks $ip" "up to $tm minutes at a time" "over $ad days old" || return 1
    nums_ok "$body" minutes "$tm" || return 1
    nums_ok "$body" days "$ad" || return 1
}
t_case 'messages: the wait and archive constants were found'
[ "$interval_ms" -gt 0 ] && [ "$total_min" -gt 0 ] && [ "$MSG_TIDY_DAYS" -gt 0 ] && t_ok || t_bad "interval=$interval_ms total=$total_min days=$MSG_TIDY_DAYS"
t_case 'README: the wait interval, the wait length and the archive age equal the code'
msg_ok "$msg_section" "$interval_phrase" "$total_min" "$MSG_TIDY_DAYS" && t_ok || t_bad "wanted: $interval_phrase, $total_min minutes, $MSG_TIDY_DAYS days"
t_case 'README drift: a different wait interval is caught'
! msg_ok "$msg_section" 'every 30 seconds' "$total_min" "$MSG_TIDY_DAYS" && t_ok || t_bad 'not caught'
t_case 'README drift: a different wait length is caught'
! msg_ok "$msg_section" "$interval_phrase" $((total_min + 1)) "$MSG_TIDY_DAYS" && t_ok || t_bad 'not caught'
t_case 'README drift: a different archive age is caught'
! msg_ok "$msg_section" "$interval_phrase" "$total_min" $((MSG_TIDY_DAYS + 1)) && t_ok || t_bad 'not caught'
# A static check of the source only: it does not run the launcher, so it cannot show that
# opening it or the other soa msg commands leave the messages alone (test_msg_cmd.sh covers the commands).
t_case 'messages (static source check): the only code outside msg-cmd.sh that calls the archive step is the Messages screen row'
callers="$(grep -rn '_msg_cmd_tidy' "$SOA_ROOT/lib" "$SOA_ROOT/bin" | grep -vc 'lib/msg-cmd.sh')"
assert_eq "$((callers))" 1
t_case 'README says the archive is run from the Messages screen or by soa msg tidy'
has_all "$msg_section" 'Tidy old messages' 'soa msg tidy' && t_ok || t_bad 'missing'

# The batch size the README states is the one in the code.
batch="$(grep -oE '\[ "\$n" -lt [0-9]+ \] \|\| break' "$SOA_ROOT/lib/msg-cmd.sh" | grep -oE '[0-9]+' | head -1)"
t_case 'README: the archive batch size equals the code'
[ -n "$batch" ] && has_all "$msg_section" "up to $batch messages each time" && t_ok || t_bad "batch=[$batch]"
t_case 'README drift: a different batch size is caught'
! has_all "$msg_section" "up to $((batch + 1)) messages each time" && t_ok || t_bad 'not caught'

# ---- 6. plain words and no em dash ----------------------------------------------

t_case 'README has no em dash'
no_em_dash "$text" && t_ok || t_bad "$(grep -n $'\xe2\x80\x94' "$README" | head -3)"
t_case 'README drift: an em dash is caught'
! no_em_dash "$text"$'\n'"a $(printf '\xe2\x80\x94') b" && t_ok || t_bad 'not caught'
t_case 'README running text avoids the banned words (scratch, workspace, push, remote, repo and so on)'
words_clean "$text" && t_ok || t_bad "$(plain_text "$text" | grep -niE "\\b($bad_words)\\b" | head -3)"
t_case 'README drift: a banned word is caught'
! words_clean "$text"$'\n''We push it to the remote.' && t_ok || t_bad 'not caught'
t_case 'README drift: a banned word inside a code block is allowed'
words_clean "$text"$'\n''```'$'\n''git push remote scratch'$'\n''```' && t_ok || t_bad 'wrongly caught'

# ---- 7. the new sections exist and are in the table of contents ------------------

for heading in 'How your AI talks' 'Keeping your computer tidy' 'Helpers and messages' 'Known limits'; do
    anchor="$(tr '[:upper:] ' '[:lower:]-' <<<"$heading")"
    t_case "README has the section and the contents link: $heading"
    [[ "$text" == *$'\n'"## $heading"$'\n'* && "$text" == *"](#$anchor)"* ]] && t_ok || t_bad 'missing'
done
t_case 'README: the contents list matches the "##" sections (before "For developers")'
toc="$(sed -nE 's/^[0-9]+\. \[(.*)\]\(#.*/\1/p' <<<"$text")"
heads="$(grep -E '^## ' <<<"$text" | sed 's/^## //' | grep -vE '^(Contents|For developers)$')"
[ "$toc" = "$heads" ] && t_ok || t_bad "contents: [$(tr '\n' ',' <<<"$toc")] sections: [$(tr '\n' ',' <<<"$heads")]"
t_case 'README: the promise about deleting is stated once'
assert_eq "$(grep -c 'only thing Son of Anton ever deletes' "$README")" 1

t_finish
