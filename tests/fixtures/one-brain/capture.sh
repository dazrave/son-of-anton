#!/usr/bin/env bash
# Renders the screens a person with ONE brain sees, into OUTDIR, one file each.
# Usage: capture.sh LAUNCHER_FOLDER OUTDIR
# The files next to this script were made by running it on the launcher as it
# was BEFORE the more-than-one-brain change (commit de4bfd8, "main"); the test
# tests/test_brains_screens.sh runs it on the current launcher and compares.
# Everything stays inside a throwaway home.
ROOT="$(cd "$1" && pwd)"
OUT="$2"
mkdir -p "$OUT"
# shellcheck source=/dev/null
source "$ROOT/tests/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
export GIT_CONFIG_NOSYSTEM=1 SOA_HOUR=9 SOA_BRAIN_LOCK_WAIT=2
git config --global user.name 'Sam Smith'
t_only_stubs claude
CFG="$HOME/.config/son-of-anton"
mkdir -p "$CFG" "$HOME/Work/brain"
printf 'SETUP_DONE=yes\nBRAIN_DIR=%s\nBRAIN_NAME=My Notes\n' "$HOME/Work/brain" >"$CFG/config"
printf 'site\t%s\n' "$HOME/Work" >"$CFG/projects.tsv"
tidy() { sed "s#$HOME#<HOME>#g; s#$T_TMP#<TMP>#g"; }

# shellcheck source=/dev/null
source "$ROOT/lib/load.sh"
soa_load_libs
ui_init
printf '0' | soa_main_menu 2>&1 | tidy >"$OUT/main-menu.txt"
printf 'S0\n0' | soa_main_menu 2>&1 | tidy >"$OUT/settings.txt"
{
    ui_banner 'My Notes'; ui_banner 'a'; ui_banner ''
    ui_banner 'abcdefghijklmnopqrstuvwxyzabcdefghijklmn'      # 40 characters: boxed
    ui_banner 'a name with ~ and $ and % in it'
} 2>&1 | tidy >"$OUT/banners.txt"
printf '0' | env TERM=dumb SOA_ROOT="$ROOT" SOA_FAST=1 "$ROOT/bin/soa" --no-update 2>&1 | tidy >"$OUT/full-start.txt"
printf '1\nx0' | env SOA_ROOT="$ROOT" "$ROOT/bin/soa" --no-update 2>&1 | tidy >"$OUT/new-chat.txt"
SOA_INPUT='' "$ROOT/bin/soa" --no-update </dev/null 2>&1 | tidy >"$OUT/not-a-terminal.txt"
t_cleanup
