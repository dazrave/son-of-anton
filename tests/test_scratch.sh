#!/usr/bin/env bash
# Test folders: making one per chat, and every deletion rule. Every test
# stays inside the throwaway HOME; nothing is written through a link.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2030,SC2031,SC2329
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB
t_load
ui_init
exec </dev/null

root="$(scratch_root)"
other="$T_TMP/elsewhere"
mkdir -p "$root/.locks" "$other"
T_HOLDERS=()
export SOA_MOUNTINFO="$T_TMP/mountinfo"
printf '1 0 8:1 / / rw - ext4 /dev/sda1 rw\n2 1 0:5 / /proc rw - proc proc rw\n' >"$SOA_MOUNTINFO"

N1=20250101-000001-1
N2=20250101-000002-2

# mkws NAME: a valid test folder holding one file.
mkws() {
    mkdir -p "$root/$1/tmp"
    printf 'created=100\nai=x\nproject=/x\npid=1\nlauncher=1\n' >"$root/$1/.soa-scratch"
    printf 'data\n' >"$root/$1/file"
}

# hold_lock NAME: another process holds the chat lock until released.
hold_lock() {
    ( exec {fd}>>"$root/.locks/$1.lock"; flock -s -n "$fd" || exit 1; : >"$T_TMP/held.$1"; exec sleep 60 ) &
    T_HOLDERS+=("$!")
    t_wait_for test -e "$T_TMP/held.$1"
}

release_holders() {
    local p
    for p in "${T_HOLDERS[@]}"; do kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; done
    T_HOLDERS=()
}

# clear_ws: tidy this test's own folder between cases.
clear_ws() { find "$root" -mindepth 1 -maxdepth 1 -name '2*' -exec rm -rf --one-file-system -- {} +; }
count_ws() { find "$root" -mindepth 1 -maxdepth 1 -name '2*' | wc -l; }
first_ws() { find "$root" -mindepth 1 -maxdepth 1 -name '2*' | sort | head -n 1; }

t_case 'size_human: MB and GB the way people read them'
assert_eq "$(size_human 122880) $(size_human 3565600) $(size_human 100)" '120 MB 3.4 GB under 1 MB'

t_case 'a valid, idle test folder is removed and its lock file goes too'
mkws "$N1"
: >"$root/.locks/$N1.lock"
scratch_remove "$root/$N1"
rc=$?
if [ "$rc" -eq 0 ] && [ ! -e "$root/$N1" ] && [ ! -e "$root/.locks/$N1.lock" ]; then t_ok; else t_bad "rc=$rc"; fi

# ---- rule 2: the child is a real folder, directly under the root -----------

t_case 'rule 2: a link to a real folder elsewhere is refused and the target survives'
mkdir -p "$other/real"
printf 'keep\n' >"$other/real/keep"
printf 'x\n' >"$other/real/.soa-scratch"
ln -s "$other/real" "$root/$N1"
scratch_remove "$root/$N1"
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$other/real/keep" ] && [ -L "$root/$N1" ] && [ "$SCRATCH_WHY" = 'is a link or not a folder' ]; then t_ok; else t_bad "rc=$rc why=$SCRATCH_WHY"; fi
rm -f "$root/$N1"

t_case 'rule 2: a root that is a link is refused and the real folder survives'
mkdir -p "$T_TMP/cache2/son-of-anton" "$T_TMP/realroot/$N1/tmp"
printf 'x\n' >"$T_TMP/realroot/$N1/.soa-scratch"
printf 'keep\n' >"$T_TMP/realroot/$N1/file"
ln -s "$T_TMP/realroot" "$T_TMP/cache2/son-of-anton/scratch"
XDG_CACHE_HOME="$T_TMP/cache2" scratch_remove "$T_TMP/cache2/son-of-anton/scratch/$N1"
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$T_TMP/realroot/$N1/file" ]; then t_ok; else t_bad "rc=$rc"; fi

