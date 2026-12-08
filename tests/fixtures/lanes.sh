#!/usr/bin/env bash
# Test-only stand-ins for every lane function, loaded last through
# SOA_EXTRA_LIB. Core tests assert on these words, never on the real
# "coming soon" stubs, so merged lanes cannot break core tests.
setup_ai_add() { ui_say 'FIXTURE add an AI'; return 1; }
setup_ai_first_run() { ui_say 'You have no AI set up yet. FIXTURE first AI'; return 1; }
setup_git_name_step() { ui_say 'FIXTURE git name'; return 1; }
setup_github_step() { ui_say 'FIXTURE github'; return 1; }
setup_github_settings() { ui_say 'FIXTURE github settings'; return 1; }
brain_link_step() { ui_say 'FIXTURE brain link'; return 1; }
brain_settings() { ui_say 'FIXTURE brain settings'; return 1; }
brain_update_at_launch() { return 0; }
brain_save_notes() { ui_say 'FIXTURE save notes'; return 1; }
projects_menu() { ui_say 'FIXTURE projects'; return 1; }
projects_add() { ui_say 'FIXTURE add project'; return 1; }
pair_menu() { ui_say 'FIXTURE pair'; return 1; }
setup_shortcut_step() { ui_say 'FIXTURE shortcut'; return 1; }
# Lane 2c resolves project slugs; the fixture knows one.
project_path() {
    [ "$1" = fixture-site ] || return 1
    printf '%s\n' "${SOA_FIXTURE_PROJECT:-}"
}
# Optional hooks from real lane files (lib/keys.sh, lib/setup-ai.sh) must not
# leak into core tests, which test the "hook is absent" path. Tests of the
# real lane code unset SOA_EXTRA_LIB, so they keep these functions.
unset -f keys_run_with setup_ai_remove_key
