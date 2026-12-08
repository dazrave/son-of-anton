#!/usr/bin/env bash
# The ways soa is started without --no-update that must NEVER update the
# installed copy or the checkout: second-opinion, msg and --selftest (they are
# handled in bin/soa before the update step). A plain launch is the control: it
# does update, so the fixture is able to show an update when there is one.
# shellcheck source=tests/helpers.sh disable=SC2015,SC2016
source "$(dirname "$0")/helpers.sh"
t_sandbox

origin="$T_TMP/origin.git"
seed="$T_TMP/seed"
mkdir -p "$seed"
cp -r "$SOA_ROOT/bin" "$SOA_ROOT/lib" "$SOA_ROOT/providers" "$SOA_ROOT/briefs" "$seed/"
git -C "$seed" init -q -b main
git -C "$seed" add -A && git -C "$seed" commit -q -m 'first'
git clone -q --bare "$seed" "$origin"
git -C "$seed" remote add origin "$origin"
newer() { printf '# newer\n' >>"$seed/lib/remote.sh"; git -C "$seed" add -A && git -C "$seed" commit -q -m newer && git -C "$seed" push -q origin main; }

# state CLONE: everything an update could change.
state() { git -C "$1" rev-parse HEAD; git -C "$1" for-each-ref; git -C "$1" status --porcelain --ignored; find "$1" -path "$1/.git" -prune -o -type f -printf '%p %s %T@\n' | sort; }

mkclone() { git clone -q "$origin" "$1"; }

for entry in 'second-opinion --ai claude --ask none.md' 'msg list' 'msg check' '--selftest'; do
    c="$T_TMP/clone-${entry%% *}"
    rm -rf "$c"; mkclone "$c"
    # The upstream moves on after the clone was made, so there is something to fetch.
    newer
    before="$(state "$c")"
    # shellcheck disable=SC2086
    printf '' | timeout 60 "$c/bin/soa" $entry >/dev/null 2>&1
    t_case "no update from: soa $entry (HEAD, refs, tree unchanged)"
    assert_eq "$(state "$c")" "$before"
    t_case "and it is still behind the upstream: soa $entry"
    [ "$(git -C "$c" rev-parse HEAD)" != "$(git -C "$seed" rev-parse HEAD)" ] && t_ok || t_bad 'it caught up'

done

c="$T_TMP/clone-control"
rm -rf "$c"; mkclone "$c"; newer
t_case 'control: a plain launch of the same clone does update it'
printf '0' | timeout 60 "$c/bin/soa" >/dev/null 2>&1
assert_eq "$(git -C "$c" rev-parse HEAD)" "$(git -C "$seed" rev-parse HEAD)"

t_finish
