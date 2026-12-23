# vein app

A REST API in Blood (pre-alpha), generated from a short spec. You do not need the Blood docs.

1. Edit `vein.spec`.
2. Write business rules in `rules/<resource>.blood` (the first check creates them).
3. Write what must happen in `scenarios.vein`.
4. Run `bin/vein check`: generates, typechecks and tests on a throwaway database. Done means it passes.

No server or curl is needed to verify a rule: scenarios call the real HTTP handlers on a real PostgreSQL.
Never edit `gen/`, `main.blood` or `vein.lock`: `bin/vein` writes them. Commit them all.

## vein.spec

```
roles clerk manager                  # optional, above every resource. Without it, "app auth" or "auth" on a resource asks for one shared key

resource product products read=any write=manager     # singular, plural (table and URL), then access
  name         str          required max=200
  price_cents  money        required
  stock        int          start=0 min=0            # only rules change it
  action restock roles=manager                       # no state change, only your hook
    amount     int          required min=1           # the input is indented deeper

resource order orders owner read=any write=any
  product_id   ref(product) required filter          # declared above
  quantity     int          required min=1 max=100
  total_cents  money        required computed        # your compute_total_cents_order, on every POST and PUT
  status       enum(open,paid,cancelled)  start=open filter
  action pay status from=open to=paid roles=clerk
  action cancel status from=open to=cancelled roles=any
    reason     str          required max=200
  freeze status=paid,cancelled
  limit 10 per owner_id where status=open
```

Fields come first, then actions and rules.

| Type | Holds | Modifiers |
|---|---|---|
| `str` | text, length in bytes, `max=200` unless set | `min` `max` |
| `int` | 64-bit integer | `min` `max` |
| `money` | integer cents, never negative, name ends in `_cents` | `min` `max` |
| `bool`, `date`, `timestamp` | `true`, `"2026-01-31"`, `"2026-01-31T12:00:00Z"` (UTC, up to 6 decimals, years 1678 to 2261) | |
| `enum(a,b)` | one of the values | |
| `ref(x)` | id of another resource, name ends in `_id` | |

Every type takes `required`, `unique` and `filter`; without `required` it may be null or absent. `id`, `created_at` and `updated_at` are automatic.
Clients that send a `start=` or `computed` field are ignored, not refused. A field that an action changes needs `start=`.

| Rule line | Effect |
|---|---|
| `freeze status=paid` | `PUT`, `DELETE` and actions that do not change `status` answer 409 |
| `limit 10 per customer_id where status=open` | the 11th answers 409, also under simultaneous requests; `where` is optional; `per owner_id` counts per user |
| `check ends_on > starts_on` | 422; also `<` `<=` `>=`, between numbers, dates or timestamps, or a number. A null passes |

`limit` and `check` hold on requests and helpers, not on your own SQL. `freeze` stops clients, not your rules.

## HTTP

- `GET`, `POST /orders`; `GET`, `PUT`, `DELETE /orders/{id}`; `POST /orders/{id}/pay`. `PUT` replaces the whole row. An action runs in one transaction with the row locked: 200 with the row, 409 when the state is not in `from`.
- A list answers `{"items": [...], "next": 123}` in id order. `?limit=` is 1 to 100 (default 50); pass `next` as `?after=`. `filter` adds `?status=open`, or `?due_on_from=` (inclusive) and `?due_on_before=` (exclusive) on a `date` or `timestamp`.
- 400 query value of the wrong type or missing `Idempotency-Key`, 401 bad key or token, 403 role, 404 unknown id, 409 duplicate, missing reference, row still referenced or reused `Idempotency-Key`, 422 invalid body, date, `limit` or unknown list parameter.
- `Idempotency-Key` (1 to 255 bytes) is required on every action and on a `POST` to a resource with a `money` field, optional on other creates. Same key and body: the first answer again, nothing runs twice. Other body: 409. A refused create frees its key. Keys are per user and resource and never expire; the saved answer stays in `idempotency_keys` after the row is deleted, so remove it there when personal data must go.

## Users and roles

- `read=`, `create=`, `update=`, `delete=` take roles or `any`; `write=` covers the last three. All four must be covered, and each action says `roles=`.
- `owner`: a row belongs to the user who created it (`owner_id`). Others get 404 whatever their role, so `roles=` cannot let a manager act on a clerk's row: leave `owner` off for that. `unique` counts per owner, and a `ref` to an `owner` resource accepts only the caller's rows. Only for new tables.
- A resource without `owner` that refs an `owner` one shows those ids to every reader, and whoever may update it can point the row at their own row. Add `owner` unless you want that.
- `API_KEY` only manages users: `POST /users` `{"name": "Ana", "role": "clerk"}` answers `{"id": 1, "token": "..."}`, the only time the token is shown (a retry does not repeat it). `GET /users`, `POST` and `DELETE /users/{id}/token` list, replace and revoke.

## Business rules

`rules/order.blood` holds empty hooks: `before_create_order(input)`, `before_update_order(old, input)`, `before_delete_order(old)`, one `before_<action>_order(old)` or `(old, input)` per action, and `compute_<field>_order(input)`, which answers 500 until you write it. Rename `_input` to `input` when you use it.
It also holds `sample_order` (and `sample_cancel_order` for an action with input): a valid input your rules accept, used by the generated tests. If it needs stock: add `needs { sql.Db }` and `let _ = (try Product.add_stock(product_id, 100)).ok()`.

