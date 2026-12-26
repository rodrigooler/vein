# The API that cyanblood generates

## HTTP

- `GET`, `POST /orders`; `GET`, `PUT`, `DELETE /orders/{id}`; `POST /orders/{id}/pay`. A create answers 201, the others 200, all with the row (`DELETE` too: the row that is gone). `PUT` replaces the whole row. An action runs with the row locked.
- A list answers `{"items": [...], "next": 123}` in id order. `?limit=` is 1 to 100 (default 50); pass `next` as `?after=`. `filter` adds `?status=open`, or `?due_on_from=` (inclusive) and `?due_on_before=` (exclusive) on a `Date` or `Timestamp`.
- Enum values are snake_case in JSON: `InTransit` is `"in_transit"`. A `Date` is `"2026-01-31"`, a `Timestamp` `"2026-01-31T12:00:00Z"` (UTC, up to 6 decimals, years 1678 to 2261).
- 400 query value of the wrong type or missing `Idempotency-Key`, 401 bad key or token, 403 role, 404 unknown id, 409 duplicate, missing reference, row still referenced or reused `Idempotency-Key`, 422 invalid body, date, `limit` or unknown list parameter.
- `Idempotency-Key` (1 to 255 bytes) is required on every action and on a `POST` to a table with money or `key: true`, optional on other creates. Same key and body: the first answer again, nothing runs twice. Other body: 409. A refused create frees its key. Keys are per user and table and never expire; the saved answer stays in `idempotency_keys` after the row is deleted, so remove it there when personal data must go.

## Users and roles

- `API_KEY` only manages users: `POST /users` `{"name": "Ana", "role": "clerk"}` answers `{"id": 1, "token": "..."}`, the only time the token is shown. `GET /users`, `POST` and `DELETE /users/{id}/token` list, replace and revoke.
- With `UserRole` every table says who may `read`, `create`, `update` and `delete`, and every action has `roles`.
- `owner: true`: others get 404 whatever their role, so `roles` cannot let a manager act on a clerk's row: leave `owner` off for that. `unique` counts per owner, and a reference to an `owner` table accepts only the caller's rows. Only for new tables.
- A table without `owner` that references an `owner` one shows those ids to every reader. Add `owner` unless you want that.

## Migrations

Automatic and append-only. Allowed on an existing table: a new optional field or one with a starting value, new enum values, other `min` or `max`, new actions and rules. Refused: removing or renaming, changing a type, `unique`, `owner` or a reference, removing a role, and a new required field. Never edit `vein.lock` or `gen/` to get around it.
Two branches changed the model: keep both sides in its `model.blood`, leave `vein.lock` as git left it (`git checkout --theirs vein.lock` if the other branch is the deployed one), run `cyanblood check`, commit.
Start over, only if the app never ran outside `cyanblood check` and `cyanblood dev`: `rm -rf gen vein.lock`, delete the rules and scenarios of each removed or renamed table, run `cyanblood check`.

## By hand

For what tables and rules cannot say. All of it is optional, and so is every `model.blood` once there are routes or SQL of your own.

**Routes**: an `http.Api` service in any file, with one layer. `XLive` answers only an authenticated caller (`UserRole` or `authenticate`), `XPublic` answers anyone. A layer may need `sql.Db`, `Caller` (not in `Public`), `std.tasks.Tasks` (for `fork`, only in a `fn` outside the layer) and `std.sys.` `Clock Dns Env Fs Net Poll Process Random Stdio TlsRoots`; provide anything else inside the function.

```blood
@derive(http.Api) @http.Api(prefix: "/v1/api-keys")
pub service ApiKeys {
    @http.get(path: "/{id}")
    fn owner_of(id: i64) -> str fails { std.NotFound, Refused }
}

pub layer ApiKeysLive: ApiKeys needs { sql.Db, Caller } {
    fn owner_of(id: i64) -> str fails { std.NotFound, Refused } {
        db(try sql"SELECT name FROM api_keys WHERE id = $id".scalar_opt<str>())? ?? fail std.NotFound {}
    }
}
```

