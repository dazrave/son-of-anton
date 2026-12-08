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
