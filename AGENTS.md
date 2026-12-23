# vein

REST apps in Blood (pre-alpha), generated from a short spec. For CRUD work you write `vein.spec` and `rules/*.blood`; you do not need the Blood docs.

1. Edit `vein.spec`. Look there first: actions, computed fields and common rules are one line each.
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

Every type takes `required`, `unique` and `filter`. Without `required` the field may be null or absent. `start=` and `computed` make a field that clients cannot set (see Actions and One-line rules). `id`, `created_at` and `updated_at` are automatic.

Each resource answers `GET` and `POST /orders`, `GET`, `PUT` and `DELETE /orders/{id}`. `PUT` replaces the whole row.
A list answers `{"items": [...], "next": 123}` in id order: `?limit=` is 1 to 100 (default 50). Pass `next` as `?after=` for the next page; `next` is null on the last one.
`filter` adds `?status=open`; on a `date` or `timestamp` it adds `?due_on_from=` (inclusive) and `?due_on_before=` (exclusive). Filters combine with AND.
Status codes: 400 a query value of the wrong type (`?limit=x`) or a missing `Idempotency-Key`, 401 bad or missing key or token, 403 role not allowed, 404 unknown id, 409 duplicate, missing reference, row still referenced or a reused `Idempotency-Key`, 422 invalid body or JSON, `limit` out of range, invalid date, or unknown list parameter.

## Actions

An action is `POST /orders/{id}/pay`: one transaction, the row locked, your hook, the new state. Put actions and rules below the fields; the input of an action is indented deeper.

```
resource product products
  price_cents  money  required
  stock        int    start=0 min=0            # only rules change it: Product.add_stock(id, n)
  action restock                               # no state change, only the hook
    amount     int    required min=1

resource order orders
  customer_id  ref(customer)  required filter
  product_id   ref(product)   required
  quantity     int            required min=1 max=100
  total_cents  money          required computed    # your compute_total_cents_order, on every POST and PUT
  status       enum(open,paid,cancelled)  start=open filter
  action pay status from=open to=paid
  action cancel status from=open to=cancelled      # not from=paid: that needs a refund
    reason     str            required max=200
  freeze status=paid,cancelled
  limit 10 per customer_id where status=open

resource event events
  order_id     ref(order)     required filter
  text         str            required
```

- A field that an action changes needs `start=`: a new row gets that value, `PUT` keeps the stored one. Clients that send a `start=` or `computed` field are ignored, not refused.
- Every action requires `Idempotency-Key` (400 without it). Same key: the first answer again, and the hook does not run twice. 200 with the row; 409 when the state is not in `from`.
- With a `roles` line each action says who: `action pay status from=open to=paid roles=clerk,manager` (or `roles=any`). On an `owner` resource `roles=` only narrows what users may do to their own rows: others get 404, so a manager cannot approve a clerk's order there. For that, leave `owner` off.
- `bin/vein` adds the missing functions to `rules/order.blood`: `before_pay_order(old)`, `before_cancel_order(old, input)` with `sample_cancel_order`, and `compute_total_cents_order(input)`, which answers 500 until you write it.
- Input takes any type, with `required`, `min` and `max`.

## One-line rules

| Line | Effect |
|---|---|
| `freeze status=paid` | `PUT`, `DELETE` and actions that do not change `status` answer 409 |
| `limit 10 per customer_id where status=open` | the 11th answers 409, also under simultaneous requests; `where` is optional; `per owner_id` counts per user |
| `check ends_on > starts_on` | 422; also `<` `<=` `>=`, between numbers, dates or timestamps, or a number: `check total_cents <= 50000`. A null passes |

`limit` and `check` hold on `POST`, `PUT`, actions and the helpers below, not on your own SQL. `freeze` stops clients, not your rules.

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

resource order orders read=any write=clerk,manager delete=manager   # shared: a manager may act on a clerk's order
  product_id   ref(product)  required

resource draft drafts owner read=any write=any                      # private to the user who created it
  text         str  required
