# cyanblood

Business apps in Blood (pre-alpha) with only the business written: the app holds `.blood` files, cyanblood generates the rest into a git-ignored `gen/`. This repository is the generator, not an app.

- How to write an app: [template/AGENTS.md](template/AGENTS.md). `cyanblood new <dir>` copies `template/` and writes the Blood guides of the installed compiler to `llms/blood/`. Its code examples are an app that `tests/cli.sh` runs.
- Install: `ln -s "$PWD/bin/cyanblood" ~/.local/bin/cyanblood`.
- Blood 0.0.23: `blood toolchain install 0.0.23`, then `blood toolchain default 0.0.23`. `template/package.lock` must name the version of the compiler: after an upgrade run `blood pkg update` in `template/` and in every app. Back to 0.0.21: `blood toolchain default 0.0.21` and revert the commit that upgraded. Blood keeps a store of about 400 MB for each app directory in `~/.cache/blood/v1/ws/`, not in the app: `blood cache prune` does not free those, delete the directory.
- Change the generator in `bin/cyanblood` (python standard library only): the Blood templates there, never their output. `cyanblood fmt` is written in Blood, in `fmt/`. The generated server must stay as fast and as small as the same API written by hand: open no transaction that protects nothing.
- `./check.sh` is the gate: `bin/cyanblood selftest`, every app in `tests/`, and `tests/cli.sh` (an app made by `cyanblood new`). Done means it passes.
- `tests/*/model.blood` together use every feature: extend them with yours. `tests/demo` is the smallest app.
- Never production, never real money: Blood TLS and crypto are unaudited.
