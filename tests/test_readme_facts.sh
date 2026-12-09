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
t_case 'README drift: a README with no How careful step is caught'
! steps_ok "${first_time//\*\*How careful.\*\*/**Your nickname.**}" "$step_count" "$step_labels" && t_ok || t_bad 'not caught'
t_case 'README: the step list names How careful, 8 steps'
assert_eq "$step_count-$(grep -c '^7\. \*\*How careful' <<<"$first_time")" '8-1'
t_case 'README drift: a step added in the code is caught'
! steps_ok "$first_time" "$step_count" "$step_labels"$'\n''A new step' && t_ok || t_bad 'not caught'
t_case 'README: does not claim that every setup step can be skipped'
assert_not_contains "$first_time" 'Each one can be skipped'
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

# ---- giving it your own name ----------------------------------------------------------
name_section="$(section "$text" 'Giving it your own name')"
# The Settings key of "Save my notes now", read from the real Settings rows.
save_key="$(grep -F '|Save my notes now|' <<<"$settings_code" | head -1 | cut -d'|' -f1)"
# sync_ok TEXT: the paragraph names that key and says the send asks first.
sync_ok() { has_all "$1" "(Settings, then \`$save_key\`), which asks before it sends" && [[ "$1" != *'sends without asking'* ]]; }
# name_ok TEXT MAX: the section states the real limit, the real labels, and the places.
name_ok() {
    local body="$1" max="$2"
    has_all "$body" "1 to $max characters" 'What would you like to call it?' \
        'It is called:' '`Change it`' "\`Back to $SOA_NAME_DEFAULT\`" 'puts it back' || return 1
    nums_ok "$body" characters "$max" || return 1
    # The rule for a name, as the code applies it (checked against the code below).
    has_all "$body" 'At least one letter, number or other character, such as an accented letter or an emoji' \
        'only of spaces and the punctuation and symbols on an English keyboard' || return 1
    [[ "$body" != *'At least one letter or number.'* ]] || return 1
    # Cleaning, as the code does it.
    has_all "$body" 'Extra spaces are tidied up and unseen control characters are removed' || return 1
    # Where it deliberately does not show, under its own heading.
    has_all "$body" '**Where it does not show, on purpose.**' || return 1
    [[ "$body" != *'Where it also shows'* ]] || return 1
    # How the name reaches another computer: two steps (and the key and the question are the code's).
    sync_ok "$body" || return 1
    has_all "$body" 'on this computer only to start with' 'the next time you send your brain with **Save my notes now**' \
        'the next time it downloads your brain when you open Son of Anton there' 'needs the internet' 'waits if an AI is busy' || return 1
    [[ "$body" != *'as soon as you change it'* ]] || return 1
    # Where it deliberately does not show.
    has_all "$body" 'The installer' 'the `soa` command' 'Please run the Son of Anton installer again' 'the label of the desktop shortcut' || return 1
    # Where it does show.
    has_all "$body" 'the title under your brain' 'on the opening screen' 'Your AIs are also told what you call it' 'This page calls it Son of Anton throughout' || return 1
}
t_case 'README: the name limit is the constant in lib/name.sh'
[ "$SOA_NAME_MAX" -gt 0 ] && name_ok "$name_section" "$SOA_NAME_MAX" && t_ok || t_bad 'name section differs from the code'
t_case 'README drift: a different name length is caught'
! name_ok "$name_section" $((SOA_NAME_MAX + 1)) && t_ok || t_bad 'not caught'
t_case 'name rule (behaviour): spaces and control characters are tidied as the README says'
assert_eq "$(name_clean "  Zed   Two$(printf '\001')  ")" 'Zed Two'
t_case 'name rule (behaviour): an emoji alone and an accented letter alone are accepted; only punctuation is refused'
okv=''
for n in '😀' 'é' 'Zed' '7'; do _name_clean_into "$n"; _name_why; [ -z "$NAME_WHY" ] || okv+=" refused:$n"; done
for n in '!!!' '$ +' '   '; do _name_clean_into "$n"; _name_why; [ -n "$NAME_WHY" ] || okv+=" accepted:$n"; done
[ -z "$okv" ] && t_ok || t_bad "$okv"
t_case 'README drift: "kept unchanged" for spaces and control characters is caught'
mut="${name_section/Extra spaces are tidied up and unseen control characters are removed/Extra spaces and control characters are kept unchanged}"
[ "$mut" != "$name_section" ] && ! name_ok "$mut" "$SOA_NAME_MAX" && t_ok || t_bad 'not caught'
t_case 'README drift: "Where it also shows" in place of the does-not-show heading is caught'
mut="${name_section/Where it does not show, on purpose./Where it also shows.}"
[ "$mut" != "$name_section" ] && ! name_ok "$mut" "$SOA_NAME_MAX" && t_ok || t_bad 'not caught'
t_case 'README drift: the old "at least one letter or number" rule is caught'
mut="${name_section/At least one letter, number or other character, such as an accented letter or an emoji./At least one letter or number.}"
[ "$mut" != "$name_section" ] && ! name_ok "$mut" "$SOA_NAME_MAX" && t_ok || t_bad 'not caught'
t_case 'README drift: "follows you as soon as you change it" is caught'
mut="${name_section/It goes online the next time you send your brain/It follows you as soon as you change it. It goes online the next time you send your brain}"
mut="${mut/the next time you send your brain with **Save my notes now**/as soon as you change it}"
[ "$mut" != "$name_section" ] && ! name_ok "$mut" "$SOA_NAME_MAX" && t_ok || t_bad 'not caught'
t_case 'README: the tone section tells the same two-step story as the name section'
has_all "$(section "$text" 'How your AI talks')" 'on this computer only to start with' 'the next time you send your brain with **Save my notes now**' 'the next time it downloads your brain' && t_ok || t_bad 'differs'
t_case 'README drift: a name section that omits the shortcut or the installer messages is caught'
mut="${name_section/, and the label of the desktop shortcut/}"
[ "$mut" != "$name_section" ] && ! name_ok "$mut" "$SOA_NAME_MAX" && t_ok || t_bad 'not caught'
mut="${name_section/Please run the Son of Anton installer again/some message}"
[ "$mut" != "$name_section" ] && ! name_ok "$mut" "$SOA_NAME_MAX" && t_ok || t_bad 'not caught'
t_case 'name: the "run the installer again" messages in the code keep the original name'
grep -rqF 'Son of Anton installer again' "$SOA_ROOT/lib" "$SOA_ROOT/bin" && t_ok || t_bad 'code differs'
t_case 'name: the Settings row, the screen text and the wizard label are the ones the README quotes'
grep -q "'N|Name|what you call it'" "$SOA_ROOT/lib/setup.sh" && grep -q "What I am called" "$SOA_ROOT/lib/name.sh" && grep -q "What to call it" "$SOA_ROOT/lib/setup.sh" && t_ok || t_bad 'code differs'
t_case 'README: Known limits says the desktop shortcut does not take the name'
assert_contains "$(section "$text" 'Known limits')" 'The desktop shortcut** does not take your own name'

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

