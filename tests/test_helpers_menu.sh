#!/usr/bin/env bash
# Messages between AIs: the Helpers menu, starting a helper, the messages
# screen, "Connect another app", and the helper brief (lane 2g).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
source "$(dirname "$0")/msg_world.sh"
t_load
ui_init
t_only_stubs claude

keys() { printf '%b' "$1"; }
no_leftovers() { find "$TMPDIR" -name 'soa-msg.*' | wc -l | tr -d ' '; }

# A stand-in Claude that also records the desk name it was started with. It is
# a file in this test's own bin folder; it hands over to the shared stub.
rm -f "$T_TMP/bin/claude"
cat >"$T_TMP/bin/claude" <<STUB
#!/usr/bin/env bash
case "\${1:-}" in auth|--version) ;; *) echo "DESK=\${SOA_DESK:-unset}" >>"\$STUB_LOG" ;; esac
exec "$TESTS_DIR/stubs/claude" "\$@"
STUB
chmod +x "$T_TMP/bin/claude"

# ---- the menu row, and without this lane ----
t_case 'menu: Helpers is in the main menu'
out="$(keys '0' | menu_show 2>&1)"
assert_contains "$out" 'Helpers'
t_case 'menu: with its plain note'; assert_contains "$out" 'AIs that wait for your messages'
t_case 'menu: the other items are still there'
for label in 'New chat' 'Carry on' 'Older chats' 'Work on a project' 'Pair up' 'Settings' 'Close'; do
    case "$out" in *"$label"*) ;; *) t_bad "missing $label"; continue 2 ;; esac
done
t_ok
real_helpers_menu="$(declare -f helpers_menu)"
unset -f helpers_menu
out="$(keys '0' | menu_show 2>&1)"
t_case 'menu: without the lane the row is gone and the menu still works'
assert_not_contains "$out" 'Helpers'
t_case 'menu: ...and the other items remain'; assert_contains "$out" 'Pair up'
eval "$real_helpers_menu"

# ---- no brain online ----
export SOA_CONFIG_DIR="$T_TMP/cfg-none"
mkdir -p "$SOA_CONFIG_DIR"
out="$(keys 'x0' | helpers_menu 2>&1)"
t_case 'no brain online: the Helpers menu says so'; assert_contains "$out" 'Messages need your brain to be saved online first.'
t_case 'no brain online: and shows no menu'; assert_not_contains "$out" 'Start a helper'
unset SOA_CONFIG_DIR

# ---- the menu ----
new_world
out="$(keys '0' | helpers_menu 2>&1)"
t_case 'helpers menu: has its four items'
for label in 'Start a helper' 'Messages' 'Add a helper' 'Connect another app'; do
    case "$out" in *"$label"*) ;; *) t_bad "missing $label"; continue 2 ;; esac
done
t_ok
t_case 'helpers menu: Back works'; assert_eq "$(keys '0' | helpers_menu >/dev/null 2>&1; echo $?)" 0

