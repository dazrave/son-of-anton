#!/usr/bin/env bash
# How your AI talks (A16): the list of switches, reading and writing TALK and
# TALK_NOTE in brain.conf, the opposites rule, the one-file hook-free commit,
# and the refusals. Everything happens inside this test's own temp folder.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2059,SC2319
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=1
t_load
ui_init

BR="$HOME/Work/brain"
CONF="$BR/brain.conf"
ORIGIN="$T_TMP/origin.git"
MARKS="$T_TMP/hook-marks"

# A fresh brain: a git folder holding brain.conf (given as printf text).
new_brain() {
    rm -rf "$BR" "$ORIGIN" "$MARKS"
    mkdir -p "$BR"
    git init -q -b main "$BR"
    printf "$1" >"$CONF"
    printf 'x\n' >"$BR/other.txt"
    git -C "$BR" add -A && git -C "$BR" commit -q -m first
    config_set BRAIN_DIR "$BR"
}
commits() { git -C "$BR" rev-list --count HEAD; }
# What the file holds, with a marker line at the end so trailing newlines show.
dump() { cat "$CONF"; printf '<end>'; }
set_conf() { printf "$1" >"$CONF"; }

# ---- the list of switches ----------------------------------------------------
t_case 'list: seven switches, in the planned order'
assert_eq "$(talk_ids | tr '\n' ' ')" 'plain detail summary short choices teach honest '
for id in $(talk_ids); do
    t_case "list: $id is a lowercase word"
    [[ "$id" =~ ^[a-z]+$ ]]; assert_rc $? 0
    t_case "list: $id has an instruction file"
    [ -s "$SOA_ROOT/briefs/talk/$id.md" ]; assert_rc $? 0
done
t_case 'list: no instruction file for a switch that is not listed'
extra=''
for f in "$SOA_ROOT"/briefs/talk/*.md; do
    id="${f##*/}"; id="${id%.md}"
    talk_ids | grep -qx "$id" || extra="$extra $id"
done
assert_eq "$extra" ''
t_case 'list: summary tells the AI to still ask before anything risky'
assert_contains "$(talk_instruction summary)" 'ask before anything risky or that cannot be undone'
t_case 'wording: no em dash in the switch files, the two lib files or the contract'
bad="$(grep -l $'\xe2\x80\x94' "$SOA_ROOT"/briefs/talk/*.md "$SOA_ROOT"/lib/talk.sh "$SOA_ROOT"/lib/talk-ui.sh "$SOA_ROOT/docs/CONTRACTS.md" 2>/dev/null)"
assert_eq "$bad" ''

# ---- reading -----------------------------------------------------------------
new_brain 'TALK=plain,bogus,PLAIN,plain,../x,honest, teach,detail\n'
talk_read
t_case 'read: unknown, odd-case, path-like and spaced ids are dropped, duplicates collapse, shipped order'
assert_eq "${TALK_ON[*]}" 'plain detail honest'
set_conf 'TALK=honest,teach,plain\n'; talk_read
t_case 'read: the order shown is the shipped order, not the file order'
assert_eq "${TALK_ON[*]}" 'plain teach honest'
set_conf 'TALK=nothing,else\n'; talk_read
t_case 'read: only unknown ids gives an empty list, not an error'
assert_eq "${#TALK_ON[@]}" '0'
t_case 'read: a file with only unknown ids still counts as having a choice'
talk_has_choice; assert_rc $? 0
set_conf 'TALK=\n'
t_case 'read: an empty TALK= is a choice (the person chose nothing)'
talk_has_choice; assert_rc $? 0
set_conf '# TALK=plain\n'; talk_read
t_case 'read: a commented-out TALK line is not a setting'
talk_has_choice; assert_rc $? 1
t_case 'read: and turns nothing on'
assert_eq "${#TALK_ON[@]}" '0'
set_conf 'OTHER=1\n'
t_case 'read: no TALK line at all is "never asked"'
talk_has_choice; assert_rc $? 1
set_conf 'TALK_NOTE=hello\n'
t_case 'read: a TALK_NOTE line alone does not count as a TALK choice'
talk_has_choice; assert_rc $? 1
set_conf 'TALK=plain\r\n'; talk_read
t_case 'read: a Windows line ending does not spoil an id'
assert_eq "${TALK_ON[*]}" 'plain'

