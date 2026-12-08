#!/usr/bin/env bash
# Messages between AIs: reading the online copy and the one place that sends
# (lane 2g). Local bare repositories stand in for GitHub; nothing leaves this
# test's own folder.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
source "$(dirname "$0")/msg_world.sh"
t_load
ui_init

# expect_refused LABEL COMMIT PARENT [MODE]: msg_push must refuse (status 2),
# say something, and leave the online copy exactly as it was.
expect_refused() {
    local label="$1" c="$2" p="$3" mode="${4:-normal}" before
    before="$(tip)"
    if [ -z "${EXPECT_RAW:-}" ] && ! git -C "$BR" cat-file -e "$c^{commit}" 2>/dev/null; then
        t_case "refused: $label"; t_bad 'test bug: the forged save was not built'
        return 0
    fi
    T_OUT="$(on_computer 1 msg_push "$c" "$p" "$mode" 2>&1)"
    T_RC=$?
    t_case "refused: $label (status 2)"; assert_rc "$T_RC" 2
    t_case "refused: $label (said why)"; [ -n "$T_OUT" ] && t_ok || t_bad 'no message'
    t_case "refused: $label (online copy unchanged)"; assert_eq "$(tip)" "$before"
}

# ---- no brain online: every command and the menu say so and do nothing else ----
export SOA_CONFIG_DIR="$T_TMP/cfg-none"
mkdir -p "$SOA_CONFIG_DIR"
for cmd in 'send --to x --as y' 'wait --as y' 'check --as y' 'take abc --as y' 'reply abc --as y' list tidy bogus; do
    # shellcheck disable=SC2086
    out="$(printf 'hello\n' | soa_msg_main $cmd 2>&1)"; rc=$?
    t_case "no brain: [$cmd] says so"; assert_eq "$out" 'Messages need your brain to be saved online first.'
    t_case "no brain: [$cmd] fails"; assert_rc "$rc" 1
done
mkdir -p "$HOME/Work/plain"
git init -q "$HOME/Work/plain"
printf 'BRAIN_DIR=%s\n' "$HOME/Work/plain" >"$SOA_CONFIG_DIR/config"
out="$(printf 'hello\n' | soa_msg_main send --to x --as y 2>&1)"
t_case 'no brain: a brain with no online copy says so'; assert_eq "$out" 'Messages need your brain to be saved online first.'
t_case 'no brain: and made no save in it'; assert_eq "$(git -C "$HOME/Work/plain" rev-list --all --count 2>/dev/null)" 0
printf 'BRAIN_DIR=%s\n' "$HOME/Work/not-there" >"$SOA_CONFIG_DIR/config"
out="$(printf 'hello\n' | soa_msg_main send --to x --as y 2>&1)"
t_case 'no brain: a missing folder says so'; assert_eq "$out" 'Messages need your brain to be saved online first.'

# ---- reading: only plain files directly in the folder ----
new_world
add_online "$GOOD_NAME" "$GOOD_BODY" "$GOOD_NAME.not-md" x README.md '# readme' 'x.seen-by-me.md' '2026-12-08T14:05:00Z' 'notes.txt' hi
c="$(forge "$(tip)" 120000 "$MSGS/link.md" "$GOOD_NAME" 100755 "$MSGS/prog.md" 'to: all' 100644 "$MSGS/sub/inner.md" 'to: all')"
[ -n "$c" ] && git -C "$BR" push -q "$ORIGIN" "$c:refs/heads/main"
on_computer 1 msg_ready
msg_sync
msg_load
t_case 'read: the plain message is found'
assert_contains " ${MSG_IDS[*]} " " ${GOOD_NAME%.md} "
t_case 'read: a link, a program and a file in a subfolder are not messages'
assert_eq "${MSG_IDS[*]}" "${GOOD_NAME%.md}"
t_case 'read: the README is not a message'
assert_eq "$(ok_msg=no; for i in "${MSG_IDS[@]}"; do [ "$i" = README ] && ok_msg=yes; done; echo $ok_msg)" no
t_case 'read: a receipt is understood'
assert_eq "$(msg_has_receipt x seen me && echo yes)" yes
t_case 'read: blobs in the listing are only 100644 ones (no link name in it)'
assert_eq "$(for n in "${!MSG_FILE[@]}"; do echo "$n"; done | grep -c -e link.md -e prog.md -e inner)" 0
t_case 'read: the text is cleaned and shown'
assert_contains "$(msg_text "${MSG_FILE[$GOOD_NAME]}")" 'Hello there.'

