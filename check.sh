#!/bin/sh
# The framework's gate: the generator's self-check, every app in tests/, and what "cyanblood new" users see.
# tests/*/model.blood together use every feature of the generator.
set -eu
cd "$(dirname "$0")"
root="$PWD"
# Blood keeps a store of hundreds of MB for each directory it builds: drop those of directories that are gone.
trap 'python3 -c "
import json, os, shutil, pathlib
xdg = os.environ.get(\"XDG_CACHE_HOME\", \"\")
cache = os.environ.get(\"BLOOD_CACHE_DIR\") or os.path.join(xdg if os.path.isabs(xdg) else os.path.expanduser(\"~/.cache\"), \"blood\")
for origin in pathlib.Path(cache).glob(\"v1/ws/*/origin\"):
    if not os.path.exists(json.loads(origin.read_text())[\"physical_path\"]):
        shutil.rmtree(origin.parent, ignore_errors=True)
"' EXIT

# What apps see changes only with its upgrade steps written down.
base="$(git merge-base origin/main HEAD)"
changed="$(git diff --name-only "$base" -- bin modules template fmt && git ls-files -o --exclude-standard -- bin modules template fmt)"
if [ -n "$changed" ] && { [ ! -f CHANGELOG.md ] || git diff --quiet "$base" -- CHANGELOG.md; }; then
    echo "check.sh: add to CHANGELOG.md the steps an app needs to upgrade (or 'nothing to do')" >&2
    exit 1
fi

# Apps deploy with the old command name: the link must keep working.
[ "$(readlink bin/vein)" = cyanblood ]
bin/cyanblood selftest
# The python of macOS is 3.9: an agent whose PATH misses the newer one gets it.
[ ! -x /usr/bin/python3 ] || /usr/bin/python3 bin/cyanblood selftest
# The formatter of "cyanblood fmt": its own tests, then every .blood file of the repository is formatted.
fmt="$(mktemp -d)"
cp fmt/*.blood "$fmt/"
(cd "$fmt" && "${BLOOD:-$HOME/.blood/bin/blood}" test)
rm -rf "$fmt"
# shellcheck disable=SC2046
bin/cyanblood fmt --check $(git ls-files -co --exclude-standard '*.blood' | grep -v 'package\.blood$')
for app in demo full users shop tenants product tickets_before tickets existing; do
    cd "$root/tests/$app"
    rm -rf gen vein.lock
    cp "$root/template/package.blood" "$root/template/package.lock" .
    echo "tests/$app"
    "$root/bin/cyanblood" check
done
"$root/tests/cli.sh"
