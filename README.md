<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/img/cover-dark.svg">
  <img src="docs/img/cover-light.svg" width="100%" alt="cyanblood: write the business, cyanblood writes the backend. Tables and rules go in; SQL, migrations, routes, validation, users, transactions and tests come out.">
</picture>

# cyanblood

cyanblood is a code generator for [Blood](https://blood-lang.org/). An app holds only `.blood` files: tables, business rules and what must happen. cyanblood generates SQL, migrations, routes, validation, users, transactions and their tests into a git-ignored `gen/`.

A generator, not a framework or a library: the output is plain Blood that you can read, with no cyanblood runtime layer under your app.

> Pre-alpha. Blood is young and its TLS and cryptography are unaudited. Know that risk before you put real data or money behind it.

![Lines of code: 40,645 in TypeScript, 8,382 in Blood with cyanblood](docs/img/code-size.svg)

## Why

Coding agents spend most of a backend on the parts every backend has: CRUD, validation, login, API keys, webhooks, idempotency, audit. cyanblood writes those once, so the agent (or the person) writes the rules of the product. Full story: [docs/WHY.md](docs/WHY.md).

## What you write

```blood
@derive(Table)
@Table(owner: true, read: "any", write: "any", freeze: "status=paid,cancelled", reserve: "quantity from product.stock until status=cancelled")
pub struct Order {
    product: Product,
    @Table(min: 1, max: 100) quantity: i64,
    @Table(formula: "product.price_cents * quantity") total_cents: i64,
    status: OrderStatus = .Open,
}

@derive(Action) @Action(change: "status=open -> cancelled", roles: "any")
pub struct CancelOrder {
    @Action(max: 200) reason: str,
}
```

```blood
pub fn Order.before_cancel(_old: Order, input: CancelOrder) fails { Refused } {
    if input.reason.trim().is_empty() { fail Refused.Invalid }   // 422
}
```

Everything of a subject sits in its folder:

```
orders/      model.blood  rules.blood  routes.blood  orders_tests.blood
products/    model.blood  rules.blood  products_tests.blood
auth/        who may call
providers/   outside services
jobs/        scheduled work
migrations/  SQL written by hand
```

That gives `GET`, `POST`, `PUT`, `DELETE /orders`, validation, ownership, idempotency and the migration. The complete example is in [template/AGENTS.md](template/AGENTS.md).

Hand-written routes, SQL migrations and custom authentication stay available for what tables and rules cannot say: [template/llms/api.md](template/llms/api.md). Ready parts (login, TOTP, teams, API keys, webhooks, rate limits, audit, field encryption, e-mail and more) are one line each: [template/llms/modules.md](template/llms/modules.md).

## Install

Requirements: Blood 0.0.23, Python 3.9 or newer (standard library only), and `pgboxdb` for the throwaway PostgreSQL databases of `cyanblood check` and `cyanblood dev`.

```sh
blood toolchain install 0.0.23 && blood toolchain default 0.0.23
git clone https://github.com/rodrigooler/cyanblood.git && cd cyanblood
ln -s "$PWD/bin/cyanblood" ~/.local/bin/cyanblood
```

## Use

```sh
cyanblood new my-app    # app skeleton, agent instructions and the Blood guides
cd my-app
cyanblood check         # generate, typecheck, run the scenarios over HTTP and PostgreSQL, start the server
cyanblood dev           # run it locally, again after each save
cyanblood fmt           # format the .blood files (a formatter written in Blood, in fmt/)
```

## Made for agents

`cyanblood new` writes:

- `AGENTS.md` (and a `CLAUDE.md` that points to it): how to write the app, with examples that the test suite runs.
- `llms/api.md`, `llms/modules.md` and `llms/idioms.md`: the generated API and the ready parts.
- `llms/blood/`: the language guides **of the installed compiler**, written again after an upgrade, so an agent never guesses the syntax of another version.

## Numbers

![Requests per second: Bun against Blood with cyanblood](docs/img/throughput.svg)

![Agent time, tokens and lines: Blood by hand against cyanblood](docs/img/agent.svg)

Method, limits and the cases where cyanblood does not win: [docs/BENCHMARKS.md](docs/BENCHMARKS.md).

## Develop

The generator is `bin/cyanblood`; the ready parts are in `modules/`. Change those, never their output. `./check.sh` is the gate: the generator self-test, every app in `tests/` and an app made by `cyanblood new`.

## License

[MIT](LICENSE)
