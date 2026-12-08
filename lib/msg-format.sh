#!/usr/bin/env bash
# Messages between AIs (A17): names, ids, headers, receipts and states.
# Nothing here touches git or the network. Reading is forgiving, writing is
# strict: a message written by another tool with an odd header is still
# shown, but every file this launcher writes has the exact shape below.
#
#   message   YYYYMMDD-HHMMSS-FROM-to-TO-abcd.md   (header, blank line, text)
#   receipt   ID.seen-by-WHO.md / ID.taken-by-WHO.md / ID.done-by-WHO.md
#   helper    helpers/NAME.md
#
# No value that came from a message, a header or a file name is ever used as
# a path, a flag or a command unless it has passed one of the checks here.

_MSG_LOWER='abcdefghijklmnopqrstuvwxyz'
_MSG_UPPER='ABCDEFGHIJKLMNOPQRSTUVWXYZ'
# Letters are spelled out, so a locale cannot widen a range such as a-z.
_MSG_NAME_BODY="[0-9${_MSG_LOWER}][0-9${_MSG_LOWER}-]{0,39}"
_MSG_NAME_RE="^${_MSG_NAME_BODY}\$"
_MSG_ID_RE="^[0-9${_MSG_LOWER}${_MSG_UPPER}][0-9${_MSG_LOWER}${_MSG_UPPER}_-]{0,119}\$"
_MSG_STRICT_ID_RE="^[0-9]{8}-[0-9]{6}-${_MSG_NAME_BODY}-to-${_MSG_NAME_BODY}-[${_MSG_LOWER}]{4}\$"
_MSG_STAMP_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
_MSG_RECEIPT_RE="^(.+)\\.(seen|taken|done)-by-(${_MSG_NAME_BODY})\\.md\$"

# A file must be smaller than this to be sent or shown whole.
MSG_MAX_BYTES=65536
# The longest text accepted for sending (the header and receipts fit beside it).
MSG_MAX_TEXT=60000
MSG_MAX_DESC=600

# A name for a person, helper or app: "all" is an ordinary name here.
msg_name_ok() { [[ "$1" =~ $_MSG_NAME_RE ]]; }

# A name that may be chosen for a person, helper or desk: "all" and "unknown"
# are kept for the launcher itself.
msg_name_chosen() { msg_name_ok "$1" && [ "$1" != all ] && [ "$1" != unknown ]; }

# The id of a message already in the folder (any tool may have written it).
msg_id_ok() { [[ "$1" =~ $_MSG_ID_RE ]]; }

# The id shape this launcher writes.
msg_id_strict_ok() { [[ "$1" =~ $_MSG_STRICT_ID_RE ]]; }

msg_stamp_ok() { [[ "$1" =~ $_MSG_STAMP_RE ]]; }

msg_blob_ok() { [[ "$1" =~ ^[0-9a-f]{40,64}$ ]]; }

# Is the file name (no folder) a message that may be read? Receipts and the
# README are not messages; neither is a name with a dot in front of the end.
msg_file_is_message() {
    local name="$1"
    [ "$name" = README.md ] && return 1
    [[ "$name" == *.md ]] || return 1
    msg_id_ok "${name%.md}"
}

# Is the file name a receipt? Sets MSG_R_ID, MSG_R_KIND and MSG_R_WHO.
msg_file_is_receipt() {
    local id kind who
    [[ "$1" =~ $_MSG_RECEIPT_RE ]] || return 1
    id="${BASH_REMATCH[1]}" kind="${BASH_REMATCH[2]}" who="${BASH_REMATCH[3]}"
    msg_id_ok "$id" || return 1
    MSG_R_ID="$id" MSG_R_KIND="$kind" MSG_R_WHO="$who"
}

msg_receipt_name() { printf '%s.%s-by-%s.md\n' "$1" "$2" "$3"; }

msg_now_utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }

# A new id into MSG_NEW_ID: stamp, from, to and four random letters. (Set in
# this shell, not printed, so every call draws fresh random letters.)
msg_make_id() {
    local tail='' i
    for i in 1 2 3 4; do tail+="${_MSG_LOWER:RANDOM%26:1}"; done
    MSG_NEW_ID="$(date -u +%Y%m%d-%H%M%S)-$1-to-$2-$tail"
}

# The year and month ("2026-12") of a time given as seconds since 1970, worked
# out in bash (date options for this differ between systems). Status 1 when
# it is not a whole number.
msg_epoch_month() {
    local t="$1" days z era doe yoe y doy mp m
    [[ "$t" =~ ^(0|[1-9][0-9]{0,11})$ ]] || return 1
    days=$((t / 86400))
    z=$((days + 719468))
    era=$((z / 146097))
    doe=$((z - era * 146097))
    yoe=$(((doe - doe / 1460 + doe / 36524 - doe / 146096) / 365))
    y=$((yoe + era * 400))
    doy=$((doe - (365 * yoe + yoe / 4 - yoe / 100)))
    mp=$(((5 * doy + 2) / 153))
    m=$((mp < 10 ? mp + 3 : mp - 9))
    [ "$m" -gt 2 ] || y=$((y + 1))
    printf '%04d-%02d\n' "$y" "$m"
}

# ---- cleaning text ----------------------------------------------------------