# ---- the setup controls, driven for real -------------------------------------------
# Each README control is typed into the real step function and the result the
# README claims is checked: 0 = carried on, 10 = went back, 1 = skipped.
ui_init
unset SOA_PROVIDERS_DIR; export SOA_PROVIDERS_DIR="$SOA_ROOT/providers"
BR="$HOME/Work/brain"
new_brain() {
    rm -rf "$BR"; mkdir -p "$BR"
    git init -q -b main "$BR"
    printf 'A=1\n' >"$BR/brain.conf"
    git -C "$BR" add -A && git -C "$BR" commit -q -m first
    config_set BRAIN_DIR "$BR"
}
# drive FUNCTION KEYS: run it with typed input; sets DRIVE_RC.
drive() { local fn="$1" keys="$2"; printf '%b' "$keys" | "$fn" >/dev/null 2>&1; DRIVE_RC=$?; }
# drive_here: the same, but in this shell so its side effects (config, git) show.
drive_here() { local fn="$1" keys="$2"; "$fn" >/dev/null 2>&1 < <(printf '%b' "$keys"); DRIVE_RC=$?; }

t_case 'setup controls: Your name: Enter takes the name shown and carries on'
rm -f "$GIT_CONFIG_GLOBAL"; : >"$GIT_CONFIG_GLOBAL"
drive_here setup_git_name_step '\n\n'
[ "$DRIVE_RC" = 0 ] && [ -n "$(git config --global user.name)" ] && t_ok || t_bad "rc=$DRIVE_RC name=[$(git config --global user.name)]"
t_case 'setup controls: Your name: Esc skips it and saves no name'
: >"$GIT_CONFIG_GLOBAL"
drive_here setup_git_name_step '\033'
[ "$DRIVE_RC" = 1 ] && [ -z "$(git config --global user.name)" ] && t_ok || t_bad "rc=$DRIVE_RC"