t_case 'rule 2: a name that does not match the pattern is refused'
mkws notes-folder
scratch_remove "$root/notes-folder"
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$root/notes-folder/file" ]; then t_ok; else t_bad "rc=$rc"; fi

t_case 'rule 2: a name with extra text on the end is refused'
mkws "$N1-old"
scratch_remove "$root/$N1-old"
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$root/$N1-old/file" ]; then t_ok; else t_bad "rc=$rc"; fi

t_case 'rule 1: a folder nested inside another test folder is refused'
mkws "$N1"
mkdir -p "$root/$N1/$N2/tmp"
printf 'x\n' >"$root/$N1/$N2/.soa-scratch"
scratch_remove "$root/$N1/$N2"
rc=$?
if [ "$rc" -ne 0 ] && [ -d "$root/$N1/$N2" ] && [ "$SCRATCH_WHY" = 'not inside the test folder area' ]; then t_ok; else t_bad "rc=$rc why=$SCRATCH_WHY"; fi

t_case 'rule 1: a well named folder outside the root is refused'
mkdir -p "$HOME/Work/$N2/tmp"
printf 'x\n' >"$HOME/Work/$N2/.soa-scratch"
printf 'mine\n' >"$HOME/Work/$N2/work.txt"
scratch_remove "$HOME/Work/$N2"
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$HOME/Work/$N2/work.txt" ] && [ "$SCRATCH_WHY" = 'not inside the test folder area' ]; then t_ok; else t_bad "rc=$rc why=$SCRATCH_WHY"; fi

t_case 'rule 1: a path that climbs out with .. is refused'
scratch_remove "$root/$N1/../$N1/.."
rc=$?
if [ "$rc" -ne 0 ] && [ -d "$root" ] && [ -f "$root/$N1/file" ]; then t_ok; else t_bad "rc=$rc"; fi

t_case 'rule 6: an empty path is refused and nothing is removed'
scratch_remove ''
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$root/$N1/file" ] && [ "$SCRATCH_WHY" = 'no folder was named' ]; then t_ok; else t_bad "rc=$rc why=$SCRATCH_WHY"; fi

t_case 'rule 6: a relative path is refused even when it points at a real test folder'
( cd "$root" && scratch_remove "./$N1"; exit "$?" )
rc=$?
( cd "$root" && scratch_remove "./$N1"; printf '%s' "$SCRATCH_WHY" >"$T_TMP/why" )
if [ "$rc" -ne 0 ] && [ -f "$root/$N1/file" ] && [ "$(cat "$T_TMP/why")" = 'not a full folder path' ]; then t_ok; else t_bad "rc=$rc why=$(cat "$T_TMP/why")"; fi

# ---- rule 3: the marker ------------------------------------------------------

t_case 'rule 3: no marker file means refused'
rm -f "$root/$N1/.soa-scratch"
scratch_remove "$root/$N1"
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$root/$N1/file" ]; then t_ok; else t_bad "rc=$rc"; fi

t_case 'rule 3: a marker that is a link is refused and its target survives'
printf 'x\n' >"$other/marker-target"
ln -s "$other/marker-target" "$root/$N1/.soa-scratch"
scratch_remove "$root/$N1"
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$root/$N1/file" ] && [ -f "$other/marker-target" ]; then t_ok; else t_bad "rc=$rc"; fi

t_case 'rule 3: a marker that is a folder is refused'
rm -f "$root/$N1/.soa-scratch"
mkdir "$root/$N1/.soa-scratch"
scratch_remove "$root/$N1"
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$root/$N1/file" ]; then t_ok; else t_bad "rc=$rc"; fi
clear_ws; rm -rf -- "${root:?}/notes-folder" "${root:?}/$N1-old"

# ---- rule 4: in use ----------------------------------------------------------

t_case 'rule 4: a folder whose chat holds its lock is refused'
mkws "$N1"
hold_lock "$N1"
scratch_remove "$root/$N1"
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$root/$N1/file" ] && [ "$SCRATCH_WHY" = 'still in use by a chat' ]; then t_ok; else t_bad "rc=$rc why=$SCRATCH_WHY"; fi
release_holders

