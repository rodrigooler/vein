# vein

Business apps in Blood (pre-alpha) with only the business written: the app holds `.blood` files, vein generates the rest into a git-ignored `gen/`. This repository is the generator, not an app.

- How to write an app: [template/AGENTS.md](template/AGENTS.md). `vein new <dir>` copies `template/` and writes the Blood guides of the installed compiler to `llms/blood/`. Its code examples are an app that `tests/cli.sh` runs.
- Install: `ln -s "$PWD/bin/vein" ~/.local/bin/vein`.
- Change the generator in `bin/vein` (python standard library only): the Blood templates there, never their output. The generated server must stay as fast and as small as the same API written by hand: open no transaction that protects nothing.
- `./check.sh` is the gate: `bin/vein selftest`, every app in `tests/`, and `tests/cli.sh` (an app made by `vein new`). Done means it passes.
- `tests/*/model.blood` together use every feature: extend them with yours. `tests/demo` is the smallest app.
- Never production, never real money: Blood TLS and crypto are unaudited.
