# Contributing to Studio2D

## Read the data model first

[The data model](docs/studio2d-data-model.md) is the authority for records, stored formats,
importers and how the editor and runtime use them. Each fact has one saved home. A change
that adds a second saved copy of a fact, or a rule the model does not state, starts with an
edit to the model that explains why.

## Keep the package generic

- `studio2d/` holds the editor, model, storage, runtime and public API. No game rules, demo
  content or third-party art belong there.
- Games, such as `example/hollowmere`, use only the [public API](docs/studio2d-tilemap-api.md).
  A gap a game finds becomes a generic API feature.
- Commit only art you may redistribute.

## Follow the code conventions

[Development](studio2d/DEVELOPMENT.md) has two rules for new code, and each names work that
is recommended before you build on the current code:

- [Metatables](studio2d/DEVELOPMENT.md#metatables): write a plain table and module functions,
  not a metatable class.
- [Constants](studio2d/DEVELOPMENT.md#constants): give numbers and strings a name.

## Check a change

Run from the repository root (tools in `rokit.toml`; see [Development](studio2d/DEVELOPMENT.md)):

```sh
lune run studio2d/tools/test.luau
python3 -m unittest discover -s studio2d/tools -p 'test_*.py'
stylua --check studio2d
python3 studio2d/tools/lint.py
python3 studio2d/tools/build.py --verify
```

Tests and builds do not prove behavior in Studio. Say in the pull request what you checked
in Studio (Edit, Walk or Play) and on which Studio and OS versions.

## Make the pull request reviewable

One change a pull request. Name the model rule it implements or the gap it closes, list the
checks you ran, and add a regression test for a fix. Bump the runtime version in
`studio2d/src/Shared/Version.luau` when you change installed Shared, Runtime, public API or
Boot code.