# ---- a good save goes, nothing local changes ----
new_world
tip0="$(tip)"
c="$(forge "$tip0" 100644 "$MSGS/$GOOD_NAME" "$GOOD_BODY")"
before="$(snap "$BR")"
out="$(on_computer 1 msg_push "$c" "$tip0" normal 2>&1)"; rc=$?
t_case 'push: a well-formed message goes'; assert_rc "$rc" 0
t_case 'push: the online copy now holds exactly that save'; assert_eq "$(tip)" "$c"
t_case 'push: nothing local changed'; assert_eq "$(snap "$BR")" "$before"
t_case 'push: nothing was printed on success'; assert_eq "$out" ''

# each kind of allowed file passes
new_world
t0="$(tip)"
c="$(forge "$t0" 100644 "$MSGS/$GOOD_NAME" "$GOOD_BODY" 100644 "$MSGS/${GOOD_NAME%.md}.seen-by-network-engineer.md" '2026-12-08T14:05:00Z' 100644 "$MSGS/helpers/network-engineer.md" $'name: network-engineer\n\njob')"
on_computer 1 msg_push "$c" "$t0" normal >/dev/null 2>&1
t_case 'push: a message, a receipt and a helper file together go'; assert_eq "$(tip)" "$c"
new_world
t0="$(tip)"
c="$(forge "$t0" 100644 "$MSGS/$GOOD_NAME" "$(head -c 65535 /dev/zero | tr '\0' x)")"
on_computer 1 msg_push "$c" "$t0" normal >/dev/null 2>&1
t_case 'push: a file of 65535 bytes (just under 64 KB) goes'; assert_eq "$(tip)" "$c"

