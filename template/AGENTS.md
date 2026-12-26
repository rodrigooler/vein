# cyanblood app

A REST API in Blood (pre-alpha). You write tables, business rules and what must happen. cyanblood generates the rest: SQL, migrations, routes, validation, users, transactions and their tests.

One folder per subject of the business, with everything of it inside: a new subject is a new folder. Write only the files you need.

| You write | Holds |
|---|---|
| `orders/model.blood` | its tables, their actions, the checked inputs of its own routes |
| `orders/rules.blood` | its business rules |
| `orders/orders_tests.blood` | what must happen, over the real API and PostgreSQL |
| `auth/model.blood` | the roles of the users |

Only for what tables and rules cannot say ([llms/api.md](llms/api.md), By hand): `orders/routes.blood`, your own routes; `auth/authenticate.blood`, who calls; `providers/<name>.blood`, the calls to one outside service; `jobs/<name>.blood`, work that cron runs; `migrations/*.sql`, SQL of yours. A database that already has its tables: `@Table(existing: ...)` in `model.blood` gives you their SQL.
A route about two subjects goes to the one its path names, and a test next to what it tests.
cyanblood reads the `.blood` files of every folder, and no name of a folder changes the API. Two names are special: SQL runs only from the `migrations/` of the root, and Blood keeps a folder `tests/` out of the server, so only `*_tests.blood` may be in one. An app that keeps `model.blood`, `rules/` and `scenarios_tests.blood` in its root works the same: follow the layout you find.

Login, API keys, e-mail, webhooks, rate limits, audit and the like are ready parts that one line switches on: [llms/modules.md](llms/modules.md). Look there before you write one.

Run `cyanblood check` after each change: it generates, typechecks, sends every request of the tests to the real API on a throwaway PostgreSQL database, then starts the server. Done means it passes: checking again with a server of your own and curl finds nothing new.
After it passes, `cyanblood check` lists what `blood lint` finds in your files. That never fails it; `cyanblood check --fix` applies what Blood can fix. `cyanblood fmt` formats your `.blood` files (indentation and blank lines only), `cyanblood fmt --check` only says which are not.
`gen/` is generated and not in git: read it, never edit it. Commit `vein.lock`, never edit it.

Before you write Blood by hand or port code: [llms/idioms.md](llms/idioms.md).

Read when you need it: [llms/api.md](llms/api.md) (HTTP answers, users, migrations, running), [llms/blood/](llms/blood) (the language, from the installed compiler: `effects.md`, `std.md`, `traps.md`, `ownership.md`, `concurrency.md`...). Never guess Blood syntax.

## The model

```blood auth/model.blood
namespace app.model

pub enum UserRole { Clerk, Manager }        // optional: without it there are no users
```

```blood products/model.blood
namespace app.model

@derive(Table) @Table(read: "any", write: "manager", key: false)
pub struct Product {
    name: str,
    price_cents: i64,                       // "_cents" is money: never negative
    @Table(min: 0) stock: i64 = 0,          // has a starting value: only rules change it
}

@derive(Action) @Action(roles: "manager")   // POST /products/{id}/restock
pub struct RestockProduct {
    @Action(min: 1) amount: i64,
}
```

```blood orders/model.blood
namespace app.model

pub enum OrderStatus { Open, Paid, Cancelled }

@derive(Table)
@Table(owner: true, read: "any", write: "any", freeze: "status=paid,cancelled", limit: "10 per owner where status=open",
    reserve: "quantity from product.stock until status=cancelled")
pub struct Order {
    @Table(filter: true) product: Product,  // a reference: product_id in JSON and in rules
    @Table(min: 1, max: 100) quantity: i64,
    note: Option<str>,                      // may be null or absent
    @Table(formula: "product.price_cents * quantity") total_cents: i64,
    @Table(filter: true) status: OrderStatus = .Open,
}

@derive(Action) @Action(change: "status=open -> paid", roles: "clerk")
pub struct PayOrder {}

@derive(Action) @Action(change: "status=open -> cancelled", roles: "any")
pub struct CancelOrder {
    @Action(max: 200) reason: str,
}
```

