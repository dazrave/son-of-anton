#!/usr/bin/env bash
# Sign-in sets (plan amendment A20): different accounts in different places.
#
# The default set is "this computer's sign-ins": no folder, nothing is applied,
# nothing is asked. An extra set is a folder of its own:
#   <config folder>/sign-ins/<set id>/            (mode 700)
#       name                one line, the name a person gave the set
#       keys, routes        saved keys and chosen routes for this set only
#       <ai id>/            that AI's own sign-in folder (mode 700)
# The current set is the exported SOA_SIGNIN_SET (later the brain will choose
# it). Anything that is not an existing set means the default, said once at an
# interactive start and REFUSED by `soa second-opinion` and `soa msg`, which
# must never use other accounts without being told.
#
# An AI is pointed at its folder through the provider's optional functions
# (docs/CONTRACTS.md section 3): signin_vars (the only variable names it may
# set), signin_env FOLDER (NAME=value lines) and signin_clear (variables that
# would otherwise bring in a different account). They are applied in the
# calling subshell only, never in the launcher's own shell.

SIGNIN_ENV=()
SIGNIN_CLEAR=()
SIGNIN_DEFAULT_ID=default

# Provider functions that read or change a sign-in, so run with the set applied.
# Not here: installed, install, update (a tool is installed once for all sets).
SOA_SIGNIN_FUNCS=' signed_in signed_in_plain signin_unchecked sign_in sign_in_methods sign_in_replaces list_chats chat_since new_chat_id '

signin_root() { printf '%s/sign-ins\n' "$(config_dir)"; }

# A set id: a slug of 1 to 32 characters that is not the word for the default.
signin_id_ok() { slug_ok "$1" && [[ "$1" != -* ]] && [ "${#1}" -le 32 ] && [ "$1" != "$SIGNIN_DEFAULT_ID" ]; }

# signin_set_path ID: the set's folder; only ever <sign-ins>/<valid id>.
signin_set_path() {
    signin_id_ok "$1" || return 1
    printf '%s/%s\n' "$(signin_root)" "$1"
}

# A real folder (not a link) the person owns and nobody else can open.
_signin_dir_ok() {
    local p
    [ -d "$1" ] && [ ! -L "$1" ] && [ -O "$1" ] || return 1
    p="$(ls -ld -- "$1" 2>/dev/null)" || return 1
    [[ "${p:4:6}" == '------' ]]
}

# Why SOA_SIGNIN_SET is not usable: 0 = usable or not set (the default),
# 1 = set but not a set that exists.
signin_set_problem() {
    local id="${SOA_SIGNIN_SET:-}" dir
    [ -z "$id" ] || [ "$id" = "$SIGNIN_DEFAULT_ID" ] && return 1
    dir="$(signin_set_path "$id")" || return 0
    _signin_dir_ok "$(signin_root)" || return 0
    _signin_dir_ok "$dir" || return 0
    return 1
}

# The current set's id, or nothing for the default.
signin_set_current() {
    local id="${SOA_SIGNIN_SET:-}"
    [ -n "$id" ] || return 0
    signin_set_problem && return 0
    [ "$id" = "$SIGNIN_DEFAULT_ID" ] && return 0
    printf '%s\n' "$id"
}

# signin_set_select ID: make a set current for this shell (the one way the
# brain wiring will choose). "default" or nothing goes back to this computer's
# sign-ins. A set that does not exist is refused and nothing changes.
signin_set_select() {
    local id="${1:-}"
    if [ -z "$id" ] || [ "$id" = "$SIGNIN_DEFAULT_ID" ]; then
        unset SOA_SIGNIN_SET
        return 0
    fi
    local dir
    dir="$(signin_set_path "$id")" && _signin_dir_ok "$dir" || return 1
    export SOA_SIGNIN_SET="$id"
}

# Every route (menu, chats, resume, helpers, pair-ups, msg, second-opinion,
# setup, sign-in, key save) calls this first: a set that is named but not
# there is refused, and nothing starts. The other sign-ins are never used in
# its place.
signin_set_require() {
    signin_set_problem || return 0
    printf "I could not find the sign-in set you asked for, so I did not start. I never switch to other sign-ins on my own.\n" >&2
    return 1
}