t_case 'rule 4: after the chat lets go the same folder can be removed'
scratch_remove "$root/$N1"
rc=$?
if [ "$rc" -eq 0 ] && [ ! -e "$root/$N1" ]; then t_ok; else t_bad "rc=$rc"; fi

t_case 'rule 4: a program whose current folder is inside is refused'
mkws "$N1"
mkdir -p "$root/$N1/sub"
( cd "$root/$N1/sub" && exec sleep 60 ) &
T_HOLDERS+=("$!")
sleeper=$!
cwd_is_set() { [ "$(readlink "/proc/$sleeper/cwd")" = "$root/$N1/sub" ]; }
t_wait_for cwd_is_set
scratch_remove "$root/$N1"
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$root/$N1/file" ] && [ "$SCRATCH_WHY" = 'still in use by a program' ]; then t_ok; else t_bad "rc=$rc why=$SCRATCH_WHY"; fi
release_holders

t_case 'rule 4: the lock is released again after a refusal for a program'
if _scratch_lock_take "$N1"; then _scratch_lock_drop; t_ok; else t_bad 'lock left held'; fi

t_case 'rule 4: a scan of running programs that shows nothing counts as in use (fail closed)'
printf '#!/usr/bin/env bash\nexit 0\n' >"$T_TMP/bin/find"
chmod +x "$T_TMP/bin/find"
hash -r
scratch_check "$root/$N1"
rc=$?
why="$SCRATCH_WHY"
rm -f "$T_TMP/bin/find"
hash -r
if [ "$rc" -ne 0 ] && [ "$why" = 'still in use by a program' ]; then t_ok; else t_bad "rc=$rc why=$why"; fi

# ---- rule 5: mount points ----------------------------------------------------

t_case 'rule 5: a mount point inside is refused'
printf '%s 1 0:9 / %s/sub rw - tmpfs tmpfs rw\n' 9 "$root/$N1" >>"$SOA_MOUNTINFO"
scratch_remove "$root/$N1"
rc=$?
if [ "$rc" -ne 0 ] && [ -f "$root/$N1/file" ] && [ "$SCRATCH_WHY" = 'has another drive attached inside it' ]; then t_ok; else t_bad "rc=$rc why=$SCRATCH_WHY"; fi

t_case 'rule 5: the mount point reader decodes spaces and lists every mount'
printf '10 1 0:9 / /mnt/my\\040disk rw - tmpfs tmpfs rw\n' >>"$SOA_MOUNTINFO"
assert_contains "$(scratch_mountpoints)" '/mnt/my disk'

t_case 'rule 5: a mount list that is empty or unreadable counts as a mount (fail closed)'
: >"$T_TMP/empty-mountinfo"
SOA_MOUNTINFO="$T_TMP/empty-mountinfo" scratch_check "$root/$N1"
rc=$?
if [ "$rc" -ne 0 ] && [ "$SCRATCH_WHY" = 'has another drive attached inside it' ]; then t_ok; else t_bad "rc=$rc why=$SCRATCH_WHY"; fi

t_case 'rule 5: with the mount gone from the list the folder can be removed'
printf '1 0 8:1 / / rw - ext4 /dev/sda1 rw\n2 1 0:5 / /proc rw - proc proc rw\n' >"$SOA_MOUNTINFO"
scratch_remove "$root/$N1"
rc=$?
if [ "$rc" -eq 0 ] && [ ! -e "$root/$N1" ]; then t_ok; else t_bad "rc=$rc"; fi

# ---- rule 6 and 7: only the root's children are touched ----------------------

t_case 'rule 7: a project folder and the root itself are never removed'
mkdir -p "$HOME/Work/project"
printf 'src\n' >"$HOME/Work/project/main.c"
scratch_remove "$HOME/Work/project"
a=$?
scratch_remove "$root"
b=$?
if [ "$a" -ne 0 ] && [ "$b" -ne 0 ] && [ -f "$HOME/Work/project/main.c" ] && [ -d "$root" ]; then t_ok; else t_bad "$a $b"; fi

