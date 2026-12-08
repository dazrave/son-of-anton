#!/usr/bin/env bash
# Messages between AIs: names, ids, headers, cleaning, states (lane 2g).
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
t_load

GOOD_NAME='20261208-140322-voice-to-network-engineer-abcd.md'
ok_yes() { "$@" && echo yes || echo no; }

# ---- names ----
for n in voice network-engineer a 0abc all a-b-c "$(printf 'a%.0s' {1..40})"; do
    t_case "name ok: $n"; assert_eq "$(ok_yes msg_name_ok "$n")" yes
done
for n in '' -x Voice 'a b' 'a/b' '../x' 'a.b' 'é' "$(printf 'a%.0s' {1..41})" $'a\nb' 'a;b' '$x'; do
    t_case "name refused: [$n]"; assert_eq "$(ok_yes msg_name_ok "$n")" no
done

# ---- ids ----
t_case 'strict id: the shape we write'
assert_eq "$(ok_yes msg_id_strict_ok 20261208-140322-voice-to-network-engineer-abcd)" yes
for i in 2026120-140322-voice-to-x-abcd 20261208-140322-Voice-to-x-abcd 20261208-140322-voice-to-x-abc 20261208-140322-voice-to-x-ABCD 20261208-140322-voice-x-abcd 'x.md' '../20261208-140322-a-to-b-abcd'; do
    t_case "strict id refused: $i"; assert_eq "$(ok_yes msg_id_strict_ok "$i")" no
done
t_case 'lenient id: a hand-made name with a wrong time is fine to read'
assert_eq "$(ok_yes msg_id_ok 99999999-999999-voice-to-network-engineer-abcd)" yes
for i in '' .. . 'a.b' 'a/b' '-a' 'a b' 'a;b' '$(x)' 'a`b`' "$(printf 'a%.0s' {1..121})" $'a\nb' '*'; do
    t_case "lenient id refused: [$i]"; assert_eq "$(ok_yes msg_id_ok "$i")" no
done

# ---- file names ----
t_case 'message file: a normal one'
assert_eq "$(ok_yes msg_file_is_message "$GOOD_NAME")" yes
t_case 'message file: README is not a message'
assert_eq "$(ok_yes msg_file_is_message README.md)" no
t_case 'message file: a receipt is not a message'
assert_eq "$(ok_yes msg_file_is_message "x.seen-by-me.md")" no
t_case 'message file: not .md is not a message'
assert_eq "$(ok_yes msg_file_is_message notes.txt)" no
t_case 'receipt: parts are split'
msg_file_is_receipt "abc-1.taken-by-network-engineer.md"
assert_eq "$MSG_R_ID|$MSG_R_KIND|$MSG_R_WHO" 'abc-1|taken|network-engineer'
t_case 'receipt: a bad kind is refused'
assert_eq "$(ok_yes msg_file_is_receipt abc.finished-by-me.md)" no
t_case 'receipt: a bad name is refused'
assert_eq "$(ok_yes msg_file_is_receipt abc.done-by-Me.md)" no
t_case 'receipt: a bad id is refused'
assert_eq "$(ok_yes msg_file_is_receipt 'a b.done-by-me.md')" no
t_case 'receipt name'
assert_eq "$(msg_receipt_name abc 'done' me)" abc.done-by-me.md

# ---- ids we make ----
msg_make_id voice network-engineer
t_case 'made id has the strict shape'
assert_eq "$(ok_yes msg_id_strict_ok "$MSG_NEW_ID")" yes
first="$MSG_NEW_ID"
t_case 'made ids differ in their random letters'
seen_other=no
for _ in 1 2 3 4 5 6 7 8 9 10; do msg_make_id voice x; [ "${MSG_NEW_ID: -4}" != "${first: -4}" ] && seen_other=yes; done
assert_eq "$seen_other" yes

# ---- time ----
t_case 'stamp: shape'
assert_eq "$(ok_yes msg_stamp_ok 2026-12-08T14:03:22Z)" yes
t_case 'stamp: bad shape refused'
assert_eq "$(ok_yes msg_stamp_ok '2026-12-08 14:03:22')" no
t_case 'month: 1970 start'
assert_eq "$(msg_epoch_month 0)" 1970-01
t_case 'month: a known day (2026-12-08T14:03:22Z)'
assert_eq "$(msg_epoch_month "$(date -u -d 2026-12-08T14:03:22Z +%s)")" 2026-12
t_case 'month: a leap day and the day after (2024-02-29, 2024-03-01)'
assert_eq "$(msg_epoch_month "$(date -u -d 2024-02-29T23:59:59Z +%s)")-$(msg_epoch_month "$(date -u -d 2024-03-01T00:00:00Z +%s)")" 2024-02-2024-03
t_case 'month: the last second of a year and the first of the next'
assert_eq "$(msg_epoch_month "$(date -u -d 2025-12-31T23:59:59Z +%s)")-$(msg_epoch_month "$(date -u -d 2026-01-01T00:00:00Z +%s)")" 2025-12-2026-01
t_case 'month: january and february of 2000'
assert_eq "$(msg_epoch_month "$(date -u -d 2000-01-31T12:00:00Z +%s)")-$(msg_epoch_month "$(date -u -d 2000-03-01T00:00:00Z +%s)")" 2000-01-2000-03
t_case 'month: not a number is refused'
assert_eq "$(ok_yes msg_epoch_month abc)" no