Refuse with `fail Refused.Conflict` (409) or `fail Refused.Invalid` (422). A hook runs in the transaction of its write, and `old` is locked. Hooks cannot change `input`; use a `computed` field. A side effect of `POST` usually needs its opposite in `before_update_order` and `before_delete_order`.

```blood
pub fn compute_total_cents_order(input: NewOrder) -> i64 needs { sql.Db } fails { Refused } {
    Product.find(input.product_id)?.price_cents.checked_mul(input.quantity) ?? fail Refused.Invalid
}

pub fn before_create_order(input: NewOrder) needs { sql.Db } fails { Refused } {
    let _ = Product.add_stock(input.product_id, -input.quantity)?    // 409 below min
}
```

| Helper, `?` is enough | |
|---|---|
| `Order.find(id)?` | the row, 409 when missing |
| `Order.lock(id)?` | same, and nobody else changes it until the request ends: use it before you decide on a value |
| `Order.save(Order { note: .Some("x"), ..row })?` | writes every field; 409 when `row` is stale or newly points to another user's row. From `old`: `..old.clone()` |
| `Order.create(NewOrder { ... })?` | like `POST`, rules included |
| `Product.add_stock(id, -2)?` | for each number with `start=`: locked, 409 outside `min` and `max` |
| `Order.count(OrderFilter { status: .Some(OrderStatus.Open) })?`, `Order.list(...)?` | by the `filter` fields, no page limit |

- On an `owner` resource helpers see only the caller's rows and need `Caller`; so do every `create` with `roles`, and `save` and `add_` on a resource that refs an `owner` one.
- `needs { sql.Db, Caller }` gives `Caller.id()` and `Caller.role() == UserRole.Manager`. Your own SQL is not limited to the caller's rows: add `AND owner_id = ${Caller.id()}`.
- Enum values are PascalCase (`in_transit` is `OrderStatus.InTransit`). An optional field is an `Option`: `if input.note is .Some(note) { ... }`. A `date` or `timestamp` is a `str`: compare them in SQL.
- SQL, when no helper fits: `db(try sql"...".scalar<i64>())?` or `.query_as<Order>()` with `SELECT ${cols_order()}`. `${expr}` is a bound parameter; an enum goes as `${sql.bind(input.status)}`.
- Overflow kills the whole server: use `a.checked_add(b) ?? fail Refused.Invalid` (also `checked_sub`, `checked_mul`), never `+`, `-` or `*` on money.

## Scenarios

Steps are indented under `scenario <name>`; `#` starts a comment. Each scenario starts with empty tables.

```
scenario cancel gives the stock back
  product p price_cents=200
  set p stock=5                       # writes a start= or computed field straight to the table
  order o product=p quantity=2 -> 201 total_cents=400 status=open
  expect p stock=3                    # reads the row
  cancel o reason="too late" key=k -> 200
  retry                               # the same request again: same status, same answer
  expect p stock=5
  expect 1 order status=cancelled     # how many rows the sender sees, at most 100
  parallel 8 order product=p quantity=1 -> 5x201 3x409
```

- Requests: `order o field=value` (POST; the name `o` is optional), `update o field=value` (PUT of what `o` was sent with, plus these; `field=null` clears), `delete o`, `get o -> 404`, `pay o`, `restock p amount=5`. `parallel 8 <request>` sends them at once.
- `-> status field=value` is optional; the default is success (201 create, 200 otherwise). In `parallel`: counts per status.
- A required field you leave out gets a valid value, unique when the field is. A required ref you leave out uses the last row of that resource, or a new one; `product=new` makes a new one for this request.
- `product=p` is short for `product_id=p`. Quote a string with spaces.
- Each create and action gets its own `Idempotency-Key`; `key=name` sets it, to reuse.
- `!field=value` sends what a client may not set (`!total_cents=1`), to show it is ignored.
- With `roles`: `as manager <step>` sends as that role; `user bia clerk` then `as bia <step>` is a second person, and `owner=bia` works in `expect`. Without `as`, the row's creator sends if allowed, else a user of the first allowed role.

What a scenario cannot say (what a helper returns inside a rule) goes in a Blood `test` in `rules/<resource>_tests.blood`.

## Migrations

Automatic and append-only. Allowed on an existing table: new optional or `start=` fields, new enum values, other `min` or `max`, new actions and rules. Refused, with a message: removing or renaming, changing type, `required`, `unique`, `owner` or a ref target, removing a role, and a new `required` field. Never edit `vein.lock` or `gen/` to get around it. Only an app that never ran outside `check` and `dev` may delete both to start over (for example to drop the placeholder resource).
Making an existing field `computed` or `start=` takes it out of `NewOrder`: remove it from `sample_order` and your rules.

## Run

`bin/vein dev` serves on a free port with a throwaway database and prints the address; with `auth` or `roles` also the path of a file with a new `API_KEY` (sent as `Authorization: Bearer <key>`). Stop with Ctrl-C, or `bin/vein dev stop` when it runs in the background.
On your own database: `DATABASE_URL=... ~/.blood/bin/blood run` serves port 8080 or `PORT`; `API_KEY` needs 32 bytes.

Do not guess Blood syntax: `~/.blood/bin/blood guide`, `guide std`, `show SYM`. Blood TLS and crypto are unaudited: never production, never real money.
