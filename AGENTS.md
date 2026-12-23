# vein

The generator of REST apps in Blood (pre-alpha). This repository is not an app.

- How to write an app (spec, rules, scenarios, commands): [template/AGENTS.md](template/AGENTS.md). `bin/vein new <dir>` copies it with `template/` and `bin/vein`.
- Change the generator in `bin/vein` (python standard library only): the Blood templates there, never their output.
- `./check.sh` is the gate: `bin/vein selftest`, every app in `tests/`, and `tests/cli.sh` (an app made by `vein new`). Done means it passes.
- `tests/*/vein.spec` use every feature together: extend them with yours. `tests/demo` is the smallest app.
- Never production, never real money: Blood TLS and crypto are unaudited.