printf 'TALK=plain\n' >"$T_TMP/elsewhere.conf"
rm -f "$CONF"; ln -s "$T_TMP/elsewhere.conf" "$CONF"; talk_read
t_case 'read: a brain.conf that is a link is not read'
assert_eq "${#TALK_ON[@]}" '0'
rm -f "$CONF"

long="$(printf 'x%.0s' $(seq 1 250))"
set_conf "TALK_NOTE=  $long  \\n"; talk_read
t_case 'note read: cut to 200 characters'
assert_eq "${#TALK_NOTE_TEXT}" '200'
set_conf 'TALK_NOTE=  padded line \n'; talk_read
t_case 'note read: spaces at both ends are trimmed'
assert_eq "$TALK_NOTE_TEXT" 'padded line'
set_conf 'TALK_NOTE=tab\there\x01bell\x07end\n'; talk_read
t_case 'note read: control characters are removed'
assert_eq "$TALK_NOTE_TEXT" 'tabherebellend'
set_conf 'TALK_NOTE=a=b # c "q" '"'"'s'"'"' $x `y` {{BRAIN_NAME}} }}\n'; talk_read
t_case 'note read: = # quotes $ backticks and braces are kept as written'
assert_eq "$TALK_NOTE_TEXT" 'a=b # c "q" '"'"'s'"'"' $x `y` {{BRAIN_NAME}} }}'

# ---- the summary -------------------------------------------------------------
set_conf 'OTHER=1\n'
t_case 'summary: nothing chosen'
assert_eq "$(talk_summary)" 'nothing chosen'
set_conf 'TALK=plain,teach\n'
t_case 'summary: the labels of what is on'
assert_eq "$(talk_summary)" 'Plain English, Teach me as I go'
set_conf 'TALK=plain,detail,teach,honest,choices\n'
t_case 'summary: too many to fit becomes a count'
assert_eq "$(talk_summary)" '5 things on'
set_conf 'TALK=\nTALK_NOTE=hi\n'
t_case 'summary: only a note of the person'"'"'s own'
assert_eq "$(talk_summary)" 'my own words'

# ---- opposites ---------------------------------------------------------------
TALK_ON=(plain summary)
out="$(talk_flip detail; printf '|%s' "${TALK_ON[*]}")"
talk_flip detail >/dev/null
t_case 'opposites: turning on detail turns summary off'
assert_eq "${TALK_ON[*]}" 'plain detail'
t_case 'opposites: and says so in one line'
assert_eq "$(printf '%s' "$out" | grep -c 'Turning on Extra detail turned off Just get on with it')" '1'
t_case 'opposites: the notice is a single line'
assert_eq "$(printf '%s' "${out%|*}" | wc -l)" '1'
TALK_ON=(plain detail)
out="$(talk_flip summary)"; talk_flip summary >/dev/null
t_case 'opposites: turning on summary turns detail off (the other direction)'
assert_eq "${TALK_ON[*]}" 'plain summary'
t_case 'opposites: with the notice'
assert_contains "$out" 'Turning on Just get on with it turned off Extra detail'
TALK_ON=(detail)
out="$(talk_flip short)"; talk_flip short >/dev/null
t_case 'opposites: short and detail do not go together either'
assert_eq "${TALK_ON[*]}" 'short'
TALK_ON=(summary short)
out="$(talk_flip detail)"; talk_flip detail >/dev/null
t_case 'opposites: detail switches both of its opposites off'
assert_eq "${TALK_ON[*]}" 'detail'
t_case 'opposites: and names both in one line'
assert_contains "$out" 'turned off Just get on with it and Keep it short, because'
TALK_ON=(summary short)
out="$(talk_flip plain)"; talk_flip plain >/dev/null
t_case 'opposites: summary and short are not opposites of each other'
assert_eq "${TALK_ON[*]}" 'plain summary short'
t_case 'opposites: turning on something with no opposite says nothing'
assert_eq "$out" ''
out="$(talk_flip plain)"; talk_flip plain >/dev/null
t_case 'opposites: turning a switch off says nothing and keeps the others'
assert_eq "${TALK_ON[*]}-$out" 'summary short-'
TALK_ON=(plain)
talk_flip teach >/dev/null; talk_flip honest >/dev/null
t_case 'flip: switches stay in the shipped order'
assert_eq "${TALK_ON[*]}" 'plain teach honest'

