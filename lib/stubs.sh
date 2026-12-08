#!/usr/bin/env bash
# "Coming soon" stand-ins for work owned by the wave-2 lanes.
# Each lane ships its own file (see load.sh); because lane files are sourced
# after this one, their functions replace these. Lanes never edit this file;
# the integrator deletes each stub once its lane has merged.
# Signatures and return codes are fixed in docs/CONTRACTS.md.

# ---- Lane 2a: lib/setup-ai.sh -----------------------------------------
# Add an AI: choose, install, sign in, confirm it works, flourish.
setup_ai_add() { ui_coming_soon 'Adding an AI from here'; return 1; }
# First launch with no AI ready. 0 = an AI is now ready, 1 = not now.
setup_ai_first_run() {
    ui_say 'You have no AI set up yet. Which would you like?'
    ui_coming_soon 'Setting up your first AI'
    return 1
}

# ---- Lane 2b: lib/setup-github.sh and lib/brain.sh ---------------------
setup_git_name_step() { ui_coming_soon 'Setting your name for saved notes'; return 1; }
setup_github_step() { ui_coming_soon 'Signing in to GitHub'; return 1; }
setup_github_settings() { ui_coming_soon 'GitHub sign-in'; return 1; }
brain_link_step() { ui_coming_soon 'Linking your brain'; return 1; }
brain_settings() { ui_coming_soon 'Brain settings'; return 1; }
# Launch-time check: fetch and fast-forward the brain when safe. Silent stub.
brain_update_at_launch() { return 0; }
brain_save_notes() { ui_coming_soon 'Save my notes now'; return 1; }
# brain_conf_get KEY -> absolute path of that brain folder (brain.conf value
# or the default), status 1 for an unknown key, status 2 when there is no
# safe folder (outside the brain, "..", or a link leading out): callers must
# then refuse to write. The stub only knows the defaults.
brain_conf_get() {
    local rel
    case "$1" in
        NOTES_DIR) rel='notes/daily' ;;
        TOPICS_DIR) rel='notes/topics' ;;
        INCIDENTS_DIR) rel='notes/incidents' ;;
        DEVICES_DIR) rel='devices' ;;
        PROJECTS_DIR) rel='projects' ;;
        MEMORY_DIR) rel='memory' ;;
        *) return 1 ;;
    esac
    brain_subdir_check "$rel"
}

# ---- Lane 2c: lib/projects.sh and lib/pair.sh --------------------------
projects_menu() { ui_coming_soon 'Working on a project'; return 1; }
projects_add() { ui_coming_soon 'Adding a project'; return 1; }
pair_menu() { ui_coming_soon 'Pair up'; return 1; }
# project_path SLUG -> absolute folder of that project on this computer.
project_path() { return 1; }

# ---- Lane 2d: lib/setup-shortcut.sh -------------------------------------
setup_shortcut_step() { ui_coming_soon 'A desktop shortcut'; return 1; }