# ---- every rule, with the bad case ----
new_world
add_online "$GOOD_NAME" "$GOOD_BODY"
t0="$(tip)"
expect_refused 'a changed file' "$(forge "$t0" 100644 "$MSGS/$GOOD_NAME" 'changed')" "$t0"
expect_refused 'a deleted file' "$(forge "$t0" DEL "$MSGS/$GOOD_NAME" x)" "$t0"
expect_refused 'a file outside the folder' "$(forge "$t0" 100644 notes/daily/b.md 'x')" "$t0"
expect_refused 'a message-shaped file at the top of the brain' "$(forge "$t0" 100644 "$GOOD_NAME" "$GOOD_BODY")" "$t0"
expect_refused 'a file beside the folder (name starts the same)' "$(forge "$t0" 100644 "${MSGS}x/$GOOD_NAME" "$GOOD_BODY")" "$t0"
expect_refused 'a file in a subfolder' "$(forge "$t0" 100644 "$MSGS/sub/$GOOD_NAME" "$GOOD_BODY")" "$t0"
expect_refused 'a file in a deeper helpers folder' "$(forge "$t0" 100644 "$MSGS/helpers/deep/x.md" 'x')" "$t0"
expect_refused 'a bad name (not a message shape)' "$(forge "$t0" 100644 "$MSGS/hello.md" 'x')" "$t0"
expect_refused 'a bad name (capital letters)' "$(forge "$t0" 100644 "$MSGS/20261208-140322-Voice-to-network-engineer-abcd.md" 'x')" "$t0"
expect_refused 'a bad name (not .md)' "$(forge "$t0" 100644 "$MSGS/20261208-140322-voice-to-network-engineer-abcd.txt" 'x')" "$t0"
expect_refused 'the README' "$(forge "$t0" 100644 "$MSGS/README.md" 'x')" "$t0"
expect_refused 'a bad receipt name' "$(forge "$t0" 100644 "$MSGS/${GOOD_NAME%.md}.finished-by-me.md" 'x')" "$t0"
expect_refused 'a bad helper name' "$(forge "$t0" 100644 "$MSGS/helpers/Bad Name.md" 'x')" "$t0"
expect_refused 'a link (mode 120000)' "$(forge "$t0" 120000 "$MSGS/20261208-140323-voice-to-network-engineer-abcd.md" 'notes/daily/a.md')" "$t0"
expect_refused 'a program (mode 100755)' "$(forge "$t0" 100755 "$MSGS/20261208-140323-voice-to-network-engineer-abcd.md" 'x')" "$t0"
expect_refused 'a file of 64 KB (65536 bytes)' "$(forge "$t0" 100644 "$MSGS/20261208-140323-voice-to-network-engineer-abcd.md" "$(head -c 65536 /dev/zero | tr '\0' x)")" "$t0"
expect_refused 'a secret in the text' "$(forge "$t0" 100644 "$MSGS/20261208-140323-voice-to-network-engineer-abcd.md" $'to: x\n\npassword: hunter22x')" "$t0"
expect_refused 'a secret in a receipt' "$(forge "$t0" 100644 "$MSGS/${GOOD_NAME%.md}.seen-by-me.md" 'token = ghp_abcdefghijklmnopqrstuvwxyz')" "$t0"
expect_refused 'an archive file in an ordinary save' "$(forge "$t0" 100644 "$MSGS/archive/2026-11/$GOOD_NAME" 'x')" "$t0"
expect_refused 'no change at all' "$(forge "$t0")" "$t0"
t_case 'refused: a secret says it looks private'
on_computer 1 msg_push "$(forge "$t0" 100644 "$MSGS/20261208-140323-voice-to-network-engineer-abcd.md" 'api_key = abcd1234efgh')" "$t0" normal 2>&1 | grep -q 'password or key' && t_ok || t_bad 'no plain secret message'
# two parents
other="$(forge "$t0" 100644 "$MSGS/20261208-140324-voice-to-network-engineer-abcd.md" 'x')"
tree="$(git -C "$BR" rev-parse "$t0^{tree}")"
two="$(git -C "$BR" commit-tree "$(git -C "$BR" rev-parse "$other^{tree}")" -p "$t0" -p "$other" -m two)"
expect_refused 'two parents' "$two" "$t0"
# a parent that is not the fetched tip
older="$(forge "$t0" 100644 "$MSGS/20261208-140325-voice-to-network-engineer-abcd.md" 'x')"
expect_refused 'a save whose parent differs from the one named' "$(forge "$older" 100644 "$MSGS/20261208-140326-voice-to-network-engineer-abcd.md" 'x')" "$t0"
expect_refused 'a root save (no parent)' "$(git -C "$BR" commit-tree "$tree" -m orphan)" "$t0"
expect_refused 'a mode that is not normal or tidy' "$(forge "$t0" 100644 "$MSGS/20261208-140327-voice-to-network-engineer-abcd.md" 'x')" "$t0" other
EXPECT_RAW=1 expect_refused 'an id that is not a commit' "zzzz" "$t0"

