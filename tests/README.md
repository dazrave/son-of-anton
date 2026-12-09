# Writing and running tests

## Running

- Everything: `bash tests/run.sh` (syntax check, shellcheck, then every test file).
- One file: `bash tests/test_menu.sh`, or `bash tests/run.sh menu` (any part of the name).
- A share of the files, as GitHub does: `bash tests/run.sh --shard 2/4`. The
  syntax and shellcheck steps run in share 1 only. `--list` prints the files a
  run would use (it honours the name pattern). The shares are balanced by line count plus known run times (`SLOW_SECONDS` in `run.sh`; the runner prints "took N s" for files over 20 s). `--no-static` skips the syntax and shellcheck steps.
- Look at a failure afterwards: `bash tests/run.sh --keep ...` keeps the run
  folder and its sandboxes and prints where they are. Delete it yourself.

Every run makes one folder under `$TMPDIR` (or `/tmp`) named `soa-run.*`, puts
every sandbox inside it and removes it when the run ends or is stopped with TERM, INT or HUP
(the signal is passed on to the running test file first). A run that is killed with KILL cannot clean up.
Each test file runs with the run folder as its working folder, not the checkout.

## Rules for a test file

1. Start with `source "$(dirname "$0")/helpers.sh"` and `t_sandbox`. Everything
   you create goes inside `$T_TMP`. `HOME` is already a folder inside it.
2. Make a fake program with `t_stub NAME <<'EOS' ... EOS` (it goes in
   `$T_TMP/bin`) or `t_stub_in DIR NAME` (any folder inside the sandbox). Never
   use `cat >` or `printf >` for a program: a link at that path would send the
   write somewhere real. The helpers refuse and replace links instead.
3. Never make a link to a real program. `t_wrap_tool REAL DIR NAME` writes a tiny
   script that runs it, and `t_mirror_tools DIR [SKIP...]` does that for every
   system program. A link to something inside your own sandbox is fine.
4. Never write to `tests/stubs`. It is checked in and is on every test's `PATH`.
5. Start the launcher from the checkout only with `--no-update`
   (`t_run_keys` does), or it may pull an update into your working copy.
6. No fixed `sleep` to wait for something. Use `t_wait_for COMMAND` (polls for up
   to 30 seconds) or a marker file the stub writes.
7. A test that sends itself Ctrl-C must start from `t_sigint_default`: a program
   started in the background ignores Ctrl-C from the start.
8. Never aim `rm` at a path you did not make. A fake that must "fail to write"
   can be a link inside the sandbox that leads to `/dev/full`.
9. Never stop processes by pattern (`pkill -f`, `killall`): other people run the
   same tests on the same machine. Keep the pid of what you start and stop only that.

`test_sandbox_rules.sh` scans every test file for the commonest breaks of rules
2 to 4 (what it does and does not catch is written at the top of its `scan_file`).

## What the guard checks

Before the first file and after each one, the runner takes a quick fingerprint
and fails the run, naming the file, if any of these changed:

- the working checkout (git status, the index, the diff against HEAD and the
  contents of untracked files; more than 3000 untracked files stops the run
  before any test, and `SOA_GUARD_UNTRACKED_MAX` raises the limit);
- `tests/stubs` (names, sizes, modes and contents);
- in the real home of whoever started the run: `~/.config/son-of-anton`,
  `~/.local/state/son-of-anton`, `~/.local/share/son-of-anton`,
  `~/.cache/son-of-anton`, `~/.local/bin/soa`, a listing of `~/.local/bin`, and
  the global git config file (size and time); the same folders under
  `XDG_CONFIG_HOME`, `XDG_STATE_HOME`, `XDG_DATA_HOME`, `XDG_CACHE_HOME`,
  `SOA_CONFIG_DIR` and `SOA_STATE_DIR` when your shell sets them;