# ---- writing: only the two lines change ---------------------------------------
orig='# my settings\n\nNOTES_DIR=notes/daily\n# TALK=old\nOTHER=a=b # not a comment\n  \n'
new_brain "$orig"
talk_save '' plain teach >/dev/null; rc=$?
t_case 'write: saves'
assert_rc "$rc" 0
t_case 'write: a missing TALK line is added at the end, every other byte stays'
assert_eq "$(dump)" "$(printf "$orig"; printf 'TALK=plain,teach\n<end>')"
t_case 'write: with an empty note and no note line, no TALK_NOTE line is added'
assert_not_contains "$(cat "$CONF")" 'TALK_NOTE'
t_case 'write: the commented # TALK= line is left alone'
assert_contains "$(cat "$CONF")" '# TALK=old'
talk_save 'my words' honest plain >/dev/null
t_case 'write: a first note is added, TALK is replaced in its own place'
assert_eq "$(dump)" "$(printf "$orig"; printf 'TALK=plain,honest\nTALK_NOTE=my words\n<end>')"
talk_save '' >/dev/null
t_case 'write: choosing nothing writes an empty TALK= (different from never asked)'
assert_contains "$(cat "$CONF")" $'\nTALK=\n'
t_case 'write: an existing note line is emptied, not removed'
assert_contains "$(dump)" $'\nTALK_NOTE=\n<end>'
t_case 'write: so the brain now reads as chosen-nothing'
talk_has_choice; assert_rc $? 0
talk_save 'x' bogus plain plain nonsense >/dev/null
t_case 'write: ids that are not shipped are never written, duplicates collapse'
assert_contains "$(cat "$CONF")" $'\nTALK=plain\n'

new_brain 'A=1\nTALK=teach\nB=2\nTALK=plain\nTALK_NOTE=one\nTALK_NOTE=two\nC=3'
talk_save 'new' short >/dev/null
t_case 'write: only the first TALK and first TALK_NOTE lines are replaced; no trailing newline stays so'
assert_eq "$(dump)" "$(printf 'A=1\nTALK=short\nB=2\nTALK=plain\nTALK_NOTE=new\nTALK_NOTE=two\nC=3<end>')"
new_brain 'A=1\nB=2'
talk_save '' plain >/dev/null
t_case 'write: a file with no final newline gets one before the added line'
assert_eq "$(dump)" "$(printf 'A=1\nB=2\nTALK=plain\n<end>')"
new_brain 'A=1\r\nTALK=plain\r\nB=2\r\n'
talk_save 'n' teach >/dev/null
t_case 'write: Windows line endings are kept on every line, including the replaced one'
assert_eq "$(dump)" "$(printf 'A=1\r\nTALK=teach\r\nB=2\r\nTALK_NOTE=n\n<end>')"

