#!/usr/bin/env bash
# Saved keys: hidden input, exact round trip, owner-only modes, no leaks,
# removal, and two writers at once.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329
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
routes_set fake key
printf '%s\n' "$weird" | keys_set FAKE_KEY >/dev/null 2>&1
t_case 'keys_env_for gives NAME=value for the names the AI reads and has saved'
keys_env_for fake
assert_eq "${#KEYS_ENV[@]}:${KEYS_ENV[0]}" "1:FAKE_KEY=$weird"
t_case 'an AI that reads no key gets an empty array'
keys_env_for nosuch; assert_eq "${#KEYS_ENV[@]}" '0'
t_case 'an AI with no saved key gets an empty array'
keys_remove FAKE_KEY; keys_env_for fake; assert_eq "${#KEYS_ENV[@]}" '0'
t_case 'keys_run_with gives the command the key in its environment'
printf '%s\n' "$weird" | keys_set FAKE_KEY >/dev/null 2>&1
got="$(keys_run_with fake bash -c 'printf %s "$FAKE_KEY"')"
assert_eq "$got" "$weird"
t_case 'and exports nothing in the caller'
assert_eq "${FAKE_KEY:-unset}" 'unset'
t_case 'the command status comes back'
keys_run_with fake bash -c 'exit 7'; assert_rc $? 7
t_case 'another AI gets nothing'
routes_set other key
assert_eq "$(keys_run_with other bash -c 'printf "[%s]" "${FAKE_KEY:-}"')" '[]'
t_case 'on the account route nothing is handed over'
routes_set fake account
assert_eq "$(keys_run_with fake bash -c 'printf "[%s]" "${FAKE_KEY:-}"')" '[]'
routes_set fake key

# ---- an empty key list prints nothing (bare export would print the environment)
keys_remove FAKE_KEY
export PLANTED_PARENT_SECRET=hunter2-parent-secret
t_case 'with no key saved keys_run_with prints no environment'
out="$(keys_run_with fake true 2>&1)"
assert_eq "$out" ''
t_case 'and keys_env_for leaves the array empty'
keys_env_for fake; assert_eq "${#KEYS_ENV[@]}" '0'
t_case 'a planted parent secret never appears when there is no key'
out="$(keys_run_with fake true 2>&1; keys_env_for fake 2>&1)"
assert_not_contains "$out" 'hunter2-parent-secret'
t_case 'a command that prints its environment still only sees the parent as before'
assert_contains "$(keys_run_with fake bash -c 'printf %s "$PLANTED_PARENT_SECRET"')" 'hunter2-parent-secret'
unset PLANTED_PARENT_SECRET
printf '%s\n' "$weird" | keys_set FAKE_KEY >/dev/null 2>&1