- the checkout's `.git`, in two levels. Always compared: this worktree's `HEAD` and
  its checked-out branch's value, its own git folder (`config.worktree`, `info/`
  except `info/refs`, a rebase, merge, cherry-pick, revert or bisect left in progress)
  the `hooks/` folder (names, modes, content hashes), `core.hooksPath`, `objects/info/alternates`
  and whether `main` or `master` still exists (too dangerous to skip, so they are checked
  even with other worktrees). Compared only when the
  repository has exactly one worktree (a plain clone, the hosted runner): the shared
  `config`, `info/` (never `info/refs`, which `git gc` rewrites),
  the names of branches, tags, notes and `refs/bisect` or `refs/original` refs, the stash
  and the worktree list. When other worktrees share the repository (as on a machine with
  one worktree per builder) the shared part is not compared at all, and the run prints
  one line saying so; a test that makes a branch or edits the shared config would be missed
  there (accepted: neighbours doing ordinary git work must not turn every local run red).
  Left out everywhere because it changes on its own: the index, `FETCH_HEAD`, `ORIG_HEAD`,
  `logs/`, `objects/`, `packed-refs`, `refs/remotes` and lock files.

Every test file is started with a token in its environment that is unique to the run
and the file. After each file the runner looks for processes of yours that carry that exact
token (so forked subshells are found too), or whose environment holds the path of one of
this run's sandboxes (the path must be followed by `/` or end the value), or whose working
folder is inside one. It waits up to 5 s for such a process to go, then fails the file,
names what is left, and stops it. A leftover that holds the file's output open does not hang
the run: the runner stops waiting a few seconds after the file itself has exited. On a
system without `/proc` the check is off and the run says so.
Only the shell the runner started sweeps by token: it records its own pid in
`SOA_TEST_MARK_OWNER` when `helpers.sh` is loaded, and a nested shell (even a detached one)
inherits another owner, so its `t_finish` never stops the file that started it. A mid-file
`t_cleanup` skips the token scan (cheap); `t_finish` and the exit trap do it.

A test file must end with `t_finish`. The runner fails a file whose output has no
`name: N passed, M failed` line (exit 0 or not), or has a `not ok` line, or a `FAIL` line;
`tests/test_finish_called.sh` names any file that sources `helpers.sh` without calling
`t_finish` (a short exception list inside it, with reasons).
The helpers stop and reap a file's own background jobs before removing its sandbox, and a test that
starts background work waits for it with `t_wait_background` (which only sees children of the
test shell; work started by a program the test ran is caught by the token instead).

Links are followed: it records a link and what it points at (type, size, mode,
time and, for a regular file up to 64 MB, a content hash; above that only size,
mode and time). A place counts as absent only when its parent folder can be listed and the name is
not in it; one that cannot be inspected (an unreadable folder, a failing command)
stops the run, before any test or, if it happens during the run, right after the
test file that caused it. The guard keeps its snapshots in memory and writes no
files, and the run folder is spelled by its physical path from the moment it is made. Its git calls ignore the caller's `GIT_*` settings, and if git cannot answer the run fails with "could not look". It only reads. A folder that does not exist is a normal state; one that appears
or changes is a failure. Do not edit the checkout while a run is going: that
trips the first check. The places can be moved with `SOA_GUARD_HOME`,
`SOA_GUARD_CHECKOUT`, `SOA_GUARD_STUBS` and `SOA_GUARD_GITCONFIG`, which is how
`test_runner.sh` tests the guard against decoys. The runner refuses to start when any of these is set
unless `SOA_GUARD_OVERRIDE_OK=1` is set too (an old export in your shell would otherwise point the guard
at the wrong place), and then prints one line per watched place. It also refuses to start when `HOME` is
empty or not a folder.

## What these safety checks are for

They guard against accidents and leftovers from this project's own test files (a
stale link, a swapped folder, a helper called with a bad variable), not against a
test that deliberately races the harness. Removals and writes are checked and
anchored in the checked folder, but a background process that swaps a folder
between the check and the write is not defended against.