t_case 'removal while the tidy lock is held by another process is refused, not forced'
mkws "$N1"
mkdir -p "$(state_dir)/locks"
( exec {fd}>>"$(state_dir)/locks/tidy.lock"; flock "$fd"; : >"$T_TMP/tidy-held"; exec sleep 60 ) &
T_HOLDERS+=("$!")
t_wait_for test -e "$T_TMP/tidy-held"
SOA_TIDY_WAIT=1 scratch_remove "$root/$N1"
rc=$?
if [ "$rc" -eq 75 ] && [ -f "$root/$N1/file" ] && [ "$SCRATCH_WHY" = 'another cleanup is running' ]; then t_ok; else t_bad "rc=$rc"; fi
release_holders
clear_ws

t_case 'item 1: swapping the root for a link after the check deletes nothing outside'
mkws "$N1"
outside="$T_TMP/outside-root"
mkdir -p "$outside/$N1/tmp"
printf 'x\n' >"$outside/$N1/.soa-scratch"
printf 'keep\n' >"$outside/$N1/file"
swap_root() { mv "$root" "$root.moved" && ln -s "$outside" "$root"; }
SCRATCH_HOOK_AFTER_CHECK=swap_root scratch_remove "$root/$N1"
rc=$?
rm -f "$root"
mv "$root.moved" "$root"
if [ "$rc" -ne 0 ] && [ -f "$outside/$N1/file" ] && [ -f "$root/$N1/file" ]; then t_ok; else t_bad "rc=$rc outside=$([ -f "$outside/$N1/file" ] && echo kept || echo DELETED)"; fi
clear_ws

# item 2: a second opinion that shares a folder keeps it in use
t_case 'item 2: with the main chat gone, a sharing second opinion still keeps the folder in use'
rm -f "$T_TMP/main.ws" "$T_TMP/second.up"
chat_dir="$T_TMP/project"; mkdir -p "$chat_dir"
( scratch_enter claude "$chat_dir"; printf '%s' "$SOA_SCRATCH" >"$T_TMP/main.ws"; exec sleep 60 ) &
main_pid=$!
t_wait_for test -s "$T_TMP/main.ws"
share_ws="$(cat "$T_TMP/main.ws")"
( export SOA_SCRATCH="$share_ws"; scratch_enter claude "$chat_dir"; : >"$T_TMP/second.up"; exec sleep 60 ) &
second_pid=$!
t_wait_for test -e "$T_TMP/second.up"
kill "$main_pid"; wait "$main_pid" 2>/dev/null
scratch_remove "$share_ws"
rc=$?
if [ "$rc" -ne 0 ] && [ -d "$share_ws" ] && [ "$SCRATCH_WHY" = 'still in use by a chat' ]; then t_ok; else t_bad "rc=$rc why=$SCRATCH_WHY"; fi
t_case 'item 2: when the second opinion ends too, the folder is cleared'
kill "$second_pid"; wait "$second_pid" 2>/dev/null
scratch_remove "$share_ws"
rc=$?
if [ "$rc" -eq 0 ] && [ ! -d "$share_ws" ]; then t_ok; else t_bad "rc=$rc why=$SCRATCH_WHY"; fi

# ---- making one for a chat ---------------------------------------------------

stubcmd="$T_TMP/chatcmd.sh"
cat >"$stubcmd" <<'EOF'
#!/usr/bin/env bash
printf '%s\n%s\n' "${SOA_SCRATCH:-}" "${TMPDIR:-}" >"$SEEN"
if [ -n "${WAIT_FOR:-}" ]; then while [ ! -e "$WAIT_FOR" ]; do sleep 0.05; done; fi
if [ -n "${STAMP_DIR:-}" ]; then mkdir -p "$SOA_SCRATCH/.soa-ended"; printf 'valuable\n' >"$SOA_SCRATCH/.soa-ended/valuable-file"; fi
if [ -n "${TMP_MARK:-}" ]; then printf 'data\n' >"$SOA_SCRATCH/tmp/.soa-scratch"; fi
if [ -n "${WRITE_KB:-}" ]; then head -c "$((WRITE_KB * 1024))" /dev/zero >"$SOA_SCRATCH/big.bin"; fi
exit 0
EOF
chmod +x "$stubcmd"
export SEEN="$T_TMP/seen"
chat_dir="$T_TMP/project"
mkdir -p "$chat_dir"
env_before_tmp="$TMPDIR"