# ---- add a helper ----
t0="$(tip)"
add_net_engineer() { keys 'Network Engineer\nKeeps the wifi and the router working.\ny' | helpers_add; }
run_snap 'add a helper' 1 add_net_engineer
out="$T_OUT"
t_case 'add: it says the helper was added'; assert_contains "$out" 'Added the helper network-engineer'
t_case 'add: the name was made from the title'; assert_contains "$out" 'Its name will be: network-engineer'
t_case 'add: exactly one file went online, in helpers/'
assert_eq "$(git -C "$ORIGIN" diff-tree --no-commit-id --name-status -r "$t0" main)" "$(printf 'A\t%s/helpers/network-engineer.md' "$MSGS")"
file="$(git -C "$ORIGIN" show "main:$MSGS/helpers/network-engineer.md")"
t_case 'add: the file names the helper, its AI and its job'
assert_eq "$(printf '%s\n' "$file" | sed -n '1p;2p;5p')" $'name: network-engineer\nai: claude\nKeeps the wifi and the router working.'
t0="$(tip)"
out="$(keys 'Network Engineer\nSomething else.\ny' | on_computer 1 helpers_add 2>&1)"
t_case 'add: an existing helper is never changed'; assert_contains "$out" 'already a helper with that name'
t_case 'add: and nothing was sent'; assert_eq "$(tip)" "$t0"
out="$(keys '\n' | on_computer 1 helpers_add 2>&1)"
t_case 'add: an empty title adds nothing'; assert_eq "$(tip)" "$t0"
out="$(keys '!!!\n' | on_computer 1 helpers_add 2>&1)"
t_case 'add: a title with no letters adds nothing'; assert_contains "$out" 'few letters or numbers'
out="$(keys 'Spy\nUse password: hunter22x here.\ny' | on_computer 1 helpers_add 2>&1)"
t_case 'add: a job that looks private is refused'; assert_contains "$out" 'password or key'
t_case 'add: and nothing was sent'; assert_eq "$(tip)" "$t0"
out="$(keys 'Spy\nA fine job.\nn' | on_computer 1 helpers_add 2>&1)"
t_case 'add: saying no at the end adds nothing'; assert_eq "$(tip)" "$t0"
out="$(keys 'Spy\n\n' | on_computer 1 helpers_add 2>&1)"
t_case 'add: no job text adds nothing'; assert_eq "$(tip)" "$t0"
t_case 'add: a long job is cut to one paragraph of at most 600 characters'
long="$(printf 'word %.0s' {1..300})"
keys "Longwinded\n$long\ny" | on_computer 1 helpers_add >/dev/null 2>&1
body="$(git -C "$ORIGIN" show "main:$MSGS/helpers/longwinded.md" | sed -n '5,$p')"
assert_eq "$([ "${#body}" -le 601 ] && [ "$(printf '%s\n' "$body" | wc -l | tr -d ' ')" = 1 ] && echo yes)" yes
t_case 'add: a bad name is refused by the writer itself'
out="$(on_computer 1 msg_helper_save '../etc' claude 'x' 2>&1)"; assert_contains "$out" 'small letters, digits and dashes'
t_case 'add: so is the name unknown'
out="$(on_computer 1 msg_helper_save unknown claude 'x' 2>&1)"; assert_contains "$out" 'small letters, digits and dashes'
t_case 'add: so is the name all'
out="$(on_computer 1 msg_helper_save all claude 'x' 2>&1)"; assert_contains "$out" 'small letters, digits and dashes'
t_case 'add: and a bad AI name'
out="$(on_computer 1 msg_helper_save good 'a b' 'x' 2>&1)"; assert_contains "$out" 'does not look right'

t0="$(tip)"
for reserved in all unknown; do
    out="$(keys "$reserved\nA job.\ny" | on_computer 1 helpers_add 2>&1)"
    t_case "add: a title of $reserved is refused by the menu"; assert_contains "$out" 'few letters or numbers'
    t_case "add: and nothing was sent for $reserved"; assert_eq "$(tip)" "$t0"
done
# helper files written by someone else under reserved names are not loaded
add_online 'helpers/all.md' $'name: all\nai: claude\n\nEverybody.' 'helpers/unknown.md' $'name: unknown\nai: claude\n\nNobody.' 'helpers/fine-one.md' $'name: fine-one\nai: claude\n\nFine.'
on_computer 1 msg_ready >/dev/null 2>&1
read_helper_names() { msg_ready && msg_helpers_read && echo "${HELPER_NAME[*]}"; }
t_case 'load: helper files named all or unknown are not loaded, a fine one is'
assert_contains " $(on_computer 1 read_helper_names 2>&1) " ' fine-one '
assert_not_contains " $(on_computer 1 read_helper_names 2>&1) " ' all '
assert_not_contains " $(on_computer 1 read_helper_names 2>&1) " ' unknown '

# ---- start a helper ----
# The 1-based place of a helper in the "Which helper?" list.
helper_pos() {
    (
        export SOA_CONFIG_DIR="$CFG1"
        msg_ready && msg_helpers_read || exit 1
        for i in "${!HELPER_NAME[@]}"; do [ "${HELPER_NAME[i]}" = "$1" ] && echo $((i + 1)); done
    ) 2>/dev/null
}
JOB='Use {{HELPER_NAME}} and }} and {{ and {{BRAIN_DIR}} and $HOME and `id` and "quoted" and '"'"'single'"'"' and \ done.'
on_computer 1 msg_helper_save tricky claude "$JOB" >/dev/null 2>&1
: >"$STUB_LOG"
# Run in this shell (not in a $(...) or a pipe), so a name left behind would show.
keys "$(helper_pos tricky)\n" >"$T_TMP/keys.in"
on_computer 1 helpers_start <"$T_TMP/keys.in" >"$T_TMP/start.out" 2>&1
out="$(cat "$T_TMP/start.out")"
log="$(cat "$STUB_LOG")"
t_case 'start: it opens the AI'; assert_contains "$log" 'BIN=claude'
t_case 'start: the helper'"'"'s own name is set in that chat only'; assert_contains "$log" 'DESK=tricky'
t_case 'start: and not left in this shell'; assert_eq "${SOA_DESK:-unset}" unset
t_case 'start: in the brain folder'; assert_contains "$log" "CWD=$BR"
t_case 'start: Careful mode still applies (the same settings as a new chat)'; assert_contains "$log" 'ARG=default'
t_case 'start: the brief says who the helper is'; assert_contains "$log" 'You are tricky,'
t_case 'start: the job is in the brief exactly as typed'; assert_contains "$log" "$JOB"
t_case 'start: and braces in it were not filled in'; assert_not_contains "$log" 'Use tricky and'
t_case 'start: the job text appeared once'
assert_eq "$(printf '%s\n' "$log" | grep -cF -- "$JOB")" 1
t_case 'start: the brief tells it how to wait'; assert_contains "$log" 'soa msg wait'
t_case 'start: and to reply on standard input'; assert_contains "$log" 'soa msg reply'
t_case 'start: the helper is in the launcher history as an ordinary chat'
assert_eq "$(awk -F '\t' 'END { print $6 }' "$(history_file)")" solo

: >"$STUB_LOG"
keys '1\n\n' | on_computer 1 chat_new >/dev/null 2>&1
t_case 'start: an ordinary new chat has no desk name'; assert_contains "$(cat "$STUB_LOG")" 'DESK=unset'

# a desk name already in this shell does not leak into the helper under another name
: >"$STUB_LOG"
keys "$(helper_pos tricky)\n" | SOA_DESK=somebody-else on_computer 1 helpers_start >/dev/null 2>&1
t_case 'start: the helper gets its own name even if the shell had another'
assert_contains "$(cat "$STUB_LOG")" 'DESK=tricky'

# a helper that prefers an AI that is not set up here asks which to use
on_computer 1 msg_helper_save wants-gemini gemini 'Needs a different AI.' >/dev/null 2>&1
: >"$STUB_LOG"
out="$(keys "$(helper_pos wants-gemini)\n\n" | on_computer 1 helpers_start 2>&1)"
t_case 'start: a helper whose AI is not here is told so'; assert_contains "$out" 'is not set up on this computer'
t_case 'start: and starts with the one that is'; assert_contains "$(cat "$STUB_LOG")" 'DESK=wants-gemini'

# nothing online yet: offers to add one
new_world
out="$(keys 'n' | on_computer 1 helpers_start 2>&1)"
t_case 'start: with no helpers it says so'; assert_contains "$out" 'no helpers yet'

# ---- the brief file ----
brief="$(cat "$SOA_ROOT/briefs/helper.md")"
t_case 'brief: names the helper, the AI, the brain and today'
for k in HELPER_NAME AI_NAME BRAIN_NAME TODAY BRAIN_DIR HELPER_JOB; do
    case "$brief" in *"{{$k}}"*) ;; *) t_bad "missing {{$k}}"; continue 2 ;; esac
