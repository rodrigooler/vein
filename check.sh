#!/bin/sh
# The single gate: regenerate from vein.spec, typecheck, then tests against a throwaway Postgres (pgboxdb).
# Then the same for tests/*/vein.spec, which together use every feature of the generator.
set -eu
cd "$(dirname "$0")"
root="$PWD"
BLOOD="${BLOOD:-$HOME/.blood/bin/blood}"
db="vein_check_$$"
trap 'pgboxdb drop "$db" >/dev/null 2>&1 || true' EXIT

check_app() {
    bin/vein
    "$BLOOD" check
    pgboxdb create "$db" --ttl 1h >/dev/null
    DATABASE_URL="$(pgboxdb url "$db")" "$BLOOD" test
    pgboxdb drop "$db" >/dev/null
}

bin/vein selftest
pgboxdb start >/dev/null
check_app
for app in full users; do
    cd "$root/tests/$app"
    rm -rf gen rules vein.lock
    cp -R "$root/bin" "$root/package.blood" "$root/package.lock" .
    check_app
done