t_case 'setup controls: GitHub: Not now skips the step'
drive setup_github_step '2'; assert_rc "$DRIVE_RC" 1
t_case 'setup controls: GitHub: 0 goes back to the previous step'
drive setup_github_step '0'; assert_rc "$DRIVE_RC" 10

t_case 'setup controls: Your brain: 0 goes back to the previous step'
drive brain_link_step '0'; assert_rc "$DRIVE_RC" 10
t_case 'setup controls: Your brain: Not now carries on and makes a brain on this computer'
config_set PROJECTS_HOME "$HOME/Work/projects"
drive_here brain_link_step '3'
[ "$DRIVE_RC" = 0 ] && [ -d "$HOME/Work/projects/brain/.git" ] && t_ok || t_bad "rc=$DRIVE_RC"

new_brain
t_case 'setup controls: What to call it: Enter keeps the name shown (written as an empty NAME=) and carries on'
drive_here name_setup_step '\n'
[ "$DRIVE_RC" = 0 ] && grep -qx 'NAME=' "$BR/brain.conf" && t_ok || t_bad "rc=$DRIVE_RC conf=$(cat "$BR/brain.conf")"
new_brain
t_case 'setup controls: What to call it: Esc goes back to the previous step and saves nothing'
drive_here name_setup_step '\033'
[ "$DRIVE_RC" = 10 ] && ! grep -q '^NAME=' "$BR/brain.conf" && t_ok || t_bad "rc=$DRIVE_RC"
new_brain
t_case 'setup controls: What to call it: any other text becomes the name'
drive_here name_setup_step 'Robo\n'
[ "$DRIVE_RC" = 0 ] && grep -qx 'NAME=Robo' "$BR/brain.conf" && t_ok || t_bad "rc=$DRIVE_RC conf=$(cat "$BR/brain.conf")"
new_brain
t_case 'setup controls: What to call it: a name that breaks a rule is refused and asked again'
drive_here name_setup_step '!!!\nRobo\n'
[ "$DRIVE_RC" = 0 ] && grep -qx 'NAME=Robo' "$BR/brain.conf" && t_ok || t_bad "rc=$DRIVE_RC conf=$(cat "$BR/brain.conf")"
new_brain
t_case 'setup controls: How your AI talks: Enter saves what is shown (Plain English) and carries on'
drive_here talk_setup_step '\n'
[ "$DRIVE_RC" = 0 ] && grep -qx 'TALK=plain' "$BR/brain.conf" && t_ok || t_bad "rc=$DRIVE_RC conf=$(cat "$BR/brain.conf")"
new_brain
t_case 'setup controls: How your AI talks: 0 goes back to the previous step and saves nothing'
drive_here talk_setup_step '0'
[ "$DRIVE_RC" = 10 ] && ! grep -q '^TALK=' "$BR/brain.conf" && t_ok || t_bad "rc=$DRIVE_RC"
t_case 'setup controls: How your AI talks: it waits (skips by itself) when there is no brain yet'
config_set BRAIN_DIR "$T_TMP/no-brain-here"
drive talk_setup_step '\n'; assert_rc "$DRIVE_RC" 1
config_set BRAIN_DIR "$BR"

t_case 'setup controls: Your first AI: 0 says not now (skipped)'
t_only_stubs none-wanted
drive setup_wizard_ai_step '0'; assert_rc "$DRIVE_RC" 1

