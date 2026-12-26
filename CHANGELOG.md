# Changelog

Every change that reaches an app gets an entry here, newest first, with the steps an app needs. `check.sh` fails when `bin/`, `modules/`, `template/` or `fmt/` changed and this file did not. The log starts after `81dc416`, at #7.

## 2026-12-26: vein is now cyanblood (#16)

Upgrade: nothing in the app. On a machine that had `vein` on the `PATH`, `ln -s ~/www/cyanblood/bin/cyanblood ~/.local/bin/cyanblood`. The command is `cyanblood`; `bin/vein` stays as a link, so scripts and `VEIN=` keep working. `vein.lock`, `vein.commit`, the `vein_` names in generated code and the `vein_` tables and role in the database keep their names: never rename them.

## Upgrade an app

An app names the cyanblood it is built with in `vein.commit`, next to its `package.lock` (a full commit hash). Give an agent this prompt, from the app's repository:

> Upgrade this app to the current `main` of cyanblood (`~/www/cyanblood`, a clean checkout).
> 1. `git -C ~/www/cyanblood switch main && git -C ~/www/cyanblood pull --ff-only`, then list the new entries: `git -C ~/www/cyanblood diff "$(cat vein.commit)"..HEAD -- CHANGELOG.md`. Skip entries whose commit is already in `vein.commit`'s history (`git -C ~/www/cyanblood merge-base --is-ancestor <commit> <vein.commit>`). Without a `vein.commit`, create the file with the cyanblood the app was ported with, or for an app made by `cyanblood new` the last cyanblood commit before its first one.
> 2. Apply each entry's steps, oldest first. Never edit `gen/`. Then copy `~/www/cyanblood/template/llms/*.md` over the app's `llms/`.
> 3. Write the new commit to `vein.commit`, run `cyanblood check` and the app's own tests, and report what failed. Do not deploy.

A new entry has the date, the title and number of its PR, and `Upgrade:` with the exact commands or search-and-replace to run, or `nothing to do`.

## 2026-12-26: one statement saves a row and the answer of its key (#14, `ae8b47c`)

Upgrade: hand-written code that calls the generated `remember(...)` runs its write as `answering(move write, caller, resource, .Some(key)).returning_one<T>()`, where `write` is an `sql"... RETURNING ..."` not yet run; the kept answer is that row as JSON, so code that kept another answer has to return it from the write. Callers of a generated `create_<name>` pass one more argument, the `Idempotency-Key` as `Option<str>` (`.None` without one); callers of `act_<name>` pass the key as the last `str`. Search outside `gen/`: `grep -rnE "remember\(|create_[a-z_]+\(|act_[a-z_]+\(" --include='*.blood' --exclude-dir=gen .`

## 2026-12-26: Blood 0.0.23, breaking (#13, `689c396`)

Upgrade:
1. `blood toolchain install 0.0.23 && blood toolchain default 0.0.23`, then `blood pkg update` in the app. Name 0.0.23 wherever the app pins the compiler (Dockerfile, CI, runbooks). The default is for the whole machine: `blood toolchain default 0.0.21` again before building an app still on 0.0.21.
2. In the app's own `.blood` files, where `X` is a service of the app (`http.App` and `http.App.handle(` stay): `@http.api(...)` becomes `@http.Api(...)`, `X.Routes` becomes `X.Http.Routes`, `X.App` becomes `X.Http.App`, `X.handle(` becomes `X.Http.handle(`, `X.Url` becomes `X.Http.Url`, `X.contract()` becomes `X.Http.contract()`, and `@http.ParamValue(rename:` becomes `@http.ParamValue(name:`. `cyanblood check` names what is left.

## 2026-12-25: turnstile answers in 5 s, refused audit writes are logged (#12, `e49b77f`)

Upgrade: functions of the app that call `audit`, `audit_ref` or `reveal`, and an own `replayed_subject`, add `std.sys.Stdio` to `needs`; callers of `need_human` add `std.sys.Clock`.

## 2026-12-25: lint in `cyanblood check`, `cyanblood fmt` (`a131c83`, `bd8f490`)

Upgrade: nothing required. To follow the standard, run `cyanblood fmt` once, in a commit of its own, and `cyanblood check --fix`.

## 2026-12-25: guide to idiomatic Blood (#10, `2593e50`)

Upgrade: add to the app's `AGENTS.md` the lines of `template/AGENTS.md` it does not have.

## 2026-12-25: generated `new_token` is now `vein_token` (`3774770`)

Upgrade: only an app that called the generated `new_token()` renames that call. An app's own `new_token` stays.

## 2026-12-25: lenient inputs, `fetch` part, start without the database (#7, `e1216b0`)

Upgrade: nothing to do; all three are opt-in.