# ---- tidy mode: only paired moves ----
new_world
mid="${GOOD_NAME%.md}"
add_online "$GOOD_NAME" "$GOOD_BODY" "$mid.done-by-network-engineer.md" '2026-01-01T00:00:00Z'
t0="$(tip)"
blob_m="$(git -C "$ORIGIN" rev-parse "main:$MSGS/$GOOD_NAME")"
expect_refused 'tidy: a delete with no matching archive file' "$(forge "$t0" DEL "$MSGS/$GOOD_NAME" x)" "$t0" tidy
expect_refused 'tidy: an archive file with no matching delete' "$(forge "$t0" 100644 "$MSGS/archive/2026-01/other-1.md" 'x')" "$t0" tidy
expect_refused 'tidy: a move that changes the content' "$(forge "$t0" DEL "$MSGS/$GOOD_NAME" x 100644 "$MSGS/archive/2026-01/$GOOD_NAME" 'different')" "$t0" tidy
expect_refused 'tidy: a move into a folder that is not year-month' "$(forge "$t0" DEL "$MSGS/$GOOD_NAME" x 100644 "$MSGS/archive/old/$GOOD_NAME" "$GOOD_BODY"$'\n')" "$t0" tidy
expect_refused 'tidy: a move to somewhere that is not the archive' "$(forge "$t0" DEL "$MSGS/$GOOD_NAME" x 100644 "notes/$GOOD_NAME" "$GOOD_BODY"$'\n')" "$t0" tidy
expect_refused 'tidy: a delete of a file outside the folder' "$(forge "$t0" DEL notes/daily/a.md x 100644 "$MSGS/archive/2026-01/a.md" hello)" "$t0" tidy
expect_refused 'tidy: a brand new message' "$(forge "$t0" 100644 "$MSGS/20261208-140328-voice-to-network-engineer-abcd.md" 'x')" "$t0" tidy
expect_refused 'tidy: a changed file' "$(forge "$t0" 100644 "$MSGS/$GOOD_NAME" 'changed')" "$t0" tidy
expect_refused 'tidy: an executable moved' "$(forge "$t0" DEL "$MSGS/$GOOD_NAME" x 100755 "$MSGS/archive/2026-01/$GOOD_NAME" "$GOOD_BODY"$'\n')" "$t0" tidy
good_move="$(forge "$t0" DEL "$MSGS/$GOOD_NAME" x 100644 "$MSGS/archive/2026-01/$GOOD_NAME" "$GOOD_BODY"$'\n')"
on_computer 1 msg_push "$good_move" "$t0" tidy >/dev/null 2>&1
t_case 'tidy: a clean move into the archive goes'; assert_eq "$(tip)" "$good_move"
t_case 'tidy: the moved file keeps its exact content'; assert_eq "$(git -C "$ORIGIN" rev-parse "main:$MSGS/archive/2026-01/$GOOD_NAME")" "$blob_m"
new_world
add_online "$GOOD_NAME" "$GOOD_BODY"
t0="$(tip)"
expect_refused 'a plain delete in an ordinary save' "$(forge "$t0" DEL "$MSGS/$GOOD_NAME" x)" "$t0"

