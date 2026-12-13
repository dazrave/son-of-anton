#!/usr/bin/env bash
# Node on demand. Some AIs are installed with Node (a free helper program).
# Core offers two helpers so no provider ever needs administrator rights.

# soa_node_major: the main version number of the Node that runs, such as 20.
# Status 1 and no output when there is no node or its answer is not a version.
# The answer is kept for 3 seconds per process (one screen asks many times), by
# the path of the node that answered; soa_node_forget drops it at once.
_SOA_NODE_CACHE=''
soa_node_forget() { _SOA_NODE_CACHE=''; }

_soa_node_probe() {
    local out
    # Bounded when the tools for it exist (run_limited needs mktemp, sleep and
    # kill; a hanging node must never hang a menu).
    if declare -F run_limited >/dev/null 2>&1 && command -v mktemp >/dev/null 2>&1 &&
        command -v sleep >/dev/null 2>&1 && command -v kill >/dev/null 2>&1; then
        out="$(run_limited 10 node --version 2>/dev/null)" || return 1
    else
        out="$(node --version 2>/dev/null </dev/null)" || return 1
    fi
    [[ "$out" =~ ^v?([0-9]+)\.[0-9]+ ]] || return 1
    printf '%s\n' "${BASH_REMATCH[1]}"
}

# _soa_node_get: sets SOA_NODE_MAJOR (empty when unknown) in THIS shell, so the
# kept answer is not lost in a command substitution. Status 1 = no version.
SOA_NODE_MAJOR=''
_soa_node_get() {
    local where cached_where cached_at cached_major
    SOA_NODE_MAJOR=''
    where="$(command -v node 2>/dev/null)" || return 1
    if [ -n "$_SOA_NODE_CACHE" ]; then
        IFS='|' read -r cached_where cached_at cached_major <<<"$_SOA_NODE_CACHE"
        if [ "$cached_where" = "$where" ] && [[ "$cached_at" =~ ^[0-9]+$ ]] && [ $((SECONDS - cached_at)) -lt 3 ]; then
            SOA_NODE_MAJOR="$cached_major"
            [ -n "$SOA_NODE_MAJOR" ]
            return
        fi
    fi
    SOA_NODE_MAJOR="$(_soa_node_probe)"
    _SOA_NODE_CACHE="$where|$SECONDS|$SOA_NODE_MAJOR"
    [ -n "$SOA_NODE_MAJOR" ]
}

soa_node_major() {
    _soa_node_get || return 1
    printf '%s\n' "$SOA_NODE_MAJOR"
}

# soa_node_fits MIN: 0 when a Node of version MIN or newer runs. An empty or
# non-numeric MIN means "any Node", so a plain check still works.
soa_node_fits() {
    [[ "${1:-}" =~ ^[0-9]+$ ]] || return 0
    _soa_node_get || return 1
    [ "$SOA_NODE_MAJOR" -ge "$1" ]
}

# soa_node_say_old MIN [LABEL]: a plain line when Node is missing, unreadable
# or too old. With LABEL (an AI that is already installed) it says so.
soa_node_say_old() {
    local major
    if _soa_node_get; then
        major="$SOA_NODE_MAJOR"
        if [ -n "${2:-}" ]; then ui_warn "$2 is installed, but it needs Node $1 or newer and this computer has Node $major."
        else ui_warn "This AI needs Node $1 or newer, and this computer has Node $major."; fi
    elif command -v node >/dev/null 2>&1; then
        if [ -n "${2:-}" ]; then ui_warn "$2 is installed, but it needs Node $1 or newer and I cannot tell which Node this computer has."
        else ui_warn "This AI needs Node $1 or newer, and I cannot tell which Node this computer has."; fi
    else
        if [ -n "${2:-}" ]; then ui_warn "$2 is installed, but it needs Node $1 or newer and this computer has no Node."
        else ui_warn "This AI needs Node $1 or newer, and this computer has no Node."; fi
    fi
}

