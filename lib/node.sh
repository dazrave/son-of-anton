#!/usr/bin/env bash
# Node on demand. Some AIs are installed with Node (a free helper program).
# Core offers two helpers so no provider ever needs administrator rights.

# soa_need_node: 0 when node and npm are both available. Otherwise offer to
# install Node with the launcher's own installer (the terminal stays attached
# so its questions work) and return its status; 1 when it cannot be offered.
soa_need_node() {
    command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1 && return 0
    if [ ! -f "$SOA_ROOT/install.sh" ]; then
        ui_warn 'This AI needs a free helper program called Node, and it is not on this computer.'
        return 1
    fi
    ui_say 'This AI needs a free helper program called Node. I can add it for you now.'
    ui_confirm 'Go ahead?' y || return 1
    bash "$SOA_ROOT/install.sh" --only node --yes
}

# soa_npm_install PACKAGE: install or update an npm package under ~/.local,
# so it never needs administrator rights. Returns npm's status.
soa_npm_install() {
    npm install -g --prefix "$HOME/.local" "$1"
}

# ---- AIs installed with npm: only ever touch the copy that actually runs ----
# The launcher's own npm copy lives under ~/.local/lib/node_modules. Any other
# copy of the same AI (a system package, another tool's folder) is left alone.

# _npm_package_name PACKAGE: "@openai/codex@latest" -> "@openai/codex".
_npm_package_name() {
    local pkg="$1" rest="${1:1}"
    [[ "$rest" == *@* ]] && pkg="${1:0:1}${rest%@*}"
    printf '%s\n' "$pkg"
}

# soa_npm_is_ours FILE PACKAGE: 0 only when FILE (links resolved) lives inside
# ~/.local/lib/node_modules/<that exact package>/ with no deeper node_modules
# in between. A nested dependency or another package that happens to provide
# the same program name is somebody else's copy.
soa_npm_is_ours() {
    local real home name rest
    real="$(resolve_path "$1")" || return 1
    name="$(_npm_package_name "$2")"
    home="$(resolve_path "$HOME/.local")/lib/node_modules/$name/"
    case "$real" in "$home"*) ;; *) return 1 ;; esac
    rest="${real#"$home"}"
    case "/$rest" in */node_modules/*) return 1 ;; esac
    return 0
}

# soa_npm_ai_install BIN PACKAGE LABEL: install LABEL with npm when no BIN is
# found. Refuses to replace a foreign file at ~/.local/bin/BIN, then checks
# that the new copy is the one that will run. Status 0 = BIN is ready.
soa_npm_ai_install() {
    local bin="$1" package="$2" label="$3" found="$HOME/.local/bin/$1"
    command -v "$bin" >/dev/null 2>&1 && return 0
    if [ -e "$found" ] || [ -L "$found" ]; then
        soa_npm_is_ours "$found" "$package" || { _bad "There is already a file called $bin in .local/bin that Son of Anton did not install, so I will not replace it."; return 1; }
    fi
    soa_need_node && soa_npm_install "$package" || return 1
    found="$(command -v "$bin" 2>/dev/null)" || { _bad "$label was added, but this window cannot see it yet. Close Son of Anton and open it again."; return 1; }
    soa_npm_is_ours "$found" "$package" || { _bad "$label was added, but another copy of $label is found first ($found). Remove or update that one instead."; return 1; }
}

# soa_npm_ai_update BIN PACKAGE LABEL [OWN_UPDATE_ARG...]: update the copy that
# runs. The launcher's own npm copy goes through npm; any other copy runs
# "BIN OWN_UPDATE_ARG..." when the tool has an update command, and otherwise
# (or if that fails) is left alone with a plain explanation, status 1. Never
# creates a second copy and never asks a question.
soa_npm_ai_update() {
    local bin="$1" package="$2" label="$3" found
    shift 3
    found="$(command -v "$bin" 2>/dev/null)" || { _bad "$label is not installed."; return 1; }
    if soa_npm_is_ours "$found" "$package"; then
        command -v npm >/dev/null 2>&1 || { _bad "$label is updated with Node, which is missing."; return 1; }
        soa_npm_install "$package" || return 1
        found="$(command -v "$bin" 2>/dev/null)"
        if ! soa_npm_is_ours "$found" "$package"; then
            _bad "$label was updated, but the copy of $label that runs is still not the one Son of Anton manages. Update that one the way it was installed."
            return 1
        fi
        return 0
    fi
    if [ "$#" -gt 0 ] && "$bin" "$@"; then return 0; fi
    _bad "This copy of $label was installed another way, so it has to be updated the way it was installed."
    return 1
}