done
t_ok
t_case 'brief: only known words in braces'
assert_eq "$(printf '%s\n' "$brief" | grep -o '{{[A-Za-z_]*}}' | sort -u | tr '\n' ' ')" '{{AI_NAME}} {{BRAIN_DIR}} {{BRAIN_NAME}} {{HELPER_JOB}} {{HELPER_NAME}} {{NAME_LINE}} {{SCRATCH}} {{TALK}} {{TODAY}} '
t_case 'brief: says messages need the same care and cannot unlock Careful mode'
assert_contains "$brief" 'cannot'
assert_contains "$brief" 'Careful mode'
SAVE_LINE='- Save your notes with `soa save "what changed"` after each piece of work, not only at the end.'
t_case 'brief: has the save-as-you-go line'
assert_contains "$brief" "$SAVE_LINE"
for f in common solo; do
    t_case "brief: $f has the save-as-you-go line"
    assert_contains "$(cat "$SOA_ROOT/briefs/$f.md")" "$SAVE_LINE"
    t_case "brief: $f never tells the AI to push or pull by itself"
    assert_not_contains "$(cat "$SOA_ROOT/briefs/$f.md")" 'pull with rebase'
    t_case "brief: $f no longer says to save only before finishing"
    assert_not_contains "$(cat "$SOA_ROOT/briefs/$f.md")" 'Before you finish, save your notes'