t_case 'setup controls: How careful: Enter keeps Ask first and carries on'
config_set CAREFUL go
drive_here careful_setup_step '\n'
assert_eq "$DRIVE_RC-$(config_get CAREFUL)" '0-ask'
t_case 'setup controls: How careful: Just go, then not saying yes, keeps Ask first'
config_set CAREFUL ask
drive_here careful_setup_step '2n'
assert_eq "$DRIVE_RC-$(config_get CAREFUL)" '0-ask'
t_case 'setup controls: How careful: Just go and a yes saves Just go'
drive_here careful_setup_step '2y'
assert_eq "$DRIVE_RC-$(config_get CAREFUL)" '0-go'
config_set CAREFUL ask
t_case 'setup controls: How careful: Esc goes back to the previous step'
drive_here careful_setup_step '\033'
assert_eq "$DRIVE_RC-$(config_get CAREFUL)" '10-ask'

t_case 'setup controls: A shortcut: Enter says yes and makes it'
printf '#!/bin/sh\nexit 0\n' | t_stub xterm
# shellcheck disable=SC2031
export SOA_PLATFORM=linux SOA_TERMINAL_LIST=xterm
drive_here setup_shortcut_step '\n'
[ "$DRIVE_RC" = 0 ] && [ -f "$XDG_DATA_HOME/applications/son-of-anton.desktop" ] && t_ok || t_bad "rc=$DRIVE_RC"
t_case 'setup controls: A shortcut: n says no, skips, and makes nothing'
rm -f "$XDG_DATA_HOME/applications/son-of-anton.desktop"
drive_here setup_shortcut_step 'n\n'
[ "$DRIVE_RC" = 1 ] && [ ! -e "$XDG_DATA_HOME/applications/son-of-anton.desktop" ] && t_ok || t_bad "rc=$DRIVE_RC"
unset SOA_PLATFORM SOA_TERMINAL_LIST

# One validator for the controls wording (each README sentence the driven checks above back).
controls_ok() {
    has_all "$1" 'Esc skips it' '`Not now` to skip it' 'Enter saves what is shown and carries on' 'It has no skip choice' \
        'press `0` to say not now' 'Enter says yes, `n` says no' \
        '`Not now` keeps your notes on this computer only' 'It still makes a brain here' \
        'Enter keeps the name shown. Esc goes back to the previous step. Any other text becomes the name' \
        'Enter keeps `Ask first`, the safe choice. Choose `Just go` and it warns you and asks for a yes. Anything but yes leaves it on `Ask first`. Esc goes back to the previous step.'
}
t_case 'setup controls (README wording, one validator): the real README passes'
controls_ok "$first_time" && t_ok || t_bad 'README wording differs'
t_case 'README drift: "Not now skips creating a brain" instead of the real behaviour is caught'
mut="${first_time/\`Not now\` keeps your notes on this computer only. It still makes a brain here, so the next steps can work./\`Not now\` skips creating a brain.}"
[ "$mut" != "$first_time" ] && ! controls_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: a changed How careful sentence is caught'
mut="${first_time/Anything but yes leaves it on \`Ask first\`/Anything leaves it on \`Just go\`}"
[ "$mut" != "$first_time" ] && ! controls_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: a changed Enter-on-the-tone-step sentence is caught'
mut="${first_time/Enter saves what is shown and carries on/Enter goes back}"
[ "$mut" != "$first_time" ] && ! controls_ok "$mut" && t_ok || t_bad 'not caught'

# ---- Careful mode: where "Just go" can be chosen ------------------------------------
careful_sec="$(section "$text" 'Careful mode, honestly')"
careful_where_ok() {
    has_all "$1" 'choosing it and saying yes to the warning, either in the setup step or later in **Settings, Careful mode**' &&
        [[ "$1" != *'only get this by choosing it in **Settings, Careful mode**'* ]]
}
t_case 'README: Just go is said to be chosen in setup or in Settings, after a yes'
careful_where_ok "$careful_sec" && t_ok || t_bad 'README wording differs'
t_case 'README drift: "only in Settings" is caught'
mut="${careful_sec/choosing it and saying yes to the warning, either in the setup step or later in \*\*Settings, Careful mode\*\*/choosing it in **Settings, Careful mode**}"
[ "$mut" != "$careful_sec" ] && ! careful_where_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README: the setup step really offers Just go (the claim is true)'
drive_here careful_setup_step '2y'
assert_eq "$(config_get CAREFUL)" go
config_set CAREFUL ask

