#!/usr/bin/env bash
# Your own name for the assistant (A18, round 2): checking a name gives the
# same answer on every computer, whatever its locale. Each case runs under
# LC_ALL=C, LC_ALL=C.UTF-8 and with every locale variable unset, and must give
# the same result. Everything happens inside this test's own temp folder.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034,SC2059,SC2319
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_BRAIN_LOCK_WAIT=1
t_load
ui_init

BR="$HOME/Work/brain"
CONF="$BR/brain.conf"
mkdir -p "$BR"; git init -q -b main "$BR"; printf 'A=1\n' >"$CONF"
git -C "$BR" add -A && git -C "$BR" commit -q -m first
config_set BRAIN_DIR "$BR"

# in_locale NAME COMMAND...: run the command with that locale in force.
in_locale() {
    local loc="$1"; shift
    case "$loc" in
        unset) unset LC_ALL LANG LC_CTYPE ;;
        *) export LC_ALL="$loc" ;;
    esac
    "$@"
}
why() { _name_clean_into "$1"; _name_why; printf '%s' "$NAME_WHY"; }
cleaned() { _name_clean_into "$1"; printf '%s' "$NAME_CLEAN"; }
rep() { local i out=''; for ((i = 0; i < $2; i++)); do out+="$1"; done; printf '%s' "$out"; }
TOO_LONG='That name is too long. Please use 30 characters or fewer.'
fam=$'\U1F468‍\U1F469‍\U1F467'

# check_all LABEL EXPR... : every locale must give the same answer.
for loc in C C.UTF-8 unset; do
    t_case "[$loc] 30 accented letters are accepted"
    assert_eq "$(in_locale "$loc" why "$(rep é 30)")" ''
    t_case "[$loc] 31 accented letters are refused as too long"
    assert_eq "$(in_locale "$loc" why "$(rep é 31)")" "$TOO_LONG"
    t_case "[$loc] one é alone is accepted"
    assert_eq "$(in_locale "$loc" why 'é')" ''
    t_case "[$loc] 29 letters plus one emoji are accepted (30 characters)"
    assert_eq "$(in_locale "$loc" why "$(rep x 29)🙂")" ''
    t_case "[$loc] 30 letters plus one emoji are refused (31 characters)"
    assert_eq "$(in_locale "$loc" why "$(rep x 30)🙂")" "$TOO_LONG"
    t_case "[$loc] 30 wide characters are accepted, 31 refused"
    assert_eq "$(in_locale "$loc" why "$(rep 界 30)")-$(in_locale "$loc" why "$(rep 界 31)")" "-$TOO_LONG"
    t_case "[$loc] an emoji or a non-Latin letter alone counts as a letter"
    assert_eq "$(in_locale "$loc" why '🙂')|$(in_locale "$loc" why 'я')" '|'
    t_case "[$loc] punctuation alone is still refused"
    assert_eq "$(in_locale "$loc" why '!!!')" 'A name needs at least one letter or number.'
    t_case "[$loc] a family emoji with joiners is kept intact"
    assert_eq "$(in_locale "$loc" cleaned "Fam $fam")" "Fam $fam"
    t_case "[$loc] a heart with a variation selector is kept intact"
    assert_eq "$(in_locale "$loc" cleaned $'a❤️')" $'a❤️'
    t_case "[$loc] a family emoji is 5 characters, so 26 letters and one family are 31 and refused, 25 are fine"
    assert_eq "$(in_locale "$loc" why "$(rep x 25)$fam")-$(in_locale "$loc" why "$(rep x 26)$fam")" "-$TOO_LONG"
    t_case "[$loc] a right-to-left override is stripped"
    assert_eq "$(in_locale "$loc" cleaned $'ab‮cd')" 'abcd'
    t_case "[$loc] every bidirectional formatting character is stripped"
    assert_eq "$(in_locale "$loc" cleaned $'a؜b‎c‏d‪e‫f‬g‭h‮i⁦j⁧k⁨l⁩m')" 'abcdefghijklm'
    t_case "[$loc] the characters next to those are kept (U+200B, U+200D, U+2063, U+206A, U+2029 excluded from the list above)"
    assert_eq "$(in_locale "$loc" cleaned $'a​b‍c⁣d⁪e')" $'a​b‍c⁣d⁪e'
    t_case "[$loc] a name of nothing but bidirectional characters is refused as empty"
    assert_eq "$(in_locale "$loc" why $'‮‏')" 'Please type a name.'
    t_case "[$loc] two-byte C1 controls are stripped, other two-byte characters kept"
    assert_eq "$(in_locale "$loc" cleaned $'a\u0085b\u009fc d·eé')" $'abc d·eé'
    t_case "[$loc] ordinary control characters and spaces are still cleaned"
    assert_eq "$(in_locale "$loc" cleaned $'  a\x01  b\x7f c\t ')" 'a b c'
    t_case "[$loc] A followed by 100 bytes of 0x80 is refused"
    assert_eq "$(in_locale "$loc" why "A$(rep $'\x80' 100)")" 'That name has a character I cannot read. Please type it again.'
    t_case "[$loc] a lone lead byte is refused (at the end and in the middle)"
    assert_eq "$(in_locale "$loc" why $'ab\xc3')|$(in_locale "$loc" why $'a\xe2b')" "$(printf '%s|%s' 'That name has a character I cannot read. Please type it again.' 'That name has a character I cannot read. Please type it again.')"
    t_case "[$loc] a cut-off emoji is refused"
    assert_eq "$(in_locale "$loc" why $'Robo \xf0\x9f\x99')" 'That name has a character I cannot read. Please type it again.'
    t_case "[$loc] a broken sequence hidden next to a good one is still refused"
    assert_eq "$(in_locale "$loc" why $'\xe2\xc3\xa9\x82\xac')" 'That name has a character I cannot read. Please type it again.'
    t_case "[$loc] valid names in four scripts are accepted (Latin, Cyrillic, CJK, emoji)"
    assert_eq "$(in_locale "$loc" why 'Zoë')|$(in_locale "$loc" why 'Антон')|$(in_locale "$loc" why '安東')|$(in_locale "$loc" why 'Bot 🙂')" '|||'
    t_case "[$loc] line and paragraph separators (U+2028, U+2029) are removed"
    assert_eq "$(in_locale "$loc" cleaned $'a\u2028b\u2029c')" 'abc'