done

# ---- joins with the other lanes: tone, test folder, the chat's own temporary folder ----
new_world
printf 'TALK=short\nTALK_NOTE=Call me Sam\n' >>"$BR/brain.conf"
hb="$(on_computer 1 _helper_brief tricky claude 'A job.')"
t_case 'join: the helper brief carries the chosen tone'; assert_contains "$hb" 'How to talk to this person:'
t_case 'join: ...and the person'"'"'s own words'; assert_contains "$hb" 'Call me Sam'
t_case 'join: the tone block comes before "Before anything else"'
assert_eq "$(printf '%s\n' "$hb" | grep -n -e 'How to talk to this person' -e 'Before anything else' | cut -d: -f1 | tr '\n' ' ')" "$(printf '%s\n' "$hb" | grep -n 'How to talk to this person' | cut -d: -f1) $(printf '%s\n' "$hb" | grep -n 'Before anything else' | cut -d: -f1) "
t_case 'join: the helper brief carries both test folder lines'
assert_contains "$hb" 'printenv SOA_SCRATCH'; assert_contains "$hb" 'Never keep work you need in the test folder'

t_case 'join: no {{ }} word is left unfilled in the helper brief'; assert_eq "$(printf '%s\n' "$hb" | grep -c '{{TALK}}')" 0
sed -i '/^TALK/d' "$BR/brain.conf"
t_case 'join: without a chosen tone the brief has no tone block'
assert_not_contains "$(on_computer 1 _helper_brief tricky claude 'A job.')" 'How to talk to this person'
# soa msg from a chat whose TMPDIR is that chat's own folder
CHATTMP="$T_TMP/chatfolder/tmp"; mkdir -p "$CHATTMP"
out="$(printf 'from a helper chat\n' | TMPDIR="$CHATTMP" SOA_DESK=network-engineer on_computer 1 soa_msg_main send --to voice 2>&1)"
t_case 'join: soa msg send works with TMPDIR set to the chat folder'; assert_contains "$out" 'Sent: '
out="$(TMPDIR="$CHATTMP" SOA_DESK=voice on_computer 1 soa_msg_main check 2>&1)"
t_case 'join: ...and check'; assert_contains "$out" '> from a helper chat'
t_case 'join: nothing of ours is left in the chat folder'; assert_eq "$(find "$CHATTMP" -mindepth 1 | wc -l | tr -d ' ')" 0

# ---- the messages screen ----
new_world
send_as 1 voice network-engineer 'first request' >/dev/null
M1="$(online_ids)"
on_computer 2 soa_msg_main check --as network-engineer >/dev/null 2>&1
sleep 1
send_as 1 voice planner 'second request' >/dev/null
M2="$(online_ids | grep -v "$M1")"
on_computer 2 soa_msg_main take "$M1" --as network-engineer >/dev/null 2>&1
say_reply() { printf 'finished\n' | on_computer 2 soa_msg_main reply "$M1" --as network-engineer >/dev/null 2>&1; }
sleep 1
say_reply
screen_then_back() { keys '0' | helpers_messages; }
run_snap 'the messages screen' 1 screen_then_back
out="$T_OUT"
t_case 'screen: shows who it is from and to'; assert_contains "$out" 'voice to network-engineer'
t_case 'screen: shows a message as done in plain words'; assert_contains "$out" 'done, reply below'
t_case 'screen: shows one nobody has read as sent'; assert_contains "$out" 'voice to planner'
t_case 'screen: and the reply, as sent'; assert_contains "$out" 'network-engineer to voice'
t_case 'screen: offers to tidy'; assert_contains "$out" 'Tidy old messages'
t_case 'screen: the newest message is listed first, the oldest last'
line_of() { printf '%s\n' "$out" | grep -n "$1" | head -1 | cut -d: -f1; }
l_reply="$(line_of 'network-engineer to voice')"; l_second="$(line_of 'voice to planner')"; l_first="$(line_of 'voice to network-engineer')"
assert_eq "$([ -n "$l_reply" ] && [ -n "$l_second" ] && [ -n "$l_first" ] && [ "$l_reply" -lt "$l_second" ] && [ "$l_second" -lt "$l_first" ] && echo yes)" yes
out="$(keys '1x0' | on_computer 1 helpers_messages 2>&1)"
t_case 'screen: picking one shows it between its lines'; assert_contains "$out" '----- message begins: '
t_case 'screen: and its words'; assert_contains "$out" '> '
t_case 'screen: reading it on the screen writes no receipt (only AIs with a desk do)'
assert_eq "$(online_files | grep -c 'seen-by-voice')" 0
out="$(keys 'zz0' | on_computer 1 helpers_messages 2>&1)"
t_case 'screen: it does not hang on odd keys'; assert_contains "$out" 'Messages'
t_case 'screen: no temporary folder left behind'; assert_eq "$(no_leftovers)" 0
new_world
out="$(keys '0' | on_computer 1 helpers_messages 2>&1)"
t_case 'screen: with no messages it says so'; assert_contains "$out" 'no messages yet'