new_brain 'A=1\n'
talk_save '' >/dev/null
t_case 'write: choosing nothing in a brain with no TALK line adds an empty TALK='
assert_eq "$(dump)" "$(printf 'A=1\nTALK=\n<end>')"
talk_save "  $long  " plain >/dev/null
t_case 'note write: cut to 200 characters and trimmed'
talk_read; assert_eq "${#TALK_NOTE_TEXT}" '200'
talk_save "$(printf 'one\x01 two\x07')" plain >/dev/null
t_case 'note write: control characters are removed'
talk_read; assert_eq "$TALK_NOTE_TEXT" 'one two'
talk_save "$(printf 'line one\nline two')" plain >/dev/null
t_case 'note write: it is always one line in the file'
assert_eq "$(grep -c '^TALK_NOTE=' "$CONF")" '1'
for sample in 'a=b' 'x # y' 'cost $5 and $(whoami)' 'back`tick`' 'say "hi" and '"'"'bye'"'"'' '{{BRAIN_NAME}} {{' '}} and }}' 'C:\path\to'; do
    talk_save "$sample" plain >/dev/null; talk_read
    t_case "note round trip: [$sample]"
    assert_eq "$TALK_NOTE_TEXT" "$sample"
done

new_brain 'TALK=plain\nTALK_NOTE=same\n'
before="$(commits)"
talk_save 'same' plain >/dev/null; rc=$?
t_case 'write: saving what is already there changes nothing and makes no commit'
assert_eq "$rc-$(commits)" "0-$before"
t_case 'write: no temporary file is left behind'
assert_eq "$(find "$BR" -maxdepth 1 -name '.brain.conf.*' | wc -l | tr -d ' ')" '0'

# ---- the commit: one file, hooks off, no push ----------------------------------
new_brain '# conf\nNOTES_DIR=notes\n'
git init -q --bare "$ORIGIN"
git -C "$BR" remote add origin "$ORIGIN"
git -C "$BR" push -q origin main 2>/dev/null
mkdir -p "$BR/.git/hooks"
for hook in pre-commit commit-msg post-commit prepare-commit-msg; do
    printf '#!/bin/sh\necho %s >>"%s"\n' "$hook" "$MARKS" >"$BR/.git/hooks/$hook"
    chmod +x "$BR/.git/hooks/$hook"
done
printf 'staged\n' >"$BR/staged.txt"; git -C "$BR" add staged.txt
printf 'dirty\n' >"$BR/other.txt"
printf 'new\n' >"$BR/untracked.txt"
before="$(commits)"
talk_save 'hello' plain summary >/dev/null; rc=$?
t_case 'commit: one new commit'
assert_eq "$rc-$(commits)" "0-$((before + 1))"
t_case 'commit: it holds exactly brain.conf'
assert_eq "$(git -C "$BR" show --name-only --format= HEAD)" 'brain.conf'
t_case 'commit: the message is the plain one'
assert_eq "$(git -C "$BR" log -1 --format=%s)" 'Change how my AI talks to me'
t_case 'commit: no hook ran (all four would have left a mark)'
[ ! -e "$MARKS" ]; assert_rc $? 0
t_case 'commit: a file someone else had staged is still staged, not committed'
assert_eq "$(git -C "$BR" diff --cached --name-only)" 'staged.txt'
t_case 'commit: a changed file and a new file are left as they were'
assert_eq "$(git -C "$BR" status --porcelain | grep -v staged.txt | sort | tr '\n' ' ')" ' M other.txt ?? untracked.txt '
t_case 'commit: nothing is sent to GitHub'
assert_eq "$(git -C "$ORIGIN" rev-list --count main)" '1'
t_case 'commit: the working file matches the commit'
git -C "$BR" diff --quiet HEAD -- brain.conf; assert_rc $? 0

# A brain.conf the brain has never held is added, and only it.
new_brain 'A=1\n'
git -C "$BR" rm -q --cached brain.conf && git -C "$BR" commit -q -m 'drop conf'
before="$(commits)"
talk_save '' plain >/dev/null
t_case 'commit: a brain.conf that was never committed is added by this one commit'
assert_eq "$(commits)-$(git -C "$BR" show --name-only --format= HEAD)" "$((before + 1))-brain.conf"