run_chat() {
    SOA_CMD=("$stubcmd") SOA_CMD_CWD="$chat_dir"
    session_run
}

t_case 'a chat gets its own test folder with a marker, mode 700, and SOA_SCRATCH and TMPDIR'
run_chat
ws="$(sed -n 1p "$SEEN")"
tmpd="$(sed -n 2p "$SEEN")"
mode="$(stat -c %a "$ws" 2>/dev/null)"
[[ "${ws##*/}" =~ $SCRATCH_NAME_RE ]] && [ "$tmpd" = "$ws/tmp" ] && [ "$mode" = 700 ] && t_ok || t_bad "ws=$ws tmp=$tmpd mode=$mode"
t_case 'the marker records time, AI, folder and chat pid'
marker_text="$(cat "$ws/.soa-scratch" 2>/dev/null)"
case "$marker_text" in *created=*ai=*"project=$chat_dir"*pid=*) t_ok ;; *) t_bad "[$marker_text]" ;; esac

t_case 'the launcher own environment is unchanged after a chat'
if [ -z "${SOA_SCRATCH:-}" ] && [ "$TMPDIR" = "$env_before_tmp" ]; then t_ok; else t_bad "SOA_SCRATCH=${SOA_SCRATCH:-} TMPDIR=$TMPDIR"; fi
t_case 'the launcher own temp files do not land in a chat workspace'
f="$(mktemp)"
case "$f" in "$root"/*) t_bad "$f" ;; *) t_ok ;; esac
rm -f "$f"
clear_ws

t_case 'the lock stays held for as long as the chat runs, then is free'
rm -f "$T_TMP/go" "$SEEN"
( WAIT_FOR="$T_TMP/go" run_chat ) &
chat_bg=$!
t_wait_for test -s "$SEEN"
ws="$(sed -n 1p "$SEEN")"
name="${ws##*/}"
if _scratch_lock_take "$name"; then _scratch_lock_drop; held=no; else held=yes; fi
: >"$T_TMP/go"
wait "$chat_bg"
if _scratch_lock_take "$name"; then _scratch_lock_drop; after=free; else after=held; fi
assert_eq "$held $after" 'yes free'

t_case 'a second opinion shares the workspace it inherits while its chat is alive'
rm -f "$T_TMP/go" "$SEEN"
( WAIT_FOR="$T_TMP/go" run_chat ) &
chat_bg=$!
t_wait_for test -s "$SEEN"
ws="$(sed -n 1p "$SEEN")"
shared="$( export SOA_SCRATCH="$ws"; ( scratch_enter claude "$chat_dir"; printf '%s' "$SOA_SCRATCH" ) )"
assert_eq "$shared" "$ws"
t_case 'an inherited workspace whose chat has gone is not reused'
: >"$T_TMP/go"
wait "$chat_bg"
fresh="$( export SOA_SCRATCH="$ws"; ( scratch_enter claude "$chat_dir"; printf '%s' "$SOA_SCRATCH" ) )"
[ -n "$fresh" ] && [ "$fresh" != "$ws" ] && t_ok || t_bad "fresh=$fresh"
clear_ws

t_case 'an inherited path that is not a real test folder is not trusted'
bad="$( export SOA_SCRATCH="$HOME/Work"; ( scratch_enter claude "$chat_dir"; printf '%s' "$SOA_SCRATCH" ) )"
case "$bad" in "$root"/2*) t_ok ;; *) t_bad "[$bad]" ;; esac
clear_ws