done

# A name saved under one locale reads back the same under another.
printf 'NAME=%s\n' "$(rep é 30)" >"$CONF"
for loc in C.UTF-8 C unset; do
    t_case "[$loc] a 30 letter accented name saved by a UTF-8 computer reads back the same"
    in_locale "$loc" name_load
    assert_eq "$SOA_NAME_CUSTOM" "$(rep é 30)"
done
printf 'NAME=Robo %s\n' "$fam" >"$CONF"
for loc in C C.UTF-8 unset; do
    t_case "[$loc] a name with a family emoji reads back whole"
    in_locale "$loc" name_load
    assert_eq "$SOA_NAME_CUSTOM" "Robo $fam"
done
for loc in C C.UTF-8; do
    LC_ALL="$loc"; export LC_ALL
    printf 'A=1\n' >"$CONF"; git -C "$BR" commit -qam reset >/dev/null 2>&1
    in_locale "$loc" name_save "Zoë $fam" >/dev/null
    t_case "[$loc] saving writes the same bytes in every locale"
    assert_eq "$(grep '^NAME=' "$CONF" | od -An -tx1 | tr -d ' \n')" "$(printf 'NAME=Zoë %s\n' "$fam" | od -An -tx1 | tr -d ' \n')"
done

# A hand-edited NAME that is not well-formed UTF-8 falls back silently, in every locale.
for loc in C C.UTF-8 unset; do
    printf 'NAME=A%s\n' "$(rep $'\x80' 100)" >"$CONF"
    in_locale "$loc" name_load
    t_case "[$loc] read: a NAME of A and 100 stray bytes falls back to the original name"
    assert_eq "$(soa_name)-$(name_is_custom && echo custom)" 'Son of Anton-'
done

# The shared writer's own check is byte based: the same under every locale.
for loc in C C.UTF-8 unset; do
    printf 'A=1\n' >"$CONF"; git -C "$BR" commit -qam reset >/dev/null 2>&1
    in_locale "$loc" brain_conf_put 'sep' $'X=a\u2028b' >/dev/null 2>&1; rc=$?
    t_case "[$loc] writer: a value holding U+2028 is accepted"
    assert_eq "$rc-$(grep -c '^X=' "$CONF")" '0-1'
    in_locale "$loc" brain_conf_put 'c1' $'Z=a\u0085b' >/dev/null 2>&1; rc=$?
    t_case "[$loc] writer: a value holding U+0085 (a control only in some locales) is accepted the same way everywhere"
    assert_eq "$rc-$(grep -c '^Z=' "$CONF")" '0-1'
    for bad in $'Y=a\nb' $'Y=a\tb' $'Y=a\rb' $'Y=a\x7fb'; do
        in_locale "$loc" brain_conf_put 'bad' "$bad" >/dev/null 2>&1; rc=$?
        t_case "[$loc] writer: a value with a control byte ($(printf '%s' "${bad#Y=}" | od -An -tx1 | tr -d ' \n')) is refused"
        assert_eq "$rc-$(grep -c '^Y=' "$CONF")" '1-0'
    done
done
export LC_ALL=C.UTF-8

t_finish