**Routes, shorter**: a line right above a function makes it a route, and cyanblood writes the service and the layer. `//@route` asks who calls, `//@public` does not; one function may have several lines.

```blood
struct Access { roles: str = "any" }   // yours: what authenticate must know of a route
struct Stop { status: u16, code: str }
fn refusal(why: Stop) -> http.Response { http.Response.error_json(why.status, why.code, "") }

//@route DELETE /v1/api-keys/{id} Access { roles: "admin" }
fn remove_key(id: i64) -> http.Response needs { sql.Db, Caller } fails { Stop } {
    if db(try sql"DELETE FROM api_keys WHERE id = $id".exec()).ok() == .Some(0) { fail Stop { status: 404, code: "not_found" } }
    http.Response.empty(204)
}
```

- Parameters: the `{parts}` of the path by name, at most one `http.Request`, at most one struct (the body; the query of a GET or DELETE).
- Return `http.Response`, or a type of yours with `@derive(std.Json)`: cyanblood answers it as JSON with 200, or with the status after the path, `//@route POST /v1/notes 201 Access { ... }`. With no return type the answer is 204 without a body.
- With `refusal`, a handler that `fails { Stop }` and nothing else answers with it. Any other error needs `std.Json`, as in a service.
- `refusal` also gives you one transaction: `let made = provide { Transaction(Stop { status: 503, code: "try_again" }) } { ... }`. A failure that leaves the block undoes everything it wrote; the `Stop` is the answer when the transaction cannot start or end. Never one inside another, no `fork` and no HTTP call inside.
- It may also need a service of yours with exactly one layer without parameters: cyanblood provides that layer.
- Write a value of one struct of yours after the path, on every route or on none. `declared_route(req)` then gives `authenticate` `.Some(("/v1/api-keys/{id}", Access { ... }))`. Refuse on `.None`.

**Checked inputs**: a struct in the `model.blood` of its subject, with `@derive(Input)`, written like a table. A `//@route` or `//@public` function that takes one runs only when every field is right.

```blood
@derive(Input) @Input(check: "due_until >= due_from")
pub struct NewNote {
    @Input(max: 80) title: str,
    @Input(format: "email") email: Option<str>,   // calls fn is_email(v: str) -> bool, yours or of a ready part
    priority: NotePriority = .Normal,             // an enum of this file, also one of a table
    @Input(min: 1, max: 80) hours: i64 = 1,       // the value when the client sends none
    due_from: Option<Date>,
    due_until: Option<Date>,
}
```

```blood
//@route POST /v1/notes 201
fn add_note(input: NewNote) -> Note needs { sql.Db } fails { Stop } { ... }
```

- The body of POST, PUT and PATCH, the query of GET and DELETE. The types and limits are those of tables: a `str` that is not `Option` may not be blank, has at most 200 bytes unless `max`, and never holds a NUL; `_cents` is never negative; a table as type is its `<name>_id`, a number that nobody looked up. No lists and no structs inside: read those from the `http.Request`, which the function may take too.
- A refusal is 422 `{"error": "invalid_input", "fields": {"title": "max", "email": "format"}}`: every wrong field with the first rule it breaks. `required` (absent, null or blank), `type` (also a value that the enum lacks, or a NUL), `min`, `max`, `format` (also a date that does not exist), `check` (under its first field, only when every field alone is right), `unknown` (a query parameter that is no field; an unknown field of a body is ignored). `fields` is empty when the body is no JSON object.
- Another shape or status: write `fn invalid_input(wrong: Vec<(str, str)>) -> http.Response` yourself, with the pairs of field and rule.
- From elsewhere, such as a webhook: `new_note_of(value)` takes a `std.json.Value` and gives `Result<NewNote, Vec<(str, str)>>`.