# ---- what each menu item asks: observed by running the real menu functions ----------
# The choose_* questions, pick lists and confirmations are replaced by recorders
# (in a subshell), so the real chat_new, chat_carry_on, chat_older, projects_menu
# and pair_menu run and the ORDER of the questions they ask is what is compared.
t_sandbox
unset SOA_EXTRA_LIB
export SOA_PROVIDERS_DIR="$SOA_ROOT/providers"
mkdir -p "$HOME/Work/brain" "$(state_dir)"
config_set BRAIN_DIR "$HOME/Work/brain"
observe() {   # FUNCTION [ARGS]: prints the tokens in the order they were asked
    (
        OBS=''
        choose_ai() { case "$1" in second_opinion) OBS+=' ai2' ;; *) OBS+=' ai' ;; esac; case "$1" in second_opinion) SOA_AI=codex ;; *) SOA_AI=claude ;; esac; return 0; }
        choose_model() { OBS+=" model@$1"; SOA_MODEL=''; return 0; }
        careful_ok() { return 0; }
        ui_pick() { case "$1" in 'Which chat?') OBS+=' chat' ;; *) OBS+=" pick:$1" ;; esac; UI_CHOICE=1; return 0; }
        ui_confirm() { case "$1" in 'Open it?'|Open\ the\ most*) OBS+=' confirm' ;; *) OBS+=' other-confirm' ;; esac; return 0; }
        _ai_ready() { return 0; }
        _chat_go() { OBS+=' start'; }
        _project_chat_go() { OBS+=' start'; }
        _projects_root() { return 0; }
        _projects_list() { if [ "${OBS_NONE:-}" = 1 ]; then PROJ_SLUGS=(); else PROJ_SLUGS=(site); fi; }
        _project_pick() { OBS+=' project'; PROJ_SLUG="${OBS_SLUG-site}"; PROJ_EXTRA=''; return 0; }
        _project_locate() { PROJ_DIR="$HOME/Work/site"; return 0; }
        project_brief() { printf 'brief'; }
        pair_brief() { printf 'brief'; }
        pair_notes() { :; }
        _pair_second_available() { return 0; }
        _orig_provider_call="$(declare -f provider_call)"
        eval "${_orig_provider_call/provider_call/_real_provider_call}"
        provider_call() { if [ "$2" = list_chats ]; then printf 'id1\t1\ttitle\n'; else _real_provider_call "$@"; fi; }
        "$@" >/dev/null 2>&1 </dev/null
        printf '%s' "${OBS# }"
    )
}
rm -f "$(state_dir)/history.tsv"
obs_new="$(observe chat_new)"
obs_carry_none="$(observe chat_carry_on)"
history_add "$(date +%s)" claude '' solo 'chat-id-1' '' >/dev/null
obs_carry="$(observe chat_carry_on)"
obs_older="$(observe chat_older)"
obs_project="$(observe projects_menu)"
obs_pair="$(OBS_SLUG='' observe pair_menu)"
obs_pair_none="$(OBS_NONE=1 observe pair_menu)"
t_case 'menu items observed: New chat asks the AI, then the model, then starts'
assert_eq "$obs_new" 'ai model@claude start'
t_case 'menu items observed: Carry on with a recorded last chat asks no AI and no model, only "Open it?"'
assert_eq "$obs_carry" 'confirm start'
t_case 'menu items observed: Carry on with no record asks which AI first'
assert_eq "$obs_carry_none" 'ai confirm start'
t_case 'menu items observed: Older chats asks the AI, then which chat, and never a model'
assert_eq "$obs_older" 'ai chat start'
t_case 'menu items observed: Work on a project asks the project, then the AI, then the model'
assert_eq "$obs_project" 'project ai model@claude start'
t_case 'menu items observed: Pair up asks both AIs, then the project, then the model'
assert_eq "$obs_pair" 'ai ai2 project model@claude other-confirm start'
t_case 'menu items observed: Pair up asks the model of the MAIN AI (the first one chosen), not the second'
[[ "$obs_pair" == *'model@claude'* && "$obs_pair" != *'model@codex'* ]] && t_ok || t_bad "$obs_pair"
t_case 'menu items observed: Pair up with no projects does not ask which project'
assert_eq "$obs_pair_none" 'ai ai2 model@claude other-confirm start'

