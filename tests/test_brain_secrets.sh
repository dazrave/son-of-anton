#!/usr/bin/env bash
# The private-looking text check: only a value that IS a placeholder is exempt.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016,SC2329,SC2119,SC2034
source "$(dirname "$0")/helpers.sh"
t_sandbox
unset SOA_EXTRA_LIB SOA_PROVIDERS_DIR
t_load
ui_init

is_secret() { printf '%s\n' "$1" | _brain_stream_secret; }
expect_secret() { t_case "secret: $1"; is_secret "$1" && t_ok || t_bad 'not caught'; }
expect_fine() { t_case "fine: $1"; is_secret "$1" && t_bad 'wrongly caught' || t_ok; }

# real secrets, including near-misses that hide a placeholder word inside
expect_secret 'password: hunter22x'
expect_secret 'PASSWORD=Sup3rSecret'
expect_secret 'password=abcd$efgh'
expect_secret 'password=abcdTODOefgh'
expect_secret 'token=abcxxxdefgh'
expect_secret 'password=changeme123'
expect_secret 'password=todo-list-9x'
expect_secret 'password=YOUR_realkey12'
expect_secret 'password=<a>realsecret'
expect_secret 'api_key=${A}tail1234'
expect_secret 'secret={{x}}real'
expect_secret 'password=$X and token=realvalue99'
expect_secret 'bearer: abcdef123456'
expect_secret 'key sk-abcdxxxxEFGHijkl1234'
expect_secret 'ghp_abcdefghijklxxxxxxxxabcdefgh'
expect_secret 'AKIAABCDEFGH12345678'
expect_secret '-----BEGIN RSA PRIVATE KEY-----'
expect_secret 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9'

# a quoted value is read whole before it is judged
expect_secret 'password="TODO realPassword123"'
expect_secret 'password="<placeholder> realPassword123"'
expect_secret 'password="${VAR} realPassword123"'
expect_secret "password='CHANGEME realPassword123'"
expect_secret 'password="xxxx realPassword123"'
expect_secret 'password: <placeholder> realPassword123'
expect_secret 'password: "unterminated realPassword123'
expect_secret "token: 'abc"

# placeholders that are the whole value
expect_fine 'password: $VAR'
expect_fine 'password=${DB_PASS}'
expect_fine 'token: <your token here>'
expect_fine 'password: "<placeholder>"'
expect_fine "password: '\${DB_PASS}'"
expect_fine 'password: "CHANGEME"'
expect_fine 'api_key={{ key }}'
expect_fine 'secret=xxxxxxxx'
expect_fine 'password=YOUR_PASSWORD'
expect_fine 'password=CHANGEME'
expect_fine 'token=REDACTED'
expect_fine 'password=TODO'
expect_fine 'api_key=/etc/keys/file'
expect_fine 'key sk-xxxxxxxxxxxxxxxxxxxxxxxx'
expect_fine 'AKIAXXXXXXXXXXXXXXXX'
expect_fine 'The password reset page is slow today.'
expect_fine 'I wrote about tokens and secrets in general.'

t_case 'size: a file too big to check counts as private-looking'
big="$T_TMP/big.md"
head -c 2200000 /dev/zero | tr '\0' 'a' >"$big"
_brain_looks_secret "$big" && t_ok || t_bad 'big file passed'
t_case 'size: a small harmless file is fine'
printf 'hello\n' >"$T_TMP/small.md"
_brain_looks_secret "$T_TMP/small.md" && t_bad 'small file flagged' || t_ok

t_finish
