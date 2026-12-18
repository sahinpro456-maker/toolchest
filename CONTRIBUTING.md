# Contributing

Thank you for helping! Toolchest stays useful by staying **small, standalone and well tested**.

## Ground rules

1. **Every module is standalone.** A module must not `require` another module of this repo, so
   people can copy a single file into their game.
2. **`--!strict` everywhere** in `src/`, with full type annotations on the public API.
3. **No Roblox-only code unless the module is about Roblox.** Pure logic runs under Lune, which is how
   it gets tested (Lune also provides `Instance`, `Vector3`, `CFrame`; see `tests/Roblox.spec.luau`). Inject anything random or time-based (`rng`, `clock`, `wait`) so tests are deterministic.
4. **Every function gets tests**, including the ugly edge cases (empty input, NaN, `nil`, cycles). Add a
   randomised / model-based test to `tests/Fuzz.spec.luau` when the function has invariants.
5. **Never fail silently.** Wrong usage should raise a clear error; runtime problems should be reported.

## Setup

Install [Lune](https://lune-org.github.io/docs), [StyLua](https://github.com/JohnnyMorganz/StyLua),
[luau-lsp](https://github.com/JohnnyMorganz/luau-lsp) and [Rojo](https://rojo.space).

```sh
lune run tests/run                  # run all tests (tests/*.spec.luau)
stylua src tests                    # format
rojo sourcemap default.project.json -o sourcemap.json
luau-lsp analyze --defs=types/globalTypes.d.luau --sourcemap=sourcemap.json src/*.luau tests/types/usage.luau examples/*.luau
```

`types/globalTypes.d.luau` is a pinned snapshot of the Roblox type definitions from luau-lsp;
see `types/README.md` for how to update it.

## Adding a function or module

1. Write the code in `src/`.
2. Write tests in `tests/<Module>.spec.luau` (any file named `*.spec.luau` is picked up automatically).
3. Add a usage line to `tests/types/usage.luau` so the public types are checked.
4. Document it in `docs/API.md` and `CHANGELOG.md`.
5. For a new module also add it to `src/init.luau`.

CI runs formatting, type checking and all tests on every pull request.

## Releasing

1. Update the version in `wally.toml` and move the "Unreleased" notes in `CHANGELOG.md` under that version.
2. Commit, then tag and push: `git tag v0.1.0 && git push origin v0.1.0`.
3. The `Release` workflow checks that the tag matches `wally.toml`, runs the tests, builds `Toolchest.rbxm`
   (drag it into Studio) and creates the GitHub release.
4. Publish to Wally with `wally publish` (needs `wally login` once).

`lune run bench/run` prints micro-benchmarks; run it before and after performance-related changes.

