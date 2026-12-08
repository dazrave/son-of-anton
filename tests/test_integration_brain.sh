#!/usr/bin/env bash
# Integration: wording carried from review for the send-time large-file stop.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_NET_TIMEOUT=3
t_load
ui_init

ORIGIN="$T_TMP/origin.git"
BR="$HOME/Work/my brain"
OTHER="$T_TMP/other"
LFS_PTR='version https://git-lfs.github.com/spec/v1\noid sha256:4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daaa5e2ca24d17e2393\nsize 12345\n'

new_world() {
    rm -rf "$ORIGIN" "$BR" "$OTHER"
    git init -q --bare "$ORIGIN"; git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
    git clone -q "$ORIGIN" "$OTHER" 2>/dev/null
    git -C "$OTHER" symbolic-ref HEAD refs/heads/main
    mkdir -p "$OTHER/notes/daily"
    printf 'one\n' >"$OTHER/notes/daily/a.md"
    git -C "$OTHER" add -A && git -C "$OTHER" commit -q -m first && git -C "$OTHER" push -q -u origin main
    git clone -q "$ORIGIN" "$BR" 2>/dev/null
    config_set BRAIN_DIR "$BR"
}
save() { printf '%b' "$1" | brain_save_notes; }

# An earlier save with a large-file pointer is waiting to be sent, and there
# is nothing new to save today: nothing was saved today, so the message must
# not claim today's notes were saved.
new_world
printf '%b' "$LFS_PTR" >"$BR/notes/daily/big.md"
git -C "$BR" add notes/daily/big.md && git -C "$BR" -c core.hooksPath=/dev/null commit -q --no-verify -m earlier
out="$(save 'y')"
t_case 'lfs send with nothing saved today: says nothing was sent'
assert_contains "$out" 'Nothing was sent. Your notes on this computer are unchanged.'
t_case 'lfs send with nothing saved today: no claim about todays notes'
assert_not_contains "$out" "Today's notes are saved"
t_case 'lfs send with nothing saved today: still explains the large files'
assert_contains "$out" 'keeps some large files in a separate store'
t_case 'lfs send with nothing saved today: nothing reached the other place'
assert_eq "$(git -C "$ORIGIN" rev-parse main)" "$(git -C "$OTHER" rev-parse HEAD)"

# A save made right now followed by the same stop keeps the old, true wording.
new_world
printf '%b' "$LFS_PTR" >"$BR/notes/daily/big.md"
git -C "$BR" add notes/daily/big.md && git -C "$BR" -c core.hooksPath=/dev/null commit -q --no-verify -m earlier
printf 'plain\n' >"$BR/notes/daily/ok.md"
out="$(save 'yy')"
t_case 'lfs send after saving today: todays notes are saved, nothing sent'
assert_contains "$out" "Today's notes are saved on this computer, but nothing was sent."

t_finish