# One validator ties each README line (items 1 to 6) to what was observed.
asks_ok() {   # README_TEXT
    local body="$1" n line obs words re tok
    local -a items=("$obs_new" "$obs_carry" "$obs_older" "$obs_project" "$obs_pair" '')
    for n in 1 2 3 4 5 6; do
        line="$(grep -E "^- \*\*$n " <<<"$body" | head -1)"
        [ -n "$line" ] || return 1
        obs="${items[n - 1]}"
        line="${line#*:** }"   # the words after the item's name, so the name cannot match
        [ "$n" = 6 ] && { [[ "$line" == *'(#helpers-and-messages)'* ]] || return 1; continue; }
        re=''
        for tok in $obs; do
            case "$tok" in
                ai) words='AI' ;; ai2) words='second AI' ;; project) words='project' ;;
                chat) words='which chat' ;; model@*) words='model' ;; *) continue ;;
            esac
            re+="${re:+.*}$words"
        done
        [ -z "$re" ] || [[ "$line" =~ $re ]] || return 1
        if [ "$n" = 5 ]; then
            # Whose model: the observed model question is for the first AI chosen.
            [[ "$obs" == *'model@claude'* && "$obs" != *'model@codex'* ]] && { [[ "$line" == *'the model for the main one'* ]] || return 1; }
            # The project question appears only when there are projects.
            [[ "$obs" == *project* && "$obs_pair_none" != *project* ]] && { [[ "$line" == *'if you have projects'* && "$line" != *'no projects'* ]] || return 1; }
        fi
        # What was never asked must be said never to be asked.
        case " $obs " in
            *' model@'*) ;;
            *' ai '*) [[ "$line" == *'does not ask for a model'* ]] || return 1 ;;
            *) [[ "$line" == *neither* && "$line" == *'Open it?'* ]] || return 1
               [[ "$line" == *"no record of a last chat does it ask which AI"* && "$obs_carry_none" == 'ai confirm start' ]] || return 1 ;;
        esac
    done
}
menu_part="$(section "$text" 'What each menu item does')"
t_case 'README: every menu item line matches the observed order of questions'
asks_ok "$menu_part" && t_ok || t_bad 'a README line differs from what the code asks'
t_case 'README drift: item 1 listing the model before the AI is caught'
mut="${menu_part/which AI (skipped if only one can do it), then which model (skipped if the AI offers only one)/which model, then which AI}"
[ "$mut" != "$menu_part" ] && ! asks_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: item 2 saying it asks which AI and model is caught'
mut="${menu_part/neither. It names/which AI and which model. It names}"
[ "$mut" != "$menu_part" ] && ! asks_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: item 3 saying it asks for a model is caught'
mut="${menu_part/It does not ask for a model./Then which model.}"
[ "$mut" != "$menu_part" ] && ! asks_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: item 4 asking the AI before the project is caught'
mut="${menu_part/which project, then which AI and model/which AI and model, then which project}"
[ "$mut" != "$menu_part" ] && ! asks_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: item 5 leaving out the project question is caught'
mut="${menu_part/(if you have projects) which project or none, /}"
[ "$mut" != "$menu_part" ] && ! asks_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: item 5 saying the model is for the second one is caught'
mut="${menu_part/the model for the main one/the model for the second one}"
[ "$mut" != "$menu_part" ] && ! asks_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: item 5 saying the project question comes even with no projects is caught'
mut="${menu_part/(if you have projects)/(even if you have no projects)}"
[ "$mut" != "$menu_part" ] && ! asks_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: item 6 without its link is caught'
mut="${menu_part//(#helpers-and-messages)/(#nowhere)}"
[ "$mut" != "$menu_part" ] && ! asks_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: dropping the Carry on "no record" sentence is caught'
mut="${menu_part/Only if there is no record of a last chat does it ask which AI./}"
[ "$mut" != "$menu_part" ] && ! asks_ok "$mut" && t_ok || t_bad 'not caught'

