# Why cyanblood exists

## The problem

A coding agent can write a backend, but most of what it writes is not the product. It is the schema, the migration, the DTOs, the validators, the middleware, the CRUD routes, the login, the API keys, and then the tests of all that. Each is a chance to get something wrong, and each costs time and tokens.

## The idea

A syntax layer over Blood, in the shape of the small frameworks people like (Hono, Elysia): import it, keep it out of sight, and write only business code. The goal was higher productivity **without giving up** what Blood offers: speed and low memory.

Three decisions follow from that:

1. **Only `.blood` files.** No second specification language. The model is Blood structs with derives; rules are Blood functions that cyanblood calls by name.
2. **Generate, do not abstract.** The output is plain Blood in `gen/`, readable and out of git. There is no runtime layer to pay for. A pure library was tried and rejected: Blood traits cannot have effectful default methods, so a forgotten rule would be silently off.
3. **The check is the spec.** `cyanblood check` sends the requests of the scenarios to the real API on a real PostgreSQL, then starts the server. An agent has one unambiguous definition of done.

## The test on a real system

A production KYC API written in TypeScript (85 routes: authentication, tenant isolation, encrypted fields, audit chain, webhooks, rate limits, scheduled jobs, external providers) was ported to Blood with cyanblood on top.

- 40,645 lines of TypeScript became 8,382 lines of hand-written Blood; cyanblood generates 4,227 more.
- The hand-written code started at 11,636 lines and fell as repeated pieces became parts of cyanblood.
- A replay of 1,916 recorded requests gave the same answers on both implementations.

The port is what turned cyanblood from a CRUD generator into something usable for a real product: hand-written routes, SQL migrations, custom authentication and the ready parts all came from it.

## What cyanblood does not do

- It does not prove anything. Blood has `requires`/`ensures` and a `verify` package for property tests and bounded models, not theorem proving.
- It does not remove the young-platform risk: Blood's TLS and cryptography are unaudited, it speaks TLS 1.3 only, and a trap ends the process.
- It does not write your business rules.
