# Development

For installation and use, see [Getting started](README.md).
For changes and review, see [Contributing](../CONTRIBUTING.md).

## Toolchain

Use Python 3.10+, Pillow for image tests, and the tools pinned in `rokit.toml`:

| Tool | Version |
| --- | --- |
| Rojo | 7.7.0 |
| Lune | 0.10.5 |
| StyLua | 2.5.2 |
| Selene | 0.31.0 |

Run `rokit install` to install them. Install Pillow in your development environment
with `python3 -m pip install Pillow`. Python is not used inside the plugin.

## Source layout

| Path | Contents |
| --- | --- |
| `src/Shared/` | Records, commands, geometry, serialization, networking and history |
| `src/Plugin/` | Editor UI, import, storage, setup and automation |
| `src/Runtime/` | Server/client game state, rendering and API implementation |
| `src/Boot/` | Startup script templates |
| `src/TileMap.luau`, `src/World.luau` | Public gameplay APIs |
| `tests/` | Luau tests |
| `tools/` | Build, lint, import transfer and test tools |
| `tools/artkit/` | Optional offline artwork preparation |
| `plugin.project.json` | Rojo plugin build definition |
| `development.project.json` | Inactive source tree for Rojo inspection |

Only `Plugin/Main` runs in the plugin package. Setup installs the runtime and
startup scripts into a place. Game-specific code and art stay outside the plugin.

### Metatables

Some modules in `src/` are classes made with a metatable: `X.__index = X`, then
`setmetatable({...}, X)` in the constructor, with methods called as `value:method()`. Each
of them has a comment at its `__index` line that points to this section.

Do not copy that pattern into new code. Prefer to avoid metatables where you can, because
they make code harder to debug: a table does not show which behaviour is attached to it, and
a lookup that falls through `__index` hides a wrong or missing field. Write a new module
as a plain table of data and module functions that take that table as their first
argument:

```lua
local Queue = {}

function Queue.new(limit: number)
	return { limit = limit, items = {} }
end

function Queue.push(queue, item)
	table.insert(queue.items, item)
end

return Queue
```

The current classes stay as they are for now. Do not convert one in a change that has
another purpose, because each conversion also changes every caller and its tests. A weak
table (`setmetatable({}, { __mode = "k" })`) is a different use and this note does not
cover it.

### Constants

Much of `src/` writes its numbers and strings where it uses them. Only some files, such as
`Plugin/Setup.luau` and the scripts in `Boot/`, give them a name in `UPPER_CASE` at the top
of the file. `Plugin/Main.server.luau` has a comment that points to this section.

In new code, give each such value a name. If you plan to build on Studio2D and not only
try it, name the current values first. That work is recommended and not yet done:

- **Names that more than one file compares.** Strings such as `"slice"`, `"object"`,
  `"tile"`, `"collision"` and `"none"` are spelled out in many files. Put each group in a
  frozen table in one module in `src/Shared/`, and read it from there. The example game does
  this in `example/hollowmere/game/src/shared/Constants.luau`.
- **Limits, timeouts and sizes in logic.** Make each one a local at the top of its file, with
  a comment that gives its unit and the reason for its value.

Leave these as they are:

- Pixel and codec data: `Plugin/Icons.luau`, `Plugin/PixelPNG.luau` and `Shared/SHA256.luau`.
- The names that `type()` and `typeof()` return, such as `"string"` and `"table"`.
- 0, 1 and 2 in arithmetic and indexing.
- A layout number in the editor's UI that is used once and is clear where it stands.

Take care with three things:

- Many of these strings are values in the saved project. Give the code a name for the value
  and do not change the value. [The data model](../docs/studio2d-data-model.md) is the
  authority for them.
- A wrong key on a table of constants reads as `nil` and gives no error. Run the tests, and
  check each new key against its table.
- A change to `Shared/`, `Runtime/` or `Boot/` needs a new runtime version (see
  [Versions](#versions)). Do this work in a change of its own.

## Build and install

From the repository root:

```sh
python3 studio2d/tools/build.py
python3 studio2d/tools/dev.py install
```

The build writes `Studio2D.rbxm`, an XML copy and a hash receipt to
`studio2d/dist/`. The installer checks the files, backs up the previous plugin
under `local/audit/`, and replaces the local plugin file.

Use `--plugin-path "/path/to/Plugins/Studio2D.rbxm"` for a non-default Plugins
folder. Save and restart Studio after installation. **Save and Reload Plugin**
can overwrite the new file with the old loaded copy.

`python3 studio2d/tools/dev.py doctor` compares the installed file with the build.
It does not query the running Studio session. The plugin's `describe` response
reports the loaded editor and runtime.

## Tests

```sh
lune run studio2d/tools/test.luau
python3 -m unittest discover -s studio2d/tools -p 'test_*.py'
stylua --check studio2d
python3 studio2d/tools/lint.py
python3 studio2d/tools/build.py --verify
python3 studio2d/tools/build.py --check --verify
```

Use `--suite IntakeContracts` on the Luau test command for a focused run; repeat
`--suite` for more suites. `--package <path.rbxm>` runs against a built package.
Two optional image-pack tests skip when their local reference files are absent.

`build.py --verify` tests the built binary. `--check` compares a fresh build with
the existing files in `dist/`, so build once before using it. Formatting can need
a second StyLua pass. UI input, rendering and multiplayer also need Studio tests;
see [Studio testing](#studio-testing).

The GitHub checks workflow runs on demand.

## Studio testing

Check drawing and picking, keyboard focus, the Play bridge, Undo/Redo, save/reopen,
startup failures and repeated open/close cleanup. Use redistributable fixtures and
preflight the actual project. Record results in the PR, distinguishing source tests,
built-package tests, Studio observations and human usability checks.

For performance, use a 64×48 top-down map, 32×24 interior and 64×32 side-view map,
four painted layers, 150 instances and 64 visible animations. Test two then eight
clients on macOS. Set `cellsHigh=19` and a viewport height that is a whole multiple
of `19 × cellSize`, so the camera shows 19 rows at whole pixel scale. Record machine,
viewport, camera, readiness and visible counts; report other workloads separately.

Targets: p95 frame interval ≤16.7 ms; selection/hide/show <50 ms; a 64-cell brush
commit including visible refresh <100 ms. Collect three warmed 180-second frame
runs and at least 100 warmed authoring actions. Measure startup/travel separately,
including CPU/render work and memory/resource counts. Format limits are not
performance guarantees. A proposed compositing renderer must show equivalent
output and a measured benefit on this workload.

## Versions

`src/Shared/Version.luau` defines code versions, formats and capabilities.
`runtime-fingerprints.json` prevents installing different runtime code under an
existing version. Bump the runtime version when changing installed Shared,
Runtime, public API or Boot code.

Setup compares the runtime's files, not just its version label. It preserves
developer-edited scripts and reports conflicts.

## Optional Rojo inspection

`development.project.json` exposes inactive source under
`ServerStorage.Studio2DRojoDevelopment.PluginCandidate`. Syncing it does not
reload the installed plugin or update the game runtime. To sync a game's own
scripts, see [game repositories](../docs/studio2d-guide.md#game-repositories).

## Local files

`dist/` and `local/` are ignored. Keep generated output, places, third-party art,
backups and scratch there. Do not commit credentials or personal settings.