# ---- the download check: the end marker --------------------------------------------
t_case 'installer: the last line of install.sh passes the end marker to main, and main refuses without it'
marker="$(sed -nE "s/^END_MARK='(.*)'$/\1/p" "$SOA_ROOT/install.sh")"
last="$(tail -n 1 "$SOA_ROOT/install.sh")"
[ -n "$marker" ] && [ "$last" = 'main "$@" "$END_MARK"' ] && grep -q 'check_complete "\$@"' "$SOA_ROOT/install.sh" && t_ok || t_bad "marker=[$marker] last=[$last]"
snap_home() { find "$HOME" -printf '%p %T@ %s\n' 2>/dev/null | sort; }
t_case 'installer: (a) the marker removed but the call kept refuses with "looks cut off" and changes nothing'
sed '$ s/ "\$END_MARK"//' "$SOA_ROOT/install.sh" >"$T_TMP/cut-a.sh"
before="$(snap_home)"
out="$(bash "$T_TMP/cut-a.sh" --yes 2>&1)"; rc=$?
[ "$rc" = 1 ] && [[ "$out" == *'looks cut off'* ]] && [ "$(snap_home)" = "$before" ] && t_ok || t_bad "rc=$rc [$out]"
t_case 'installer: (b) the whole last line removed exits without a word and changes nothing'
head -n -1 "$SOA_ROOT/install.sh" >"$T_TMP/cut-b.sh"
before="$(snap_home)"
out="$(bash "$T_TMP/cut-b.sh" --yes 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && [ "$(snap_home)" = "$before" ] && t_ok || t_bad "rc=$rc [$out]"
t_case 'installer: the intact install.sh does not say it looks cut off (so the check above is not a false alarm)'
out="$(bash "$SOA_ROOT/install.sh" --help 2>&1)"
assert_not_contains "$out" 'looks cut off'
t_case 'installer: the Windows setup refuses an install.sh that does not end with the marker'
grep -q "EndsWith('\"\$END_MARK\"')" "$SOA_ROOT/install-windows.ps1" && grep -q 'looks cut off' "$SOA_ROOT/install-windows.ps1" && t_ok || t_bad 'check not found'
# One validator for what the README says about the downloads.
download_ok() {
    local body="$1"
    has_all "$body" 'checks the download before it runs anything' 'never half-installs Son of Anton' \
        'or it says the file looks cut off, run the line again' \
        'It downloads the setup and checks it before running it' 'you see `Setup could not start` and nothing is changed' || return 1
    ! grep -qiE '(checks?|checked|makes sure|confirms?)[^.]{0,40}\b(complete|completeness|whole)\b|arrived whole' <<<"$body"
}
t_case 'README: what it says about the downloads is accurate (one validator)'
download_ok "$text" && t_ok || t_bad 'README download wording differs'
t_case 'README drift: the Linux line claiming completeness is caught'
mut="${text/checks the download before it runs anything/checks it is complete before it runs it}"
[ "$mut" != "$text" ] && ! download_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: the Windows line claiming completeness is caught'
mut="${text/It downloads the setup and checks it before running it./It downloads the setup and checks the file is complete before it runs it.}"
[ "$mut" != "$text" ] && ! download_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: promising the installer always stops and says so is caught'
mut="${text/or it says the file looks cut off, run the line again/it always stops and tells you}"
[ "$mut" != "$text" ] && ! download_ok "$mut" && t_ok || t_bad 'not caught'
t_case 'README drift: "checked for completeness" anywhere is caught'
! download_ok "$text"$'\n''The download is checked for completeness.' && t_ok || t_bad 'not caught'
t_case 'README drift: "checks the download is complete" anywhere is caught'
! download_ok "$text"$'\n''It also checks the download is complete.' && ! download_ok "$text"$'\n''It makes sure the download is complete.' && t_ok || t_bad 'not caught'