t_case 'the folder is set up before a saved key takes over (keys_run_with path)'
keys_run_with() { printf '%s\n' "${SOA_SCRATCH:-none}" >"$T_TMP/keyseen"; "${@:2}"; }
run_chat
unset -f keys_run_with
case "$(cat "$T_TMP/keyseen")" in "$root"/2*) t_ok ;; *) t_bad "[$(cat "$T_TMP/keyseen")]" ;; esac
clear_ws

# ---- when a chat ends --------------------------------------------------------

t_case 'chat end: an empty test folder is removed at once'
run_chat
scratch_chat_ended
assert_eq "$(count_ws)" '0'

t_case 'item 5: a marker-named file deeper inside means the folder is not empty'
TMP_MARK=1 run_chat
scratch_chat_ended
ws="$(first_ws)"
if [ -f "$ws/tmp/.soa-scratch" ] && grep -q '^ended=[0-9]' "$ws/.soa-ended"; then t_ok; else t_bad 'removed or not stamped'; fi
clear_ws

t_case 'item 2: a folder named like the ended stamp does not make the test folder empty'
STAMP_DIR=1 run_chat
scratch_chat_ended
ws="$(first_ws)"
if [ -f "$ws/.soa-ended/valuable-file" ]; then t_ok; else t_bad 'valuable file was removed'; fi
clear_ws

t_case 'chat end: a folder with files stays and gets an ended stamp'
WRITE_KB=2 run_chat
scratch_chat_ended
ws="$(first_ws)"
if [ -f "$ws/big.bin" ] && grep -q '^ended=[0-9]' "$ws/.soa-ended"; then t_ok; else t_bad "$(find "$ws" | head -n 5)"; fi

t_case 'chat end: a folder over the limit asks, and No keeps it'
clear_ws
WRITE_KB=100 run_chat
out="$(SOA_SCRATCH_BIG_KB=64 scratch_chat_ended <<<n 2>&1)"
assert_contains "$out" 'This chat left'

t_case 'chat end: the question names the size the way people read it'
assert_contains "$out" 'of test files. Clear them now?'

t_case 'chat end: saying No keeps the files'
[ -f "$(first_ws)/big.bin" ] && t_ok || t_bad 'files gone'

t_case 'chat end: saying yes clears them through the single remover'
clear_ws
WRITE_KB=100 run_chat
SOA_SCRATCH_BIG_KB=64 scratch_chat_ended <<<y >/dev/null 2>&1
assert_eq "$(count_ws)" '0'

t_case 'chat end: under the limit it does not ask'
WRITE_KB=2 run_chat
out="$(SOA_SCRATCH_BIG_KB=64 scratch_chat_ended 2>&1)"
assert_not_contains "$out" 'Clear them now'

t_case 'chat end: with TIDY=off a big folder asks nothing and is kept'
clear_ws
config_set TIDY off
WRITE_KB=100 run_chat
out="$(SOA_SCRATCH_BIG_KB=64 scratch_chat_ended <<<y 2>&1)"
if [ -f "$(first_ws)/big.bin" ]; then assert_not_contains "$out" 'Clear them now'; else t_bad 'files were cleared'; fi
clear_ws
t_case 'chat end: with TIDY=off a folder with files is kept and still gets its ended stamp'
config_set TIDY off
WRITE_KB=2 run_chat
scratch_chat_ended
ws="$(first_ws)"
if [ -f "$ws/big.bin" ] && grep -q '^ended=[0-9]' "$ws/.soa-ended"; then t_ok; else t_bad "kept=$([ -f "$ws/big.bin" ] && echo y || echo n) stamp=$(cat "$ws/.soa-ended" 2>&1)"; fi
clear_ws
t_case 'chat end: with TIDY=auto a big folder still asks (only Off stops the question)'
config_set TIDY auto
WRITE_KB=100 run_chat
out="$(SOA_SCRATCH_BIG_KB=64 scratch_chat_ended <<<n 2>&1)"
assert_contains "$out" 'Clear them now?'
clear_ws
t_case 'chat end: with TIDY=ask a big folder still asks'
config_set TIDY ask
WRITE_KB=100 run_chat
out="$(SOA_SCRATCH_BIG_KB=64 scratch_chat_ended <<<n 2>&1)"
assert_contains "$out" 'Clear them now?'
clear_ws
for mode in ask auto off; do
    t_case "chat end: an empty test folder is removed in every mode ($mode)"
    config_set TIDY "$mode"
    run_chat
    scratch_chat_ended
    assert_eq "$(count_ws)" '0'
