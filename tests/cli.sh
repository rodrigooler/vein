#!/bin/sh
# What an app sees from bin/vein, from "vein new" on. Run by check.sh; prints every failure.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
db="vein_cli_$$"
holder=
cleanup() {
    "$tmp/app/bin/vein" dev stop >/dev/null 2>&1
    [ -n "$holder" ] && kill "$holder" 2>/dev/null && wait "$holder" 2>/dev/null
    pgboxdb drop "$db" >/dev/null 2>&1
    rm -rf "$tmp"
}
trap cleanup EXIT
failed=0
bad() { echo "cli: FAIL $1" >&2; echo "$out" | tail -n 5 >&2; failed=1; }
# want <0|1> <text> <command...>: the command ends ok (0) or not (1) and prints the text.
want() {
    status=$1 text=$2; shift 2
    out="$("$@" 2>&1)"; code=$?
    [ "$code" -ne 0 ] && code=1
    { [ "$code" = "$status" ] && echo "$out" | grep -qF -- "$text"; } || bad "$* (wanted exit $status and: $text)"
}
one_line() { [ "$(echo "$out" | wc -l)" -eq 1 ] || bad "$1: more than one line"; }

"$root/bin/vein" new "$tmp/app" >/dev/null || exit 1
cd "$tmp/app" || exit 1
want 1 "add 'resource <singular> <plural>'" bin/vein check
one_line "a new app"

cat >vein.spec <<'EOF'
resource item items
  name    str  required unique
  stock   int  required min=0
  action take
EOF
want 1 "pub fn Item.before_take(old: Item) needs { sql.Db } fails { Refused } {" bin/vein check
mkdir rules
rule() { printf 'namespace vein\n\npub fn %s(old: Item) needs { sql.Db } fails { Refused } {\n    let _ = Item.add_stock(old.id, -1)?\n}\n' "$1" >rules/item.blood; }
rule Item.before_tale
want 1 "rules/item.blood:3: nothing calls Item.before_tale. Item has: before_create, before_update, before_delete, before_take" bin/vein check
one_line "misspelled rule"
rule Item.before_take
want 0 "no scenario ran, so the rules are untested" bin/vein check

: >scenarios.vein
want 1 "scenarios.vein: no scenario" bin/vein check
printf '# todo\n' >scenarios.vein
want 1 "scenarios.vein: no scenario" bin/vein check
printf 'scenario nothing\n\nscenario x\n  item\n' >scenarios.vein
want 1 "scenarios.vein:1: scenario 'nothing' has no step" bin/vein check
printf 'scenario take\n  item i stock=1\n  take i\n  expect i stock=0\n  take i -> 409\n' >scenario.vein
rm scenarios.vein
want 1 "scenario.vein is not read: rename it to scenarios.vein" bin/vein check
mv scenario.vein scenarios.vein
for f in scenarios.vein vein.spec; do { printf '\357\273\277'; cat $f; } >bom.tmp && mv bom.tmp $f; done
want 0 "vein check: ok (1 scenario)" bin/vein check
printf 'scenario race\n  parallel 3 item name=pen -> 3x201\n' >scenarios.vein
want 1 "expected 3x201, got 1x201 2x409" bin/vein check
rm scenarios.vein

# The server of an app, without a database and on a taken port. The URL goes by environment only.
want 0 "" bin/vein
serve() { PORT="$1" "${BLOOD:-$HOME/.blood/bin/blood}" run; }
nowhere() { ( export DATABASE_URL=postgres://127.0.0.1:1/vein_nowhere; serve 8080 ); }
want 1 "cannot reach the database" nowhere
one_line "no database"
refused() { ( export DATABASE_URL=postgres://nobody@127.0.0.1:1/vein_nowhere; serve 8080 ); }
want 1 "cannot reach the database" refused
one_line "database down"
echo "$out" | grep -qF "127.0.0.1:1" && bad "database down: printed the URL"
python3 -c 'import socket,time; s=socket.socket(); s.bind(("127.0.0.1",0)); s.listen(); print(s.getsockname()[1],flush=True); time.sleep(120)' >port &
holder=$!
while [ ! -s port ]; do sleep 0.1; done
pgboxdb create "$db" --ttl 15m >/dev/null
taken() { ( DATABASE_URL="$(pgboxdb url "$db")"; export DATABASE_URL; serve "$(cat port)" ); }
want 1 "cannot listen on port $(cat port)" taken
echo "$out" | grep -q "blood failure: { kind" && bad "port in use: raw failure"

# kill -9 cannot be trapped: the next "dev stop" or "dev" removes what stayed.
start_dev() {
    bin/vein dev >dev.log 2>&1 &
    dev=$!
    for _ in $(seq 600); do
        url="$(grep -m1 '^http://' dev.log)" && return
        sleep 0.1
    done
    out="$(cat dev.log)"; bad "dev did not start"
}
left() {
    out="$(pgboxdb ls | grep "vein_dev_$1_")" && bad "$2: the database stayed"
    curl -s -m 2 -o /dev/null "$3" && bad "$2: the server stayed"
}
start_dev; kill -9 $dev; wait $dev 2>/dev/null; first=$dev old="$url"
want 0 "removed what a killed run left" bin/vein dev stop
left $first "dev stop after kill -9" "$old/items"
[ -e .vein/api_key ] && bad "dev stop after kill -9: the key stayed"
start_dev; kill -9 $dev; wait $dev 2>/dev/null; second=$dev old="$url"
start_dev
left $second "dev after kill -9" "$old/items"
out="$(pgboxdb ls | grep "vein_dev_${dev}_")"; echo "$out" | grep -qw 2h || bad "dev database TTL is not 2h"
want 0 "vein dev: stopped" bin/vein dev stop

# Start over, as AGENTS.md says it: for an app that never ran outside check and dev.
printf 'namespace vein\n\ntest "sample" {\n    assert NewItem.sample().stock == 1\n}\n' >rules/item_tests.blood
sed 's/item items/thing things/' vein.spec >spec.tmp && mv spec.tmp vein.spec
rm -rf gen vein.lock
want 1 "rules/item.blood:3: no resource makes a type Item: delete Item.before_take, or put the resource back" bin/vein check
one_line "leftover rules"
[ -e rules/item.blood ] || bad "leftover rules were deleted"
rm rules/item.blood rules/item_tests.blood
printf 'namespace vein\n\npub fn Thing.before_take(_old: Thing) {\n}\n' >rules/thing.blood
want 0 "vein check: ok" bin/vein check

[ $failed = 0 ] && echo "cli: ok"
exit $failed
