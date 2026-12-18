# Studio2D architecture

This reference describes the editor, storage, runtime, and public interfaces.
Start with [Getting started](../studio2d/README.md) to use the plugin.

The [data model](studio2d-data-model.md) defines records, units, ownership and behavior.
The [editor guide](studio2d-guide.md) explains how to use them.

## Supported features

Studio2D composes orthogonal pixel-art games in Roblox Studio. Shared Library definitions supply artwork. Maps place independent instances and painted cells in one World tree. The plugin owns authoring; a separate runtime draws GUI crops and runs movement, state, interaction and travel.

UI and automation use the same commands and validation. Import works in the plugin
without an AI assistant or companion app. Library editing needs no open map.

Top-down movement uses continuous collision. Arch underpasses require blocking
supports, a passage wide enough for the whole player body and correct overlap.
Side-view movement supports walking, jumping, falling, platforms and ladders.
Set Dress supports one author during Studio Play; Save and Lock saves the complete
affected set atomically after Stop. Game rules, HUD and menus are developer code.

The following are unsupported: phone/touch, simultaneous routes above and below
one bridge, traversal levels and ramps, editable art layers inside an object,
folder/instance opacity, typed character definitions, native `.aseprite` and Tiled
scene import, ambiguous reimport mapping UI, chunk compositing and a compiled-atlas
workbench. Windows, simultaneous Team Create editing and published-game performance
remain untested. Distribution is from source, not the Creator Store.

The old project formats, panels, cell-owned objects and baked collision are not part of this package. Unsupported projects are refused without writes.

## Editor principles

- Use the model's [glossary](studio2d-data-model.md#glossary) in labels and commands.
  Link to record definitions instead of duplicating them in UI specifications.
- Keep one window with tools, Library, canvas, Layers, Properties and status. Show
  the open map, active tool, brush and selection. Canvas and panels share selection.
- Follow familiar drawing-tool conventions. Each command has one discoverable
  home; contextual menus and shortcuts expose the same action. Nothing is available
  only through an agent or shortcut.
- Show frequent properties inline, group related fields, and put rare settings
  under More. Keep labels short and show the next action when something fails.
- Preview imports and destructive changes. Warn before losing work. Use the same
  map tools in Edit and Set Dress, with unavailable actions clearly explained.
- Check real editing workflows with three users monthly and fix the largest usability
  problems. UI behavior must be observed, not inferred from unit tests.

## 2. Architecture

```mermaid
flowchart LR
  UI[Plugin editor] --> Commands[Typed commands]
  Agent[MCP endpoint] --> Commands
  Import[Import review] --> Commands
  Commands --> Plan[Detached preparation and validation]
  Plan --> Store[Atomic commit with native history]
  Store --> Project[ServerStorage.Studio2DProject]
  Project --> Server[Runtime World on server]
  Game[Developer game scripts] --> API[Public TileMap / World API]
  API --> Server
  Server --> Snapshot[Current-map snapshots and patches]
  Snapshot --> Client[Client movement and crop renderer]
  UI --> Dress[Studio-only Set Dress journal]
  Dress --> Server
  Dress -->|Received Save after Stop| Plan
```

| Boundary | Implementation | Responsibility |
| --- | --- | --- |
| Pure records and rules | `Model.luau`, `Library.luau`, `Tree.luau`, `Transform.luau`, `Commands.luau` | Validation, reference resolution, deterministic transforms and edits |
| Persistence | `Codec.luau`, `NativeStore.luau`, `Transactions.luau`, `Plugin/Storage.luau` | Bounded entries, exact manifests, prepared changes, history and recovery |
| Studio's own commands | `Plugin/StudioGuard.luau` | Empty Studio selection under editor input; event-driven detection of store changes Studio2D did not make |
| Editor | `Plugin/Controller.luau`, `Editor.luau`, `Properties.luau`, `TreeView.luau`, `LibraryView.luau` | One selection, panels, tools, presentation and command dispatch |
| Editor workflows | `Workflows.luau`, `GameWorkflows.luau`, `EditorChrome.luau`, `CanvasTools.luau`, `CellSelection.luau` | Discoverable authoring, shared bounds, free collision and contextual actions |
| Intake | `Intake.luau`, `PixelReader.luau`, `AsepriteJSON.luau`, `KitReader.luau`, `ImportMerge.luau`, `ImportGeometry.luau` | Detached proposals, identity, ownership and coherent image/crop review |
| Native adapters | `IntakeAdapter.luau`, `Setup.luau`, `Bridge.luau`, `Endpoint.luau`, `RequestQueue.luau` | File/image access, installation, Edit/Play transport and bounded automation |
| Shared game rules | `Collision.luau`, `CollisionField.luau`, `Movement.luau`, `PlayerInput.luau`, `Playback.luau`, `Interactions.luau`, `Dress.luau` | Both views' geometry, the player's keys, clocks, target selection and scoped authoring history |
| Runtime | `Runtime/World.luau`, `Network.luau`, `Snapshots.luau`, `Actors.luau`, `DrawList.luau`, `Renderer.luau` | Server authority, client prediction, dependency delivery and presentation |
| Public game boundary | `Runtime/API.luau`, `src/TileMap.luau`, `src/World.luau` | Immutable queries, stable handles, actions and lifecycle |