# soa_node_route MIN [LABEL]: THE one place that decides how a Node that is
# missing or too old is got. Today: the system's package manager through
# install.sh, after asking it (no password, nothing installed) whether it could
# offer a Node that is new enough; when it cannot, one plain line and status 1
# with nothing run. A later change that gives the launcher its own Node download
# replaces this function only. LABEL names an AI that is already installed.
# Status 0 = a fitting Node and npm are there now.
soa_node_route() {
    local min="${1:-}" label="${2:-}" args=(--only node --yes) old=0
    command -v node >/dev/null 2>&1 && ! soa_node_fits "$min" && old=1
    if [ ! -f "$SOA_ROOT/install.sh" ]; then
        if [ "$old" = 1 ]; then soa_node_say_old "$min" "$label"
        else ui_warn 'This AI needs a free helper program called Node, and it is not on this computer.'; fi
        return 1
    fi
    [ "$old" = 1 ] && soa_node_say_old "$min" "$label"
    if [ -n "$min" ]; then
        # The installer says (plainly) why when it could not help.
        bash "$SOA_ROOT/install.sh" --only node --min "$min" --can-help || return 1
        args=(--only node --min "$min" --yes)
    fi
    if [ "$old" = 1 ]; then ui_say 'I can try to add a newer one for you now.'
    else ui_say 'This AI needs a free helper program called Node. I can add it for you now.'; fi
    ui_confirm 'Go ahead?' y || return 1
    bash "$SOA_ROOT/install.sh" "${args[@]}" || return $?
    soa_node_forget
    soa_node_fits "$min" || { soa_node_say_old "$min" "$label"; return 1; }
}

# soa_node_ready MIN: 0 when node and npm are both there and Node fits MIN.
soa_node_ready() {
    command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1 && soa_node_fits "${1:-}"
}

# soa_need_node [MIN [LABEL]]: 0 when node and npm are both available (and, when
# MIN is given, Node is version MIN or newer). Otherwise soa_node_route.
soa_need_node() {
    soa_node_forget
    soa_node_ready "${1:-}" && return 0
    soa_node_route "${1:-}" "${2:-}"
}

# _npm_ai_node_min BIN: the Node version an npm-installed AI needs, from the
# AI's own file (prov_<BIN>_node_min). Empty when it declares none.
_npm_ai_node_min() {
    declare -F "prov_${1}_node_min" >/dev/null 2>&1 && "prov_${1}_node_min"
    return 0
}

# soa_npm_ai_node_ok BIN PACKAGE: 0 unless BIN is the launcher's own npm copy
# and the Node on this computer is older than that AI needs (or is missing).
# A copy installed another way is not judged here.
soa_npm_ai_node_ok() {
    local found min
    found="$(command -v "$1" 2>/dev/null)" || return 0
    soa_npm_is_ours "$found" "$2" || return 0
    min="$(_npm_ai_node_min "$1")"
    soa_node_fits "$min"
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
    if command -v "$bin" >/dev/null 2>&1; then
        soa_npm_ai_node_ok "$bin" "$package" && return 0
        soa_need_node "$(_npm_ai_node_min "$bin")" "$label" || return 1
        soa_npm_ai_node_ok "$bin" "$package"
        return
    fi
    if [ -e "$found" ] || [ -L "$found" ]; then
        soa_npm_is_ours "$found" "$package" || { _bad "There is already a file called $bin in .local/bin that $(soa_name) did not install, so I will not replace it."; return 1; }
    fi
    soa_need_node "$(_npm_ai_node_min "$bin")" && soa_npm_install "$package" || return 1
    found="$(command -v "$bin" 2>/dev/null)" || { _bad "$label was added, but this window cannot see it yet. Close $(soa_name) and open it again."; return 1; }
    soa_npm_is_ours "$found" "$package" || { _bad "$label was added, but another copy of $label is found first ($found). Remove or update that one instead."; return 1; }
}