# ---- a failed commit puts the file back ---------------------------------------
fail_setup() {
    new_brain "$1"
    git -C "$BR" rev-parse HEAD >"$BR/.git/MERGE_HEAD"
}
orig='# keep\nTALK=teach\nTALK_NOTE=old\nZ=1\n'
fail_setup "$orig"
before="$(commits)"
out="$(talk_save 'new words' plain 2>&1)"; rc=$?
t_case 'failed commit: reports failure'
assert_rc "$rc" 1
t_case 'failed commit: says plainly nothing was changed'
assert_contains "$out" 'Nothing was changed'
t_case 'failed commit: brain.conf is back exactly as it was'
assert_eq "$(dump)" "$(printf "$orig"; printf '<end>')"
t_case 'failed commit: no commit was made'
assert_eq "$(commits)" "$before"
t_case 'failed commit: nothing is left staged and no temporary file stays'
assert_eq "$(git -C "$BR" diff --cached --name-only | wc -l | tr -d ' ')-$(find "$BR" -maxdepth 1 -name '.brain.conf.*' | wc -l | tr -d ' ')" '0-0'
new_brain 'A=1\n'
git -C "$BR" rm -q --cached brain.conf && git -C "$BR" commit -q -m 'drop conf'
git -C "$BR" rev-parse HEAD >"$BR/.git/MERGE_HEAD"
talk_save '' plain >/dev/null 2>&1
t_case 'failed commit: a never-committed brain.conf is put back and not left staged'
assert_eq "$(dump)-$(git -C "$BR" ls-files --cached -- brain.conf | wc -l | tr -d ' ')" "$(printf 'A=1\n<end>')-0"

# ---- refusals ------------------------------------------------------------------
new_brain 'TALK=plain\n'
printf 'TALK=plain\n' >"$T_TMP/real.conf"
rm -f "$CONF"; ln -s "$T_TMP/real.conf" "$CONF"
before="$(commits)"
out="$(talk_save 'n' teach 2>&1)"; rc=$?
t_case 'refuse: a brain.conf that is a link'
assert_rc "$rc" 1
t_case 'refuse: link: says so and that nothing changed'
assert_contains "$out" 'is a link, so I will not change it. Nothing was changed.'
t_case 'refuse: link: the file it points to is untouched'
assert_eq "$(cat "$T_TMP/real.conf")" 'TALK=plain'
t_case 'refuse: link: still a link, no commit, no temporary file'
assert_eq "$([ -L "$CONF" ] && echo link)-$(commits)-$(find "$BR" -maxdepth 1 -name '.brain.conf.*' | wc -l | tr -d ' ')" "link-$before-0"

new_brain 'TALK=plain\n'
config_set BRAIN_DIR "$T_TMP/no-such-folder"
out="$(talk_save 'n' teach 2>&1)"; rc=$?
t_case 'refuse: the brain folder is missing'
assert_rc "$rc" 1
t_case 'refuse: missing folder: says so'
assert_contains "$out" 'I cannot find your brain folder. Nothing was changed.'
t_case 'refuse: missing folder: plain message and nothing created'
assert_eq "$([ -e "$T_TMP/no-such-folder" ] && echo made)-$(printf '%s' "$out" | grep -c 'Nothing was changed')" '-1'
config_set BRAIN_DIR "$BR"

if [ "$(id -u)" -ne 0 ]; then
    new_brain 'TALK=plain\n'
    chmod a-w "$CONF"
    out="$(talk_save 'n' teach 2>&1)"; rc=$?
    t_case 'refuse: a brain.conf that cannot be written'
    assert_rc "$rc" 1
    t_case 'refuse: unwritable file: says so'
    assert_contains "$out" 'cannot be written to. Nothing was changed.'
    t_case 'refuse: unwritable file: nothing changed'
    assert_eq "$(cat "$CONF")" 'TALK=plain'
    chmod u+w "$CONF"
    chmod a-w "$BR"
    out="$(talk_save 'n' teach 2>&1)"; rc=$?
    chmod u+w "$BR"
    t_case 'refuse: a brain folder that cannot be written'
    assert_rc "$rc" 1
    t_case 'refuse: unwritable folder: says so'
    assert_contains "$out" 'cannot be written to. Nothing was changed.'
    t_case 'refuse: unwritable folder: nothing changed, nothing left over'
    assert_eq "$(cat "$CONF")-$(find "$BR" -maxdepth 1 -name '.brain.conf.*' | wc -l | tr -d ' ')" 'TALK=plain-0'
