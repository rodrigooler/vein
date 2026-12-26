# Ready parts

What most products need, written once. One line in any of your files switches parts on; a part brings those it uses. Without the line your app has none of their code.

```blood
namespace app
//@use kit
```

- Their code lands in `gen/use_<part>.blood`: read it for the signatures, never edit it.
- What a part marks `//@default` is yours to replace: define the same name in your own file, and cyanblood leaves its own out. Any other name of a part is taken.
- Their tables are migrations that run before yours, and `Fresh` empties them. `//@use kit (tables: mine)` leaves the migrations out, for a database that already has the tables.

## fetch

A call to another server with a deadline that gunzips what comes as `content-encoding: gzip`, for your own answers and checks. `kit` has its own, `Web`.

```blood
//@use fetch
let got = fetch_get("https://api.example.com/v1/x", [("accept", "application/json")], 700) ?? return .None   // None: no answer
let sent = fetch_post(url, body, [("authorization", "Bearer $key")], 5000)                                    // body is JSON text
let page = fetch_url(url, FetchOptions { timeout_ms: 20000, max_bytes: 32000000, redirects: true })          // Err says why
```

- An `HttpReply` has `status`, `body: Vec<u8>` (gunzipped) and `headers` (`got.headers.get("etag")`). A status of 400 or more is an answer.
- The caller needs `std.sys.Net, std.sys.Dns, std.sys.Clock, std.sys.Poll, std.sys.Random, std.sys.TlsRoots`.
- `FetchOptions` also has `headers`, `body`, `connect_ms` (5000) and `plain_http`. `max_bytes` (16000000) limits the body as sent and as gunzipped. `timeout_ms` is for each hop, not for the whole chain of redirects. Plain HTTP only to `http://127.0.0.1` unless `plain_http`, which opens no private address. With `redirects`, another host gets your headers too, such as `x-api-key`: only `authorization` and `cookie` are dropped. No retry. Never inside a transaction.

## kit

JSON answers, checked bodies, rate limits, calls to other servers.

```blood
//@public POST /v1/hello
fn hello(req: http.Request) -> http.Response needs { Limits, std.sys.Clock, std.sys.Env } fails { Stop } {
    at_most("hello:${client_ip(req)}", 20, 60000)?                       // the 21st in a minute: 429 and Retry-After
    let body = json_object(req, "invalid_request")?                      // 400 when it is no JSON object
    let name = bounded_text(body, "name", 80) ?? fail wrong("name_required")
    reply(200, obj([("hello", text(name))]))
}
```

A route over a table of your own, with a checked input (`TicketPage` is an `Input` of `tickets/model.blood`: [api.md](api.md)):

```blood
@derive(sql.Row, std.Json)
struct Ticket { id: i64, title: str, due_on: Option<str>, created_at: str }

//@public GET /v1/tickets
fn list_tickets(q: TicketPage) -> Page<Ticket> needs { sql.Db } fails { Stop } {
    let which = sql.where_all([sql"id > ${q.after}", sql.opt(q.status) { v => sql"status = ${sql.bind(v)}" }])   // an absent filter is no condition
    page_by(rows_of<Ticket>(sql"SELECT ${cols<Ticket>()} FROM tickets $which ORDER BY id LIMIT ${q.limit + 1}")?, q.limit) { t => t.id }
}

//@public GET /v1/tickets/{id}
fn get_ticket(id: i64) -> Ticket needs { sql.Db } fails { Stop } { row_of(sql"SELECT ${cols<Ticket>()} FROM tickets WHERE id = $id")? }
```