# ---- the address: the same refusals as saving notes ----
refuse_address() {
    local label="$1" setup="$2" t0 c
    new_world
    t0="$(tip)"
    c="$(forge "$t0" 100644 "$MSGS/$GOOD_NAME" "$GOOD_BODY")"
    $setup
    expect_refused "$label" "$c" "$t0"
}
two_places() { git init -q --bare "$T_TMP/second.git"; git -C "$BR" config --add remote.origin.pushurl "$ORIGIN"; git -C "$BR" config --add remote.origin.pushurl "$T_TMP/second.git"; }
rewrite_rule() { git -C "$BR" config remote.origin.pushurl "$ORIGIN"; git -C "$BR" config "url.$T_TMP/evil/.pushInsteadOf" "$ORIGIN"; }
rewrite_fetch() { git -C "$BR" config "url.$T_TMP/evil/.insteadOf" "$ORIGIN"; }
bare_word() { git -C "$BR" config remote.origin.pushurl somewhere; }
other_remote() { git -C "$BR" remote add second "$T_TMP/second.git"; git -C "$BR" config remote.origin.pushurl second; }
relative_path() { git -C "$BR" config remote.origin.pushurl ./rel/place.git; }
with_login() { git -C "$BR" config remote.origin.pushurl 'https://user:secret@example.invalid/o/n.git'; }
refuse_address 'two addresses' two_places
refuse_address 'a rewrite rule on the push address' rewrite_rule
refuse_address 'a rewrite rule on the address' rewrite_fetch
refuse_address 'a bare word as the address' bare_word
refuse_address 'the name of another saved link' other_remote
refuse_address 'a relative folder' relative_path
refuse_address 'a password inside the address' with_login
detached() { git -C "$BR" checkout -q --detach; }
refuse_address 'not on a branch' detached
t_case 'refused: not on a branch says the brain must be online'
t_assert_online() { [[ "$T_OUT" == *'saved online first'* ]]; }
t_assert_online && t_ok || t_bad "$T_OUT"
untracked() { git -C "$BR" config --unset branch.main.remote; git -C "$BR" config --unset branch.main.merge; git init -q --bare "$T_TMP/second.git"; git -C "$BR" remote add second "$T_TMP/second.git"; }
refuse_address 'several saved links and none to follow (no question asked)' untracked
t_case 'refused: several links says so, and did not wait for a key'
case "$T_OUT" in *'more than one place'*) t_ok ;; *) t_bad "$T_OUT" ;; esac
# control: the same save, once the address is clean, goes
new_world
t0="$(tip)"
c="$(forge "$t0" 100644 "$MSGS/$GOOD_NAME" "$GOOD_BODY")"
git -C "$BR" config remote.origin.pushurl "$ORIGIN"
on_computer 1 msg_push "$c" "$t0" normal >/dev/null 2>&1
t_case 'refused: control, one clean address of its own goes'; assert_eq "$(tip)" "$c"

# ---- how it pushes: never forced, hooks off, never asks ----
new_world
mkdir -p "$BR/.git/hooks"
printf '#!/bin/sh\ntouch "%s/hook-ran"\nexit 1\n' "$T_TMP" >"$BR/.git/hooks/pre-push"
chmod +x "$BR/.git/hooks/pre-push"
t0="$(tip)"
c="$(forge "$t0" 100644 "$MSGS/$GOOD_NAME" "$GOOD_BODY")"
PUSH_LOG="$T_TMP/push.log"
: >"$PUSH_LOG"
git() {
    case " $* " in *" push "*) { printf 'ARGS:'; printf ' [%s]' "$@"; printf ' TERMINAL_PROMPT=%s\n' "${GIT_TERMINAL_PROMPT:-unset}"; } >>"$PUSH_LOG" ;; esac
    command git "$@"
}
on_computer 1 msg_push "$c" "$t0" normal >/dev/null 2>&1
unset -f git
log="$(cat "$PUSH_LOG")"
t_case 'how: it went'; assert_eq "$(tip)" "$c"
t_case 'how: a pre-push hook in the brain did not run'; assert_eq "$([ -e "$T_TMP/hook-ran" ] && echo ran || echo no)" no
t_case 'how: exactly one push'; assert_eq "$(grep -c '^ARGS' "$PUSH_LOG")" 1
for bad in '[--force]' '[-f]' '[--force-with-lease' '[--mirror]' '[--delete]' '[--all]' '[--tags]' '[+'; do
    t_case "how: no $bad"; assert_not_contains "$log" "$bad"
done
t_case 'how: no refspec starts with a plus'; assert_not_contains "$log" "[+$c"
t_case 'how: options end before the address'; assert_contains "$log" "[--] [soa-msg-send] [$c:refs/heads/main]"
t_case 'how: that one-off remote points at the approved address'; assert_contains "$log" "remote.soa-msg-send.url=$ORIGIN"
t_case 'how: hooks are switched off'; assert_contains "$log" 'core.hooksPath=/dev/null'
t_case 'how: it never stops to ask for a password'; assert_contains "$log" 'TERMINAL_PROMPT=0'
t_case 'how: it sent to the address itself, not the link name'; assert_not_contains "$log" '[origin]'