**Lenient inputs**: for clients that already exist and expect your own checks and error codes. cyanblood reads the body into a type and refuses nothing.

```blood
@derive(Input) @Input(lenient: true)
pub struct Signup { email: str = "", productId: Option<str>, on: bool = true, brands: Vec<str> = [], sizes: Option<Json> }
```

```blood
let input = signup_body(req) ?? return error_of(400, "invalid_json")   // None: the body is not JSON
```

- A field is the key of the body, camelCase too. Its type is `str`, `i64`, `bool`, `Vec<str>` or `Json` (a `std.json.Value` with whatever was sent, `null` included; always `Option`), and it is `Option<T>` or has the value of an absent one. No rules.
- A value of another type counts as absent, a body that is no object as an empty one, `Vec<str>` keeps the strings of an array, the last of two equal keys wins. A string arrives as sent, also blank or with a NUL, which PostgreSQL refuses.
- `signup_of(value)` reads a `std.json.Value`. No `//@route` takes one as a parameter: take the `http.Request`.

A HTTP call: need `std.sys.Net, std.sys.Dns, std.sys.Clock, std.sys.Poll, std.sys.Random, std.sys.TlsRoots`, then `provide { http.DnsLookup, http.ClientFetch(http.ClientFetchConfig {}) } { (try http.Client.get(url)).ok() }`. Never inside a transaction: it would hold a connection.
In a scenario: `TestCall { method: "GET", path: "/v1/api-keys/1", headers: [("x-api-key", "k")] }.answer()`.

**SQL**: `migrations/*.sql` (not its subdirectories) run when the server starts, in name order, before the tables of the model. Each file is one transaction, so its own `BEGIN` and `COMMIT` are ignored; a file with `CREATE INDEX CONCURRENTLY` runs statement by statement, so keep it alone. The table `vein_sql_files` keeps the SHA-256 of each applied file: change one and the server refuses to start, so write a new file. Start one server at a time when there is something to apply. `MIGRATE=off` starts without touching the schema, for a server whose role may not change it: apply the files first with one that may. `Fresh` empties only the tables of the model, those with `existing` too: a scenario empties your others with its own `TRUNCATE`.

**Tables that the database already has**: `existing` names the primary key of a table that `migrations/*.sql` makes. cyanblood writes its SQL and nothing else: no migration, no route, no `id`, `created_at` or `updated_at` of its own. `cyanblood check` compares the struct with the table that `migrations/*.sql` makes and names each line that disagrees; it never sees your production database, so keep those files equal to its schema.

```blood
@derive(Table) @Table(existing: "member_id", table: "prefs", touch: "updated_at")
pub struct Prefs {
    member_id: Uuid,                       // str in your code, also Json, Date and Timestamp
    sizes: Json = Json { text: "[]" },
    opt_out: bool = false,
}

@derive(Table) @Table(existing: "member_id, product_id", order: "created_at desc", soft_delete: "deleted_at")
pub struct Favorite { member_id: Uuid, product_id: str }
```

- Declare only the columns that you use: a new row gets the defaults of the database for the others, and one that is `NOT NULL` without a default makes `create`, `put` and `patch` fail. `computed: true` on a field that the database fills, `filter: true` on one to filter by; the key always filters.
- `order`: of the lists, the key when absent. `soft_delete`: the time a row was taken away; every function sees only the rows without it. cyanblood does not guess it: leave it out of a table that has such a column and you read the removed rows, and `delete` really deletes. `touch`: a time that every write sets to now: `create`, `put`, `patch`, and of the sign-in below `set_password`, `start`, a renewal, `issue` and `redeem`. A `Timestamp` comes back in UTC with microseconds, so it finds its own row.

