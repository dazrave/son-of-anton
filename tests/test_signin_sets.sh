#!/usr/bin/env bash
# Sign-in sets (A20): the data. Ids, names, folders, keys per set, and the
# promise that nothing a person types can become a path outside sign-ins/.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
source "$(dirname "$0")/helpers.sh"
source "$(dirname "$0")/signin_world.sh"
signin_world
root="$HOME/.config/son-of-anton/sign-ins"

t_case 'default: no set is current when nothing is chosen'
assert_eq "$(signin_set_current)" ''
t_case 'default: the word default is the default and is not a problem'
SOA_SIGNIN_SET=default; export SOA_SIGNIN_SET
assert_eq "$(signin_set_current)" ''
t_case 'default: asking for it by name raises no problem'
signin_set_problem; assert_rc $? 1
unset SOA_SIGNIN_SET

t_case 'create: a set is made'
signin_set_create work 'My work accounts' 2>/dev/null; assert_rc $? 0
t_case 'create: its folder is mode 700'
assert_eq "$(stat -c %a "$root/work")" '700'
t_case 'create: the folder above is mode 700 too'
assert_eq "$(stat -c %a "$root")" '700'
t_case 'create: it is listed'
assert_eq "$(signin_set_list)" 'work'
t_case 'create: its name is kept'
assert_eq "$(signin_set_name work)" 'My work accounts'
t_case 'create: the name file is private'
assert_eq "$(stat -c %a "$root/work/name")" '600'
t_case 'create: the same id twice is refused'
signin_set_create work 'Again' 2>/dev/null; assert_rc $? 1
t_case 'create: the first name is untouched by the refused one'
assert_eq "$(signin_set_name work)" 'My work accounts'

t_case 'names: control characters and doubled spaces are cleaned like the assistant name'
signin_set_create home $'  Home\x01  and   away \x7f' 2>/dev/null
assert_eq "$(signin_set_name home)" 'Home and away'
t_case 'names: an empty name is refused'
signin_set_create empty '   ' 2>/dev/null; assert_rc $? 1
t_case 'names: and no folder was made for it'
assert_eq "$(find "$root" -maxdepth 1 -name empty | wc -l)" '0'
t_case 'names: a name that is too long is refused'
signin_set_create long "$(printf 'x%.0s' $(seq 1 200))" 2>/dev/null; assert_rc $? 1
t_case 'names: rename works'
signin_set_rename home 'At home' 2>/dev/null; assert_eq "$(signin_set_name home)" 'At home'
t_case 'names: rename of a set that does not exist is refused'
signin_set_rename nothing 'X' 2>/dev/null; assert_rc $? 1

before="$(find "$HOME/.config" -mindepth 1 | sort | tr '\n' ' ')"
for bad in '../x' 'a/b' 'Up' 'default' '' '.' '..' 'has space' "$(printf 'a%.0s' $(seq 1 40))" '-rf' '/abs'; do
    t_case "ids: [$bad] is refused"
    signin_set_create "$bad" 'Name' 2>/dev/null; assert_rc $? 1
done
t_case 'ids: a name that looks like a path never becomes a folder'
signin_set_create okid '../../../evil' 2>/dev/null
assert_eq "$(signin_set_name okid)" '../../../evil'
t_case 'ids: nothing outside sign-ins/ was made by any of that'
after="$(find "$HOME/.config" -mindepth 1 -not -path "$root/okid*" | sort | tr '\n' ' ')"
case "$after" in *evil*|*"$HOME/.config/x"*) t_bad 'a stray path appeared' ;; *) t_ok ;; esac
t_case 'ids: the path of a bad id is refused'
signin_set_path '../x' 2>/dev/null; assert_rc $? 1

t_case 'select: an existing set becomes current'
signin_set_select work
assert_eq "$(signin_set_current)" 'work'
t_case 'select: a missing set is refused and the choice is unchanged'
signin_set_select ghost; rc=$?
assert_eq "$rc:$(signin_set_current)" '1:work'
t_case 'select: default goes back'
signin_set_select default
assert_eq "${SOA_SIGNIN_SET:-none}" 'none'
t_case 'select: a traversal id is refused'
signin_set_select '../..' ; assert_rc $? 1

