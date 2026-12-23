#!/bin/sh
# The single gate: regenerate from vein.spec, typecheck, then tests against a throwaway Postgres (pgboxdb).
set -eu
cd "$(dirname "$0")"
BLOOD="${BLOOD:-$HOME/.blood/bin/blood}"
bin/vein selftest
bin/vein
"$BLOOD" check
db="vein_check_$$"
pgboxdb start >/dev/null
pgboxdb create "$db" --ttl 1h >/dev/null
trap 'pgboxdb drop "$db" >/dev/null' EXIT
DATABASE_URL="$(pgboxdb url "$db")" "$BLOOD" test
