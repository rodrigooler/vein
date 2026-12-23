# vein

REST apps in Blood (pre-alpha), generated from a short spec. For CRUD work you write `vein.spec` and `rules/*.blood`; you do not need the Blood docs.

1. Edit `vein.spec`.
2. Run `./check.sh`: generates, typechecks, tests on a throwaway pgboxdb database. Done means it passes.
3. Put business rules in `rules/<resource>.blood`, then run `./check.sh` again.

Never edit `gen/`, `main.blood` or `vein.lock`: `bin/vein` writes them. Commit them all.

## vein.spec

```
app auth                                   # optional: one shared key protects every resource

resource customer customers auth           # singular, plural (table and URL), optional auth
  name         str              required
  email        str              required unique max=254

resource order orders auth
  customer_id  ref(customer)    required   # customer must be declared above
  total_cents  money            required min=1
  status       enum(open,paid)  required filter
  due_on       date             filter
  note         str              max=500
```

| Type | Holds | Modifiers |
|---|---|---|
| `str` | text, length in bytes, `max=200` unless set | `min` `max` |
| `int` | 64-bit integer | `min` `max` |
| `money` | integer cents, never negative, name ends in `_cents` | `min` `max` |
| `bool` | `true` or `false` | |
| `date` | `"2026-01-31"` | |
| `timestamp` | UTC instant, `"2026-01-31T12:00:00Z"`, up to 6 decimals, years 1678 to 2261 | |
| `enum(a,b)` | one of the values | |
| `ref(x)` | id of another resource, name ends in `_id` | |

Every type takes `required`, `unique` and `filter`. Without `required` the field may be null or absent. `id`, `created_at` and `updated_at` are automatic.

Each resource answers `GET` and `POST /orders`, `GET`, `PUT` and `DELETE /orders/{id}`. `PUT` replaces the whole row.
A list answers `{"items": [...], "next": 123}` in id order: `?limit=` is 1 to 100 (default 50). Pass `next` as `?after=` for the next page; `next` is null on the last one.
`filter` adds `?status=open`; on a `date` or `timestamp` it adds `?due_on_from=` (inclusive) and `?due_on_before=` (exclusive). Filters combine with AND.
Status codes: 400 a query value of the wrong type (`?limit=x`) or a missing `Idempotency-Key`, 401 bad or missing key or token, 403 role not allowed, 404 unknown id, 409 duplicate, missing reference, row still referenced or a reused `Idempotency-Key`, 422 invalid body or JSON, `limit` out of range, invalid date, or unknown list parameter.

## Safe retries

Send `Idempotency-Key: <1 to 255 bytes of UTF-8, new for each row you want>` on a `POST` that creates a row. A resource with a `money` field requires it (400 without it); elsewhere it is optional.
Same key and same body (a null field counts as absent): the original answer again, and no new row. Same key, other body: 409. A refused create frees its key. Keys are kept per user (one shared space without `roles`) and per resource, and never expire. The saved answer stays in `idempotency_keys` after the row is deleted: remove it there too when personal data must go.
`POST /users` ignores the key, because saving its answer would save a token. If the answer is lost, find the user in `GET /users` and replace the token.

## Users and roles

A `roles` line gives each person their own token. It replaces `auth`: every resource then says who may use it.

```
roles clerk manager                        # above every resource

resource product products read=any write=manager
  name         str  required

resource order orders owner read=any write=clerk,manager delete=manager
  product_id   ref(product)  required
```

- `read=`, `create=`, `update=`, `delete=` take roles, or `any` for every signed-in user. `write=` covers the last three. All four must be covered.
- `owner`: each row belongs to the user who created it, in `owner_id`. Everyone else gets 404, whatever their role, and `unique` counts per owner. A `ref` to an `owner` resource accepts only the caller's own rows. Only for new tables.
- A resource without `owner` that has a `ref` to an `owner` one shows those ids to everyone who may read it, and anyone who may update it can point the row at a row of their own. Add `owner` to it unless you want that.
- Users are managed with `API_KEY`, which opens nothing else: `POST /users` `{"name": "Ana", "role": "clerk"}` answers `{"id": 1, "token": "..."}`, the only time the token is shown. `GET /users` lists, `POST /users/{id}/token` replaces the token, `DELETE /users/{id}/token` revokes it.
- In a rule, add `Caller` to the needs (`needs { sql.Db, Caller }`), then use `Caller.id()` and `Caller.role() == UserRole.Manager`. Your own SQL is not limited to the caller's rows: add `AND owner_id = ${Caller.id()}`.