# Where the current set keeps its keys and routes (the config folder itself
# for the default set, so the default's files stay exactly where they were).
# A named set that is not there gives a place that cannot exist, so nothing
# is read from or written to the default's files in its place.
signin_files_dir() {
    local set
    if signin_set_problem; then printf '/dev/null/missing-sign-in-set\n'; return 0; fi
    set="$(signin_set_current)"
    if [ -n "$set" ]; then signin_set_path "$set"; else config_dir; fi
}

# ---- sets: make, list, name ---------------------------------------------

# A set's name, cleaned the way the assistant's name is. Prints it, or returns
# 1 with the reason in NAME_WHY.
_signin_name_clean() {
    _name_clean_into "$1"
    _name_why
    [ -z "$NAME_WHY" ] || return 1
    printf '%s\n' "$NAME_CLEAN"
}

# Under the config lock: write the name file as a new file, then move it.
_signin_name_write() {
    local dir="$1" name="$2" tmp
    tmp="$(umask 077; mktemp "$dir/name.XXXXXX")" || return 1
    if printf '%s\n' "$name" >"$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$dir/name"; then return 0; fi
    rm -f "$tmp"
    return 1
}

_signin_make_locked() {
    local id="$1" name="$2" root dir
    root="$(signin_root)"
    dir="$root/$id"
    [ -e "$dir" ] || [ -L "$dir" ] && return 3
    [ ! -L "$root" ] || return 1
    (umask 077; mkdir -p "$root") && chmod 700 "$root" || return 1
    _signin_dir_ok "$root" || return 1
    (umask 077; mkdir "$dir") && chmod 700 "$dir" || return 1
    _signin_name_write "$dir" "$name" || { rmdir "$dir" 2>/dev/null; return 1; }
}

# Make each separate AI's folder now (Codex gets its settings file) and say
# plainly what is and is not known about each one.
_signin_set_prepare() {
    local old="${SOA_SIGNIN_SET:-}" id
    SOA_SIGNIN_SET="$1"
    for id in "${PROVIDER_IDS[@]}"; do signin_ai_separate "$id" && signin_ai_dir "$1" "$id" >/dev/null; done
    printf 'Your new sign-in set:\n'
    signin_ai_lines
    if [ -n "$old" ]; then SOA_SIGNIN_SET="$old"; else unset SOA_SIGNIN_SET; fi
}

# signin_set_create ID NAME. 0 made; 1 not made (reason printed to stderr).
signin_set_create() {
    local id="$1" name rc
    signin_id_ok "$id" || { printf 'A set id uses small letters, digits and dashes (up to 32), and cannot be "%s".\n' "$SIGNIN_DEFAULT_ID" >&2; return 1; }
    name="$(_signin_name_clean "$2")" || { printf '%s\n' "$NAME_WHY" >&2; return 1; }
    soa_with_lock config 10 _signin_make_locked "$id" "$name"
    rc=$?
    case "$rc" in
        0) _signin_set_prepare "$id"; return 0 ;;
        3) printf 'There is already a sign-in set with that id.\n' >&2 ;;
        *) printf 'I could not make that sign-in set just now.\n' >&2 ;;
    esac
    return 1
}

# signin_set_list: the ids of the sets that exist, one per line.
signin_set_list() {
    local d id
    for d in "$(signin_root)"/*; do
        id="${d##*/}"
        signin_id_ok "$id" && _signin_dir_ok "$d" && printf '%s\n' "$id"
    done
    return 0
}

# signin_set_name ID: the set's name (its id when the name cannot be read).
signin_set_name() {
    local dir name=''
    dir="$(signin_set_path "$1")" && _signin_dir_ok "$dir" || return 1
    if [ -f "$dir/name" ] && [ ! -L "$dir/name" ]; then IFS= read -r name <"$dir/name" || true; fi
    name="$(_signin_name_clean "$name")" || name="$1"
    printf '%s\n' "$name"
}

# signin_set_rename ID NAME
signin_set_rename() {
    local dir name
    if ! dir="$(signin_set_path "$1")" || ! _signin_dir_ok "$dir"; then
        printf 'There is no such sign-in set.\n' >&2
        return 1
    fi
    name="$(_signin_name_clean "$2")" || { printf '%s\n' "$NAME_WHY" >&2; return 1; }
    soa_with_lock config 10 _signin_name_write "$dir" "$name" || { printf 'I could not save that name.\n' >&2; return 1; }
}