# The shortcut label is the brain's name, not the assistant's: run the real step.
shortcut_label_check() {   # prints the Name= line of the shortcut the real step makes
    local desk="$XDG_DATA_HOME/applications/son-of-anton.desktop"
    rm -f "$desk"
    printf '#!/bin/sh\nexit 0\n' | t_stub xterm
    # shellcheck disable=SC2030
    ( export SOA_PLATFORM=linux SOA_TERMINAL_LIST=xterm
      if [ -n "${1:-}" ]; then
          sed 's/name="\$(brain_name)"/name="$(soa_name)"/' "$SOA_ROOT/lib/setup-shortcut.sh" >"$T_TMP/shortcut-copy.sh"
          # shellcheck source=/dev/null
          source "$T_TMP/shortcut-copy.sh"
      fi
      printf '\n' | setup_shortcut_step >/dev/null 2>&1 )
    grep -m1 '^Name=' "$desk" 2>/dev/null
}
label_ok() { [[ "$1" == *Alpha* && "$1" != *Zed* ]]; }
new_brain
printf 'NAME=Zed\n' >>"$BR/brain.conf"
config_set BRAIN_NAME Alpha
name_load
t_case 'name: the test set-up really has a brain called Alpha and an assistant called Zed'
assert_eq "$(soa_name)-$(config_get BRAIN_NAME)" 'Zed-Alpha'
t_case 'name: the real shortcut step labels the shortcut with the brain name (Alpha), not the assistant (Zed)'
label="$(shortcut_label_check)"
label_ok "$label" && t_ok || t_bad "label=[$label]"
t_case 'name drift: a shortcut step switched to the assistant name is caught (on a copy of the step)'
label="$(shortcut_label_check copy)"
[ -n "$label" ] && ! label_ok "$label" && t_ok || t_bad "label=[$label]"
t_case 'name (static check): the Windows shortcut takes its name from BRAIN_NAME in the settings file'
grep -q 'function Get-BrainName' "$SOA_ROOT/install-windows.ps1" && grep -q '\^BRAIN_NAME=' "$SOA_ROOT/install-windows.ps1" && grep -q '"\$brain.lnk"' "$SOA_ROOT/install-windows.ps1" && t_ok || t_bad 'differs'


# ---- the "Save my notes now" key and its question, tied to the code ---------------------
tone_section="$(section "$text" 'How your AI talks')"
t_case 'sync: the Settings key README names for "Save my notes now" is the one the code shows'
[ -n "$save_key" ] && sync_ok "$name_section" && sync_ok "$tone_section" && t_ok || t_bad "key=[$save_key]"
t_case 'README drift: naming Settings row 8 instead of the real key is caught (name section and tone section)'
mut1="${name_section/(Settings, then \`$save_key\`)/(Settings, then \`8\`)}"
mut2="${tone_section/(Settings, then \`$save_key\`)/(Settings, then \`8\`)}"
[ "$mut1" != "$name_section" ] && [ "$mut2" != "$tone_section" ] && ! sync_ok "$mut1" && ! sync_ok "$mut2" && ! name_ok "$mut1" "$SOA_NAME_MAX" && t_ok || t_bad 'not caught'
# The send path really asks: drive the real Save my notes now action to its question.
ORIGIN="$T_TMP/origin.git"; OTHER="$T_TMP/other"; SB="$HOME/Work/send brain"
rm -rf "$ORIGIN" "$OTHER" "$SB"
git init -q --bare "$ORIGIN"; git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
git clone -q "$ORIGIN" "$OTHER" 2>/dev/null; git -C "$OTHER" symbolic-ref HEAD refs/heads/main
mkdir -p "$OTHER/notes/daily"; printf 'one\n' >"$OTHER/notes/daily/a.md"
git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m first && git -C "$OTHER" push -q -u origin main
git clone -q "$ORIGIN" "$SB" 2>/dev/null
config_set BRAIN_DIR "$SB"
printf 'two\n' >"$SB/notes/daily/a.md"
sent_before="$(git -C "$ORIGIN" rev-parse main)"
out="$(printf 'yn' | brain_save_notes 2>&1)"
t_case 'sync (behaviour): Save my notes now asks "Send ... to that address now?" before sending'
assert_contains "$out" 'save(s) to that address now?'
t_case 'sync (behaviour): answering no sends nothing, and says so'
[ "$(git -C "$ORIGIN" rev-parse main)" = "$sent_before" ] && [[ "$out" == *'Not sent.'* ]] && t_ok || t_bad "[$out]"
t_case 'sync (behaviour): the save itself stayed on this computer'
[ "$(git -C "$SB" rev-parse HEAD)" != "$sent_before" ] && t_ok || t_bad 'no local save'
t_case 'README drift: "sends without asking" is caught'
mut="${name_section/which asks before it sends/which sends without asking}"
[ "$mut" != "$name_section" ] && ! sync_ok "$mut" && ! name_ok "$mut" "$SOA_NAME_MAX" && t_ok || t_bad 'not caught'
t_case 'README drift: "sends without asking" in the tone section is caught'
mut="${tone_section/which asks before it sends/which sends without asking}"
[ "$mut" != "$tone_section" ] && ! sync_ok "$mut" && t_ok || t_bad 'not caught'

t_finish