# Read the current requests (including missing ones) or the installed versions.
# Keep only the supported identities after verifying one inventory object.
_mise_ai_inventory() {
    local scope="$1" listing
    shift
    listing="$(mise ls "$scope" --json </dev/null)" || return 1
    jq -ces '
        select(length == 1) | .[0] | select(type == "object")
        | select(all(.[]; type == "array"))
        | with_entries(select(.key as $tool | $ARGS.positional | index($tool)))
        | select(all(.[][]; (.installed | type == "boolean")
            and (.version | type == "string" and length > 0)
            and (.install_path | type == "string" and startswith("/"))))
    ' --args "$@" <<<"$listing" 2>/dev/null
}

# Recognize small shell wrappers with a literal mise invocation. Omarchy
# also sets the release age and runs mise use before handing off.
_mise_ai_wrapper_tool() {
    local file="$1" bin="$2" line tool='' use_tool=''
    local word='[[:alnum:]_:@./-]+'
    local shebang='^#![[:blank:]]*(/[^[:blank:]]*/(bash|sh)|/[^[:blank:]]*/env[[:blank:]]+(bash|sh))[[:blank:]]*$'
    local exec_line="^[[:blank:]]*exec[[:blank:]]+mise[[:blank:]]+(x|exec)[[:blank:]]+(\"$word\"|'$word'|$word)[[:blank:]]+--[[:blank:]]+(\"$bin\"|'$bin'|$bin)[[:blank:]]+\"\\\$@\"[[:blank:]]*$"
    local use_line="^[[:blank:]]*mise use -g --quiet (\"$word\"|'$word'|$word) \\|\\| exit 1[[:blank:]]*$"
    local blank='^[[:blank:]]*(#.*)?$'
    local release_age='^[[:blank:]]*export MISE_MINIMUM_RELEASE_AGE=[0-9]+[[:blank:]]*$'
    {
        IFS= read -r line && [[ "$line" =~ $shebang ]] || return 1
        while IFS= read -r line || [ -n "$line" ]; do
            [[ "$line" =~ $blank ]] && continue
            [ -z "$tool" ] || return 1
            if [[ "$line" =~ $exec_line ]]; then
                tool="${BASH_REMATCH[2]}"
            elif [[ "$line" =~ $use_line && -z "$use_tool" ]]; then
                use_tool="${BASH_REMATCH[1]}"
            elif ! [[ "$line" =~ $release_age ]]; then
                return 1
            fi
        done
    } <"$file"
    tool="${tool//[\"\']/}"
    use_tool="${use_tool//[\"\']/}"
    [ -n "$tool" ] && { [ -z "$use_tool" ] || [ "$use_tool" = "$tool" ]; } || return 1
    printf '%s\n' "$tool"
}

# Classify the executable without running it or asking mise to resolve it.
# Status 2 means a clearly external file, 1 means ownership is inconclusive.
_mise_ai_source() {
    local bin="$1" data="$2" installs="$3" shims="$4" found parent target size rc=0
    local -n source_kind="$5" source_value="$6"
    found="$(command -v "$bin")" && parent="$(resolve_path "$(dirname -- "$found")")" &&
        target="$(readlink -f -- "$found")" && [ -f "$target" ] && [ -x "$target" ] &&
        [ -r "$target" ] && size="$(stat -c %s -- "$target" 2>/dev/null || stat -f %z "$target")" || return 1
    if [ "$parent" = "$shims" ] ||
        [ "$target" = "$(readlink -f -- "$(command -v mise)")" ]; then
        source_kind=shim
    elif [[ "$target" == "$installs/"* ]]; then
        source_kind=install
        source_value="$target"
    else
        [[ "$parent/" != "$data/"* && "$parent/" != "$installs/"* &&
            "$target" != "$data/"* && "$target" != "$shims/"* ]] || return 1
        # Without -q, grep reports a read error even if it already found a match.
        LC_ALL=C grep -Iiw -- mise "$target" >/dev/null || rc=$?
        case "$rc" in
            1) return 2 ;;
            0) ;;
            *) return 1 ;;
        esac
        [ "$size" -le 4096 ] && source_value="$(_mise_ai_wrapper_tool "$target" "$bin")" || return 1
        source_kind=wrapper
    fi
}

