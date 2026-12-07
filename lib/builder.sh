#!/usr/bin/env bash
# `soa build`: the one command a lead AI runs to hand a plan to a builder.
#   soa build --ai ID --project SLUG-OR-FULL-PATH --plan FILE [--model ID]
# One builder at a time (lock "builder"). The builder works in the project
# folder only, with the saved careful setting, and reads the plan file on
# standard input. Exit status: the builder's, or 2 bad input, 74 brain busy,
# 75 another builder still working.

SOA_BUILD_WAIT="${SOA_BUILD_WAIT:-900}"

_build_usage() {
    printf 'Usage: soa build --ai ID --project NAME-OR-FULL-PATH --plan FILE [--model ID]\n' >&2
}

# Parse options into BUILD_AI, BUILD_PROJECT, BUILD_PLAN, BUILD_MODEL.
_build_parse() {
    BUILD_AI='' BUILD_PROJECT='' BUILD_PLAN='' BUILD_MODEL=''
    while [ "$#" -gt 0 ]; do
        [ "$#" -ge 2 ] || { _build_usage; return 2; }
        case "$1" in
            --ai) BUILD_AI="$2" ;;
            --project) BUILD_PROJECT="$2" ;;
            --plan) BUILD_PLAN="$2" ;;
            --model) BUILD_MODEL="$2" ;;
            *) _build_usage; return 2 ;;
        esac
        shift 2
    done
    [ -n "$BUILD_AI" ] && [ -n "$BUILD_PROJECT" ] && [ -n "$BUILD_PLAN" ] || { _build_usage; return 2; }
}

# Sets BUILD_DIR (absolute) and BUILD_SLUG (slug or empty).
_build_project() {
    BUILD_SLUG=''
    case "$BUILD_PROJECT" in
        /*) BUILD_DIR="$BUILD_PROJECT" ;;
        *)
            slug_ok "$BUILD_PROJECT" || { printf 'Project names use small letters, digits and dashes.\n' >&2; return 2; }
            BUILD_DIR="$(project_path "$BUILD_PROJECT")" || BUILD_DIR=''
            [ -n "$BUILD_DIR" ] || { printf 'I do not know a project called %s on this computer.\n' "$BUILD_PROJECT" >&2; return 2; }
            BUILD_SLUG="$BUILD_PROJECT" ;;
    esac
    if ! abs_path_ok "$BUILD_DIR" || ! [ -d "$BUILD_DIR" ]; then
        printf 'The project folder was not found: %s\n' "$BUILD_DIR" >&2
        return 2
    fi
    BUILD_DIR="$(resolve_path "$BUILD_DIR")"
}

_build_check() {
    provider_known "$BUILD_AI" || { printf 'Unknown AI: %s\n' "$BUILD_AI" >&2; return 2; }
    provider_ready "$BUILD_AI" || { printf '%s is not ready on this computer.\n' "$(provider_call "$BUILD_AI" label)" >&2; return 2; }
    provider_can "$BUILD_AI" one_shot || { printf '%s cannot run a builder step.\n' "$(provider_call "$BUILD_AI" label)" >&2; return 2; }
    [ -n "$BUILD_MODEL" ] || BUILD_MODEL="$(provider_call "$BUILD_AI" builder_model)"
    provider_model_ok "$BUILD_AI" "$BUILD_MODEL" || { printf 'That model is not one this AI offers: %s\n' "$BUILD_MODEL" >&2; return 2; }
    if ! [ -f "$BUILD_PLAN" ] || ! [ -r "$BUILD_PLAN" ]; then
        printf 'The plan file was not found: %s\n' "$BUILD_PLAN" >&2
        return 2
    fi
    BUILD_PLAN="$(resolve_path "$BUILD_PLAN")"
    _build_project
}

_build_locked() {
    local started entry rc
    started="$(date +%s)"
    ai_one_shot_build "$BUILD_AI" "$BUILD_MODEL" "$BUILD_DIR" - || return 2
    entry="$(history_add "$started" "$BUILD_AI" "$BUILD_SLUG" builder '' "$BUILD_MODEL")" || entry=''
    session_run "$BUILD_PLAN"
    rc=$?
    # 75 belongs to the builder lock; a busy brain is reported as 74.
    [ "$rc" -eq 75 ] && rc=74
    [ -n "$entry" ] && _build_note_id "$entry" "$started"
    return "$rc"
}

# Record the builder's chat id when exactly one new chat appeared.
_build_note_id() {
    local id
    id="$(provider_call "$BUILD_AI" chat_since "$BUILD_DIR" "$2" 2>/dev/null)"
    [ -n "$id" ] && history_set_chat_id "$1" "$id"
    return 0
}

soa_build_main() {
    local rc
    _build_parse "$@" || return 2
    _build_check || return 2
    printf 'Careful mode: %s\n' "$(provider_call "$BUILD_AI" careful_note "$(config_get CAREFUL)" one_shot)"
    soa_with_lock builder 0 _build_locked
    rc=$?
    if [ "$rc" -eq 75 ]; then
        printf 'Another builder is still working; waiting for it to finish.\n'
        soa_with_lock builder "$SOA_BUILD_WAIT" _build_locked
        rc=$?
        [ "$rc" -eq 75 ] && printf 'Another builder is still working. Try again when it has finished.\n' >&2
    fi
    return "$rc"
}

# ---- Helpers also used by lane 2c ---------------------------------------

# ai_one_shot_build AI MODEL PROJECT_DIR INSTRUCTIONS
# Fills SOA_CMD / SOA_CMD_CWD for a builder step that works in PROJECT_DIR
# only (no extra folders), with the saved careful setting. INSTRUCTIONS is
# the plan text, or "-" to read it from standard input.
ai_one_shot_build() {
    local ai="$1" model="$2" project="$3" prompt="$4"
    provider_can "$ai" one_shot || { ui_warn "$(provider_call "$ai" label) cannot run a builder step."; return 1; }
    SOA_EXTRA_OPTS=()
    provider_call "$ai" command one_shot "$(config_get CAREFUL)" "$model" "$project" '' "$prompt"
}