## Migrations

Automatic and append-only. Allowed on an existing table: new optional fields, new enum values, other `min` or `max`.
Refused, with a message: removing or renaming, changing type, `required`, `unique`, `owner` or a ref target, removing a role, and a new `required` field. Tables from before `created_at` and `updated_at` existed get both, filled with the time of the migration. Do what the message says; never edit `vein.lock` or `gen/migrations.blood` to get around it.

## Business rules

`bin/vein` creates `rules/order.blood` once and never touches it again. It holds:

- `sample_order`: a valid input your rules accept. The generated tests create it.
- `before_create_order(input)`, `before_update_order(old, input)`, `before_delete_order(old)`: empty hooks. Rename a parameter from `_input` to `input` when you use it.

Refuse with `fail Refused.Conflict` (409) or `fail Refused.Invalid` (422). A hook runs in the same transaction as its write, and `old` is locked. Hooks cannot change `input`.

```blood
pub fn before_create_order(input: NewOrder) needs { sql.Db } fails { Refused } {
    // Lock the customer first, so two simultaneous orders cannot both pass the count.
    let _ = db(try sql"SELECT id FROM customers WHERE id = ${input.customer_id} FOR UPDATE".scalar_opt<i64>())?
    let open = db(try sql"SELECT count(*) FROM orders WHERE customer_id = ${input.customer_id} AND status = 'open'".scalar<i64>())?
    if open >= 10 { fail Refused.Conflict }
}

pub fn before_update_order(old: Order, _input: NewOrder) needs { sql.Db } fails { Refused } {
    if old.status == OrderStatus.Paid { fail Refused.Conflict }
}

pub fn before_delete_order(old: Order) needs { sql.Db } fails { Refused } {
    if old.status == OrderStatus.Paid { fail Refused.Conflict }
}
```

- Enum values are PascalCase in Blood: `in_transit` is `OrderStatus.InTransit`.
- An optional field is an `Option`: `if input.note is .Some(note) { ... }`.
- A `date` or `timestamp` is a `str` in Blood. Compare timestamps in SQL (`WHERE sent_at < now()`), not as text.
- Wrap every query as above: `db(try sql"...".scalar<i64>())?`, or `.query_as<Order>()` for rows (`sql"SELECT ${cols_order()} FROM orders WHERE ..."` selects every column).
- `${expr}` in `sql"..."` is a bound parameter, never pasted text. An enum goes as `${sql.bind(input.status)}`.
- Overflow kills the whole server: for money use `let sum = a.checked_add(b) ?? fail Refused.Invalid` (also `checked_sub`, `checked_mul`), never `+`, `-` or `*`.

Test each rule in `rules/order_tests.blood`. `sql.Recorder` is a fake database: queries return no rows.

```blood
namespace vein

test "a paid order is frozen" {
    provide { sql.Recorder(.Postgres) } {
        let paid = Order { id: 1, customer_id: 1, total_cents: 500, status: OrderStatus.Paid }
        assert (try before_update_order(paid, sample_order(1))).err() == .Some(Refused.Conflict)
        assert (try before_delete_order(paid)).err() == .Some(Refused.Conflict)
        assert (try before_delete_order(Order { status: OrderStatus.Open, ..paid })).is_ok()
    }
}
```

## Run

`DATABASE_URL=... ~/.blood/bin/blood run` serves http://localhost:8080. With `auth` or `roles` it also needs `API_KEY` (32 bytes or more, refuses to start without it); clients send `Authorization: Bearer <key>`.

## Beyond the spec

- Do not guess Blood syntax or APIs: `~/.blood/bin/blood guide` (laws), `guide std`, `show SYM`, `map --sig`. Errors as JSON: `blood --json check`.
- `bin/vein` is the generator; `bin/vein selftest` checks it, and `tests/*/vein.spec` use every feature: extend them with yours. Change the templates there, not their output.
- Blood TLS and crypto are unaudited: never production, never real money.
