#!/usr/bin/env bash
# The shortcut step: a shortcut named after the brain. On Linux it is a .desktop
# entry (apps menu, and the Desktop folder when there is one). On Windows
# the Windows setup makes it instead.

SOA_TERMINAL_CANDIDATES='x-terminal-emulator gnome-terminal konsole xfce4-terminal mate-terminal kitty alacritty xterm foot ghostty wezterm'

# "wsl", "mac" or "linux" (SOA_PLATFORM lets tests choose).
shortcut_platform() {
    if [ -n "${SOA_PLATFORM:-}" ]; then printf '%s\n' "$SOA_PLATFORM"; return 0; fi
    if [ -n "${WSL_DISTRO_NAME:-}" ] || grep -qi microsoft /proc/version 2>/dev/null; then
        echo wsl
    elif [ "$(uname -s 2>/dev/null)" = Darwin ]; then echo mac
    else echo linux; fi
}

# The words each terminal needs before the command to run.
shortcut_terminal_flag() {
    case "${1##*/}" in
        gnome-terminal) printf '%s\n' '--' ;;
        xfce4-terminal|mate-terminal) printf '%s\n' '-x' ;;
        kitty|xdg-terminal-exec|foot) printf '\n' ;;
        wezterm) printf '%s\n' 'start --' ;;
        *) printf '%s\n' '-e' ;;
    esac
}

# Use the desktop's preferred terminal, then the first installed candidate.
shortcut_find_terminal() {
    local t
    if [ -z "${SOA_TERMINAL_LIST:-}" ]; then
        if type -P xdg-terminal-exec >/dev/null 2>&1; then
            printf '%s\n' xdg-terminal-exec
            return 0
        fi
        t="${TERMINAL:-}"
        case "$t" in
            ''|-*|*'='*|*[$'\n\r\t']*|[!/]*/*) ;;
            *) if type -P -- "$t" >/dev/null 2>&1; then printf '%s\n' "$t"; return 0; fi ;;
        esac
    fi
    for t in ${SOA_TERMINAL_LIST:-$SOA_TERMINAL_CANDIDATES}; do
        type -P -- "$t" >/dev/null 2>&1 && { printf '%s\n' "$t"; return 0; }
    done
    return 1
}

# Quote the terminal executable as one desktop Exec argument.
shortcut_terminal_exec() {
    local t="$1"
    if [[ "$t" == *[!a-zA-Z0-9_./-]* ]]; then
        t="${t//\\/\\\\}"
        t="${t//\"/\\\"}" t="${t//\$/\\\$}" t="${t//\`/\\\`}"
        t="${t//\\/\\\\}" t="${t//%/%%}"
        printf '"%s"\n' "$t"
    else
        printf '%s\n' "$t"
    fi
}

# Fill @NAME@ @EXEC@ @ICON@ without letting any value act as a pattern
# or a command.
shortcut_render() {
    local line before after
    local name="${1//\\/\\\\}"
    while IFS= read -r line; do
        case "$line" in
            *@NAME@*) before="${line%%@NAME@*}" after="${line#*@NAME@}"; line="$before$name$after" ;;
            *@EXEC@*) before="${line%%@EXEC@*}" after="${line#*@EXEC@}"; line="$before$2$after" ;;
            *@ICON@*) before="${line%%@ICON@*}" after="${line#*@ICON@}"; line="$before$3$after" ;;
        esac
        printf '%s\n' "$line"
    done <"$SOA_ROOT/linux/son-of-anton.desktop.in"
}

# Write FILE only when its content would change; make it runnable. Never
# writes through a link, and never replaces a file this setup did not make
# unless the person says yes.
shortcut_write() {
    local file="$1" content="$2"
    if [ -L "$file" ]; then
        ui_warn "$file is a link, so I left it alone."
        return 1
    fi
    if [ -f "$file" ] && [ "$(cat "$file")" = "$content" ]; then
        [ -x "$file" ] || chmod +x "$file"
        return 0
    fi
    if [ -e "$file" ] && ! grep -q '^X-SonOfAnton=true' "$file" 2>/dev/null; then
        ui_warn "A file called $file is already there, and $(soa_name) did not make it."
        ui_confirm 'Replace it?' n || { ui_note 'OK, I left it as it is.'; return 1; }
    fi
    mkdir -p "$(dirname "$file")" && printf '%s\n' "$content" >"$file" && chmod +x "$file" || return 1
    command -v gio >/dev/null 2>&1 && gio set "$file" metadata::trusted true >/dev/null 2>&1
    return 0
}

shortcut_desktop_dir() {
    printf '%s\n' "${XDG_DESKTOP_DIR:-$HOME/Desktop}"
}

setup_shortcut_step() {
    local platform term flag name content apps desk
    platform="$(shortcut_platform)"
    case "$platform" in
        wsl)
            ui_tick 'On Windows the Windows setup makes your shortcut. Nothing to do here.'
            return 0 ;;
        mac)
            ui_note 'Shortcuts are not made on a Mac yet. Open Terminal and type soa.'
            return 1 ;;
    esac
    if ! term="$(shortcut_find_terminal)"; then
        ui_warn "I could not find a terminal program to start $(soa_name) from a shortcut."
        ui_note 'You can still open any terminal window and type soa.'
        return 1
    fi
    name="$(brain_name)"
    ui_confirm "Make a shortcut called \"$name\" in your apps menu?" y || {
        ui_note 'No shortcut made. Open a terminal and type soa whenever you like.'
        return 1
    }
    flag="$(shortcut_terminal_flag "$term")"
    content="$(shortcut_render "$name" "$(shortcut_terminal_exec "$term")${flag:+ $flag} bash -lic \"exec soa\"" "$SOA_ROOT/linux/son-of-anton.png")"
    apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
    shortcut_write "$apps/son-of-anton.desktop" "$content" || { ui_warn 'The shortcut could not be saved.'; return 1; }
    ui_tick "Shortcut \"$name\" is in your apps menu."
    desk="$(shortcut_desktop_dir)"
    if [ -d "$desk" ] && shortcut_write "$desk/son-of-anton.desktop" "$content"; then
        ui_tick 'A copy is on your Desktop too.'
    fi
    return 0
}