# ---- tracing never shows a key
trace="$T_TMP/trace.out"; : >"$T_TMP/trace.all"
SECRET='TRACE-SECRET-aaaaaaaaaaaa'
run_traced() {
    : >"$trace"
    exec 9>"$trace"
    BASH_XTRACEFD=9
    set -x
    "$@"
    local rc=$?
    set +x
    exec 9>&-
    cat "$trace" >>"$T_TMP/trace.all"
    unset BASH_XTRACEFD
    return $rc
}
t_case 'keys_set under set -x leaves the typed key out of the trace'
run_traced keys_set TRACED_ONE <<<"$SECRET" >/dev/null 2>"$T_TMP/trace.err"
assert_eq "$(grep -cF -- "$SECRET" "$trace" "$T_TMP/trace.err" | tr -d '\n')" "$trace:0$T_TMP/trace.err:0"
t_case 'it was saved'
assert_eq "$(keys_get TRACED_ONE)" "$SECRET"
t_case 'keys_run_with under set -x leaves the key out of the trace'
routes_set fake key; printf '%s\n' "$SECRET" | keys_set FAKE_KEY >/dev/null 2>&1
run_traced keys_run_with fake true 2>"$T_TMP/trace.err"
assert_eq "$(grep -cF -- "$SECRET" "$trace" "$T_TMP/trace.err" | tr -d '\n')" "$trace:0$T_TMP/trace.err:0"
t_case 'keys_env_for, keys_get, keys_check and keys_remove under set -x too'
{
    run_traced keys_env_for fake
    run_traced keys_check FAKE_KEY '^TRACE'
    run_traced keys_get FAKE_KEY >/dev/null
    run_traced keys_remove TRACED_ONE
} 2>"$T_TMP/trace.err"
assert_eq "$(grep -cF -- "$SECRET" "$T_TMP/trace.all" "$T_TMP/trace.err" | tr -d '\n')" "$T_TMP/trace.all:0$T_TMP/trace.err:0"
t_case 'the caller tracing setting is put back afterwards'
case "$-" in *x*) t_bad 'tracing left on' ;; *) t_ok ;; esac
exec 8>/dev/null; BASH_XTRACEFD=8; set -x; keys_check FAKE_KEY '^TRACE' 2>/dev/null; case "$-" in *x*) set +x; t_ok ;; *) t_bad 'tracing was lost' ;; esac
unset BASH_XTRACEFD; exec 8>&-
keys_check FAKE_KEY '^TRACE'; assert_rc $? 0
t_case 'keys_check says no for a different shape, and never prints the value'
out="$(keys_check FAKE_KEY '^nope' 2>&1)"; rc=$?
assert_eq "$rc:$out" '1:'

# ---- a failed write never replaces good keys
printf '%s\n' 'good-key-1' | keys_set GOOD_ONE >/dev/null 2>&1
before="$(cat "$file")"
MVLOG="$T_TMP/mv.log"; : >"$MVLOG"
mv() { echo MV >>"$MVLOG"; command mv "$@"; }
# The temporary file is a link inside the sandbox that leads to /dev/full: every
# write to it fails with "no space left", and the code's own clean-up (rm -f)
# removes the link, never the device.
mktemp() { rm -f -- "$T_TMP/full.tmp"; ln -s /dev/full "$T_TMP/full.tmp" && printf '%s\n' "$T_TMP/full.tmp"; }
t_case 'a write that fails (disk full) reports failure'
printf '%s\n' 'new-key-2' | keys_set NEW_ONE >/dev/null 2>&1; assert_rc $? 1
t_case 'and nothing was moved over the old file'
assert_eq "$(cat "$MVLOG")" ''
t_case 'and the old keys are exactly as they were'
assert_eq "$(cat "$file")" "$before"
t_case 'a removal on a full disk fails too and keeps the old file'
keys_remove GOOD_ONE; assert_rc $? 1
assert_eq "$(cat "$file")" "$before"
unset -f mktemp
mkdir -p "$T_TMP/ro"
t_case 'a move that fails reports failure and leaves no temporary file'
mv() { return 1; }
printf '%s\n' 'new-key-3' | keys_set NEW_TWO >/dev/null 2>&1; assert_rc $? 1
unset -f mv
assert_eq "$(find "$dir" -name 'keys.*' | wc -l | tr -d ' ')" '0'
t_case 'and the old keys are still intact'
assert_eq "$(cat "$file")" "$before"
t_case 'a keys file that cannot be read is not overwritten'
chmod 000 "$file"
printf '%s\n' 'new-key-4' | keys_set NEW_THREE >/dev/null 2>&1; rc=$?
chmod 600 "$file"
assert_rc "$rc" 1
t_case 'and still holds the old keys'
assert_eq "$(cat "$file")" "$before"

