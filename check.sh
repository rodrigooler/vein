#!/bin/sh
# The framework's gate: the generator's self-check, every app in tests/, and what "vein new" users see.
# tests/*/model.blood together use every feature of the generator.
set -eu
cd "$(dirname "$0")"
root="$PWD"

bin/vein selftest
# The python of macOS is 3.9: an agent whose PATH misses the newer one gets it.
[ ! -x /usr/bin/python3 ] || /usr/bin/python3 bin/vein selftest
# The formatter of "vein fmt": its own tests, then every .blood file of the repository is formatted.
fmt="$(mktemp -d)"
cp fmt/*.blood "$fmt/"
(cd "$fmt" && "${BLOOD:-$HOME/.blood/bin/blood}" test)
rm -rf "$fmt"
# shellcheck disable=SC2046
bin/vein fmt --check $(git ls-files -co --exclude-standard '*.blood' | grep -v 'package\.blood$')
for app in demo full users shop tenants product tickets_before tickets existing; do
    cd "$root/tests/$app"
    rm -rf gen vein.lock
    cp "$root/template/package.blood" "$root/template/package.lock" .
    echo "tests/$app"
    "$root/bin/vein" check
done
"$root/tests/cli.sh"
