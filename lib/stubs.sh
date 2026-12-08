#!/usr/bin/env bash
# "Coming soon" stand-ins for work owned by a wave-2 lane that has not merged.
# The lane's own file (see load.sh) is sourced after this one, so its function
# replaces the stand-in. Lanes 2a, 2b and 2c have merged, so their stand-ins
# are gone; the integrator deletes the last one when lane 2d merges.
# Signatures and return codes are fixed in docs/CONTRACTS.md.

# ---- Lane 2d: lib/setup-shortcut.sh -------------------------------------
setup_shortcut_step() { ui_coming_soon 'A desktop shortcut'; return 1; }