# ---- an interrupted rewrite leaves no secret behind and keeps the caller traps
trap 'echo CALLER' TERM
mv() { kill -TERM "$BASHPID"; sleep 1; }
t_case 'an interrupted rewrite reports failure'
printf '%s\n' 'new-key-5' | keys_set NEW_FOUR >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && t_ok || t_bad 'reported success'
unset -f mv
t_case 'it leaves no keys.XXXXXX file behind'
assert_eq "$(find "$dir" -name 'keys.*' | wc -l | tr -d ' ')" '0'
t_case 'the old keys are untouched'
assert_eq "$(cat "$file")" "$before"
t_case 'the caller TERM trap is still the caller one'
assert_eq "$(trap -p TERM)" "trap -- 'echo CALLER' SIGTERM"
trap - TERM
t_case 'the caller status is not changed by a later successful save'
printf '%s\n' 'ok-key-6' | keys_set OK_SIX >/dev/null 2>&1; assert_rc $? 0

# ---- one line only
t_case 'a two-line paste is refused'
out="$(printf 'first-line-key\nsecond-line\n' | keys_set TWO_LINES 2>&1)"; rc=$?
assert_rc "$rc" 1
t_case 'it says so plainly'
assert_contains "$out" 'more than one line'
t_case 'and nothing at all was saved'
keys_get TWO_LINES >/dev/null; assert_rc $? 1
t_case 'the leftover lines do not answer a later question'
left="$(printf 'one\ntwo\nthree\n' | { keys_set THREE_LINES >/dev/null 2>&1; IFS= read -r -t 1 next; printf '[%s]' "${next:-}"; })"
assert_eq "$left" '[]'
t_case 'one line with no final newline is fine'
printf 'lone-key-7' | keys_set LONE >/dev/null 2>&1; assert_rc $? 0
assert_eq "$(keys_get LONE)" 'lone-key-7'

# ---- routes
t_case 'no route chosen at first'
rm -f "$dir/routes"; assert_eq "$(routes_get fake)" ''
t_case 'a route is remembered'
routes_set fake existing; assert_eq "$(routes_get fake)" 'existing'
t_case 'the routes file is 600 and the folder 700'
assert_eq "$(mode "$dir/routes"):$(mode "$dir")" '600:700'
t_case 'a bad route or AI name is refused'
routes_set fake bogus; r1=$?; routes_set 'Bad Name' key; r2=$?
assert_eq "$r1$r2" '11'
t_case 'a damaged routes value reads as no route'
printf 'fake=bogus\n' >"$dir/routes"; assert_eq "$(routes_get fake)" ''
t_case 'routes are per AI'
routes_set fake key; routes_set other account
assert_eq "$(routes_get fake) $(routes_get other)" 'key account'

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
routes_set gemini key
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

# ---- every remaining key-touching function is trace-safe too
t_case 'keys_list, routes_get, routes_set, routes_clear and a shaped keys_set under set -x'
: >"$T_TMP/trace.all"
printf '%s\n' "$SECRET" | keys_set LISTED_ONE >/dev/null 2>&1
{
    run_traced keys_list
    run_traced routes_get fake
    run_traced routes_set fake key
    run_traced routes_clear fake
    printf '%s\n' "$SECRET" | run_traced keys_set SHAPED_ONE '^TRACE-'
    run_traced keys_remove LISTED_ONE
} >/dev/null 2>"$T_TMP/trace.err"
assert_eq "$(grep -cF -- "$SECRET" "$T_TMP/trace.all" "$T_TMP/trace.err" | tr -d '\n')" "$T_TMP/trace.all:0$T_TMP/trace.err:0"
t_case 'routes_clear forgets a route'
routes_set fake key; routes_clear fake; assert_eq "$(routes_get fake)" ''
t_case 'a key that does not match the shape is refused and the earlier key is kept'
printf '%s\n' 'TRACE-good-original-key' | keys_set SHAPED_TWO '^TRACE-' >/dev/null 2>&1
printf '%s\n' 'wrong-shape' | keys_set SHAPED_TWO '^TRACE-' >/dev/null 2>&1; rc=$?
assert_rc "$rc" 1
assert_eq "$(keys_get SHAPED_TWO)" 'TRACE-good-original-key'

t_finish