| Function | |
|---|---|
| `Favorite.get(member, product)?` | `Option<Favorite>` |
| `Favorite.list(FavoriteFilter { member_id: .Some(id) })?`, `Favorite.first(500, ...)?`, `Favorite.count(...)?` | the rows that match, at most 500 of them, how many |
| `Favorite.create(Favorite { ... })?` | a new row, 409 when the key is taken. Gives the row when it has a `computed` field |
| `Favorite.put(Favorite { ... })?` | new, or over the row with its key; it also brings back a deleted one. Not for a key that is `computed` |
| `Prefs.patch(member, PrefsPatch { opt_out: .Some(true) })?` | only what is given, new or not. For a table without `soft_delete` whose fields all start with a value |
| `Favorite.delete(FavoriteFilter { ... })?` | how many it took away. A filter without a field is refused |

Each is one statement and fails with `Refused`: to answer it your way, write `fn refusal(why: Refused) -> http.Response`. A row without a `Json` field can be the answer of a route. Anything else, such as a join or `clicks = clicks + 1`, is SQL of yours.

**Sign-in over tables that the database already has**: three more settings of `existing`. The answers, the cookie and the limit of tries stay yours.

```blood
@derive(Table) @Table(existing: "id", soft_delete: "deleted_at", password: "password_hash")
pub struct Member { @Table(computed: true) id: Uuid, @Table(filter: true) email: str }

@derive(Table) @Table(existing: "token", session: "member_id of Member until expires_at for 30 days renewed")
pub struct Session { token: str, @Table(filter: true) member_id: Uuid }

@derive(Table) @Table(existing: "token", one_time: "used_at until expires_at for 30 minutes")
pub struct ResetLink { token: str, email: str }
```

| Function | |
|---|---|
| `Member.with_password(MemberFilter { email: .Some(email) }, password)?` | `Option<Member>`: the one row that matches, when this is its password. An unknown row costs the time of a check |
| `Member.set_password(MemberFilter { ... }, password)?` | the row, or `.None` when not exactly one matches. It ends no session: `Session.delete(SessionFilter { member_id: .Some(id) })?` does |
| `Session.start(member_id)?` | the secret for the cookie. The table keeps only its SHA-256, and the values that the model starts with |
| `Session.holder(secrets_of(req, "sid"))?` | `Option<SessionHolder>`: the fields of `Member` and `secret`, while the session lasts and the member is there. `.None` when live sessions of two people come at once. For `authenticate` |
| `Session.stop(secrets_of(req, "sid"))?` | signs out, says how many sessions ended |
| `ResetLink.issue(email)?`, `ResetLink.redeem(secret)?` | the secret for the link; its row, once and in time |

- The key of the last two is a `text` column with the SHA-256 of the secret in lowercase hex, so rows of the program before keep working when it wrote that. The columns named in the settings stay out of the struct. No other column ends a session: if yours has a `revoked_at`, join it in your own SQL instead.
- Passwords are argon2id in the `$argon2id$v=19$...` form, whatever its cost. The time of a refused login hides which rows exist only when their hashes cost what cyanblood's do, `m=65536,t=2,p=1`: a cheaper one answers sooner until its person gets a new password. Blood has no bcrypt or scrypt: such a hash never opens, so those people need a reset link.
- Mail a link to the address in the row, never to the one typed: two addresses that differ may match one row once in lowercase.
- `renewed`: a use starts the days again, with at most one write a day. `secrets_of(req, "sid")` gives every cookie of that name, then the bearer token. Another host of your domain can plant one, so sessions of two people open neither; after `stop` and a new sign-in it works again. Name the cookie `__Host-sid` and browsers let nobody plant it.

**Values that requests share**: a line above a function keeps what it returns.

```blood
//@cached seconds: 900, stamp: newest_price
fn lowest_prices() -> Map<str, i64> needs { sql.Db } fails { Refused } { ... }

fn newest_price() -> i64 needs { sql.Db } fails { Refused } { ... }   // asked every time: keep it cheap

//@cached seconds: 60, most: 2000
fn page_of(brand: str, page: i64) -> str needs { sql.Db } fails { Refused } { ... }
```