fi

new_brain 'TALK=plain\n'
rm -rf "$BR/.git"
out="$(talk_save 'n' teach 2>&1)"; rc=$?
t_case 'refuse: a folder that is not a git brain'
assert_rc "$rc" 1
t_case 'refuse: not a git brain: says so'
assert_contains "$out" 'Your brain is not ready for saving yet. Nothing was changed.'
t_case 'refuse: not a git brain: file untouched'
assert_eq "$(cat "$CONF")" 'TALK=plain'

# ---- a write that fails must never be reported as success (round 2, item 1)
# Shims in this test's own bin folder: while SHIM_FULL is set, the temporary
# file is a link to /dev/full (every write to it fails; SHIM_FULL names a marker
# file so only the first mktemp is shimmed) and cp does nothing.
cat >"$T_TMP/bin/mktemp" <<'EOS'
#!/bin/sh
if [ -n "$SHIM_FULL" ] && [ ! -e "$SHIM_FULL" ]; then
    : >"$SHIM_FULL"
    f="${1%/*}/.brain.conf.shim"
    ln -s /dev/full "$f" && printf '%s\n' "$f"
elif [ -n "$RETARGET_LINK" ] && [ ! -e "$RETARGET_LINK.done" ]; then
    : >"$RETARGET_LINK.done"
    t="$(/usr/bin/mktemp "$@")" && ln -sfn "$RETARGET_TO" "$RETARGET_LINK" && printf '%s\n' "$t"
else
    exec /usr/bin/mktemp "$@"
fi
EOS
cat >"$T_TMP/bin/cp" <<'EOS'
#!/bin/sh
[ -n "$SHIM_FULL" ] && exit 0
exec /bin/cp "$@"
EOS
chmod +x "$T_TMP/bin/mktemp" "$T_TMP/bin/cp"; hash -r
new_brain 'TALK=plain\nZ=1\n'
before="$(commits)"
out="$(SHIM_FULL="$T_TMP/shim-used" talk_save '' teach 2>&1)"; rc=$?
t_case 'failed write: reports failure, not success'
assert_rc "$rc" 1
t_case 'failed write: brain.conf is byte-identical'
assert_eq "$(dump)" "$(printf 'TALK=plain\nZ=1\n<end>')"
t_case 'failed write: no temporary file is left (the link included)'
assert_eq "$(find "$BR" -maxdepth 1 -name '.brain.conf.*' | wc -l | tr -d ' ')" '0'
t_case 'failed write: no commit was made'
assert_eq "$(commits)" "$before"
t_case 'failed write: says nothing was changed'
assert_contains "$out" 'Nothing was changed'
t_case 'failed write: the same save works once writes work again'
talk_save 'n' teach >/dev/null; assert_rc $? 0