t_case 'problem: a set that does not exist is a problem and means the default'
SOA_SIGNIN_SET=ghost; export SOA_SIGNIN_SET
signin_set_problem; rc=$?
assert_eq "$rc:$(signin_set_current)" '0:'
t_case 'problem: a traversal value is a problem'
SOA_SIGNIN_SET='../..'; signin_set_problem; assert_rc $? 0
t_case 'problem: a link in place of a set is refused'
mkdir -p "$T_TMP/elsewhere"; ln -s "$T_TMP/elsewhere" "$root/linked"
SOA_SIGNIN_SET=linked; signin_set_problem; assert_rc $? 0
t_case 'list: a link is not listed as a set'
assert_eq "$(signin_set_list | grep -c '^linked$')" '0'
unset SOA_SIGNIN_SET

t_case 'ai folder: made inside the set, mode 700'
d="$(signin_ai_dir work claude)"
assert_eq "$d:$(stat -c %a "$d")" "$root/work/claude:700"
t_case 'ai folder: an id that is not a slug is refused'
signin_ai_dir work '../claude' 2>/dev/null; assert_rc $? 1

# ---- keys and routes belong to the set ----------------------------------
dflt="$HOME/.config/son-of-anton"
printf 'DEFAULT-KEY-VALUE-123456789\n' | keys_set GEMINI_API_KEY >/dev/null 2>&1
routes_set gemini key
sum_before="$(cksum <"$dflt/keys")$(cksum <"$dflt/routes")"
signin_set_select work
t_case 'keys: in a set the default key is not visible'
keys_get GEMINI_API_KEY >/dev/null; assert_rc $? 1
t_case 'keys: in a set the default route is not visible'
assert_eq "$(routes_get gemini)" ''
printf 'WORK-KEY-VALUE-1234567890\n' | keys_set GEMINI_API_KEY >/dev/null 2>&1
routes_set gemini account
t_case 'keys: a key saved in a set is read back in that set'
assert_eq "$(keys_get GEMINI_API_KEY)" 'WORK-KEY-VALUE-1234567890'
t_case 'keys: it lives under the set folder, mode 600'
assert_eq "$(stat -c %a "$root/work/keys")" '600'
t_case 'keys: the set folder is still mode 700'
assert_eq "$(stat -c %a "$root/work")" '700'
t_case 'keys: the default key file was not touched'
assert_eq "$(cksum <"$dflt/keys")$(cksum <"$dflt/routes")" "$sum_before"
signin_set_select default
t_case 'keys: back in the default the old key is still there'
assert_eq "$(keys_get GEMINI_API_KEY)" 'DEFAULT-KEY-VALUE-123456789'
t_case 'keys: and the default route'
assert_eq "$(routes_get gemini)" 'key'
t_case 'keys: no key text is in the set name file or listing'
assert_eq "$(grep -rl 'WORK-KEY-VALUE' "$root" | grep -vc '/keys$')" '0'

# ---- the sign-ins folder and each set folder must be private and real ----------------
signin_set_create tight Tight >/dev/null 2>&1
t_case 'a set folder anybody can open is refused'
chmod 755 "$root/tight"
signin_set_select tight; assert_rc $? 1
( SOA_SIGNIN_SET=tight signin_set_problem ); assert_rc $? 0
t_case '... and not listed'
assert_not_contains "$(signin_set_list)" 'tight'
chmod 700 "$root/tight"
t_case 'a private set folder is fine again'
signin_set_select tight; assert_rc $? 0
signin_set_select default
t_case 'a sign-ins folder anybody can open makes every set unusable'
chmod 755 "$root"
( SOA_SIGNIN_SET=tight signin_set_problem ); assert_rc $? 0
chmod 700 "$root"
t_case 'a sign-ins folder that is a link: refused for use'
mv "$root" "$T_TMP/real-sign-ins"; ln -s "$T_TMP/real-sign-ins" "$root"
( SOA_SIGNIN_SET=tight signin_set_problem ); assert_rc $? 0
t_case 'a sign-ins folder that is a link: no new set is made through it'
signin_set_create viaLink 'Via' >/dev/null 2>&1; assert_rc $? 1
t_case '... and nothing was made behind the link'
assert_eq "$(find "$T_TMP/real-sign-ins" -mindepth 1 -maxdepth 1 -name 'vialink' | wc -l)" '0'
rm -f "$root"; mv "$T_TMP/real-sign-ins" "$root"

t_finish