done
config_set TIDY ask

t_case 'chat end: a chat that is still running is left alone (no stamp)'
clear_ws
rm -f "$T_TMP/go" "$SEEN"
( WAIT_FOR="$T_TMP/go" run_chat ) &
chat_bg=$!
t_wait_for test -s "$SEEN"
scratch_chat_ended
ws="$(sed -n 1p "$SEEN")"
[ -d "$ws" ] && [ ! -e "$ws/.soa-ended" ] && t_ok || t_bad "ws=$ws"
: >"$T_TMP/go"
wait "$chat_bg"

# item 1: a stamp name that holds anything but a regular file is never written or read
stamp_case() {
    local kind="$1" ws="$root/$N1" st rc1 rc2 rc3
    mkws "$N1"
    st="$ws/.soa-ended"
    case "$kind" in
        fifo) mkfifo "$st" ;;
        linkfifo) mkfifo "$T_TMP/outside-fifo"; ln -s "$T_TMP/outside-fifo" "$st" ;;
        dir) mkdir "$st" ;;
        linkfile) printf 'ended=1\n' >"$T_TMP/outside-file"; ln -s "$T_TMP/outside-file" "$st" ;;
    esac
    run_limited 5 scratch_stamp_ended "$ws"; rc1=$?
    run_limited 5 scratch_ended_epoch "$ws" >/dev/null; rc2=$?
    case "$kind" in
        fifo) [ -p "$st" ] && [ ! -L "$st" ] || rc1=99 ;;
        linkfifo) [ -L "$st" ] && [ -p "$T_TMP/outside-fifo" ] || rc1=99 ;;
        dir) [ -d "$st" ] && [ -z "$(find "$st" -mindepth 1 | head -n 1)" ] || rc1=99 ;;
        linkfile) [ -L "$st" ] && [ "$(cat "$T_TMP/outside-file")" = 'ended=1' ] || rc1=99 ;;
    esac
    run_limited 5 scratch_remove "$ws"; rc3=$?
    if [ "$rc1" -ne 124 ] && [ "$rc1" -ne 99 ] && [ "$rc2" -eq 1 ] && [ "$rc3" -ne 0 ] && [ "$rc3" -ne 124 ] && [ -f "$ws/file" ]; then t_ok; else t_bad "stamp=$rc1 read=$rc2 remove=$rc3"; fi
    clear_ws
    rm -f "$T_TMP/outside-fifo" "$T_TMP/outside-file"
}
t_case 'item 1: a FIFO at the stamp name is not written or read, and the folder is not cleared'
stamp_case fifo
t_case 'item 1: a link to a FIFO at the stamp name is not written or read, and the folder is not cleared'
stamp_case linkfifo
t_case 'item 1: a link to a plain file at the stamp name is not read through, and the folder is not cleared'
stamp_case linkfile
t_case 'item 1: a folder at the stamp name is not written into, and the folder is not cleared'
stamp_case dir

# The scan of running programs: lines are "path<TAB>target", it may exit 0 or 1,
# and the checking process itself must appear in it.
fake_scan() {
    printf '%s\n' "$2" >"$T_TMP/scan.out"
    printf '#!/usr/bin/env bash\ncat "%s/scan.out"\nexit %s\n' "$T_TMP" "$1" >"$T_TMP/bin/find"
    chmod +x "$T_TMP/bin/find"
    hash -r
}
unfake_scan() { rm -f "$T_TMP/bin/find" "$T_TMP/scan.out"; hash -r; }
self_line="/proc/$$/cwd"$'\t'"$HOME"
other_line="/proc/999999/cwd"$'\t'"/somewhere/else"
inside_line="/proc/999998/cwd"$'\t'"$root/$N1/sub"