| | |
|---|---|
| Refuse | `fail Stop { status: 409, code: "taken" }`, or `bad_request()` 400, `wrong(code)` 400, `forbidden()` 403, `conflict(code)` 409, `broken_db()` 500. The body is `{"error": code}`; replace `failure(status, code)` for another form |
| Rows | `rows_of<T>(sql"...")?`; `row_of<T>(sql"...")?`, 404 `not_found` when there is none; `maybe_row<T>(sql"...")? ?? fail conflict("not_open")`; `changed(sql"...")?`, how many rows a write touched. SELECT and RETURNING alike |
| Columns | `${cols<T>()}`: the fields of a row struct, in SELECT and RETURNING. The name says the type: `_at` is a `timestamptz` read as `"2026-01-31T12:00:00.000Z"`, `_on` a `date` read as `"2026-01-31"`, both `str` in the struct |
| Pages | `page_by(rows, limit) { r => r.id }` over `limit + 1` rows: `{"items": [...], "next": id or null}`, a `Page<T>` |
| Other statements | `stored(try sql"...".scalar<i64>())?`: a failed statement is a 500 that says nothing about it |
| Write JSON | return a struct with `std.Json`. For a shape that no struct has: `obj([("id", text(id)), ("n", int(1)), ("on", yes_no(true)), ("note", maybe(note))])`, `json_list(values)`, `text_list(strs)`, then `reply(200, value)` |
| Read a body | `need_json_type(req)?`, `json_object(req, code)?`, then `read_str`, `bounded_text(body, key, max)`, `int_up_to(body, key, max)`, `list_of`, `value_of`, `keys_of`; `is_email(s)` |
| Read a query | `query_value(req, "status")`, `page_limit(req, 50, 100)`, `id_cursor(req, "cursor")?`. Select `limit + 1` rows, then `let (rows, more) = page_of(rows, limit)` |
| Limit | `at_most(key, times, window_ms)?`, or `Limits.hit` and `Limits.undo` to give an attempt back. Per process |
| Other servers | needs `Web`: `Web.get(url, headers)` and `Web.post(url, headers, body)`, None when there was no answer. 15 s, https and public addresses only, unless `APP_ENV` is `development` or `test` or the address starts with one of `INTERNAL_URLS` (`http://10.0.0.5:8090,...`), the servers of your own network |
| Client | `client_ip(req)`: the `CLIENT_IP_HEADER` of a proxy listed in `TRUSTED_PROXY_CIDRS`, else the peer, 127.0.0.1. Blood does not tell who connected, so it is empty when `LISTEN_ADDR` is not a loopback address. `ip_allowed("10.0.0.0/8 192.168.1.7", ip)` |
| Ids, time, log | `short_id("ord_")`, `new_token("tok_")`, `sha_hex`, `same_secret(a, b)`, `wall_ms()`, `iso_at(ms)`, `iso_of(raw)`, `trimmed_env(name)`, `log_line("info", "paid", request_id, [("id", text(id))])` |

Also `fold(s)`, upper case without accents for a search (`fold("José") == "JOSE"`), and `is_domain(s)`.

## documents, mx, envelope, docs

Four small parts that need only `kit` and bring no table.

| Part | Brings |
|---|---|
| `documents` | Brazil. `document_of(raw)`: a CPF or CNPJ (also with letters) without punctuation, or None. `is_cpf`, `is_cnpj`, `is_document` and `is_phone` are formats for an input, `@Input(format: "cpf") cpf: str`; the first three take it without punctuation only. `phone_of(raw)`: `Result<Phone { e164, ddd, mobile }, str>`. To show one: `cpf_text`, `cnpj_text`, `mask_document` |
| `mx` | `receives_mail(email)`: false only when the domain surely takes no mail, so a name server that is down turns nobody away. `mail_exchange(domain)` says `has_mx`, `address_only`, `no_mx`, `timeout` or `dns_failure`. Both need `std.sys.Net, std.sys.Dns, std.sys.Poll, std.sys.Random, std.sys.Fs` and wait up to 5 s for each name server: never inside a transaction |
| `envelope` | around every request: a new `x-request-id` in the request, the answer, the audit trail and the logs; `cache-control: no-store` unless the answer sets its own; `nosniff`; one JSON log line on stderr with method, route pattern, status and ms, never the path or the query as sent. An `AppAround` of your own replaces it and can call its `with_first_header`, `in_envelope` and `log_request` |
| `docs` | `/docs`, a page that shows `/openapi.json`, both open to anyone. The document lists every route, without bodies: write `fn openapi_document() -> str` for more. `const DOCS_TITLE`. The page loads its script from cdn.jsdelivr.net, pinned by hash |

The server does not start with: an `APP_ENV` that is not development, test, staging or production (`kit`, so every module), no `TURNSTILE_SECRET_KEY` outside test or a published one outside development (`turnstile`), or, outside development and test: field keys (`fields`) or audit keys (`audit`) that are missing or published, a `LISTEN_ADDR` that is not loopback, or a `CLIENT_IP_HEADER` without `127.0.0.1` in `TRUSTED_PROXY_CIDRS` (`kit`).

So in production the proxy runs on the same machine, or in the same network namespace of a container. An app that needs no client address can listen elsewhere with its own `fn boot_client_ip() -> Option<str> { .None }`: then `client_ip` is empty, all clients share one limit, a key with a network list is refused, and the audit trail has no address.

## A product in one line

```blood
//@use totp team keys webhooks idempotency
```

That line gives accounts with isolated rows, password login, sessions with CSRF, two-factor, invites and roles, API keys, signed webhooks, an e-mail queue, an audit trail, sealed columns and safe retries. `tests/product` of cyanblood is such an app.

These parts name errors in the style of kit and declare routes with `//@route` and an `Access` instead of `//@public`. In production the server does not start until their keys are set; under `cyanblood dev` and `cyanblood check` they use published ones.

