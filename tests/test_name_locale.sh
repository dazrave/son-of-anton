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
export LC_ALL=C.UTF-8

t_finish