# ---- applying a set to one AI ----------------------------------------------

# signin_ai_dir SET AI: the AI's folder in the set (made, mode 700).
signin_ai_dir() {
    local set_dir
    slug_ok "$2" || return 1
    set_dir="$(signin_set_path "$1")" && _signin_dir_ok "$set_dir" || return 1
    [ -d "$set_dir/$2" ] || (umask 077; mkdir "$set_dir/$2") || return 1
    [ -d "$set_dir/$2" ] && [ ! -L "$set_dir/$2" ] && [ -O "$set_dir/$2" ] || return 1
    chmod 700 "$set_dir/$2" || return 1
    # Settings the AI needs in its own new folder (Codex: keep the sign-in in a file).
    if provider_has "$2" signin_prepare; then provider_call "$2" signin_prepare "$set_dir/$2" || return 1; fi
    printf '%s\n' "$set_dir/$2"
}

# Does this AI keep a sign-in of its own per set? Both functions are needed.
signin_ai_separate() {
    provider_has "$1" signin_env && provider_has "$1" signin_vars
}

_signin_name_shape_ok() { [[ "$1" =~ ^[A-Z][A-Z0-9_]{0,63}$ ]]; }

_signin_listed() {
    local want="$1" line
    shift
    for line in "$@"; do [ "$line" = "$want" ] && return 0; done
    return 1
}