# ---- races: the online copy moves between the read and the send ----
# The wrapper counts in a file, because the save is built in a child process.
RACER="$T_TMP/racer"
RACE_FILE="$T_TMP/race.count"
race_once() {
    local n
    n="$(cat "$RACE_FILE")"
    [ -d "$RACER" ] || command git clone -q "$ORIGIN" "$RACER" >/dev/null 2>&1
    command git -C "$RACER" pull -q --ff-only origin main >/dev/null 2>&1
    printf 'race %s\n' "$n" >"$RACER/race-$n.txt"
    command git -C "$RACER" add -A >/dev/null 2>&1
    command git -C "$RACER" commit -q -m "race $n" >/dev/null 2>&1
    command git -C "$RACER" push -q origin HEAD:main >/dev/null 2>&1
}
git() {
    local n
    case " $* " in
        *" commit-tree "*)
            n="$(cat "$RACE_FILE" 2>/dev/null || echo 0)"
            if [ "$n" -lt "${RACE_MAX:-0}" ]; then
                printf '%s\n' "$((n + 1))" >"$RACE_FILE"
                race_once
            fi ;;
    esac
    command git "$@"
}
new_world
rm -rf "$RACER"
printf '0\n' >"$RACE_FILE"
RACE_MAX=2
out="$(send_as 1 voice network-engineer 'Raced, but should arrive.')"
t_case 'race: it still arrives after the online copy moved twice'
assert_contains "$out" 'Sent: '
t_case 'race: the message is online'
assert_eq "$(online_ids | wc -l | tr -d ' ')" 1
t_case 'race: the other writer'"'"'s two files are still there (nothing lost)'
assert_eq "$(git -C "$ORIGIN" ls-tree -r --name-only main | grep -c '^race-')" 2
t_case 'race: it took three tries in all'
assert_eq "$(cat "$RACE_FILE")" 2
t_case 'race: history was never rewritten (fast forward only)'
assert_eq "$(git -C "$ORIGIN" rev-list --count main)" 4
new_world
rm -rf "$RACER"
printf '0\n' >"$RACE_FILE"
RACE_MAX=99
out="$(send_as 1 voice network-engineer 'Never gets through.')"
t_case 'race: when the online copy moves every time it gives up politely after 5 tries'
assert_contains "$out" 'Could not send just now. Please try again.'
t_case 'race: it tried five times, no more'
assert_eq "$(cat "$RACE_FILE")" 5
RACE_MAX=0
t_case 'race: nothing of ours was sent'
assert_eq "$(online_ids | wc -l | tr -d ' ')" 0
t_case 'race: the other writer'"'"'s files are all there'
assert_eq "$(git -C "$ORIGIN" ls-tree -r --name-only main | grep -c '^race-')" 5
unset -f git

t_case 'no temporary file or folder is left behind by any of this'
assert_eq "$(find "$TMPDIR" -name 'soa-msg.*' | wc -l | tr -d ' ')" 0

# ---- the lane only ever pushes in one place ----
pushes="$(grep -nE '(^|[^a-z_-])push[[:space:]]' "$SOA_ROOT"/lib/msg-*.sh "$SOA_ROOT"/lib/helpers-menu.sh | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | grep -E 'git|push --' || true)"
t_case 'static: git push appears on one line in this lane'
assert_eq "$(printf '%s\n' "$pushes" | grep -c 'push --quiet')" 1
t_case 'static: and it is in msg-store.sh, inside msg_push'
assert_contains "$pushes" 'msg-store.sh'
t_case 'static: no force, no plus refspec, no delete anywhere in the lane'
assert_eq "$(grep -hE -e '--force|--mirror|--delete|push -f| -f ' "$SOA_ROOT"/lib/msg-*.sh "$SOA_ROOT"/lib/helpers-menu.sh | grep -vE '^[[:space:]]*#' | grep -c 'push')" 0
t_case 'static: the lane never calls the notes push functions'
assert_eq "$(grep -hE '_brain_push_checked|_brain_push_exact' "$SOA_ROOT"/lib/msg-*.sh "$SOA_ROOT"/lib/helpers-menu.sh | grep -cvE '^[[:space:]]*#')" 0

t_finish