# Text on standard input, with control characters taken out (new lines and
# tabs stay), and the two-byte "C1" controls and the text-direction switches
# too, so a message can never move the cursor, change colours or fake output.
msg_clean_stream() {
    local LC_ALL=C s
    s="$(tr -d '\000-\010\013-\037\177'; printf x)"
    s="${s%x}"
    s="${s//$'\xc2'[$'\x80'-$'\x9f']/}"
    s="${s//$'\xe2\x80'[$'\xaa'-$'\xae']/}"
    s="${s//$'\xe2\x81'[$'\xa6'-$'\xa9']/}"
    printf '%s' "$s"
}

# The same for a value held in a variable: msg_clean TEXT prints it.
msg_clean() { printf '%s' "$1" | msg_clean_stream; }

# One paragraph, at most MSG_MAX_DESC characters: line breaks and tabs become
# spaces, runs of spaces become one, the ends are trimmed.
msg_one_paragraph() {
    local s
    s="$(msg_clean "$1")"
    s="${s//$'\n'/ }"
    s="${s//$'\t'/ }"
    while [[ "$s" == *'  '* ]]; do s="${s//  / }"; done
    s="${s# }"
    s="${s:0:MSG_MAX_DESC}"
    printf '%s' "${s% }"
}

# ---- writing ----------------------------------------------------------------

# msg_compose TO FROM RE TEXT: the whole file. RE may be empty.
msg_compose() {
    printf 'to: %s\nfrom: %s\nsent: %s\n' "$1" "$2" "$(msg_now_utc)"
    [ -z "$3" ] || printf 're: %s\n' "$3"
    printf '\n%s\n' "$4"
}

# A receipt is one line: when.
msg_receipt_text() { printf '%s\n' "$(msg_now_utc)"; }

# A helper file: a short header, a blank line, the one paragraph.
msg_helper_compose() {
    printf 'name: %s\nai: %s\nsaved: %s\n\n%s\n' "$1" "$2" "$(msg_now_utc)" "$3"
}

# ---- reading ----------------------------------------------------------------

# Split a header line "Key: value" into MSG_H_KEY (lower case) and MSG_H_VAL.
_msg_header_line() {
    local line="$1" key val
    [[ "$line" =~ ^[[:space:]]*([A-Za-z]{1,12})[[:space:]]*:[[:space:]]*(.*)$ ]] || return 1
    key="${BASH_REMATCH[1],,}"
    val="${BASH_REMATCH[2]}"
    val="${val%"${val##*[![:space:]]}"}"
    MSG_H_KEY="$key" MSG_H_VAL="$val"
}

# msg_parse TEXT (already cleaned): sets MSG_P_TO MSG_P_FROM MSG_P_SENT
# MSG_P_RE MSG_P_BODY. A missing or odd header gives from "unknown" to "all".
# Only values that pass their checks are kept; the rest are dropped.
msg_parse() {
    local -a lines=()
    local i=0 n first=1 val
    MSG_P_TO=all MSG_P_FROM=unknown MSG_P_SENT='' MSG_P_RE='' MSG_P_BODY=''
    mapfile -t lines <<<"$1"
    n="${#lines[@]}"
    while [ "$i" -lt "$n" ] && _msg_header_line "${lines[i]}"; do
        if [ "$first" = 1 ]; then
            case "$MSG_H_KEY" in to|from|sent|re) ;; *) break ;; esac
            first=0
        fi
        val="${MSG_H_VAL,,}"
        case "$MSG_H_KEY" in
            to) msg_name_ok "$val" && MSG_P_TO="$val" ;;
            from) msg_name_ok "$val" && MSG_P_FROM="$val" ;;
            sent) msg_stamp_ok "${MSG_H_VAL^^}" && MSG_P_SENT="${MSG_H_VAL^^}" ;;
            re) msg_id_ok "$MSG_H_VAL" && MSG_P_RE="$MSG_H_VAL" ;;
        esac
        i=$((i + 1))
    done
    [ "$i" -lt "$n" ] && [ -z "${lines[i]//[[:space:]]/}" ] && i=$((i + 1))
    for ((; i < n; i++)); do MSG_P_BODY+="${lines[i]}"$'\n'; done
    return 0
}

# Helper files: msg_helper_parse TEXT sets MSG_P_NAME, MSG_P_AI and MSG_P_BODY
# (the one-paragraph job). The name and AI keep only if they pass their checks.
msg_helper_parse() {
    local -a lines=()
    local i=0 n val
    MSG_P_NAME='' MSG_P_AI='' MSG_P_BODY=''
    mapfile -t lines <<<"$1"
    n="${#lines[@]}"
    while [ "$i" -lt "$n" ] && _msg_header_line "${lines[i]}"; do
        val="${MSG_H_VAL,,}"
        case "$MSG_H_KEY" in
            name) msg_name_ok "$val" && MSG_P_NAME="$val" ;;
            ai) msg_name_ok "$val" && MSG_P_AI="$val" ;;
        esac
        i=$((i + 1))
    done
    [ "$i" -lt "$n" ] && [ -z "${lines[i]//[[:space:]]/}" ] && i=$((i + 1))
    for ((; i < n; i++)); do MSG_P_BODY+="${lines[i]}"$'\n'; done
    MSG_P_BODY="$(msg_one_paragraph "$MSG_P_BODY")"
}

# ---- states -----------------------------------------------------------------

# Plain words for a receipt kind, and its rank (furthest receipt wins).
msg_state_rank() {
    case "$1" in seen) printf '1' ;; taken) printf '2' ;; done) printf '3' ;; *) printf '0' ;; esac
}

msg_state_word() {
    case "$1" in
        1) printf 'read' ;;
        2) printf 'being worked on' ;;
        3) printf 'done, reply below' ;;
        *) printf 'sent' ;;
    esac
}
