# The API that vein generates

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
Two branches changed the model: keep both sides in `model.blood`, leave `vein.lock` as git left it (`git checkout --theirs vein.lock` if the other branch is the deployed one), run `vein check`, commit.
Start over, only if the app never ran outside `vein check` and `vein dev`: `rm -rf gen vein.lock`, delete the rules and scenarios of each removed or renamed table, run `vein check`.

## Run

`vein dev` serves on a free port with a throwaway database and prints the address; with `auth` or roles also the path of a file with a new `API_KEY` (sent as `Authorization: Bearer <key>`). Stop with Ctrl-C, or in the background `vein dev stop` (also after `kill -9`).
On your own database: `vein`, then `DATABASE_URL=... ~/.blood/bin/blood run` serves port 8080 or `PORT`; `API_KEY` needs 32 bytes.
