#!/usr/bin/env bash
# Saved keys: hidden input, exact round trip, owner-only modes, no leaks,
# removal, and two writers at once.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
t_load

dir="$XDG_CONFIG_HOME/son-of-anton"
file="$dir/keys"
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
weird='ab c "q" '"'"'z'"'"' $HOME $(touch '"$T_TMP"'/PWNED) `id` \ back\\n * ; & | #end'

t_case 'keys.sh is loaded by setup-ai.sh'
declare -F keys_set >/dev/null; assert_rc $? 0
t_case 'no keys at first'
assert_eq "$(keys_list)" ''
t_case 'keys_get of a missing key fails'
keys_get SOME_KEY >/dev/null; assert_rc $? 1

t_case 'a key with spaces, quotes, dollar, backslashes and more is saved'
out="$(printf '%s\n' "$weird" | keys_set MY_KEY 2>&1)"; rc=$?
assert_rc "$rc" 0
t_case 'typing the key shows nothing of it'
assert_not_contains "$out" 'ab c'
t_case 'the key comes back exactly'
assert_eq "$(keys_get MY_KEY)" "$weird"
t_case 'a $(...) in a key is never run'
[ ! -e "$T_TMP/PWNED" ] && t_ok || t_bad 'the key was executed'
t_case 'the folder is owner-only (700)'
assert_eq "$(mode "$dir")" '700'
t_case 'the file is owner-only (600)'
assert_eq "$(mode "$file")" '600'
t_case 'keys_list shows names, never values'
assert_eq "$(keys_list)" 'MY_KEY'
t_case 'saving the same name again replaces it'
printf '%s\n' 'second' | keys_set MY_KEY >/dev/null 2>&1
assert_eq "$(keys_get MY_KEY)" 'second'
t_case 'and keeps one line for it'
assert_eq "$(grep -c '^MY_KEY=' "$file")" '1'
t_case 'a key that is only spaces inside survives'
printf '%s\n' '  lead and trail  ' | keys_set SPACEY >/dev/null 2>&1
assert_eq "$(keys_get SPACEY)" '  lead and trail  '
t_case 'the file is still 600 after a second write'
assert_eq "$(mode "$file")" '600'
t_case 'a loose folder mode is tightened again'
chmod 755 "$dir"; printf 'x\n' | keys_set ANOTHER >/dev/null 2>&1
assert_eq "$(mode "$dir")" '700'

t_case 'an empty key is refused'
printf '\n' | keys_set EMPTY_ONE >/dev/null 2>&1; assert_rc $? 1
t_case 'end of input is refused'
keys_set NOTHING_HERE </dev/null >/dev/null 2>&1; assert_rc $? 1
t_case 'a bad name is refused'
printf 'x\n' | keys_set 'bad name' >/dev/null 2>&1; assert_rc $? 1
t_case 'a name that looks like a flag is refused'
printf 'x\n' | keys_set '--x' >/dev/null 2>&1; assert_rc $? 1
t_case 'a lower-case name is refused'
printf 'x\n' | keys_set my_key >/dev/null 2>&1; assert_rc $? 1
t_case 'nothing was saved for the refused ones'
assert_eq "$(keys_list | tr '\n' ' ')" 'ANOTHER MY_KEY SPACEY '

t_case 'removing a key works'
keys_remove MY_KEY; assert_rc $? 0
t_case 'it is gone'
keys_get MY_KEY >/dev/null; assert_rc $? 1
t_case 'the others stay'
assert_eq "$(keys_get SPACEY)" '  lead and trail  '
t_case 'removing a missing key says no'
keys_remove MY_KEY; assert_rc $? 1
t_case 'the file is still 600 after removing'
assert_eq "$(mode "$file")" '600'
t_case 'a line in the file without = is ignored when reading'
printf 'garbage line\n' >>"$file"
assert_eq "$(keys_list | tr '\n' ' ')" 'ANOTHER SPACEY '

# ---- two writers at once
rm -f "$file"
pids=()
for n in 1 2 3 4 5 6 7 8; do
    ( printf 'value-%s\n' "$n" | keys_set "WRITER_$n" >/dev/null 2>&1 ) &
    pids+=("$!")
done
wait "${pids[@]}"
t_case 'two writers do not lose a key'
assert_eq "$(keys_list | wc -l | tr -d ' ')" '8'
t_case 'and every value is right'
ok=1; for n in 1 2 3 4 5 6 7 8; do [ "$(keys_get "WRITER_$n")" = "value-$n" ] || ok=0; done
[ "$ok" = 1 ] && t_ok || t_bad 'a value was lost'

# ---- handing keys to an AI
rm -f "$file"
prov_fake_key_env() { printf 'FAKE_KEY\nOTHER_KEY\n'; }
PROVIDER_IDS+=(fake); prov_fake_label() { echo Fake; }
printf '%s\n' "$weird" | keys_set FAKE_KEY >/dev/null 2>&1
t_case 'keys_env_for gives NAME=value for the names the AI reads and has saved'
keys_env_for fake
assert_eq "${#KEYS_ENV[@]}:${KEYS_ENV[0]}" "1:FAKE_KEY=$weird"
t_case 'an AI that reads no key gets an empty array'
keys_env_for nosuch; assert_eq "${#KEYS_ENV[@]}" '0'
t_case 'an AI with no saved key gets an empty array'
keys_remove FAKE_KEY; keys_env_for fake; assert_eq "${#KEYS_ENV[@]}" '0'
t_case 'the array can be exported in a subshell without any key in an argument list'
printf '%s\n' "$weird" | keys_set FAKE_KEY >/dev/null 2>&1
keys_env_for fake
got="$( ( export "${KEYS_ENV[@]}"; printf '%s' "$FAKE_KEY" ) )"
assert_eq "$got" "$weird"

# ---- nothing else holds the key
printf '%s\n' "$weird" | keys_set LEAK_CHECK >/dev/null 2>&1
t_case 'the key text is in no other file under the config or state folders'
hits="$(grep -rlF -- 'ab c "q"' "$HOME" 2>/dev/null | grep -v '/keys$' | head -3)"
assert_eq "$hits" ''

# ---- a full chat with a saved key leaves it out of history, logs and output
rm -f "$T_TMP"/providers/*.sh
cp "$SOA_ROOT/providers/gemini.sh" "$T_TMP/providers/"
printf 'SETUP_DONE=yes\nBRAIN_NAME=Test Brain\n' >"$dir/config"
LEAKKEY='AIzaSy"q"$x\\DUMMY123456789012345'
printf '%s\n' "$LEAKKEY" | keys_set GEMINI_API_KEY >/dev/null 2>&1
: >"$STUB_LOG"
t_run_keys '1\n\nx0'
t_case 'a chat started with a saved key shows the key nowhere on screen'
assert_not_contains "$T_OUT" "$LEAKKEY"
t_case 'it is not in history.tsv'
assert_eq "$(grep -cF -- "$LEAKKEY" "$HOME/.local/state/son-of-anton/history.tsv" 2>/dev/null)" '0'
t_case 'it is not in any argument the stub AI logged'
assert_eq "$(grep -cF -- "$LEAKKEY" "$STUB_LOG")" '0'
t_case 'it is not in the brain folder'
assert_eq "$(grep -rlF -- "$LEAKKEY" "$HOME/Work" 2>/dev/null | wc -l | tr -d ' ')" '0'
t_case 'the chat did start'
assert_contains "$(t_stub_log)" 'BIN=gemini'

t_finish
