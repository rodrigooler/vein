#!/bin/sh
# What an app sees from cyanblood, from "cyanblood new" on. Run by check.sh; prints every failure.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
db="vein_cli_$$"
cyanblood="$root/bin/cyanblood"
holder=
others=
cleanup() {
    ( cd "$tmp/app" && "$cyanblood" dev stop ) >/dev/null 2>&1
    [ -n "$holder" ] && kill "$holder" 2>/dev/null && wait "$holder" 2>/dev/null
    for pid in $others; do kill "$pid" 2>/dev/null && wait "$pid" 2>/dev/null; done
    pgboxdb drop "${db}_late" >/dev/null 2>&1
    pgboxdb drop "$db" >/dev/null 2>&1
    pgboxdb drop "${db}_sql" >/dev/null 2>&1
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

cd "$tmp" && want 1 "no package.blood here" "$cyanblood" check
"$cyanblood" new "$tmp/app" >/dev/null || exit 1
cd "$tmp/app" || exit 1
want 1 "no table yet: write a struct with @derive(Table) in <subject>/model.blood" "$cyanblood" check
one_line "a new app"

cat >model.blood <<'EOF'
namespace app.model

@derive(Table)
pub struct Item {
    @Table(unique: true) name: str,
    @Table(min: 0) stock: i64,
}

@derive(Action)
pub struct TakeItem {}
EOF
want 1 "pub fn Item.before_take(old: Item) needs { sql.Db } fails { Refused } {" "$cyanblood" check
mkdir rules
rule() { printf 'namespace app\n\npub fn %s(old: Item) needs { sql.Db } fails { Refused } {\n    let _ = Item.add_stock(old.id, -1)?\n}\n' "$1" >rules/item.blood; }
rule Item.before_tale
want 1 "rules/item.blood:3: nothing calls Item.before_tale. Item has: before_create, before_update, before_delete, before_take" "$cyanblood" check
one_line "misspelled rule"
rule Item.before_take
want 0 "no scenario ran, so the rules are untested" "$cyanblood" check
git init -q . && git add -A
out="$(git ls-files | tr '\n' ' ')"
case "$out" in *gen/*|*.blood/pkgs*) bad "generated files in git" ;; esac
for f in CLAUDE.md llms/api.md llms/blood/effects.md vein.lock; do echo "$out" | grep -qF "$f " || bad "$f is not in git"; done

# Lint reports what the app wrote, with its line, and fails nothing.
want 0 "advice lint[unmarked_copy] (app.model.TakeItem)" "$cyanblood" check
echo "$out" | grep -qE '^model\.blood:[0-9]+: advice' || bad "a lint finding without its line"
echo "$out" | grep -qE '^(gen|\.blood)/' && bad "lint reported a file that the app did not write"
# cyanblood drops the database password from the reports of "blood test": they must still be where it looks.
find "${BLOOD_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/blood}"/v1/ws/*/*/test-runs -type f -newer model.blood | grep -q . || bad "Blood moved its test reports: see forget_reports"
printf 'namespace app\n\npub fn same(n: i64) -> i64 { n.clone() }\n' >same.blood
want 0 "cyanblood check: lint --fix wrote same.blood" "$cyanblood" check --fix
grep -q clone same.blood && bad "check --fix changed nothing"
rm same.blood
printf 'namespace app\n\npub fn twice(n: i64) -> i64 {\n  n * 2   \n}\n' >loose.blood
want 1 "loose.blood: not formatted" "$cyanblood" fmt --check
want 0 "cyanblood fmt: wrote loose.blood" "$cyanblood" fmt
[ "$(cat loose.blood)" = "$(printf 'namespace app\n\npub fn twice(n: i64) -> i64 {\n    n * 2\n}')" ] || bad "cyanblood fmt: unexpected result"
want 0 "" "$cyanblood" fmt --check
printf 'fn f() {\n' >loose.blood
want 1 "cannot format this" "$cyanblood" fmt
[ "$(cat loose.blood)" = "fn f() {" ] || bad "cyanblood fmt wrote a file that it cannot read"
rm loose.blood
printf 'def f():\n    pass\n' >loose.py
want 1 "usage" "$cyanblood" fmt loose.py
printf 'namespace app\n\npub fn twice(n: i64) -> i64 {\nn * 2\n}\n' >loose.txt
chmod 644 loose.txt && ln -s loose.txt loose.blood
want 0 "cyanblood fmt: wrote loose.txt" "$cyanblood" fmt loose.blood
[ -L loose.blood ] && [ -n "$(find loose.txt -perm 644)" ] || bad "cyanblood fmt replaced a link or changed a mode"
rm loose.blood loose.txt loose.py

scenario() { printf 'namespace app\n\ntest "take" {\n    provide { Fresh } {\n        let i = TestItem { stock: 1 }.made()\n        assert i.http_take().status() == 200 && i.now().stock == 0\n        %s\n    }\n}\n' "$1" >scenarios_tests.blood; }
scenario 'assert i.http_take().status() == 409'
want 0 "cyanblood check: ok (1 scenario over HTTP and PostgreSQL; the server started and answered GET /items 200)" "$cyanblood" check
printf '#!/bin/sh\n[ "$1" = run ] && { echo "boom"; exit 1; }\nexec "$HOME/.blood/bin/blood" "$@"\n' >"$tmp/no-run" && chmod +x "$tmp/no-run"
want 1 "the tests pass, but the server does not start" env BLOOD="$tmp/no-run" "$cyanblood" check
scenario 'assert i.http_take().status() == 200'
want 1 "409 != 200" "$cyanblood" check
echo "$out" | grep -qF "scenarios_tests.blood:7: assert i.http_take().status() == 200" || bad "a failed scenario does not show its line"
echo "$out" | grep -qF "last request: POST /items/1/take" || bad "a failed scenario does not show its last request"
scenario 'let _ = TestItem { stock: -1 }.made()'
want 1 "answered 422" "$cyanblood" check
scenario 'assert TestItem { name: "pen" }.call().times(3) == "3x201"'
want 1 '"1x201 2x409" != "3x201"' "$cyanblood" check
scenario 'assert i.now().stok == 0'
want 1 "scenarios_tests.blood:7" "$cyanblood" check
scenario 'assert i.http_take().status() == 409'
cp rules/item.blood "$tmp/item.blood"
printf 'namespace app\n\npub fn Item.before_take(_old: Item) needs { sql.Db } fails { Refused } {\n    let _ = db(try sql"SELECT nope FROM items".scalar<i64>())?\n}\n' >rules/item.blood
want 1 'because of SQL: column "nope" does not exist' "$cyanblood" check
rm scenarios_tests.blood
want 1 'because of SQL: column "nope" does not exist' "$cyanblood" check
mv "$tmp/item.blood" rules/item.blood

# gen/ is not in git: it follows vein.lock from branch to branch.
git() { command git -c user.name=t -c user.email=t@example.com "$@"; }
commit() { git add -A && git commit -qm "$1"; }
commit base; main="$(git branch --show-current)"; git checkout -q -b more
sed 's/^    @Table(min: 0) stock/    note: Option<str>,\n&/' model.blood >model.tmp && mv model.tmp model.blood
want 0 "cyanblood check: ok" "$cyanblood" check
grep -q note gen/migrations.blood || bad "the new field has no migration"
commit more; git checkout -q "$main"
want 0 "cyanblood check: ok" "$cyanblood" check
grep -q note gen/migrations.blood && bad "gen/ kept the migration of another branch"
git checkout -q -b crates
printf '\n@derive(Table)\npub struct Crate { label: str, }\n' >>model.blood
printf 'namespace app\n\npub fn Crate.before_create(input: NewCrate) {\n}\n' >rules/crate.blood
want 0 "cyanblood check: ok" "$cyanblood" check
commit crates; git checkout -q "$main"
want 0 "cyanblood check: ok" "$cyanblood" check
[ -e gen/crates.blood ] && bad "gen/ kept the table of another branch"
git checkout -q -b other
sed 's/^    @Table(min: 0) stock/    color: Option<str>,\n&/' model.blood >model.tmp && mv model.tmp model.blood
want 0 "cyanblood check: ok" "$cyanblood" check
commit other; git merge -q more >/dev/null 2>&1 && bad "two branches changed vein.lock and git saw no conflict"
sed -E '/^(<<<<<<<|=======|>>>>>>>)/d' model.blood >model.tmp && mv model.tmp model.blood
want 0 "cyanblood check: ok" "$cyanblood" check
grep -q color gen/migrations.blood && grep -q note gen/migrations.blood || bad "a merge lost a migration"
printf '<<<<<<< HEAD\n' >>vein.lock
want 1 "vein.lock has a merge conflict: keep both sides in <subject>/model.blood" "$cyanblood" check
one_line "merge conflict"
git checkout -q -f "$main"
want 0 "cyanblood check: ok" "$cyanblood" check
[ -z "$(git status --short)" ] || { out="$(git status --short)"; bad "a check after a branch switch changed files in git"; }

# The server of an app, without a database and on a taken port. The URL goes by environment only.
want 0 "" "$cyanblood"
serve() { PORT="$1" "${BLOOD:-$HOME/.blood/bin/blood}" run; }
nowhere() { ( export DATABASE_URL=postgres://127.0.0.1:1/vein_nowhere; serve 8080 ); }
want 1 "cannot reach the database" nowhere
one_line "no database"
refused() { ( export DATABASE_URL=postgres://nobody@127.0.0.1:1/vein_nowhere; serve 8080 ); }
want 1 "cannot reach the database" refused
one_line "database down"
echo "$out" | grep -qF "127.0.0.1:1" && bad "database down: printed the URL"
python3 -c 'import socket,time; s=socket.socket(); s.bind(("127.0.0.1",0)); s.listen(); print(s.getsockname()[1],flush=True); time.sleep(600)' >port &
holder=$!
while [ ! -s port ]; do sleep 0.1; done
pgboxdb create "$db" --ttl 15m >/dev/null
taken() { ( DATABASE_URL="$(pgboxdb url "$db")"; export DATABASE_URL; serve "$(cat port)" ); }
want 1 "cannot listen on 127.0.0.1:$(cat port)" taken
# TEST-NET-1 belongs to no machine: the server tried the address it was given.
export LISTEN_ADDR=192.0.2.1
want 1 "cannot listen on 192.0.2.1:$(cat port)" taken
export LISTEN_ADDR=localhost
want 1 "LISTEN_ADDR must be an IPv4 address" taken
one_line "bad address"
unset LISTEN_ADDR
echo "$out" | grep -q "blood failure: { kind" && bad "port in use: raw failure"

# migrations/*.sql: "cannot listen" means that the server got past them.
port="$PWD/port"
cp -R "$root/tests/tenants" "$tmp/tenants" && cd "$tmp/tenants" && rm -rf gen .blood && cp "$root/template/package.blood" "$root/template/package.lock" .
pgboxdb create "${db}_sql" --ttl 1h >/dev/null
start() { "$cyanblood" >/dev/null && ( DATABASE_URL="$(pgboxdb url "${db}_sql")"; export DATABASE_URL; serve "$(cat "$port")" ); }
want 1 "cannot listen on" start
want 1 "cannot listen on" start
printf 'CREATE TABLE half (id BIGINT);\nSELECT nope;\n' >migrations/004_half.sql
want 1 'migrations/004_half.sql failed: column "nope" does not exist' start
printf 'CREATE TABLE half (id BIGINT);\n' >migrations/004_half.sql
want 1 "cannot listen on" start
echo "-- a word" >>migrations/002_verifications.sql
want 1 "migrations/002_verifications.sql changed after it was applied" start
export MIGRATE=off
want 1 "cannot listen on" start
unset MIGRATE
cp "$root/tests/tenants/migrations/002_verifications.sql" migrations/

# The server of an app with ready parts does not start when a secret is missing or published; no database is reached.
"$cyanblood" new "$tmp/parts" >/dev/null && cd "$tmp/parts" && rm -r customers
printf 'namespace app\n//@use fields turnstile\n' >parts.blood
"$cyanblood" >/dev/null || bad "cyanblood: ready parts"
boot() { ( export DATABASE_URL=postgres://127.0.0.1:1/vein_nowhere "$@"; serve 8080 ); }
own=CQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQk
prod() { boot APP_ENV=production TURNSTILE_SECRET_KEY=own-secret FIELD_ENCRYPTION_MASTER_KEYS="{\"k1\":\"$own\"}" FIELD_ENCRYPTION_ACTIVE_KEY_ID=k1 FIELD_BLIND_INDEX_KEY="$own" AUDIT_PSEUDONYM_KEY="p$own" AUDIT_CHAIN_KEY="c$own" "$@"; }
want 1 "APP_ENV must be exactly one of" boot APP_ENV=prod
one_line "misspelled APP_ENV"
want 1 "APP_ENV must be exactly one of" boot APP_ENV="test "
want 1 "TURNSTILE_SECRET_KEY is required" prod TURNSTILE_SECRET_KEY=
want 1 "TURNSTILE_SECRET_KEY is required" prod TURNSTILE_SECRET_KEY=1x0000000000000000000000000000000AA
want 1 "FIELD_ENCRYPTION_MASTER_KEYS" prod FIELD_ENCRYPTION_MASTER_KEYS=
want 1 "FIELD_ENCRYPTION_MASTER_KEYS" prod FIELD_BLIND_INDEX_KEY=AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI
want 1 "AUDIT_PSEUDONYM_KEY" prod AUDIT_CHAIN_KEY=
want 1 "AUDIT_PSEUDONYM_KEY" prod AUDIT_CHAIN_KEY="p$own"
want 1 "AUDIT_PSEUDONYM_KEY" prod AUDIT_PSEUDONYM_KEY=local-dev-only-audit-pseudonym-key-0123456789
want 1 "LISTEN_ADDR must be a loopback address" prod LISTEN_ADDR=0.0.0.0
one_line "client address"
want 1 "LISTEN_ADDR must be a loopback address" prod LISTEN_ADDR=0.0.0.0 CLIENT_IP_HEADER=x-ip TRUSTED_PROXY_CIDRS=0.0.0.0/0
want 1 "TRUSTED_PROXY_CIDRS must hold 127.0.0.1" prod CLIENT_IP_HEADER=x-ip
want 1 "TRUSTED_PROXY_CIDRS must hold 127.0.0.1" prod CLIENT_IP_HEADER=x-ip TRUSTED_PROXY_CIDRS=10.0.0.0/8
want 1 "TRUSTED_PROXY_CIDRS contains a malformed entry" prod CLIENT_IP_HEADER=x-ip TRUSTED_PROXY_CIDRS=127.0.0.1,nope
want 1 "cannot reach the database" prod CLIENT_IP_HEADER=x-ip TRUSTED_PROXY_CIDRS="127.0.0.1/32, 10.0.0.0/8"
want 1 "cannot reach the database" prod LISTEN_ADDR=127.0.0.2
want 1 "cannot reach the database" boot APP_ENV=development TURNSTILE_SECRET_KEY=any LISTEN_ADDR=0.0.0.0
want 1 "cannot reach the database" prod
cd "$tmp/tenants" || exit 1

# The scenarios of tests/tenants see a tenant that reads the rows of another, and a door left open.
breaks() {
    sed "$2" "$1" >"$tmp/broken" && ! cmp -s "$1" "$tmp/broken" || bad "nothing to break: $2"
    cp "$1" "$tmp/whole" && cp "$tmp/broken" "$1"
    want 1 "$3" "$cyanblood" check
    cp "$tmp/whole" "$1"
}
breaks migrations/002_verifications.sql 's/USING (account_id = app_tenant())/USING (true)/' "row level security keeps the rows"
breaks rules/auth.blood 's/("role", "pg_monitor"), //' "row level security keeps the rows"
breaks rules/auth.blood 's/"csrf_failed"/"other"/' "session without its csrf token"
breaks rules/around.blood 's/, "x-request-id", id)$/, "x-other", id)/' "names every request and stops a large one"
breaks rules/verifications.blood 's/VerificationsLive/VerificationsPublic/' "VerificationsPublic answers anyone, so it has no Caller"
breaks rules/verifications.blood 's/SharedLinksPublic/SharedLinksOpen/' "write one layer for SharedLinks: SharedLinksLive asks who the caller is, SharedLinksPublic answers anyone"
breaks model.blood 's/key: true/auth: true/' "authenticate already guards every table: drop auth"

# A server that starts without its database, and the ready part fetch against a stub.
"$cyanblood" new "$tmp/plumb" >/dev/null && cd "$tmp/plumb" && rm -r customers
mkdir f && printf 'namespace app.model\n\n@derive(Input) @Input(lenient: false)\npub struct Extra { name: str }\n' >f/model.blood
cat >app.blood <<'EOF'
namespace app
//@use fetch

const START_WITHOUT_DATABASE: bool = true

//@public GET /one
fn one() -> http.Response needs { sql.Db } {
    match try sql"SELECT 1::bigint".scalar<i64>() { .Ok(n) => http.Response.text(200, "$n"), .Err(_) => http.Response.text(503, "down") }
}

pub fn job_call(args: Vec<str>) -> u8 needs { std.sys.Stdio, std.sys.Net, std.sys.Dns, std.sys.Clock, std.sys.Poll, std.sys.Random, std.sys.TlsRoots } {
    if args.len() < 2 { return 0 }
    let max = match args.len() { 2 => 16000000u64, _ => args[2].parse_u64() ?? 0u64 }
    match fetch_url(args[0].clone(), FetchOptions { timeout_ms: 2000, redirects: args[1] == "follow", max_bytes: max }) {
        .Ok(got) => {
            let line = "${got.status} ${got.headers.get("x-seen") ?? "-"} "
            let _ = try std.sys.Stdio.write_out(std.bytes.of_str(line))
            let _ = try std.sys.Stdio.write_out(got.body)
            0
        }
        .Err(why) => { std.sys.Stdio.eprintln(why); 1 }
    }
}
EOF
cat >"$tmp/stub.py" <<'EOF'
import gzip, http.server


class Stub(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        zipped = "gzip" in self.headers.get("accept-encoding", "")
        body = gzip.compress(b"a" * 2000 if self.path == "/big" else b"small") if zipped else b"plain"
        if self.path == "/file.gz":
            body = gzip.compress(b"x" * 100, mtime=0)
        moved = self.path == "/moved"
        self.send_response(302 if moved else 404 if self.path == "/no" else 200)
        if moved:
            self.send_header("location", "/")
            body = b""
        else:
            self.send_header("x-seen", "yes")
            if zipped and self.path != "/file.gz":
                self.send_header("content-encoding", "gzip")
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


server = http.server.HTTPServer(("127.0.0.1", 0), Stub)
print(server.server_port, flush=True)
server.serve_forever()
EOF
python3 "$tmp/stub.py" >stub.port &
others="$!"
python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])' >app.port
{ "$cyanblood" && "${BLOOD:-$HOME/.blood/bin/blood}" check && "${BLOOD:-$HOME/.blood/bin/blood}" build -o server; } >build.log 2>&1 || { out="$(cat build.log)"; bad "the app of the plumbing does not build"; }
while [ ! -s stub.port ]; do sleep 0.1; done
stub="http://127.0.0.1:$(cat stub.port)"
late() { ( DATABASE_URL="$(pgboxdb url "$db" | sed "s/$db/${db}_late/")"; export DATABASE_URL; exec "$@" ); }
here() { ( DATABASE_URL="$(pgboxdb url "$db")"; export DATABASE_URL; "$@" ); }
# The first bytes of the body after "200 yes ", in hex.
piped() { here ./server call "$1" no | tail -c +9 | head -c 4 | od -An -tx1; }
want 0 "200 yes small" here ./server call "$stub/" no
want 0 "404 yes small" here ./server call "$stub/no" no
want 0 "302 -" here ./server call "$stub/moved" no
want 0 "200 yes small" here ./server call "$stub/moved" follow
# max_bytes is the limit of the gunzipped body too, and only what the server says is gzip is gunzipped.
want 0 "200 yes aaaa" here ./server call "$stub/big" no 2000
want 1 "over max_bytes (1999)" here ./server call "$stub/big" no 1999
want 0 "200 yes small" here ./server call "$stub/" no 18446744073709551615
want 0 "$(python3 -c 'import gzip,sys; sys.stdout.buffer.write(gzip.compress(b"x"*100, mtime=0)[:4])' | od -An -tx1)" piped "$stub/file.gz"
want 1 "Connection refused" here ./server call "http://127.0.0.1:1/" no
want 1 "cannot reach the database" late ./server call
# Not through late(): $! has to be the server, or the cleanup leaves it running.
DATABASE_URL="$(pgboxdb url "$db" | sed "s/$db/${db}_late/")" PORT="$(cat app.port)" ./server >server.log 2>&1 &
others="$others $!"
url="http://127.0.0.1:$(cat app.port)/one"
want 0 "down 503" curl -s -w ' %{http_code}' --retry 50 --retry-delay 1 --retry-connrefused --max-time 30 "$url"
pgboxdb create "${db}_late" --ttl 15m >/dev/null
answers() { for _ in 1 2 3 4 5 6 7 8 9 10; do [ "$(curl -s "$url")" = 1 ] && { echo back; return; }; sleep 1; done; return 1; }
want 0 "back" answers

# Routes and SQL of the app's own, and no model.blood.
"$cyanblood" new "$tmp/bare" >/dev/null && cd "$tmp/bare" && rm -r customers && mkdir migrations
echo "CREATE TABLE idempotency_keys (id BIGINT); INSERT INTO idempotency_keys VALUES (7);" >migrations/1.sql
cat >hello.blood <<'EOF'
namespace app

@derive(http.Api)
@http.Api(prefix: "/v1/hello-world")
pub service Hello {
    @http.patch(path: "/{name}")
    fn greet(name: str) -> str fails { Refused }
}

pub layer HelloLive: Hello needs { sql.Db } {
    fn greet(name: str) -> str fails { Refused } {
        "$name ${db(try sql"SELECT id FROM idempotency_keys".scalar<i64>())?}"
    }
}
EOF
printf 'namespace app\n\ntest "hello" {\n    provide { Fresh } { assert TestCall { method: "PATCH", path: "/v1/hello-world/ana" }.answer().body == "ana 7" }\n}\n' >scenarios_tests.blood
want 1 "HelloLive needs a caller, and nothing says who that is" "$cyanblood" check
one_line "no authenticate"
sed 's/HelloLive/HelloPublic/' hello.blood >hello.tmp && mv hello.tmp hello.blood
want 0 "cyanblood check: ok (1 scenario over HTTP" "$cyanblood" check
want 0 "cyanblood check: ok (1 scenario over HTTP" "$cyanblood" check
# A model that says something else than the database: every mismatch in one run.
mkdir -p "$tmp/had/migrations" && cd "$tmp/had" && cp "$root/template/package.blood" "$root/template/package.lock" .
cat >migrations/1.sql <<'EOF'
CREATE TABLE notes (id BIGINT PRIMARY KEY, title TEXT NOT NULL, body TEXT, why TEXT NOT NULL, gone_at TIMESTAMPTZ NOT NULL DEFAULT now());
CREATE TABLE tags (a TEXT NOT NULL, b TEXT); CREATE UNIQUE INDEX ON tags (a, lower(b));
CREATE TABLE late (a TEXT NOT NULL, UNIQUE (a) DEFERRABLE);
EOF
cat >model.blood <<'EOF'
namespace app.model
@derive(Table) @Table(existing: "id", soft_delete: "gone_at", touch: "sent_at")
pub struct Note { id: i64, title: i64, body: str, why: Option<str> }
@derive(Table) @Table(existing: "a")
pub struct Tag { a: str }
@derive(Table) @Table(existing: "a", table: "late")
pub struct Late { a: str }
EOF
want 1 "no route yet" "$cyanblood" check
printf 'namespace app\n\n//@public GET /tags\nfn tags() -> Vec<Tag> needs { sql.Db } fails { Refused } { Tag.list(TagFilter {})? }\n' >tags.blood
want 1 "notes.title is text" "$cyanblood" check
for line in "notes.body may be null: write Option" "notes.why is never null: write it without Option" "notes has no column sent_at" "notes.gone_at is never null: soft_delete" \
    "tags has no primary key or unique index on a" "late has no primary key or unique index on a"; do
    echo "$out" | grep -qF "$line" || bad "a wrong model does not show: $line"
done
sed 's/table: "late"/table: "absent"/' model.blood >model.tmp && mv model.tmp model.blood
want 1 'relation "absent" does not exist' "$cyanblood" check
cd "$tmp/bare" || exit 1
# A job and what runs beside the server.
cat >jobs.blood <<'EOF'
namespace app

pub shareable service Seen { fn hit() -> u64 }
pub layer SeenOnce: Seen {
    let n: std.sync.Atomic<u64> = std.sync.Atomic.new(0u64)
    fn hit() -> u64 { n.fetch_add(1u64, std.sync.Ordering.SeqCst) }
}

pub fn job_say_id(args: Vec<str>) -> u8 needs { sql.Db, std.sys.Stdio, std.sys.Env } {
    let id = (try sql"SELECT 7::bigint".scalar<i64>()).ok() ?? return 1
    let _ = (try std.sys.Stdio.write_out("${args.len()} $id\n")).ok()
    if args.len() == 0 { 1 } else { 0 }
}

pub fn background() needs { sql.Db, Seen } {
    let _ = Seen.hit()
    let _ = (try sql"CREATE TABLE beside AS SELECT 1::bigint AS id".exec()).ok()
}
EOF
want 0 "cyanblood check: ok (1 scenario over HTTP" "$cyanblood" check
"${BLOOD:-$HOME/.blood/bin/blood}" build -o job >/dev/null
with_db() { ( DATABASE_URL="$(pgboxdb url "$db")"; export DATABASE_URL; "$@" ); }
want 0 "1 7" with_db ./job say-id one
want 1 "0 7" with_db ./job say-id
want 1 "no job nope: this app has say-id" with_db ./job nope
# A route that does two things at once.
cat >twice.blood <<'EOF'
namespace app

@derive(http.Api)
@http.Api(prefix: "/v1/twice")
pub service Twice {
    @http.get(path: "/{n}")
    fn both(n: i64) -> str fails { Refused }
}

fn doubled(n: i64) -> i64 { n * 2 }

fn both_of(n: i64) -> str needs { sql.Db, std.tasks.Tasks } fails { Refused } {
    let beside: i64 = 0
    let id = scope {
        let task = fork { doubled(n) }
        let found = try sql"SELECT id FROM idempotency_keys".scalar<i64>()
        beside = std.tasks.Task.join_ok(move task)
        found
    }
    "$beside ${db(id)?}"
}

pub layer TwicePublic: Twice needs { sql.Db, std.tasks.Tasks } {
    fn both(n: i64) -> str fails { Refused } { both_of(n)? }
}
EOF
printf 'namespace app\n\ntest "twice" {\n    provide { Fresh } { assert TestCall { method: "GET", path: "/v1/twice/4" }.answer().body == "8 7" }\n}\n' >twice_tests.blood
want 0 "cyanblood check: ok (2 scenarios over HTTP" "$cyanblood" check
# A slow query holds only its own request: one at a time, 8 of 0.5 s take 4 s.
sed 's/SELECT id FROM idempotency_keys/SELECT id FROM beside, pg_sleep(0.5)/' hello.blood >hello.tmp && mv hello.tmp hello.blood
want 0 "" "$cyanblood" dev stop
"$cyanblood" dev >dev.log 2>&1 &
dev=$!
for _ in $(seq 600); do url="$(grep -m1 '^http://' dev.log)" && break; sleep 0.1; done
sleep 1
out="$(python3 - "$url" <<'EOF'
import concurrent.futures, sys, time, urllib.request
ask = lambda _: urllib.request.urlopen(urllib.request.Request(sys.argv[1] + "/v1/hello-world/ana", method="PATCH")).status
start = time.monotonic()
with concurrent.futures.ThreadPoolExecutor(8) as pool:
    codes = list(pool.map(ask, range(8)))
print("parallel" if codes == [200] * 8 and time.monotonic() - start < 2 else f"{codes} in {time.monotonic() - start:.1f} s")
EOF
)"
[ "$out" = parallel ] || bad "8 slow requests at once"
"$cyanblood" dev stop >/dev/null 2>&1; wait $dev 2>/dev/null
cd "$tmp/app"

# kill -9 cannot be trapped: the next "dev stop" or "dev" removes what stayed.
start_dev() {
    "$cyanblood" dev >dev.log 2>&1 &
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
want 0 "removed what a killed run left" "$cyanblood" dev stop
left $first "dev stop after kill -9" "$old/items"
[ -e .vein/api_key ] && bad "dev stop after kill -9: the key stayed"
start_dev; kill -9 $dev; wait $dev 2>/dev/null; second=$dev old="$url"
start_dev
left $second "dev after kill -9" "$old/items"
out="$(pgboxdb ls | grep "vein_dev_${dev}_")"; echo "$out" | grep -qw 2h || bad "dev database TTL is not 2h"
want 0 "cyanblood dev: stopped" "$cyanblood" dev stop

# A save restarts the server: same address, same rows, and never an answer of the old version.
starts() { grep -c '^http://' dev.log; }
restarted() {
    for _ in $(seq 600); do [ "$(starts)" -gt "$n" ] && return; sleep 0.1; done
    out="$(cat dev.log)"; bad "$1: dev did not restart"
}
save() { n="$(starts)"; sed "$2" "$1" >"$tmp/saved" && ! cmp -s "$1" "$tmp/saved" || bad "nothing to save: $2"; cp "$tmp/saved" "$1"; }
logged() { for _ in $(seq 100); do grep -qF "$1" dev.log && return; sleep 0.1; done; out="$(cat dev.log)"; bad "dev did not say: $1"; }
says() { out="$(curl -s -m 5 -w ' %{http_code}' "$@")"; }
pen() { says -d '{"name":"pen","stock":9}' -H 'Content-Type: application/json' -H 'Idempotency-Key: a' "$url/items"; }
cp rules/item.blood "$tmp/item.blood"
start_dev
pen
save rules/item.blood 's/-1)/-3)/'; restarted "a rule"
says -X POST -H 'Idempotency-Key: b' "$url/items/1/take"; says "$url/items/1"
echo "$out" | grep -q '"stock":6.* 200$' || bad "a saved rule: the new rule on the old row"
save rules/item.blood 's/old.id/old.idd/'
for _ in 1 2 3 4 5; do says "$url/items/1"; [ "$out" = " 000" ] && break; sleep 0.1; done
[ "$out" = " 000" ] || bad "half a second after a save, the old version answered"
logged "no \`idd\` field"; logged "rules/item.blood:4"
save rules/item.blood 's/old.idd/old.id/'; want 0 "cyanblood check: ok" "$cyanblood" check; restarted "a fixed rule, with a check at the same time"
cp model.blood "$tmp/model.blood"; cp vein.lock "$tmp/vein.lock"
save model.blood 's/^    @Table(min: 0) stock/    shelf: Option<str>,\n&/'; restarted "a new field"
says "$url/items/1"; echo "$out" | grep -q '"shelf":null.*"stock":6.* 200$' || bad "a new field: on the old row"
mkdir -p migrations; n="$(starts)"; echo 'CREATE TABLE one (id BIGINT);' >migrations/1.sql; restarted "a new migration"
echo 'CREATE TABLE late (id BIGNT);' >migrations/2.sql; logged 'migrations/2.sql failed: type "bignt" does not exist'
save migrations/2.sql 's/BIGNT/BIGINT/'; restarted "a corrected migration"
printf '// caf\351\n' >odd.blood; logged "can't decode byte"; n="$(starts)"; rm odd.blood; restarted "a file that is not UTF-8"
says "$url/items/1"; echo "$out" | grep -q ' 200$' || bad "new migrations: the rows are gone"
echo 'SELECT pg_sleep(600);' >migrations/3.sql
for _ in $(seq 100); do grep -rqF 'pg_sleep(600)' gen && break; sleep 0.1; done
n="$(starts)"; rm migrations/3.sql; restarted "a save while the server starts"
pen
save migrations/1.sql 's/one/two/'; restarted "a changed migration"
says "$url/items/1"; echo "$out" | grep -q ' 404$' || bad "a changed migration: not a new database"
pen; n="$(starts)"; rm migrations/2.sql; restarted "a removed migration"
says "$url/items/1"; echo "$out" | grep -q ' 404$' || bad "a removed migration: not a new database"
pen; echo 'CREATE TABLE four (id BIGINT);' >migrations/4.sql; echo 'CREATE TABLE five (id BIGNT);' >migrations/5.sql; logged 'migrations/5.sql failed'
rm migrations/4.sql; save migrations/5.sql 's/BIGNT/BIGINT/'; restarted "a removed migration, after another failed"
says "$url/items/1"; echo "$out" | grep -q ' 404$' || bad "a removed migration, after another failed: not a new database"
pen; echo 'CREATE TABLE zero (id BIGNT);' >migrations/0.sql; logged 'migrations/0.sql failed'
rm migrations/5.sql; save migrations/0.sql 's/BIGNT/BIGINT/'; restarted "a removed migration, after a new one before it failed"
says "$url/items/1"; echo "$out" | grep -q ' 404$' || bad "a removed migration, after a new one before it failed: not a new database"
# The first role brings users: the key is made then, and stays.
save model.blood 's/^@derive(Table)/pub enum UserRole { Clerk }\n& @Table(read: "any", write: "any")/; s/^@derive(Action)/& @Action(roles: "any")/'; restarted "a first role"
key="$(cat .vein/api_key)"
save rules/item.blood 's/-3)/-2)/'; restarted "a rule, with a key"
says -H "Authorization: Bearer $key" "$url/users"; echo "$out" | grep -q ' 200$' || bad "a restart changed the key"
save rules/item.blood 's/old.id/old.idx/'; logged "no \`idx\` field"
want 0 "cyanblood dev: stopped" "$cyanblood" dev stop
left $dev "dev stop while nothing compiles" "$url/items"
[ -e .vein/dev.json ] && bad "dev stop while nothing compiles: the record stayed"
want 1 "typecheck failed" "$cyanblood" dev
rm migrations/*.sql; cp "$tmp/item.blood" rules/item.blood; cp "$tmp/model.blood" model.blood; cp "$tmp/vein.lock" vein.lock

# Start over, as AGENTS.md says it: for an app that never ran outside check and dev.
printf 'namespace app\n\ntest "sample" {\n    assert NewItem.sample().stock == 1\n}\n' >rules/item_tests.blood
sed 's/Item/Thing/' model.blood >model.tmp && mv model.tmp model.blood
rm -rf gen vein.lock
want 1 "rules/item.blood:3: the model has no table Item: delete Item.before_take, or put the table back" "$cyanblood" check
one_line "leftover rules"
[ -e rules/item.blood ] || bad "leftover rules were deleted"
rm rules/item.blood rules/item_tests.blood
printf 'namespace app\n\npub fn Thing.before_take(_old: Thing) {\n}\n' >rules/thing.blood
want 0 "cyanblood check: ok" "$cyanblood" check

# The examples of AGENTS.md and llms/idioms.md are one app that passes.
"$cyanblood" new "$tmp/guide" >/dev/null && cd "$tmp/guide" && mkdir auth products orders offers
awk '/^```blood /{f=$2; printf "" >f; next} /^```/{f=""} f{print >f}' AGENTS.md llms/idioms.md || bad "the examples of the guides are missing"
[ -s offers/offers_tests.blood ] || bad "llms/idioms.md has no example"
want 0 "cyanblood check: ok (3 scenarios over HTTP" "$cyanblood" check

# Lookups of requests that arrive together share a message to the database: nobody may get the answer of another.
start_dev
out="$(python3 - "$url" .vein/api_key <<'EOF'
import concurrent.futures, http.client, json, random, sys, time
host, admin = sys.argv[1].removeprefix("http://"), open(sys.argv[2]).read()

def ask(c, method, path, token, body=None, key=""):
    c.request(method, path, json.dumps(body) if body else None, {"Authorization": f"Bearer {token}", "Content-Type": "application/json", **({"Idempotency-Key": key} if key else {})})
    r = c.getresponse()
    text = r.read()
    return r.status, json.loads(text) if r.status < 300 else None

c = http.client.HTTPConnection(host, timeout=20)
ana, bia = (ask(c, "POST", "/users", admin, {"name": n, "role": "manager"})[1]["token"] for n in ("ana", "bia"))
made = [ask(c, "POST", "/products", ana, {"name": f"p{i}", "price_cents": i}, f"p{i}")[1] for i in range(1, 41)]
end = time.monotonic() + 3

def reader(n):
    c, asked, wrong = http.client.HTTPConnection(host, timeout=20), 0, []
    while time.monotonic() < end:
        p, who = random.choice(made), random.choice((ana, bia, "nobody"))
        want = (200, p) if who != "nobody" else (401, None)
        got = ask(c, "GET", f"/products/{p['id']}", who)
        asked += 1
        if got != want:
            wrong.append((want, got))
    return asked, wrong

with concurrent.futures.ThreadPoolExecutor(24) as pool:
    done = list(pool.map(reader, range(24)))
wrong = [w for _, ws in done for w in ws]
print("no answer crossed" if not wrong and sum(n for n, _ in done) > 500 else f"{len(wrong)} wrong of {sum(n for n, _ in done)}: {wrong[:2]}")
EOF
)"
[ "$out" = "no answer crossed" ] || bad "lookups that share a message"
want 0 "cyanblood dev: stopped" "$cyanblood" dev stop

[ $failed = 0 ] && echo "cli: ok"
exit $failed