| Part | Brings | You set |
|---|---|---|
| `access` | who calls, and what each route asks | `const ROLES`, `const TOTP_REQUIRED` |
| `login` (access, mail, audit) | `/v1/auth/login`, `logout`, `session`, `password/forgot`, `password/reset` | `const TOKENS` (start of tokens), cookie names |
| `totp` (login) | `/v1/auth/2fa/enroll`, `2fa/disable`, `login/2fa`, `DELETE /v1/team/members/{id}/2fa`; ten recovery codes | `const TOTP_ISSUER` |
| `team` (login) | `/v1/team/members`, `/v1/team/invites`, `invites/accept`; the last owner stays | `fn member_removed` |
| `keys` (audit) | `/v1/api-keys`: scopes, networks, limits by minute and day, rotation, test keys | `const KEY_BRAND`, `ALL_SCOPES`, `ADMIN_SCOPES`, `QUOTA_ZONE` |
| `webhooks` (audit, fields) | `/v1/webhooks`, `webhooks/deliveries`, `{id}/test`; job `webhooks-deliver` | `WEBHOOK_ALLOWED_HOSTS` (hosts, or `*`), `const SIGNATURE_HEADER` |
| `idempotency` (audit, fields) | `first_time`, `once_done` | |
| `mail` (fields) | `enqueue_email`; job `emails-send` through Resend | `RESEND_API_KEY`, `EMAIL_FROM`, `APP_URL`, `fn mail_text`, `const MAIL_LANG` |
| `audit` (access) | `audit`, `reveal`, `/v1/audit`, `/v1/audit/export.csv`; jobs `audit-verify`, `audit-anchor` | `AUDIT_CHAIN_KEY`, `AUDIT_PSEUDONYM_KEY` (32 characters or more, different) |
| `turnstile` (login) | a robot check on login and on the forgotten password: `turnstile_token` in the body; 503 `turnstile_unavailable` when Cloudflare does not answer in 5 s | `TURNSTILE_SECRET_KEY`, `TURNSTILE_HOSTNAMES` |
| `fields` (access) | `seal_field`, `open_field`, `blind_index` | `FIELD_ENCRYPTION_MASTER_KEYS` (`{"id": "32 bytes in base64url"}`), `FIELD_ENCRYPTION_ACTIVE_KEY_ID`, `FIELD_BLIND_INDEX_KEY` |

Run the jobs every minute with `DATABASE_URL` of a login that sees every account. Accounts start in your own sign-up route or job: `new_account(name, email, person, password_hash(password))?` gives the id, or None when the e-mail is taken.

A route of yours, with all of it:

```blood
//@route POST /v1/notes Access { kind: "AddNote", roles: "owner admin apiKey", scopes: "write" }
fn add_note(req: http.Request) -> http.Response needs { sql.Db, Caller, std.sys.Env, std.sys.Random, std.sys.Stdio } fails { Stop } {
    let id = match first_time(req, "/v1/notes")? { .Ok(id) => id, .Err(answered) => return answered }     // a retry gets the first answer
    once_done(id, try write_note(req))?
}

fn write_note(req: http.Request) -> (u16, std.json.Value) needs { sql.Db, Caller, std.sys.Env, std.sys.Random, std.sys.Stdio } fails { Stop } {
    let words = bounded_text(json_object(req, "invalid_request")?, "text", 200) ?? fail wrong("text_required")
    let id = short_id("note_") ?? fail broken_db()
    provide { Transaction(broken_db()) } {                                   // all three, or none
        let _ = stored(try sql"INSERT INTO notes (id, owner, words) VALUES ($id, ${Caller.principal().owner}, $words)".exec())?
        audit("note.add", "note:$id", member("text", text(words)))?          // keeps a keyed digest of the value, never the value
        let _ = queue_event("evt_$id", "note.added", member("id", text(id)), "")?
    }
    (201u16, member("id", text(id)))
}
```

- `roles`: who may call; `apiKey` lets keys in. `scopes`: what a key needs, `console_only` for people only, `none` for no scope. `public: true`: no sign-in, with `roles: ""`. `unenrolled: true`: open before the second factor is on. `sandbox: true`: test keys may call.
- A browser sends the cookie and, on a write, `X-CSRF-Token` with the `csrf_token` of `/v1/auth/session`. A key goes in `X-API-Key`.
- `Caller.principal()` has `owner` (`account:<id>`), `actor`, `role`, `environment` (`live` or `test`), `ip`, `request_id`.
- Isolate your own tables, and no query needs a condition on the owner:

```sql
ALTER TABLE notes ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON notes TO vein_tenant USING (owner = app_tenant()) WITH CHECK (owner = app_tenant());
```

- Seal a column: `seal_field(field_key(owner)?, "table.column", row_id, value)?`, read it with `open_field(owner, "table.column", row_id, sealed)`. It opens only in its own row, column and account. Find rows by `blind_index(value)?`.
- `reveal(action, resource, after)?` writes an audit row on its own, before private data leaves. When a row cannot be written, `audit`, `audit_ref` and `reveal` answer 503 `audit_unavailable` and log `audit_append_failed` (or `audited_action_failed`: an earlier statement of the transaction failed): alert on it. A function that calls them needs `std.sys.Stdio`.