# Find the installed identity and version that supply BIN.
# Status 2 means the resolved executable is inside mise but absent from this inventory.
_mise_ai_tool() {
    local bin="$1" inventory="$2" installs="$3" kind="$4" source="$5"
    local target wrapper='' tool version dir records
    local -A matches=()
    case "$kind" in
        shim) target="$(mise which "$bin" </dev/null)" || return 1 ;;
        install) target="$source" ;;
        wrapper)
            wrapper="$source"
            # An explicit tool in mise exec can override the default used by a shim.
            jq -e --arg tool "$wrapper" 'has($tool)' <<<"$inventory" >/dev/null || return 1
            target="$(mise which "$bin" --tool="$wrapper" </dev/null)" || return 1 ;;
    esac
    [[ "$target" == /* ]] && target="$(readlink -f -- "$target")" &&
        [[ "$target" == "$installs/"* && -f "$target" && -x "$target" ]] || return 1
    records="$(jq -r --arg wrapper "$wrapper" '
        to_entries[] | .key as $tool | select($wrapper == "" or $tool == $wrapper)
        | .value[] | select(.installed) | $tool + "\t" + .version + "\t" + .install_path
    ' <<<"$inventory")" || return 1
    while IFS=$'\t' read -r tool version dir; do
        [ -n "$dir" ] && dir="$(readlink -f -- "$dir")" &&
            [[ "$dir" == "$installs/"* && "$target" == "$dir/"* ]] && matches["$tool"$'\t'"$version"]=1
    done <<<"$records"
    [ "${#matches[@]}" -ne 0 ] || return 2
    [ "${#matches[@]}" -eq 1 ] || return 1
    printf '%s\n' "${!matches[@]}"
}

# A version pinned by PATH or a link can still be installed after its current
# request moves to a newer version.
_mise_ai_active() {
    local bin="$1" inventory="$2" installs="$3" kind="$4" source="$5" rc=0
    shift 5
    _mise_ai_tool "$bin" "$inventory" "$installs" "$kind" "$source" || rc=$?
    [ "$rc" -eq 2 ] || return "$rc"
    inventory="$(_mise_ai_inventory --installed "$@")" || return 1
    _mise_ai_tool "$bin" "$inventory" "$installs" "$kind" "$source"
}

# Compare resolved versions only when every current request is installed.
_mise_ai_versions() {
    jq -ce --arg tool "$1" '
        .[$tool] | select(length > 0 and all(.[]; .installed)) | map(.version) | unique
    ' <<<"$2"
}

# Keep mise diagnostics for the report while keeping the existing quiet UI.
_mise_ai_upgrade() (
    local bin="$1" diagnostics inventory active tool version updated_tool updated_version versions current resolved rc=0
    local data installs shims kind='' source=''
    local -a identities
    case "$bin" in
        claude) identities=(claude claude-code npm:@anthropic-ai/claude-code) ;;
        codex) identities=(codex npm:@openai/codex) ;;
        gemini) identities=(gemini gemini-cli npm:@google/gemini-cli) ;;
        grok) identities=(grok npm:@xai-official/grok) ;;
        *) return 2 ;;
    esac
    diagnostics="$(mktemp)" || return 1
    trap 'rm -f -- "$diagnostics"' EXIT
    trap 'exit 143' HUP INT TERM
    data="$(resolve_path "${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}")" &&
        installs="$(resolve_path "$data/installs")" && shims="$(resolve_path "$data/shims")" || return 1
    _mise_ai_source "$bin" "$data" "$installs" "$shims" kind source 2>>"$diagnostics" || rc=$?
    [ "$rc" -ne 1 ] || return 1
    inventory="$(_mise_ai_inventory --current "${identities[@]}" 2>>"$diagnostics")" || return 1
    [ "$rc" -eq 0 ] || return "$rc"
    active="$(_mise_ai_active "$bin" "$inventory" "$installs" "$kind" "$source" "${identities[@]}" 2>>"$diagnostics")" || return 1
    IFS=$'\t' read -r tool version <<<"$active"
    _mise_ai_versions "$tool" "$inventory" >/dev/null || return 1
    unset MISE_QUIET
    mise upgrade "$tool" </dev/null >>"$diagnostics" 2>&1 || return 1
    _mise_ai_source "$bin" "$data" "$installs" "$shims" kind source 2>>"$diagnostics" || return 1
    inventory="$(_mise_ai_inventory --current "${identities[@]}" 2>>"$diagnostics")" || return 1
    active="$(_mise_ai_active "$bin" "$inventory" "$installs" "$kind" "$source" "${identities[@]}" 2>>"$diagnostics")" || return 1
    IFS=$'\t' read -r updated_tool updated_version <<<"$active"
    [ "$tool" = "$updated_tool" ] || return 1
    versions="$(_mise_ai_versions "$tool" "$inventory")" || return 1
    current="$(jq -r 'select(length == 1) | .[0]' <<<"$versions")" || return 1
    if [ -z "$current" ]; then
        # Inventory order does not tell us which requested version mise runs.
        resolved="$(_mise_ai_tool "$bin" "$inventory" "$installs" wrapper "$tool" 2>>"$diagnostics")" || return 1
        IFS=$'\t' read -r _ current <<<"$resolved"
    fi
    [ "$updated_version" = "$current" ] || return 5
    [ "$version" = "$updated_version" ] || return 3
    grep -qxF 'mise All tools are up to date' "$diagnostics" || return 4
    grep -qvxF 'mise All tools are up to date' "$diagnostics" || rc=$?
    [ "$rc" -eq 1 ] || return 4
)

# soa_mise_ai_update BIN FALLBACK [ARGS...]: update the active mise copy or
# call the provider's usual updater for an external copy.
soa_mise_ai_update() {
    local bin="$1" rc=0
    shift
    if command -v mise >/dev/null 2>&1; then
        _mise_ai_upgrade "$bin" || rc=$?
        case "$rc" in
            0) return 0 ;;
            2) ;;
            3) SOA_AI_UPDATED=1; return 0 ;;
            4) SOA_AI_UPDATED=unknown; return 0 ;;
            5) SOA_AI_UPDATED=pinned; return 1 ;;
            *) return 1 ;;
        esac
    fi
    "$@"
}

# soa_npm_ai_update BIN PACKAGE LABEL [OWN_UPDATE_ARG...]: update the copy that
# runs, using npm for the launcher's own copy and mise for tools it manages.
# Other copies are updated with their own command where available.
soa_npm_ai_update() {
    local bin="$1" package="$2" label="$3" found
    shift 3
    found="$(command -v "$bin" 2>/dev/null)" || { _bad "$label is not installed."; return 1; }
    if soa_npm_is_ours "$found" "$package"; then
        command -v npm >/dev/null 2>&1 || { _bad "$label is updated with Node, which is missing."; return 1; }
        soa_npm_ai_node_ok "$bin" "$package" || { _bad "$label needs a newer Node than this computer has, so I left it as it is."; return 1; }
        soa_npm_install "$package" || return 1
        found="$(command -v "$bin" 2>/dev/null)"
        if ! soa_npm_is_ours "$found" "$package"; then
            _bad "$label was updated, but the copy of $label that runs is still not the one $(soa_name) manages. Update that one the way it was installed."
            return 1
        fi
        return 0
    fi
    soa_mise_ai_update "$bin" _npm_ai_update_external "$bin" "$label" "$@"
}

_npm_ai_update_external() {
    local bin="$1" label="$2"
    shift 2
    if [ "$#" -gt 0 ] && "$bin" "$@"; then return 0; fi
    _bad "This copy of $label was installed another way, so it has to be updated the way it was installed."
    return 1
}