```

- `read=`, `create=`, `update=`, `delete=` take roles, or `any` for every signed-in user. `write=` covers the last three. All four must be covered.
- `owner`: each row belongs to the user who created it, in `owner_id`. Everyone else gets 404, whatever their role, and `unique` counts per owner. A `ref` to an `owner` resource accepts only the caller's own rows. Only for new tables.
- A resource without `owner` that has a `ref` to an `owner` one shows those ids to everyone who may read it, and anyone who may update it can point the row at a row of their own. Add `owner` to it unless you want that.
- Users are managed with `API_KEY`, which opens nothing else: `POST /users` `{"name": "Ana", "role": "clerk"}` answers `{"id": 1, "token": "..."}`, the only time the token is shown. `GET /users` lists, `POST /users/{id}/token` replaces the token, `DELETE /users/{id}/token` revokes it.
- In a rule, add `Caller` to the needs (`needs { sql.Db, Caller }`), then use `Caller.id()` and `Caller.role() == UserRole.Manager`. Your own SQL, unlike the helpers, is not limited to the caller's rows: add `AND owner_id = ${Caller.id()}`.

## Migrations

Automatic and append-only. Allowed on an existing table: new optional fields, new `start=` fields (old rows get the value), new enum values, other `min` or `max`, new actions and rules.
Refused, with a message: removing or renaming, changing type, `required`, `unique`, `owner` or a ref target, removing a role, and a new `required` field. Tables from before `created_at` and `updated_at` existed get both, filled with the time of the migration. Do what the message says; never edit `vein.lock` or `gen/migrations.blood` to get around it.
Making an existing field `computed` or `start=` takes it out of `NewOrder`: remove it by hand from `sample_order` and your rules in `rules/order.blood`. A retry of a create from before the change then answers 409, and creates no second row.

## Business rules

`bin/vein` creates `rules/order.blood` and later only adds functions that a new action or computed field needs. It holds:

- `sample_order`: a valid input your rules accept. The generated tests create it. If it needs stock, let it make some: add `needs { sql.Db }` and `let _ = (try Product.add_stock(product_id, 100)).ok()`.
- `before_create_order(input)`, `before_update_order(old, input)`, `before_delete_order(old)`: empty hooks. Rename a parameter from `_input` to `input` when you use it.

Refuse with `fail Refused.Conflict` (409) or `fail Refused.Invalid` (422). A hook runs in the same transaction as its write, and `old` is locked. Hooks cannot change `input`; use a `computed` field.

```blood
pub fn compute_total_cents_order(input: NewOrder) -> i64 needs { sql.Db } fails { Refused } {
    Product.find(input.product_id)?.price_cents.checked_mul(input.quantity) ?? fail Refused.Invalid
}

pub fn before_create_order(input: NewOrder) needs { sql.Db } fails { Refused } {
    let _ = Product.add_stock(input.product_id, -input.quantity)?    // 409 below min
}

pub fn before_cancel_order(old: Order, input: CancelOrder) needs { sql.Db } fails { Refused } {
    let _ = Product.add_stock(old.product_id, old.quantity)?
    let _ = Event.create(NewEvent { order_id: old.id, text: input.reason.clone() })?
}
```

A side effect of `POST` usually needs its opposite in `before_update_order` and `before_delete_order` (stock back, then taken again).

Every resource has these. They run in the request's transaction and fail with `Refused`, so `?` is enough:

| Helper | |
|---|---|
| `Order.find(id)?` | the row, 409 when missing |
| `Order.lock(id)?` | same, and nobody else changes it until the request ends: use it before you decide on a value. New rows may still point to it |
| `Order.save(Order { note: .Some("x"), ..row })?` | writes every field, returns the new row; 409 when `row` is stale or newly points to another user's row. From `old`: `..old.clone()` |
| `Order.create(NewOrder { ... })?` | like `POST`, rules included |
| `Product.add_stock(id, -2)?` | for each number with `start=`: locked, 409 outside `min` and `max` |
| `Order.count(OrderFilter { customer_id: .Some(id), status: .Some(OrderStatus.Open) })?` | with the `filter` fields |
| `Order.list(OrderFilter { ... })?` | every match, no page limit |

On an `owner` resource they see only the caller's rows and need `Caller`. So do every `create` in an app with `roles`, and `save` and `add_` on a resource with a `ref` to an `owner` one: `needs { sql.Db, Caller }`.

- Enum values are PascalCase in Blood: `in_transit` is `OrderStatus.InTransit`.
- An optional field is an `Option`: `if input.note is .Some(note) { ... }`.
- A `date` or `timestamp` is a `str` in Blood. Compare timestamps in SQL (`WHERE sent_at < now()`), not as text.
- When no helper fits, write SQL and wrap it: `db(try sql"...".scalar<i64>())?`, or `.query_as<Order>()` for rows (`sql"SELECT ${cols_order()} FROM orders WHERE ..."` selects every column).
- `${expr}` in `sql"..."` is a bound parameter, never pasted text. An enum goes as `${sql.bind(input.status)}`.
- Overflow kills the whole server: for money use `let sum = a.checked_add(b) ?? fail Refused.Invalid` (also `checked_sub`, `checked_mul`), never `+`, `-` or `*`.

Test each rule in `rules/order_tests.blood`. `sql.Recorder` is a fake database: queries return no rows.

```blood
namespace vein

test "an unknown product is refused" {
    provide { sql.Recorder(.Postgres) } {
        assert (try before_create_order(sample_order(1, 1))).err() == .Some(Refused.Conflict)
    }
}
```

## Run

`DATABASE_URL=... ~/.blood/bin/blood run` serves http://localhost:8080. With `auth` or `roles` it also needs `API_KEY` (32 bytes or more, refuses to start without it); clients send `Authorization: Bearer <key>`.

## Beyond the spec

- Do not guess Blood syntax or APIs: `~/.blood/bin/blood guide` (laws), `guide std`, `show SYM`, `map --sig`. Errors as JSON: `blood --json check`.
- `bin/vein` is the generator; `bin/vein selftest` checks it, and `tests/*/vein.spec` use every feature: extend them with yours. Change the templates there, not their output.
- Blood TLS and crypto are unaudited: never production, never real money.