# ---- a brain reached through a linked folder (round 2, item 2)
new_brain 'TALK=plain\n'
LINK="$T_TMP/linked-brain"
ln -s "$BR" "$LINK"
config_set BRAIN_DIR "$LINK"
before="$(commits)"
talk_save 'via link' honest >/dev/null; rc=$?
t_case 'linked folder: a brain reached through a linked folder saves'
assert_eq "$rc-$(grep '^TALK=' "$CONF")" '0-TALK=honest'
t_case 'linked folder: the commit lands in the real repository, holding brain.conf only'
assert_eq "$(commits)-$(git -C "$BR" show --name-only --format= HEAD)" "$((before + 1))-brain.conf"
t_case 'linked folder: the link itself is still a link, no temporary file left'
assert_eq "$([ -L "$LINK" ] && echo link)-$(find "$BR" -maxdepth 1 -name '.brain.conf.*' | wc -l | tr -d ' ')" 'link-0'
# The link is pointed somewhere else while the save is half way: every step
# must stay on the folder that was resolved at the start.
new_brain 'TALK=plain\n'
DECOY="$T_TMP/decoy"; rm -rf "$DECOY"; mkdir "$DECOY"; git init -q -b main "$DECOY"
printf 'TALK=teach\n' >"$DECOY/brain.conf"; git -C "$DECOY" add -A; git -C "$DECOY" commit -q -m d
rm -f "$LINK"; ln -s "$BR" "$LINK"; config_set BRAIN_DIR "$LINK"
before="$(commits)"
RETARGET_LINK="$LINK" RETARGET_TO="$DECOY" talk_save '' honest >/dev/null; rc=$?
t_case 'linked folder: a link moved mid-save does not move the save'
assert_eq "$rc-$(grep '^TALK=' "$CONF")-$(commits)" "0-TALK=honest-$((before + 1))"
t_case 'linked folder: the other repository was not touched'
assert_eq "$(cat "$DECOY/brain.conf")-$(git -C "$DECOY" rev-list --count HEAD)-$(find "$DECOY" -maxdepth 1 -name '.brain.conf.*' | wc -l | tr -d ' ')" 'TALK=teach-1-0'
rm -f "$LINK"; ln -s "$BR" "$LINK"
printf 'TALK=plain\n' >"$T_TMP/real2.conf"
rm -f "$CONF"; ln -s "$T_TMP/real2.conf" "$CONF"
out="$(talk_save 'n' teach 2>&1)"; rc=$?
t_case 'linked folder: brain.conf itself a link is still refused'
assert_eq "$rc-$(cat "$T_TMP/real2.conf")" '1-TALK=plain'
config_set BRAIN_DIR "$BR"

# ---- opposites never reach the brief together (round 2, item 3)
new_brain 'A=1\n'
for clash in 'detail,summary:summary' 'detail,short:short' 'detail,summary,short:summary short' 'summary,detail,plain:plain summary'; do
    set_conf "TALK=${clash%%:*}\n"; talk_read
    t_case "read: [${clash%%:*}] resolves to [${clash#*:}] (the quieter choice wins)"
    assert_eq "${TALK_ON[*]}" "${clash#*:}"
done
set_conf 'TALK=detail,summary\n'
t_case 'read: resolving a clash never rewrites the file'
talk_read; assert_eq "$(dump)" "$(printf 'TALK=detail,summary\n<end>')"
new_brain 'TALK=plain\n'
talk_save '' detail summary >/dev/null
t_case 'write: a clashing set is never written to the file'
assert_eq "$(grep '^TALK=' "$CONF")" 'TALK=summary'

# ---- the brain lock -------------------------------------------------------------
new_brain 'TALK=plain\n'
rm -f "$T_TMP/held" "$T_TMP/release"
holder() { : >"$T_TMP/held"; while [ ! -e "$T_TMP/release" ]; do sleep 0.1; done; }
( soa_with_lock brain 10 holder ) &
holder_pid=$!
t_wait_for test -e "$T_TMP/held"
before="$(commits)"
out="$(talk_save 'n' teach 2>&1)"; rc=$?
: >"$T_TMP/release"; wait "$holder_pid"
t_case 'lock: while the brain is busy the save gives up with status 75'
assert_rc "$rc" 75
t_case 'lock: and says the plain launcher message'
assert_contains "$out" 'Your brain is being updated just now. Please try again in a moment.'
t_case 'lock: nothing was written and nothing committed'
assert_eq "$(cat "$CONF")-$(commits)" "TALK=plain-$before"
talk_save 'n' teach >/dev/null; rc=$?
t_case 'lock: once it is free the same save works'
assert_rc "$rc" 0

t_finish