# ---- names a person or tool may choose ----
t_case 'chosen name: an ordinary name'; assert_eq "$(ok_yes msg_name_chosen network-engineer)" yes
t_case 'chosen name: all is reserved'; assert_eq "$(ok_yes msg_name_chosen all)" no
t_case 'chosen name: unknown is reserved'; assert_eq "$(ok_yes msg_name_chosen unknown)" no
t_case 'chosen name: a bad shape is refused'; assert_eq "$(ok_yes msg_name_chosen 'Bad Name')" no
t_case 'chosen name: all and unknown are still ordinary names to read'
assert_eq "$(ok_yes msg_name_ok all)$(ok_yes msg_name_ok unknown)" yesyes

# ---- cleaning ----
t_case 'clean: control characters go, new lines and tabs stay'
out="$(msg_clean $'a\x01b\x07c\x1b[31mred\x1b[0m\td\ne\r'; printf x)"
assert_eq "${out%x}" $'abc[31mred[0m\td\ne'
t_case 'clean: no escape byte survives'
case "$out" in *$'\033'*) t_bad 'escape kept' ;; *) t_ok ;; esac
t_case 'clean: a C1 control (CSI) is removed, ordinary accents stay'
out="$(msg_clean $'x\xc2\x9by caf\xc3\xa9 \xc2\xa9')"
assert_eq "$out" $'xy caf\xc3\xa9 \xc2\xa9'
t_case 'clean: text direction switches are removed'
out="$(msg_clean $'a\xe2\x80\xaeb\xe2\x81\xa6c')"
assert_eq "$out" abc
t_case 'clean: one paragraph, spaces squeezed, trimmed'
assert_eq "$(msg_one_paragraph $'  one\n\ntwo\t three  ')" 'one two three'
t_case 'clean: a paragraph is cut at 600 characters'
long="$(msg_one_paragraph "$(printf 'x%.0s' {1..700})")"
assert_eq "${#long}" 600
t_case 'clean: braces, dollars and quotes stay as typed'
assert_eq "$(msg_one_paragraph "Use {{HELPER_NAME}} and \$HOME and \`id\` and \"q\" 'q'")" "Use {{HELPER_NAME}} and \$HOME and \`id\` and \"q\" 'q'"

# ---- compose and parse ----
text="$(msg_compose network-engineer voice '' 'Hello there.')"
msg_parse "$text"
t_case 'parse: round trip to/from/body'
assert_eq "$MSG_P_TO|$MSG_P_FROM|$MSG_P_BODY" $'network-engineer|voice|Hello there.\n'
t_case 'parse: sent is a stamp'
assert_eq "$(ok_yes msg_stamp_ok "$MSG_P_SENT")" yes
t_case 'parse: no re when none given'
assert_eq "$MSG_P_RE" ''
msg_parse "$(msg_compose voice network-engineer 20261208-140322-voice-to-network-engineer-abcd 'Done.')"
t_case 'parse: re is kept when it is a good id'
assert_eq "$MSG_P_RE" 20261208-140322-voice-to-network-engineer-abcd
msg_parse $'to: x\nfrom: y\nre: ../../etc/passwd\n\nhi'
t_case 'parse: a bad re is dropped'
assert_eq "$MSG_P_RE" ''
msg_parse $'To:   Network-Engineer  \nFROM: Voice\nSent: 2026-12-08t14:03:22z\n\nhi'
t_case 'parse: forgiving about case and spaces'
assert_eq "$MSG_P_TO|$MSG_P_FROM|$MSG_P_SENT" 'network-engineer|voice|2026-12-08T14:03:22Z'
msg_parse $'to: not a name!\nfrom: ../x\nsent: yesterday\n\nhi'
t_case 'parse: bad header values fall back to unknown and all'
assert_eq "$MSG_P_TO|$MSG_P_FROM|$MSG_P_SENT" 'all|unknown|'
msg_parse $'Just some words\nover two lines'
t_case 'parse: no header at all'
assert_eq "$MSG_P_TO|$MSG_P_FROM|$MSG_P_BODY" $'all|unknown|Just some words\nover two lines\n'
msg_parse $'to: me\nsubject: odd\nfrom: you\nhello'
t_case 'parse: an unknown header line does not end the header; text may follow with no blank line'
assert_eq "$MSG_P_TO|$MSG_P_FROM|$MSG_P_BODY" $'me|you|hello\n'
msg_parse $'Note: this is not a header\n\nbody'
t_case 'parse: a first line that is not a known header is not a header'
assert_eq "$MSG_P_FROM|$MSG_P_BODY" $'unknown|Note: this is not a header\n\nbody\n'

# ---- helper files ----
msg_helper_parse "$(msg_helper_compose network-engineer claude 'Looks after the wifi and the router.')"
t_case 'helper: round trip'
assert_eq "$MSG_P_NAME|$MSG_P_AI|$MSG_P_BODY" 'network-engineer|claude|Looks after the wifi and the router.'
msg_helper_parse $'name: ../x\nai: $(id)\n\nA job.'
t_case 'helper: a bad name and a bad ai are dropped'
assert_eq "$MSG_P_NAME|$MSG_P_AI|$MSG_P_BODY" '||A job.'

# ---- states ----
t_case 'states: ranks and words'
assert_eq "$(msg_state_word "$(msg_state_rank seen)")|$(msg_state_word "$(msg_state_rank taken)")|$(msg_state_word "$(msg_state_rank 'done')")|$(msg_state_word 0)" 'read|being worked on|done, reply below|sent'

t_finish