- Types: `str` (at most 200 bytes unless `max`), `i64`, `bool`, `Date`, `Timestamp`, an enum named table plus field (`OrderStatus`), another table. `id`, `created_at` and `updated_at` are automatic.
- On a field: `unique`, `filter` (adds `?status=open` to the list), `computed`, `formula`, `min`, `max`. A field with a starting value, `computed` or `formula` is ignored when a client sends it.
- `formula: "product.price_cents * quantity"`: computed on create and PUT from the `i64` that the client sends and those of a reference, with `+ - * ( )`; overflow answers 422. Anything else, such as a division: `computed: true` and its rule.
- On a table: `read`, `create`, `update`, `delete`, `write` (the last three) take roles or `any`. `owner: true`: only the user who created a row sees it. `auth: true`: one shared key instead of users. `table: "people"`: another plural. `path: "/v1/price-lists"`: another path than `/<table>`.
- A POST to a table with money needs an `Idempotency-Key`, so that a retry cannot count twice. `key: false` drops that (a catalog with prices), `key: true` asks for it anywhere.
- `freeze: "status=paid"`: PUT, DELETE and actions that do not change `status` answer 409.
- `limit: "10 per product where status=open"`: the 11th answers 409, also under simultaneous requests.
- `reserve: "quantity from product.stock until status=cancelled"`: a row takes its `quantity` (or a number, `1 from session.seats`) and gives it back on that state, PUT or DELETE. Below the `min` of `stock` answers 409, also under simultaneous requests. Write no rule for it. `stock` has a starting value, so that no PUT writes over what is left: an action adds to it. Added to a table with rows, it gives back for those too: if no rule took it before, correct the stock once.
- `check: "ends_on > starts_on; beds >= 1"`: 422. Two limits, checks, freezes or reserves go in one string, with `;`.
- An action is named verb plus table. `change` moves an enum and refuses other states with 409; without it, write its rule.

## Rules

cyanblood calls a rule because of its name. Write only those you need, in any file with `namespace app`:
`Order.before_create(input)`, `before_update(old, input)`, `before_delete(old)`, `before_<action>(old)` or `(old, input)`, and one `compute_<field>(input)` per computed field.

```blood orders/rules.blood
namespace app

pub fn Order.before_cancel(_old: Order, input: CancelOrder) fails { Refused } {
    if input.reason.trim().is_empty() { fail Refused.Invalid }
}
```

```blood products/rules.blood
namespace app

pub fn Product.before_restock(old: Product, input: RestockProduct) needs { sql.Db } fails { Refused } {
    let _ = Product.add_stock(old.id, input.amount)?   // 409 outside min and max
}
```

- Refuse with `fail Refused.Conflict` (409), `Refused.Invalid` (422) or `Refused.Forbidden` (403): everything the request wrote is undone, side effects included. `old` is locked. A side effect of a create usually needs its opposite in update and delete.
- A rule that only looks at `input` drops `needs { sql.Db }`: it is pure and costs no transaction. Move calculations to small pure functions.
- Overflow kills the server: `a.checked_add(b) ?? fail Refused.Invalid` on money, also `checked_sub`, `checked_mul`.
- The generated API test sends its own valid order. Only when your rules refuse it, write `pub fn NewOrder.sample(product_id: i64) -> NewOrder`, with one they accept.

| Helper | |
|---|---|
| `Order.find(id)?` | the row, 409 when missing |
| `Order.lock(id)?` | same, and nobody changes it until the request ends: before you decide on a value |
| `Order.save(Order { note: .Some("x"), ..row })?` | writes every field, 409 when `row` is stale. From `old`: `..old.clone()` |
| `Order.create(NewOrder { ... })?` | like POST, rules included |
| `Product.add_stock(id, -2)?` | every number field has one: safe under simultaneous requests, 409 outside `min` and `max` |
| `Order.count(OrderFilter { status: .Some(OrderStatus.Open) })?`, `Order.list(...)?` | by the `filter` fields |