Runtime modules never depend on plugin panels or import code. `studio2d/` ships no demo content, game rules or third-party art. Demos use only the [public API](studio2d-tilemap-api.md).

## 3. Authoritative state and storage

The [Stores contract](studio2d-data-model.md#stores-revisions-and-dependency-closure) specifies the complete saved layout and version family. One project contains a Library and maps; a map stores references to Library records. Clips belong to their tile, slice or character. Tree nodes alone own hierarchy, sibling order, eye and lock.

Persistence is bounded JSON in StringValues under `ServerStorage.Studio2DProject`. Cells and objects are chunked; large dictionaries and frames are paged. Imports and explicit Studio override intent are editor data. Runtime snapshots carry only the current map's dependency closure, including the Player record and inactive states. Reference art and private bindings are included only in the authorized editor projection.

`Codec.luau` (`Codec.pack`, `Codec.unpack`, `Codec.wire`, `Codec.assemble`) handles the supported format family only. `NativeStore.luau` (`Store.entries`) refuses unknown containers, duplicate names and unfinished commits before exposing data. There is no automatic conversion on open.

## 4. Commands, history and recovery

`Commands.luau` (`Commands.apply`) transforms detached values. `Transactions.luau` (`Transactions:prepare`) captures the exact baseline, allocates IDs once, validates the entire affected project, derives collision and prepares encoded storage/wire entries. Commit checks identity, revisions, generation, digest and manifest again before writing.

`Plugin/Storage.luau` (`Storage:commit`) owns the native recording and rollback. Bulk transactions preserve exact preimages under the owned backup store and publish a pending marker before active writes. Recovery follows the [transaction contract](studio2d-data-model.md#project-transactions). When the store cannot be read, `Storage.luau` (`Storage:review`, `Storage:restore`) compares complete backups with it and restores one reviewed preimage in one recording. A failed or stale plan produces no successful receipt. One gesture or affected-set Save is one Undo operation.

Native Undo restores authored bytes; transaction generations invalidate older plans. Bounded consumed receipts prevent retries from reapplying an undone action. View listener failures are isolated from commit success. UI and [MCP](studio2d-agent-protocol.md) share these commands; neither edits storage directly.

## 5. Import and reimport

Intake accepts PNG/ZIP, the existing `studio2d.kit.v1` contract, and the declared Aseprite JSON export profile. Source bytes are data and never execute. The [intake contract](studio2d-data-model.md#the-bridge-import-and-reimport) defines limits, normalization, alpha, source identity and reader priority.

The pixel reader proposes grids and slices, exact alpha occupancy, kind, pivot and bounded base collision. A separate collision PNG or qualified hit slice can provide explicit geometry. Ordinary UI exposes cuts, part boundaries, binding, full fact values, collision review and explicit character mappings.

Reimport compares current Library facts, previous accepted source facts and new source facts. Explicit Studio intent is separate from the current value, including equal-to-base and intentionally unset facts. Removed names preserve stable IDs as tombstones. Binding, crops, alpha and frame registration are reviewed as coherent geometry groups. A cancelled, expired, invalid or stale plan advances no source base.

The plugin can draw an image by asset ID even when permitted pixel access is unavailable. Review states that matching dimensions do not prove pixel identity and requires explicit image association. File picking supplies names and bytes, not filesystem paths; reimport requires picking the source set again.

## 6. Movement, collision and depth

Editor placement is distinct from gameplay movement. `Editor.luau` provides
one active Move/Place tool; `Editor:setTool` cancels uncommitted gestures and
invalidates pending Library choices. `LibraryView.luau` and sampling select Place
explicitly. Pointer duplication reads `InputObject` modifiers, not the held-key
cache. Objects/Characters omit cell-only controls; Terrain retains them. These
changes affect the shared Edit/Set Dress editor, not the movement runtime.

The [placement equations](studio2d-data-model.md#placement-coordinates) supply one world pivot for drawing, picking and collision. Art transforms use world art pixels. Player motion and public geometry queries use cells.

Top-down collision resolves Block, Open/exits/decks, instance shapes and tile shapes in the model's order. The continuous solver checks the whole player body, including thin walls and narrow openings. Arch supports can block independently while the opening passes; the overhead art sorts at its base. A dual-route bridge cannot be inferred from that one sort coordinate and is unsupported.

Side view keeps exact cell occupancy at the instance's grid anchor. Free art transforms do not silently change that collision grid. The shared solver supports walking, jumping, platforms and ladders. The server checks reported path, speed, rise and the server-time travel budget; it does not invent a path around obstacles.

Movement delivery follows [the movement rules](studio2d-data-model.md#collision-resolution). `Movement.luau` (`Movement.budget`, `Movement.refill`, `Movement.spend`) maintains server-time travel credit independently of packet arrival spacing. `Runtime/World.luau` (`Server:report`) validates the report's generation and predecessor and charges each accepted path once. Actor announcements acknowledge movement and repeat a pending correction. `Client:correct` restores the authoritative body and replays bounded pending inputs through the same solver; exhausted history/catch-up/path limits block movement until a fresh snapshot. No full-world rollback or saved movement record is added.

`DrawList.luau` (`Draw.compile`, `Draw.build`, `Draw.pick`) implements the [tree comparator](studio2d-data-model.md#tree-and-depth-contract). Ground and Foreground follow tree order; top-down World interleaves art and actors by base. Together produces one draw unit. Stable ties and reverse-order picking keep overlapping instances individually selectable.

The renderer uses individual ImageLabels with crop, trim, pivot, rotation, scale and flips. It culls off-screen bounds and keeps a bounded pool. It draws pixel art on whole screen pixels: `Runtime/World.luau` (`playCamera`) picks the largest whole Play scale that shows the camera's rows and centres the player's rounded anchor, and `Runtime/Renderer.luau` (`Renderer.pixel`, `Renderer.span`) rounds every label edge from one snapped origin. The editor's canvas, overlays and Walk preview use the same functions at free zoom. Removed/unavailable art shows a placeholder; timed empties draw nothing. Playback clocks originate on the server and survive culling/late join. Chunk compositing is unsupported; adopting it requires measured equivalence and benefit.

## 7. Runtime and network lifecycle

Game setup installs the runtime under `ReplicatedStorage.Studio2D`, plus `ServerScriptService.Studio2DSession` and `StarterPlayer.StarterPlayerScripts.Studio2DClient`. It compares inventory, source, enabled boot scripts and capabilities against the package. It refuses to overwrite developer-owned or edited code.

Startup decodes and validates the full server project and preflights every map. Per-map derived caches are then created as used; this is not fully lazy server loading. Each player receives its current map, with immutable snapshot leases, per-visit epochs, bounded patch frames and revision/clock announcements. Gaps or missing final notifications recover through a snapshot. Remote actor interpolation is display state only. `Actors.luau` retains accepted-pose timing through report bursts and uses the bounded adaptive clock in [Remote playback](studio2d-data-model.md#remote-playback); `Runtime/World.luau` still draws local prediction immediately. Both reporting accumulators preserve their remainder without sending catch-up floods.

The server owns map assignment, interactions, state, exits and authoritative animation clocks. One interaction chooses one deterministic eligible target. Developer callbacks and state/map-entry notifications run only after successful actions. Public wrappers expose no mutable coordinator tables.

Failed initialization releases partially acquired resources. World shutdown releases remotes/connections and restores the previous `CharacterAutoLoads` value. Initial client failures reach the boot diagnostic; later snapshot failures appear in the view. Details are in the [delivery contract](studio2d-data-model.md#edits-from-play).

## 8. Set Dress and input

The plugin owns the same editor in Edit and Play. `PluginConnectionService` connects the two plugin contexts; `StudioTestService.EditModeActive` governs when Edit may commit. The Studio-only SetDress endpoint gives one author a journal, bounded Library browsing and selected-definition leases. Other test clients remain players.

Authoring history records semantic field preconditions and scoped deltas separately from gameplay state. A conflicting edit refuses the whole action; Undo of a prop move leaves a separate gameplay door state intact. Save and Lock freezes and transfers the complete journal. A received acknowledgement means the draft is in Edit plugin memory. Only a post-Stop transaction receipt means saved. Ordinary Stop changes no authored project bytes.

Only the playtest client's plugin copy turns Set Dress on and off: from the Studio2D toolbar button, Cmd/Ctrl+Shift+8 or a bindable Toggle Set Dress plugin action that this copy creates and releases (`Editor.luau` (`Editor:dressKey`, `Editor:toggleDress`), [Set Dress](studio2d-data-model.md#edits-from-play)).

Typing retains text editing shortcuts. Edit Undo uses Studio's history; Play uses scoped Dress history. Play and Walk read the player's keys through `PlayerInput.luau` (`PlayerInput.intent`), following [player input](studio2d-data-model.md#player-input).

## 9. Build and installation

The [development guide](../studio2d/DEVELOPMENT.md) lists build commands. The builder
packages production code as `.rbxm` and `.rbxmx` files. Installation backs up and
replaces the local plugin. Save and restart Studio to load it.
