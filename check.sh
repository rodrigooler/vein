#!/bin/sh
# The framework's gate: the generator's self-check, every app in tests/, and an app made by "vein new".
# tests/*/vein.spec together use every feature of the generator.
set -eu
cd "$(dirname "$0")"
root="$PWD"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

bin/vein selftest
for app in demo full users shop; do
    cd "$root/tests/$app"
    rm -rf gen main.blood vein.lock
    case "$app" in full | users) rm -rf rules ;; esac
    cp -R "$root/bin" "$root/template/package.blood" "$root/template/package.lock" .
    echo "tests/$app"
    bin/vein check
done
"$root/bin/vein" new "$tmp/app"
"$tmp/app/bin/vein" check