t_case 'scan: output with our own line that exits 1 is trusted, and nothing inside means not in use'
mkws "$N1"
fake_scan 1 "$self_line"$'\n'"$other_line"
scratch_check "$root/$N1"; rc=$?
unfake_scan
assert_rc "$rc" 0
t_case 'scan: a trusted scan that exits 1 still finds a process inside the folder'
fake_scan 1 "$self_line"$'\n'"$inside_line"
scratch_check "$root/$N1"; rc=$?; why="$SCRATCH_WHY"
unfake_scan
if [ "$rc" -ne 0 ] && [ "$why" = 'still in use by a program' ]; then t_ok; else t_bad "rc=$rc why=$why"; fi
t_case 'scan: output without our own line is not trusted, so the folder is in use'
fake_scan 1 "$other_line"
scratch_check "$root/$N1"; rc=$?; why="$SCRATCH_WHY"
unfake_scan
if [ "$rc" -ne 0 ] && [ "$why" = 'still in use by a program' ]; then t_ok; else t_bad "rc=$rc why=$why"; fi
t_case 'scan: an exit status of 2 with full output means in use'
fake_scan 2 "$self_line"$'\n'"$other_line"
scratch_check "$root/$N1"; rc=$?; why="$SCRATCH_WHY"
unfake_scan
if [ "$rc" -ne 0 ] && [ "$why" = 'still in use by a program' ]; then t_ok; else t_bad "rc=$rc why=$why"; fi
t_case 'scan: the real scan sees a program sitting inside a folder and lists our own process'
mkdir -p "$root/$N1/sub"
( cd "$root/$N1/sub" && exec sleep 60 ) &
T_HOLDERS+=("$!")
sleeper=$!
cwd_is_set() { [ "$(readlink "/proc/$sleeper/cwd")" = "$root/$N1/sub" ]; }
t_wait_for cwd_is_set
_scratch_cwd_scan; rc=$?
case "$SCRATCH_CWD_LIST" in *"$root/$N1/sub"*) seen=yes ;; *) seen=no ;; esac
release_holders
if [ "$rc" -eq 0 ] && [ "$seen" = yes ]; then t_ok; else t_bad "rc=$rc seen=$seen"; fi
clear_ws

t_case 'item 6: a stalled scan of running programs counts as in use and returns promptly'
mkws "$N1"
printf '#!/usr/bin/env bash\nexec sleep 30\n' >"$T_TMP/bin/find"
chmod +x "$T_TMP/bin/find"
hash -r
start=$SECONDS
SCRATCH_SCAN_WAIT=1 scratch_check "$root/$N1"
rc=$?
why="$SCRATCH_WHY"
elapsed=$((SECONDS - start))
rm -f "$T_TMP/bin/find"
hash -r
if [ "$rc" -ne 0 ] && [ "$why" = 'still in use by a program' ] && [ "$elapsed" -lt 5 ]; then t_ok; else t_bad "rc=$rc why=$why took ${elapsed}s"; fi
clear_ws

t_case 'item 7: when the test folder area cannot be made the chat still runs, with no SOA_SCRATCH or test TMPDIR'
mkdir -p "$T_TMP/cache3"
printf 'in the way\n' >"$T_TMP/cache3/son-of-anton"
rm -f "$SEEN"
XDG_CACHE_HOME="$T_TMP/cache3" run_chat 2>/dev/null
rc=$?
seen_ws="$(sed -n 1p "$SEEN" 2>/dev/null)"
seen_tmp="$(sed -n 2p "$SEEN" 2>/dev/null)"
if [ "$rc" -eq 0 ] && [ -f "$SEEN" ] && [ -z "$seen_ws" ] && [ "$seen_tmp" = "$env_before_tmp" ]; then t_ok; else t_bad "rc=$rc ws=[$seen_ws] tmp=[$seen_tmp]"; fi

release_holders
t_finish