- With an `owner` table, helpers see only the caller's rows and need `needs { sql.Db, Caller }`, which also gives `Caller.id()` and `Caller.role() == UserRole.Manager`. With roles, `create` needs it too.
- Your own SQL: `db(try sql"SELECT count(*) FROM orders WHERE product_id = ${id}".scalar<i64>())?`, or `.query_as<Order>()` with `SELECT ${cols_order()}`. `${}` is a bound parameter; an enum goes as `${sql.bind(status)}`. It is not limited to the caller's rows.
- Dates are `str` in rules: compare them in SQL.

## Scenarios

```blood orders/orders_tests.blood
namespace app

test "a cancel gives the stock back" {
    provide { Fresh } {
        let p = TestProduct { price_cents: 200, stock: 5 }.made()
        let o = TestOrder { product_id: p.id, quantity: 2 }.made()
        assert o.total_cents == 400 && p.now().stock == 3
        assert o.http_cancel(CancelOrder { reason: "late" }).status() == 200
        assert o.now().status == OrderStatus.Cancelled && p.now().stock == 5
    }
}

test "the last items sell once" {
    provide { Fresh } {
        let p = TestProduct { stock: 5 }.made()
        assert TestOrder { product_id: p.id, quantity: 2 }.call().times(8) == "2x201 6x409"
        assert p.now().stock == 1 && Order.all().len() == 2
    }
}

test "a paid order is frozen and private" {
    provide { Fresh } {
        let ana = test_user(.Clerk)
        let p = TestProduct { stock: 5 }.made()
        let o = TestOrder { product_id: p.id, by: ana }.made()
        assert o.http_pay().times(2) == "1x200 1x409"
        assert Order { quantity: 3, ..o.now() }.http_put().status() == 409
        assert o.http_get().by(test_user(.Manager)).status() == 404
    }
}
```

- Each test with `Fresh` starts with empty tables. Test every rule: what it does, what it refuses, and two at once when it guards a number.
- `TestOrder { field: value }`: what you leave out is valid, and a missing parent is made. A field with a starting value can be set here. A `unique` field gets a new value unless you set it. `.made()` creates it and gives the row, `.call()` is only the request.
- Requests: `o.http_get()`, `o.http_put()`, `o.http_delete()`, `o.http_pay()`, or `o.http_cancel(CancelOrder { ... })` when the action has fields. A create answers 201, the others 200 with the row. Then `.status()`, `.answer().body`, `.times(8)`, `.by(user)`, or `.key("k")` to send the same request again. `TestCall.together(calls)` sends different ones at once.
- Who sends: the owner of the row if the role allows it, else a user with an allowed role.
- `o.now()` reads the row, `Order.all()` every row. To change a row: `..o.now()`, because `..o` would consume `o`.
- A pure function needs only `test "x" { assert f(2) == 4 }`.

## Blood in short

- No imports: every file with `namespace app` sees the others. A method is `pub fn Order.is_big(o: Order) -> bool { o.quantity > 50 }`, never in an `impl`.
- `let` is already mutable. The last expression is the result. `match`, `if x is .Some(v) { }`, `let .Some(v) = x else { return 0 }`, `for i in 0..n`, `xs.filter { x => x.ok }`, `"text $name ${a + b}"`, `xs.len()`.
- Effects are in the signature: `-> T needs { service } fails { Error }`. `call()?` passes a failure on, `call() ?? value` replaces it, `(try call()).ok()` makes an Option. cyanblood provides `sql.Db` and `Caller` to rules; a rule cannot reach the network or the clock (in SQL: `now()`).
- There is no async or await: write direct code, the server runs requests in parallel. Tasks and channels: `llms/blood/concurrency.md`.
- A parameter is borrowed: `.clone()` a `str` to keep it.

Never production, never real money: Blood TLS and crypto are unaudited.
