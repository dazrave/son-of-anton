#!/usr/bin/env bash
# Test-only stand-ins for every optional-library function, loaded last through
# SOA_EXTRA_LIB. Core tests assert on these words, never on the real optional
# code, so changes there cannot break core tests.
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
# The projects library resolves project slugs; the fixture knows one.
project_path() {
    [ "$1" = fixture-site ] || return 1
    printf '%s\n' "${SOA_FIXTURE_PROJECT:-}"
}
