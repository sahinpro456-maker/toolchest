# Roblox type definitions (pinned)

`globalTypes.d.luau` is the Roblox API type definition file from
[luau-lsp](https://github.com/JohnnyMorganz/luau-lsp) (`scripts/globalTypes.d.luau`), MIT licensed
(see `LICENSE-luau-lsp.md`). Snapshot taken on 2026-12-17.

Why it is committed: CI type-checks the library against the Roblox API. Downloading the file from
the `main` branch on every run means an upstream change can break CI for reasons unrelated to this
repository. Pinning it keeps builds reproducible.

Update it deliberately:

```sh
curl -fsSL -o types/globalTypes.d.luau \
  https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.d.luau
```

then run the type check (see CONTRIBUTING.md) and commit the new snapshot.
