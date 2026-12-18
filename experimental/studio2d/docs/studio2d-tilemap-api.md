# Studio2D gameplay API

Use these Luau APIs to add game logic. Records and behavior are defined in the
[data model](studio2d-data-model.md).

Game scripts use the installed public modules and live in the game's own [repository](studio2d-guide.md#game-repositories). They never require plugin modules or write the authored project. The implementation is `Runtime/API.luau`; the modules named `TileMap` and `World` at the package root are its public entry points.

```luau
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TileMap = require(ReplicatedStorage.Studio2D.TileMap)
local World = require(ReplicatedStorage.Studio2D.World)
```

## Units and lifetimes

- Map IDs, object IDs and script keys are stable identifiers, not display names.
- Instance positions and transforms use **world art pixels**, with the [world pivot convention](studio2d-data-model.md#placement-coordinates). `MoveTo(16, 32)` means pixels.
- Cells, player positions, player-body dimensions, geometry queries and side-view simulation use **cells**. Cell indices are zero-based; multiply by `cellSize` only at the boundary that needs pixels.
- Queries return immutable copies. `NewSideBody` / `StepSide` return detached simulation values for callers to advance.
- Gameplay mutations are server-only and affect the live game. They do not save the place or enter authored Undo. Use the editor/MCP for persistent authoring.
- A client can read only its current map and reachable Library definitions. A handle for an unavailable map refuses queries; reacquire the current map after travel.
- `map:Destroy()` closes that handle and its subscriptions, including its object handles. It does not destroy the running game. `world:Destroy()` shuts down the shared coordinator and invalidates all its handles.

## TileMap entry points

| Call | Context | Result |
| --- | --- | --- |
| `TileMap.Load(mapId)` | Server | Handle for an existing map; starts the runtime if needed |
| `TileMap.OpenReplica(mapId?)` | Client | Handle for the current map; a different requested map is refused |
| `TileMap.GetWorld()` | Server | Public World facade |
| `TileMap.Travel(player, mapId, spawnName?)` | Server | Travels a connected player; returns map ID |
| `TileMap.GetPlayerMap(player)` | Server | Current map ID or nil before assignment |
| `TileMap.GetPlayerPosition(player)` | Server | Immutable `{mapId, x, y, facing}` from the body the server last accepted, or nil before assignment. `x, y` are cells; multiply by `cellSize` to compare with an object's `GetPosition()` ([contract](studio2d-data-model.md#gameplay-and-command-details)) |
| `TileMap.GetInteractionTarget(player)` | Server | Immutable `{mapId, kind, id, key?, exitId?}` naming the target that one interact press would select now, or nil. Read-only: no action, once flag or callback runs ([contract](studio2d-data-model.md#gameplay-and-command-details)) |
| `TileMap.PlayerEnteredMap:Connect(callback)` | Server | Disconnectable subscription; callback `(player, mapId, spawnName)` after successful travel |
| `TileMap.version` | Either | Runtime version string |

Arrival uses the chosen spawn or map default, then finds a clear body-sized position. Missing maps/spawns and maps with no clear position fail. See [the movement and travel contract](studio2d-data-model.md#gameplay-and-command-details).

## Map queries

Every handle has `Id`.

| Method | Result |
| --- | --- |
| `GetSnapshot()` | Current map document; no mutable runtime state |
| `GetSize()` | `width, length, cellSize` |
| `GetRevision()` / `GetView()` | Revision / `top` or `side` |
| `GetProperties()` / `GetCamera()` / `GetMovementSettings()` | Map properties / resolved camera / resolved side-view movement defaults |
| `GetLayerTree()` | Flat tree dictionary |
| `GetLayer(layerId)` / `GetLayers(tag?)` | Layer metadata, including effective band/eye/lock; omits tile dictionaries. List is in bottom-to-top tree order |
| `GetLayerState(layerId)` | Effective visibility, lock, band and parent, or nil |
| `GetCell(layerId, u, v)` | Cell reference or nil; layer must exist |
| `GetCellStack(u, v)` | All layers in top-to-bottom order, each with its cell if present |
| `GetTile(id)` / `GetSlice(id)` / `GetCharacter(id)` | Reachable Library definition or nil |
| `GetSliceImage(sliceId)` | Immutable `{image, x, y, w, h}`: the image URI and art-pixel crop that draw a reachable slice, or nil for an unknown, removed or empty slice or an unbound page ([contract](studio2d-data-model.md#gameplay-and-command-details)) |
| `GetPlayer()` | Project Player record or nil for the diagnostic marker |
| `GetSpawns()` / `GetExits()` | Dictionaries from this map |
| `FindTiles(definitionId?, tag?)` | `{layerId, u, v, cell}` matches. With both filters, matches either; with neither, returns all painted cells |
| `GetObject(idOrKey)` | Stable object handle or nil |
| `GetObjects(tag?)` | Object handles sorted by ID, optionally filtered by tag |
| `GetDiagnostics()` | ID, revision, view, runtime session and whether this is a server handle |

Library lookup results follow the [model's definition records](studio2d-data-model.md#records). An instance's currently sampled animation frame is presentation; its stored state owns collision and natural sorting.

## Map actions and events

| Method | Contract |
| --- | --- |
| `Apply(operations)` | One server transaction on this map; returns its revision. Allowed operations: `setObjectTransform`, `setState`, `setInstance`, `setExit`, `paint`, `setCellCollision`. Supplied map IDs must match the handle |
| `ApplyCells(edits)` | `{{layerId, u, v, ref?}, ...}`; absent ref erases. Groups paint operations into one change; returns revision |
| `SetExitEnabled(exitId, enabled)` | Sets one existing exit's enabled flag |
| `Travel(player, spawnName?)` | Travels a player into this handle's map; returns its ID |
| `Changed:Connect(callback)` / `OnChanged(callback)` | Callback `(revision)` after map changes |
| `OnInteract(idOrKey, callback)` | Server callback `(player, objectHandle)` for the selected eligible interaction target |
| `OnStateChanged(idOrKey, callback)` | Server callback `(objectHandle, oldState, newState)` after a committed transition |
| `Destroy()` | Disconnects subscriptions owned by this handle; repeat calls are harmless |

Subscriptions return a connection with `Connected` and `Disconnect()`. Interaction chooses one deterministic nearest eligible target; one E press does not activate every nearby object. `TileMap.GetInteractionTarget(player)` names that target before the press. Built-in data actions execute before that object's script callbacks. Callback errors are reported without changing a completed transaction into failure. A no-op state assignment emits no state-change event.

## Geometry and side simulation

These methods query/simulate geometry; they do not move the networked player or an instance.

| Method | Units and behavior |
| --- | --- |
| `IsClear(x, y, radius?)` | Cells. Top-down uses the configured/default circle, or radius 0–2. Side view uses the configured side body and ignores radius |
| `CanMove(x, y, dx, dy, radius?)` | Top-down only; tests a complete straight movement for the body |
| `Move(x, y, dx, dy, radius?)` | Top-down only; returns the swept/slid `newX, newY` in cells |
| `NewSideBody(x?, y?)` | Side map only. Creates a detached body at finite cell coordinates, or at the default arrival when both are omitted |
| `StepSide(body, input, dt)` | Returns the next detached body. Input has `x`, `y`, `jump`; time is seconds. Uses this map's current collision/settings |

The [collision contract](studio2d-data-model.md#collision-resolution) defines precedence, body-sized openings, side occupancy and movement bounds. Under-arch passage is required; per-player traversal levels for simultaneous bridge routes are unsupported.

## Object handles

An object handle keeps its stable `Id`, resolved once from the ID or key. Renaming the display name or moving it does not change its binding.

| Method | Result or action |
| --- | --- |
| `Get()` / `GetInfo()` | Immutable current instance record |
| `GetPosition()` | World-pivot `x, y` in art pixels |
| `GetState()` / `GetProperties()` / `GetTags()` | Current state key / flat properties / query tags |
| `IsVisible()` | Effective tree eye and gameplay visibility |
| `SetState(name)` / `PlayState(name)` | Selects an existing state; the alias does not restart an unchanged state |
| `MoveTo(x, y)` | Absolute world pivot in art pixels |
| `SetTransform(fields)` | Any of `x, y, scale, rotation, flipX, flipY, zOffset`; angles in degrees, depth offset in art pixels |
| `SetVisible(boolean)` | Changes gameplay `hidden`; attached followers/colliders obey the model's hidden-ancestor rule |
| `SetCollision(choice?)` | Model CollisionChoice. Nil or inherit clears the instance override |
| `SetProperties(properties)` / `SetTags(tags)` | Replaces the corresponding dictionary/list; does not merge it |

Object mutations return the map revision. Shapes passed as state/instance overrides use pivot-local pixels. Eye/lock are authoring presentation/editing rules; gameplay visibility controls collision through `hidden`. Runtime state never overwrites the authored initial state.

## World facades

`World.start()` returns the same public server surface as `TileMap.GetWorld()`. `World.join()` returns a public client facade. Repeated calls share the running coordinator; facade values expose no project/cache internals.

| Server facade | Client facade |
| --- | --- |
| `GetMap(mapId)` | `GetMap()` for the current map |
| `GetMaps()` → sorted `{id,name,view}` rows | `GetMapId()` |
| `GetPlayerMap(player)` | `GetDiagnostics()` → map ID, session, loading/error |
| `GetPlayerPosition(player)` → as `TileMap.GetPlayerPosition` | `Destroy()` |
| `GetInteractionTarget(player)` → as `TileMap.GetInteractionTarget` | |
| `GetPlayers(mapId?)` → connected players sorted by user ID | |
| `Travel(player, mapId, spawnName?)` | |
| `PlayerEnteredMap:Connect(callback)` | |
| `Destroy()` | |

## Example: a stable door binding

Replace `map-your-id` and `door-key` with authored IDs/keys. The instance must already have `closed` and `open` states. Put this in a developer-owned server Script after Game setup.

```luau
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TileMap = require(ReplicatedStorage.Studio2D.TileMap)
local map = TileMap.Load("map-your-id")
local connection = map:OnInteract("door-key", function(player, door)
    if door:GetState() == "closed" then
        door:SetState("open")
    end
end)
```

For several changes that must succeed together, call `map:Apply` once with their typed operations. Several independent method calls are several live transactions. To move artwork by one cell, get `cellSize` from `GetSize()` and add it to `GetPosition()`; do not mix cell indices with pixel coordinates.

## Authoring is a different interface

Create maps, import Library art, change tree structure and save persistent edits through the plugin or [agent protocol](studio2d-agent-protocol.md). Developer scripts stay outside the plugin package and survive runtime setup/update. Ordinary Stop discards runtime-only changes; Set Dress saves only its accepted authoring journal.
