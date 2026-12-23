#!/bin/sh
# The single gate: regenerate from vein.spec, typecheck, then tests against a throwaway Postgres (pgboxdb).
# Then the same for tests/*/vein.spec, which together use every feature of the generator.
set -eu
cd "$(dirname "$0")"
root="$PWD"
BLOOD="${BLOOD:-$HOME/.blood/bin/blood}"
db="vein_check_$$"
trap 'pgboxdb drop "$db" >/dev/null 2>&1 || true' EXIT

# Arguments: names of the tests to run, one after the other. None means every test.
check_app() {
    [ $# -gt 0 ] || set -- ""
    bin/vein
    "$BLOOD" check
    pgboxdb create "$db" --ttl 1h >/dev/null
    for only; do
        DATABASE_URL="$(pgboxdb url "$db")" "$BLOOD" test -k "$only"
    done
    pgboxdb drop "$db" >/dev/null
}

bin/vein selftest
pgboxdb start >/dev/null
check_app
for app in full users shop; do
    cd "$root/tests/$app"
    rm -rf gen vein.lock
    [ "$app" = shop ] || rm -rf rules
    cp -R "$root/bin" "$root/package.blood" "$root/package.lock" .
    case "$app" in
        full) check_app "generated API" "concurrent retries" ;;
        shop) check_app "generated API" "shop rules" ;;
        *) check_app ;;
    esac
done