- `seconds`: read again after that. `stamp`: a function with the same parameters that returns a `str`, `i64` or `u64`, such as a newest id or the time a file was written; read again when it gives another. One or both.
- Without parameters: `with_lowest_prices() { all => all.lookup(id) }?` reads the value in place; nothing in the block may fail. `cached_lowest_prices()?` gives a `std.sync.Shared` for several reads: `defer std.sync.Shared.release(move x)`. While one request reads it again, the others get the value before.
- With parameters (`str`, `i64`, `u64`, `bool`): `cached_page_of(brand, 2)?` is a copy, one value for each list of parameters. At `most`, 1000 when absent, all are dropped.
- The caller needs `Cached`, what both functions need, and `std.sys.Clock` when there are `seconds`. A failure is not kept. Calling the function itself always reads.
- One value goes to everybody. When `authenticate` gives `db` settings, or cyanblood cannot tell that it gives none (write `db: []` in every `Principal` and touch its `db` nowhere else), the first caller's row level security would decide what is read, so cyanblood refuses a function or stamp that needs `sql.Db` or a service there. When its rows are the same for every caller, end the line with `, shared: true`; a tenant comes as a parameter, the one of `Caller`. Not inside a transaction either: it would keep rows that a rollback takes away.
- Each process has its own. In a scenario so has each `TestCall`; `provide { CachedOnce } { ... }` keeps one for a block.

**Who calls**: write `authenticate` and it guards every generated table and every `Live` layer, instead of `UserRole`, `/users` and `API_KEY`.

```blood
pub struct Principal { id: i64, db: Vec<(str, str)>, scopes: str }   // id and db are required, the rest is yours

pub fn authenticate(req: http.Request) -> Result<Principal, http.Response> needs { sql.Db } {
    let hash = std.enc.hex_32(std.crypto.sha256(req.bearer() ?? ""))
    let found = (try sql"SELECT account_id FROM api_keys WHERE key_hash = $hash".scalar_opt<i64>()).ok() ?? return .Err(http.Response.status(503))
    let id = found ?? return .Err(http.Response.error_json(401, "unauthorized", "unknown key"))
    .Ok(Principal { id, db: [("role", "app_user"), ("app.tenant_id", "$id")], scopes: "read" })
}
```

- `id` may be `str`, such as a uuid, in an app whose tables all have `existing`.
- The `Err` is the answer: 401, 403 for a missing scope (`req.method()`, `req.path()`) or CSRF header, 503. A cookie: `http.Cookie.get(req.header("cookie") ?? "", "session")`.
- `db` holds PostgreSQL settings, applied with `set_config(name, value, true)` in every statement and transaction of the request and gone after it: `role` and what your row level security policies read. `[]` for none. A single statement then costs a transaction. `authenticate` itself and `Public` layers use the plain connection; a `Public` one scopes itself with `provide { DbAs([("role", "app_user")]) } { ... }`.
- `Caller.id()` and `Caller.principal()` in rules and routes. `owner: true` compares `owner_id` with `Principal.id`. The database role needs rights on the generated tables: `ALTER DEFAULT PRIVILEGES GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO app_user;` in your first file.
- cyanblood has no credentials here, so it generates no API test: write the 401, the 403 and the other account in scenarios. `TestOrder { by: headers.clone() }.made()`, `o.http_get().by(headers)` with `headers: Vec<(str, str)>`.

**Around every request**: `pub layer AppAround: http.App needs { http.App }`, at most one, sees each request before its route and authentication, also one that no route answers, and each answer after them: a header on every answer, a size limit, a log line, a fallback. It may also need `sql.Db`, `std.sys.*` and your `Once` services. To tell a handler something, copy the request with a header of yours before those of the client: `with_first_header` in cyanblood's `tests/tenants/rules/around.blood`.