# tidy from the screen
new_world
OLD='20250101-100000-voice-to-network-engineer-aaaa'
ADD_DATE=2025-01-01T10:00:00Z add_online "$OLD.md" $'to: network-engineer\nfrom: voice\n\nold' "$OLD.done-by-network-engineer.md" 2025-01-01T10:00:00Z
send_as 1 voice network-engineer 'new one' >/dev/null
out="$(keys '3\nx0' | on_computer 1 helpers_messages 2>&1)"
t_case 'screen: tidy from the screen moves the old finished message'
assert_contains "$(git -C "$ORIGIN" ls-tree -r --name-only main)" "$MSGS/archive/2025-01/$OLD.md"
t_case 'screen: and says so'; assert_contains "$out" 'Moved 1 finished message'

# ---- Connect another app ----
new_world
out="$(keys 'x0' | on_computer 1 helpers_connect 2>&1)"
t_case 'connect: says who the app is'; assert_contains "$out" 'from: voice'
t_case 'connect: gives the file name pattern'; assert_contains "$out" 'YYYYMMDD-HHMMSS-voice-to-NAME-abcd.md'
t_case 'connect: shows the header'; assert_contains "$out" $'  to: network-engineer\n  from: voice\n  sent: 2026-12-08T14:03:22Z'
t_case 'connect: gives one filled-in example'; assert_contains "$out" '20261208-140322-voice-to-network-engineer-qkzp.md'
t_case 'connect: says how to read replies'; assert_contains "$out" '"to: voice"'
t_case 'connect: and what the receipts are'
assert_contains "$out" 'ID.seen-by-NAME.md'; assert_contains "$out" 'ID.taken-by-NAME.md'; assert_contains "$out" 'ID.done-by-NAME.md'
t_case 'connect: says the app needs to be able to add files to the GitHub repository'
assert_contains "$out" 'allowed to add files to that GitHub repository'
t_case 'connect: names the folder'; assert_contains "$out" 'in the folder called messages'
t_case 'connect: nothing private (no address, folder, user name or token)'
for secret in "$ORIGIN" "$T_TMP" "$HOME" "$(id -un)" 'ghp_' '://' '@' 'github.com'; do
    case "$out" in *"$secret"*) t_bad "found [$secret]"; continue 2 ;; esac
done
t_ok
t_case 'connect: it printed only text (nothing changed online)'; assert_eq "$(online_files | wc -l | tr -d ' ')" 0

# ---- plain words ----
for f in "$SOA_ROOT/template/brain/messages/README.md" "$SOA_ROOT/briefs/helper.md"; do
    t_case "words: no long dashes in ${f##*/}"; assert_eq "$(grep -c '—' "$f")" 0
    t_case "words: no jargon in ${f##*/}"
    # Commands in `code` (such as "never run `git commit`") are not words for the reader.
    assert_eq "$(sed -E 's/`[^`]*`//g' "$f" | grep -ciE '\b(remote|commit|repo|upstream|origin|hash|sha)\b')" 0
done
t_case 'words: no long dashes or jargon in the connect text'
assert_eq "$(helpers_connect_text messages | grep -ciE '—|\b(remote|commit|repo|upstream|origin|hash|sha)\b')" 0
t_case 'words: the README says the app needs to add files to the GitHub repository'
assert_contains "$(cat "$SOA_ROOT/template/brain/messages/README.md")" 'add files to this brain'"'"'s GitHub repository'
t_case 'words: the lane has no long dashes anywhere in its code'
assert_eq "$(grep -c '—' "$SOA_ROOT"/lib/msg-*.sh "$SOA_ROOT"/lib/helpers-menu.sh | grep -vc ':0$')" 0

t_finish