# A value must be the AI's own folder or something inside it.
_signin_inside_ok() {
    local value="$1" dir="$2"
    case "$value" in *$'\n'*|*$'\r'*|*/../*|*/..) return 1 ;; esac
    [ "$value" = "$dir" ] || [[ "$value" == "$dir"/* ]]
}

# signin_env_for AI: fills SIGNIN_ENV (NAME=value) and SIGNIN_CLEAR (names to
# remove). Status 0 ok (both may be empty); 1 refused (the AI named something
# it is not allowed to). The default set, and an AI that shares one sign-in,
# give nothing and status 0.
signin_env_for() {
    local ai="$1" set dir line name value
    local -a allowed=() clear=()
    SIGNIN_ENV=()
    SIGNIN_CLEAR=()
    set="$(signin_set_current)"
    [ -n "$set" ] || return 0
    signin_ai_separate "$ai" || return 0
    dir="$(signin_ai_dir "$set" "$ai")" || return 1
    mapfile -t allowed < <(provider_call "$ai" signin_vars 2>/dev/null)
    while IFS= read -r line; do
        [[ "$line" == *=* ]] || return 1
        name="${line%%=*}"
        value="${line#*=}"
        _signin_name_shape_ok "$name" && _signin_listed "$name" "${allowed[@]}" || return 1
        _signin_inside_ok "$value" "$dir" || return 1
        SIGNIN_ENV+=("$name=$value")
    done < <(provider_call "$ai" signin_env "$dir" 2>/dev/null)
    [ "${#SIGNIN_ENV[@]}" -gt 0 ] || return 1
    if provider_has "$ai" signin_clear; then
        mapfile -t clear < <(provider_call "$ai" signin_clear 2>/dev/null)
        for name in "${clear[@]}"; do
            [ -n "$name" ] || continue
            _signin_name_shape_ok "$name" || return 1
            SIGNIN_CLEAR+=("$name")
        done
    fi
    return 0
}

# signin_value AI NAME: the value the current set gives AI's variable NAME,
# without exporting anything. Status 1 = nothing (default set, shared AI, or
# no such variable). For provider code that reads the AI's own folder from the
# launcher's shell, so what it reads is the set's folder, not the default's.
signin_value() {
    local e
    [ -n "${SOA_SIGNIN_SET:-}" ] || return 1
    signin_env_for "$1" || return 1
    for e in "${SIGNIN_ENV[@]}"; do
        [ "${e%%=*}" = "$2" ] && { printf '%s\n' "${e#*=}"; return 0; }
    done
    return 1
}

# signin_apply AI: export the set's variables for AI in THIS shell. Only ever
# call it inside a subshell that is about to run the AI. Status 1 = refused,
# and the AI must not be started.
signin_apply() {
    signin_env_for "$1" || {
        printf 'I could not safely use that sign-in set for this AI, so I did not start it.\n' >&2
        return 1
    }
    [ "${#SIGNIN_CLEAR[@]}" -eq 0 ] || unset "${SIGNIN_CLEAR[@]}" || return 1
    [ "${#SIGNIN_ENV[@]}" -eq 0 ] || export "${SIGNIN_ENV[@]}" || return 1
}

# signin_call AI FUNCTION [ARGS...]: run a provider function with the current
# set applied, in a subshell of its own. Used by provider_call.
signin_call() {
    local ai="$1"
    shift
    signin_set_require || return 1
    if [ -z "$(signin_set_current)" ] || ! signin_ai_separate "$ai"; then "$@"; return; fi
    ( signin_apply "$ai" || exit 1; "$@" )
}

# ---- plain words for screens -------------------------------------------------

# signin_ai_status AI: what can honestly be said about AI in the current set,
# as "KIND reason" with KIND one of separate | unproven | notsep | shared.
# Nothing in the default set. Only what is known is called separate.
signin_ai_status() {
    local ai="$1" set dir line
    set="$(signin_set_current)"
    [ -n "$set" ] || return 0
    if signin_ai_separate "$ai"; then
        dir="$(signin_ai_dir "$set" "$ai")" || { printf 'unproven I could not look at this sign-in folder.\n'; return 0; }
        if provider_has "$ai" signin_status; then
            line="$(provider_call "$ai" signin_status "$dir" 2>/dev/null)"
            line="${line%%$'\n'*}"
        fi
        case "$line" in
            separate\ ?*|unproven\ ?*|notsep\ ?*) printf '%s\n' "$line" ;;
            *) printf 'unproven Meant to be separate, but nothing was checked for this AI.\n' ;;
        esac
    elif provider_has "$ai" signin_status; then
        line="$(provider_call "$ai" signin_status '' 2>/dev/null)"
        line="${line%%$'\n'*}"
        case "$line" in shared\ ?*) printf '%s\n' "$line" ;; *) printf 'shared Nothing in this set changes it.\n' ;; esac
    else
        printf 'shared Nothing in this set changes it.\n'
    fi
}

# signin_ai_line AI: one plain line for a screen: the label and the reason.
signin_ai_line() {
    local label status kind reason
    [ -n "$(signin_set_current)" ] || return 0
    label="$(provider_call "$1" label)"
    status="$(signin_ai_status "$1")"
    kind="${status%% *}"
    reason="${status#* }"
    case "$kind" in
        separate) printf '%s: separate sign-in. %s\n' "$label" "$reason" ;;
        unproven) printf '%s: meant to be separate, not proven on this computer. %s\n' "$label" "$reason" ;;
        notsep) printf '%s: not separate. %s\n' "$label" "$reason" ;;
        *) printf '%s: the same sign-in in every set. %s\n' "$label" "$reason" ;;
    esac
}

# signin_shared_note AI: a line for an AI that has no sign-in of its own in the
# current set. Nothing in the default set or when it has one.
signin_shared_note() {
    [ -n "$(signin_set_current)" ] || return 0
    signin_ai_separate "$1" && return 0
    signin_ai_line "$1"
}

# signin_ai_lines: one plain line per AI for the current set, then GitHub.
signin_ai_lines() {
    local id
    [ -n "$(signin_set_current)" ] || return 0
    for id in "${PROVIDER_IDS[@]}"; do signin_ai_line "$id"; done
    printf 'GitHub: the same sign-in in every set.\n'
}

# Before an AI starts in a set: a provider may name a reason the set would not
# keep its sign-in apart (Gemini: a key file on the way up from the working
# folder). It is said once and the person decides; when nobody can be asked,
# nothing starts. signin_start_gate AI WORKDIR.
signin_start_gate() {
    local ai="$1" dir="$2" warn
    [ -n "$(signin_set_current)" ] || return 0
    provider_has "$ai" signin_start_warn || return 0
    warn="$(provider_call "$ai" signin_start_warn "$dir" 2>/dev/null)"
    [ -n "$warn" ] || return 0
    printf '%s\n' "$warn" >&2
    if [ -t 0 ] || [ "${SOA_INPUT:-}" = pipe ]; then
        ui_confirm 'Start it anyway?' n && return 0
        printf 'Nothing was started.\n' >&2
        return 1
    fi
    printf 'I cannot ask here, so nothing was started.\n' >&2
    return 1
}