```blood
pub layer AppAround: http.App needs { http.App } {
    fn handle(mut req: http.Request) -> http.Response { http.App.handle(mut req).with_header("x-content-type-options", "nosniff") }
    ..
}
```

**Bodies over 1 MiB**: the server answers 413 past 1 MiB before `AppAround` sees the request. `const MAX_BODY: u64 = 20000000` in any of your files moves that; keep it as low as the largest route needs, since a body is held in memory.

**More than 10 requests at once**: the server runs as many requests at the same time as the pool has connections, 10; the others wait for their turn. `const WORKERS: u64 = 32` in any of your files moves that. Do it only when requests spend their time waiting for another server: with more workers than connections, those that query wait up to 5 s for one and then fail. An API that mostly answers `GET /items/{id}` and never holds a transaction for long also gains from a few more, such as 14: reads by id that arrive together share one message to the database, except when `authenticate` gives `db` settings.

**State that requests share** (a rate limiter; for values read again use `//@cached`): `pub shareable service Hits { fn next() -> u64 }` with `pub layer HitsOnce: Hits { let n: std.sync.Atomic<u64> = std.sync.Atomic.new(0u64) ... }`. The server makes it once; `Live`, `Public`, `authenticate` and `AppAround` may need `Hits`. Use `Atomic` or `Mutex`: requests run at the same time. Each process has its own, and in a scenario so has each request.

**Jobs**: `pub fn job_send_mail(args: Vec<str>) -> u8` in any of your files is `<app> send-mail <args>`, run instead of the server by cron or by hand; the `u8` is the exit code. It may need `sql.Db`, `sql.pg.Pg` (the message of a refused statement), `std.tasks.Tasks`, `std.sys.*` and your `Once` services, has no `Caller`, never migrates, needs no `API_KEY`, and handles its own errors (no `fails`). `DATABASE_URL` is its login: give a job that reads every tenant its own. Two runs may overlap: claim rows with `FOR UPDATE SKIP LOCKED`.

**Start without the database**: the server does not start when it cannot reach the database. With `const START_WITHOUT_DATABASE: bool = true` it does, when `MIGRATE=off` or there is nothing to migrate: statements fail until the database answers, then work, without a restart. Jobs still ask first.

**Beside the requests**: `pub fn background()`, at most one, starts with the server in its own task, same `needs` as a job. It loops for as long as the server lives, usually over a `std.sync.Channel` of a `Once` service: what an answer must not wait for, such as a log row. What is still queued when the process stops is lost, so work that must happen goes in a table and a job.

## Run

`cyanblood dev` serves on a free port with a throwaway database and prints the address; with `auth` or roles also the path of a file with a new `API_KEY` (sent as `Authorization: Bearer <key>`). Stop with Ctrl-C, or in the background `cyanblood dev stop` (also after `kill -9`).
Each save restarts it in a second or two (about five after a change of the model), on the same address with the same key and rows, once a running `cyanblood check` ends; changing a `migrations/*.sql` that is already there gives a new database. An old version never answers: 0.1 s after the save, connections are refused until the new one is up (`curl --retry 30 --retry-delay 1 --retry-connrefused`). When they stay refused, its output says why; fix and save.
On your own database: `cyanblood`, then `DATABASE_URL=... ~/.blood/bin/blood run` serves port 8080 or `PORT`; `API_KEY` needs 32 bytes. It listens on 127.0.0.1, this machine only; `LISTEN_ADDR=0.0.0.0` (or another IPv4 address of this machine) opens it, for a container or behind a proxy.

**Refuse to start**: `fn boot_payments() -> Option<str> needs { std.sys.Env }` in any of your files: the server prints the text and does not start, before it opens `DATABASE_URL`. It may need any `std.sys.*`, not `sql.Db`: to ask a database, open your own `sql.pg.Pool`. Jobs do not run it.
