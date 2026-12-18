# Studio2D data model

This document defines Studio2D's records, units, ownership and behavior, and how
they map to Roblox. Start with the [Roblox summary](#roblox-datamodel-summary)
and [import/edit/Play lifecycle](#the-lifecycle-import-edit-play).

The [architecture](studio2d-tech-spec.md) describes supported features and the code.
This page is the authority for records, units, ownership and behavior.

## Design rules

Each fact has one saved home. Library definitions hold reusable art; maps reference
them. Rendering, collision caches and editor selections are derived from those records.

| Area | Definition | Cases covered |
| --- | --- | --- |
| Complete records | [Records](#records), [Stores](#stores-revisions-and-dependency-closure) | Exclusive variants; empty and removed art; removed clips; player-only dependency; sparse pages; bounded entries |
| Collision | [Collision resolution](#collision-resolution) | Two pillars and an open arch; inherited/default/off/override; hidden parent and attached collider |
| Coordinates/movement | [Placement coordinates](#placement-coordinates), [Collision resolution](#collision-resolution) | Trim/state/pivot anchors; flips/turns/scales; swept body through a doorway/thin wall |
| Import pixels | [Aseprite conversion boundary](#aseprite-conversion-boundary), [Alpha evidence](#alpha-evidence) | Trim example; hidden/empty frames; 64 × 3 repeat refusal; one-pixel occupancy; half-transparent mask |
| Identity/merge | [Identity](#identity), [The merge](#the-merge) | Bidirectional one-to-one matching; qualified names; equal-to-base override; seen-unset vs no history |
| Transactions | [Project transactions](#project-transactions), [Requested bulk edits](#requested-bulk-edits) | Camera preservation; failed/stale two-map commit; binding+geometry activation; one Undo |
| Tree/depth | [Tree and depth contract](#tree-and-depth-contract) | One root World; flat bounded nodes; deterministic ties; reparenting and invalid-parent refusal |
| Play authoring | [Edits from Play](#edits-from-play) | Dress Undo leaves gameplay alone; single author; baseline conflicts; two-map save/Stop/retry |
| Rendering | [Drawing](#drawing) | Contiguous draw groups; animation/opacity/parallax; 1024-pixel and memory limits; fallback; whole-pixel edges at every camera position |
| Persistence | [Persistence](#persistence) | Format round-trips and recovery; unsupported-format refusal; multiplayer and save/reopen |

## Roblox DataModel summary

[The lifecycle](#the-lifecycle-import-edit-play) follows the data through import,
editing and Play. The [architecture](studio2d-tech-spec.md#3-authoritative-state-and-storage)
lists the Roblox instances used for storage.

1. **Storage.** The saved project is JSON in StringValues, in bounded chunks, under `ServerStorage.Studio2DProject`. The store has no Instance for each tile. Undo is ChangeHistoryService. Studio2D puts nothing in `Workspace`, and from `Workspace` it calls only `GetServerTimeNow`.
2. **Images.** Each page is one image asset, or one for each part of a large page, uploaded by the locally loaded plugin or with Asset Manager and bound by ID ([Images](#images)). Tiles, slices and frames are crops of their page. Asset fetching reports delivery, never moderation status.
3. **Scripts.** Game setup copies the runtime into `ReplicatedStorage.Studio2D`, the `Studio2DSession` script into `ServerScriptService`, and the `Studio2DClient` script into `StarterPlayer.StarterPlayerScripts` ([Runtime copy](#runtime-copy)). A game's own scripts call the TileMap API.
4. **Play.** The server decodes and validates the complete project before accepting players. It retains the project in server memory; collision and snapshot caches are built per map as needed, after detached startup preflight. Each client gets only its current map, in pages, through the remotes in `ReplicatedStorage.Studio2D.Transport`. `ServerStorage` does not replicate, so no client holds the whole project.
5. **Drawing and collision.** The client draws `ImageLabel` crops in `PlayerGui.Studio2DMap`. They are views, and they carry no identity. Collision is Luau math that follows the map's view ([Two views](#two-views-top-down-and-side-view)). Studio2D uses no `BasePart`, physics, `Humanoid`, `Touched`, pathfinding or Workspace streaming, and the `Studio2DSession` script turns off `Players.CharacterAutoLoads`.
6. **Prior art.** Aseprite, Photoshop, Godot, Unity, Tiled and LDtk shape the import and the editor ([Appendix](#appendix-prior-art)). No file, format or code from them loads at Play.
7. **Play and Edit.** Play changes only its own copy of the place. The one path from Play back to the saved map is Set Dress Save and Lock, in Studio only ([Edits from Play](#edits-from-play)).

## Glossary

One word names one idea in this map, in the [editor guide](studio2d-guide.md), in command messages and in the UI. A second word for an idea defined here is removed, not kept as a synonym: an entry in Layers is a layer, and a row is only a row of cells, pixels or a table.

- **Band.** One of the three depth ranges of a top-down map. **Ground**, which this map also calls the floor, draws under players. **World** sorts with players by their feet. **Foreground** draws over players.
- **Base.** The rows of an instance's art that it stands on. The base decides where the instance sorts and, by default, what it blocks.
- **Base value.** The value that the file gave a fact at the last import. The merge compares with it ([The merge](#the-merge)).
- **Cell.** One square of a map's grid, at column `u` and row `v` ([Units](#units)).
- **Character sprite.** A Library record of named clips, each with frames for each facing.
- **Clip.** A list of frames, each a slice or a tile with a duration, and a loop mode. Aseprite calls it a tag.
- **Collider.** A Block or Open shape in `map.collision`: a rectangle, a circle or a turned rectangle. Only top-down maps have colliders.
- **Deck.** A tile or a slice with the `deck` property. Players walk on it, and it opens the cells under it.
- **DataModel.** Roblox's tree of Instances in a place. It is not the project model.
- **Follower.** An instance that nests under another instance in the tree and moves with it.
- **Import record.** The record that connects a picked source to the Library, in `Studio2DProject.Imports`. A JSON export and its PNGs/collision image form a source set; [Identity](#identity) defines its acquisition and fingerprint contract.
- **Instance.** A placed copy of Library art, with its own ID, position and states, stored in `tileObjects`. The TileMap API calls it an object. A **placed character** is an instance whose states play clips of a character sprite.
- **Layer.** One entry in the editor's Layers panel, in Photoshop's sense: a tile layer, an instance, a folder, a collider or a reference image. Each layer is one node of `map.tree`. A tile layer is the one kind that holds cells.
- **Library.** The tier of definitions that every map shares ([The model](#the-model)).
- **Library source.** A saved pattern of cells that you paint, as Godot's `TileMapPattern` is. Its only home is `library.sources`.
- **Map.** One document: its settings, one tree, tile layers, instances, colliders and play data.
- **World.** The one root folder that owns World sorting. Side-view instances and players draw at this folder.
- **Page.** One PNG image and its grid, bound to one image asset or to one for each part. Code and storage call it a sheet or a tileset (`sheetId`, `Tilesets.<sheetId>`), Aseprite calls it a sprite sheet, and an atlas page is the same thing.
- **Part.** One of the images that a page too large for one image binds as ([Images](#images)).
- **Playback.** When a clip of a tile or a slice plays: always; `near`, once each time a player's feet come within one cell; or `hold`, forward while a player is near and back when none is.
- **Project model.** The records that Studio2D saves for one place: the Library and the maps. This map's title calls it the data model. It is not Roblox's DataModel.
- **Reader.** Code that turns a source file into proposed Library records.
- **Set Dress.** The editor for the live map during Play, in Studio only. The Studio2D toolbar button, Cmd/Ctrl+Shift+8 and the Toggle Set Dress plugin action turn it on and off ([Edits from Play](#edits-from-play)).
- **Slice.** A named rectangle of a page, with a pivot, an optional 9-slice center, collision data and properties. The word is Aseprite's; its keyframed source annotation needs conversion into page crops.
- **Tags.** Labels that queries find. Aseprite's tag is a clip.
- **Tile.** One grid cell of a page and its facts. Its ID is `<sheetId>.<col>.<row>`.
- **Tile layer.** A layer of cells, each of which points at a tile.
- **Unset.** A fact that nobody set, so its record has no value for it.
- **Walk exit.** An exit that a player takes by walking into its area. It is enabled while its `enabled` flag is on, and unlocked while the instance state that it requires holds.
- **World group.** The one folder of the tree that sets the bands: layers above it are Foreground, layers below it are Ground, and layers inside it are World.

## Units

- **Art pixel.** One pixel of a page image, and the unit of every length that Studio2D stores in pixels. Generated art arrives scaled so that one art pixel is one pixel of the image. The [art prompts](studio2d-art-prompts.md) call a pixel of a generated image an image pixel.
- **Cell.** One square of a map's grid. A map's cell size is the width of one cell in art pixels, from 1 to 1024. Positions `u` and `v`, map sizes, spawns, exits, speeds in cells a second, and player bodies are in cells: the current/default top-down radius is 0.17 cell, and the side-view body is 0.6 by 0.9 cells. [Records](#records) validates the configurable player body.
- **Origins.** A length in art pixels counts from one of four origins:
  - page pixels, from the page's top-left: a slice's `pixels.rect` and a page's grid;
  - owner pixels, from the logical top-left of art: pivot, center, sort origin and Library collision geometry;
  - pivot pixels, from an instance's registration point: state/instance override geometry ([Placement coordinates](#placement-coordinates));
  - world pixels, from the map's top-left: colliders, and the pivot that `setObjectTransform` takes.
- **Transform.** [Placement coordinates](#placement-coordinates) defines the target world pivot, cell decomposition and transform order. Scale is uniform; zOffset changes sort depth only.
- **Pixel-reader squares.** The pixel reader's size rules count squares of 16 art pixels, as `sources.py` (`CELL`) does, whatever a map's cell size. One square under 35 percent coverage is decor, and a prop over 256 squares is ground.
- **Chunks.** A map stores cells and instances in chunks of 16 × 16 cells. So a merged chunk image is 16c × 16c art pixels at a cell size of c, and at 4 bytes a pixel it takes 1,024c² bytes: 256 KiB at 16-pixel cells.
- **Time.** A frame's duration is whole milliseconds, from 1 to 60,000 (`Model.luau` (`frames`)).

## The model

Studio2D saves one project model, in two tiers:

- **Library (definitions).** Pages, tiles, slices, Library sources, terrain sets, character sprites and the player record. Typed character definitions are unsupported; use tags and flat properties. A clip lives inside the tile, slice or character sprite that plays it. The Library uses Aseprite's words, and it is stored the way Godot stores a TileSet: the facts sit on each tile and slice, and every map shares them.
- **Maps (placements).** Each map has one tree, `map.tree`, of folders, tile layers, instances and colliders. Each node holds a qualified identity, and each record stays in its own store: tile layers in `map.layers`, instances in `tileObjects`, colliders in `map.collision` and references in `map.referenceImages`. You compose a map as you compose a Photoshop document. Each state shows a slice or plays a character clip ([rule 5](#the-rules)).

An import runs in memory only. Each reader returns **proposed Library records**, and each fact carries the reader that gave it. The **import record** connects a source file to the Library. It keeps the file's name, a fingerprint of its bytes, the import settings, one entry for each page that the file gives, a map from names in the file to Library IDs, and the base value of each fact.

**Names in this map.** The [project envelope](#project-envelope) is authoritative. A map document holds `map` and `tileObjects`; the Library is reached through the project context. No map saves a second Library.

## The lifecycle: import, edit, play

A solid arrow is data that flows. The dotted arrow is the one path from Play back to Edit.

```mermaid
flowchart LR
  subgraph diskStage [Disk outside Roblox]
    files["Source files: PNG, ZIP, kit.json, Aseprite JSON"]
  end
  subgraph assetStage [Roblox asset service]
    assets["Image assets: one for each page or part, moderated"]
  end
  subgraph editStage [Edit DataModel]
    review["Plugin memory: readers and Import review"]
    editor["Editor and agents: Controller:execute"]
    store["ServerStorage.Studio2DProject: JSON"]
  end
  subgraph playStage [Play DataModels on server and clients]
    server["Server: live maps in Luau tables"]
    client["Client: ImageLabels in PlayerGui.Studio2DMap"]
  end
  files -->|"picked, and picked again to reimport"| review
  review -->|"reviewed exact-pixel upload, or existing image IDs"| assets
  review -->|"Library and import records, never a map"| store
  editor -->|"maps and Library facts"| store
  store -->|"copied at Play"| server
  server -->|"Transport: this client's map only"| client
  assets -->|"crops by asset ID"| client
  server -.->|"Set Dress Save and Lock over PluginConnectionService, Studio only"| editor
```

| Stage | Runs in | Writes | Roblox features it uses | Not used |
| --- | --- | --- | --- | --- |
| Import | Plugin memory, in the Edit DataModel | Library records and import records, never a map | Locally loaded plugin upload or existing IDs. Each page or part is an `rbxassetid://` image ([Images](#images)) | The place never stores the source file, and nothing watches the disk. A reimport picks the file again |
| Edit | The Edit DataModel | Maps, and Library facts that a person sets. Edits go through `Controller:execute`, from the editor or from an agent | StringValues under `ServerStorage.Studio2DProject`. One ChangeHistoryService recording for each gesture. Agents send the same commands through `Studio2DAuthoring` | No Instance for each tile, and nothing in `Workspace`. Identity is a string ID in the JSON, never an Instance reference |
| Play | A copy of the place: one server DataModel, and one client DataModel for each player. Studio deletes the copy at Stop | The live map, in server memory. The server owns instance state, doors and travel. At Stop the saved maps are unchanged ([Set Dress](studio2d-guide.md#set-dress-and-saving)), except through Set Dress Save and Lock ([Edits from Play](#edits-from-play)) | `Transport.Request`, a RemoteFunction, sends a client its current map in pages. `Transport.Changed` sends patches, and `Transport.World` carries position reports, interaction and travel. Both are RemoteEvents. `ImageLabel`s in `PlayerGui.Studio2DMap` | `BasePart`, `Model`, `Humanoid`, physics, `Touched`, pathfinding and Workspace streaming ([storage](studio2d-tech-spec.md#3-authoritative-state-and-storage)). Roblox avatars: `Studio2DSession` turns off `CharacterAutoLoads` |

A published game runs the Play row with no plugin. Game scripts change instances on the server through the [TileMap API](studio2d-tilemap-api.md), by instance ID. They do not edit the `ImageLabel`s.

## Two views: top-down and side view

Each map is top-down or side view (`map.view`), and no part of a map has a view of its own. `createMap`, the New map dialog and the first prompt set the view, and Map properties can change it. A player changes view only through an exit to a map of the other view, and on arrival takes that map's movement, camera and collision. Godot's Floating and Grounded `CharacterBody2D.motion_mode` values are movement analogies, not equivalents of a Studio2D map's view or renderer.

The two views store the same fields and read them by different rules. This table is the one home of the side-view rules. A rule in this map that names no view applies to both.

| Fact | Top-down map | Side-view map |
| --- | --- | --- |
| `v` | Ground depth, which sets draw order | Height. It grows downward and sets no order |
| Player point | The feet, for movement and for exits | The feet for movement, and the middle of the body for exits (`Runtime/World.luau` (`Server:exits`)) |
| Spawn arrival | The feet at the center of the cell | The feet at the middle of the cell's bottom edge, and then the player falls |
| Movement | `Movement.luau` (`Movement.top`), 4 cells a second on every map | `Movement.luau` (`Movement.side`): walk, jump, fall, platforms and ladders, with the map's `map.movement` settings |
| The player's clips and body | Idle and walk, in each facing. The body has a radius of 0.17 cell | Idle, walk, jump, fall and climb, facing left or right. The body is 0.6 by 0.9 cells |
| Collision | Shapes in art pixels, in the order of [rule 7](#the-rules) | Cell kinds: solid, platform and ladder. No colliders, no decks and no bake |
| Free placement | The art and its collision move together | The art moves, and the instance blocks the cells at its `u` and `v` |
| An instance whose collision nobody set | Blocks its base | Blocks every cell of its art that has opaque pixels |
| Painted collision | Up to 4 rectangles for a tile; up to 4 rectangle/circle primitives for a slice | Each cell that the shapes overlap is solid. This errs toward solid, as a Block collider does on a top-down map, so one pixel of paint makes its whole cell solid |
| Depth | Three bands, and every instance sorts at its base ([rule 11](#the-rules)) | Layers draw in tree order, and players and instances draw at the World group in a fixed order ([rule 11](#the-rules)) |
| Bridges | A deck opens the cells under it. Simultaneous routes on and under one bridge need traversal levels and are unsupported | Platform tiles: players stand on them from above and pass under them |
| Parallax | Applies in Play | Applies in Play |
| Collision tool in Set Dress | Selects, moves and sizes shapes | Shows and edits cell collision kinds |
| Terrain height | Unsupported | Unsupported |

## Concept map

The Roblox column says where Edit stores a fact, or how Play draws it. The lifecycle table says which Instances exist at each stage, and [the appendix](#prior-art-concept-map) maps each concept to Aseprite, Photoshop and Godot.

| Concept | Studio2D record | Roblox |
| --- | --- | --- |
| Project | `Studio2DProject`: format; `Project` holds revision, start map and camera; `Player` is a separate project record ([Stores](#stores-revisions-and-dependency-closure)) | `ServerStorage.Studio2DProject` Folder |
| Import record | `Imports.<importId>` ([Records](#records)) | Format 2 is a folder of paged JSON entries |
| Page | `Tilesets.<sheetId>`: grid (cell size, margin, spacing), bound image, parts | Image asset `rbxassetid://`, one for each part |
| Tile | Tile definition `<sheetId>.<col>.<row>`: kind, collision kind, shapes, sort origin, alpha, playback, clip, tags, properties | A crop: `ImageRectOffset`, `ImageRectSize` |
| Slice | A slice record, keyed by its slice ID ([Records](#records)) | One `ImageLabel` crop. Logical trim/pivot offsets. 9-slice metadata is retained; no 9-slice editing or rendering UI is implemented |
| Library source | `library.sources[id]`: dimensions and cell references | Painted cells |
| Clip | Inside the record that plays it: a tile's `clip`, a slice's `clip`, or a character sprite's clips | A crop swapped on a shared clock |
| Character sprite | A name, a pivot at the feet, and clips by name and facing | One `ImageLabel` crop, swapped on a clock |
| Terrain set | `terrainSets`: 47-tile blob, 16-tile edge | Plain cells. The brush picks tiles as you paint |
| Map | Map document, `Maps.<mapId>` | Folder `Maps.<mapId>` in Edit. During Play, `PlayerGui.Studio2DMap` is its view |
| Map settings | `map.view`, `map.movement`, `map.camera`. `map.movement` applies only to side view | Map header JSON |
| Platform and ladder | Tile collision kind `platform` or `ladder`, read only on side-view maps | None: Luau math in `Movement.luau` |
| Tree | `map.tree`: folder, tile layer, instance, collider and reference nodes, stored flat ([Tree contract](#tree-and-depth-contract)) | StringValues, one wire entry for each node |
| Folder | A tree folder: name, visible, locked, collapsed, render together. One folder is the World group | None. Its flags pass down |
| Tile layer | `map.layers[id]` and its tree node, with `parallax`. Cell `u:v` has a tile, rotation, flipX and flipY | One `ImageLabel` for each visible cell; the draw list rejects off-screen bounds |
| Instance | `tileObjects[id]` ([Records](#records)) | One `ImageLabel` for a slice/clip frame. A turned label turns about its own centre, which the renderer places from the pivot ([Drawing](#drawing)) |
| Follower | An instance node under another instance node | Same as its instance |
| State | An instance's `states[name]`: slice or character clip, with collision policy | Authored initial state; live state owned by the server, sent to clients |
| Facing | Character clip `facings[name]`, and `facing` on a character instance | The facing's crop |
| Opacity and tint | Tile layer `opacity`. Folder and instance opacity are unsupported | `ImageTransparency`, `ImageColor3` |
| Lock | `locked` on any node. `lockMove` on an instance | — |
| Spawn | `map.spawns[name]` and `map.defaultSpawn` | Map header JSON |
| Player | The player record: the character sprite, the clip for each movement state on each view, and the body on each view | An actor's `ImageLabel` in `PlayerGui.Studio2DMap`. Roblox characters are off (`CharacterAutoLoads`) |
| Player input | Not saved. One table of the player's actions and their keys, and one held-key rule, that Play and the Walk preview share ([Player input](#player-input)) | Play: `UserInputService` key events. Walk preview: key events on the editor window's GUI objects |
| Exit | `map.exits[id]` | Map header JSON. The server decides travel |
| Behavior binding | `map.bindings`: an instance ID and allowlisted actions | Map header JSON. The server runs the actions |
| Collider | `map.collision[id]`: Block or Open, a rectangle, a circle or a turned rectangle, on a top-down map | `Maps.<mapId>.Colliders`, apart from the header, one wire entry each |
| Collision | The order of [rule 7](#the-rules) | None: Luau math |
| Blend modes, masks, effects | Flattened before export; diagnostics only for features the input exposes | Flattened image pixels |
| Properties | Flat `properties`: text, number, boolean | JSON, read through the TileMap API |
| Tags | `tags`, labels that queries find: up to 16 on an instance or a layer, and up to 32 on a tile ([gameplay API](studio2d-tilemap-api.md)) | JSON, not CollectionService tags ([storage](studio2d-tech-spec.md#3-authoritative-state-and-storage)). `map:GetObjects(tag)` finds instances |
| Character type | No typed character definition is implemented; use tags and flat `properties` | JSON that game scripts read through the TileMap API |
| Reference image | An editor-only tree node | Not drawn in Play |
| Elevation | Unsupported | No authored store |
| Edit and Undo | One typed operation list for each gesture, through `Controller:execute` | One ChangeHistoryService recording |
| Edit during Play | Set Dress operations on the live map ([Edits from Play](#edits-from-play)) | `SetDress` RemoteFunction (Studio only), `PluginConnectionService` |

## The rules

Each rule states the design, then why it wins.

1. **Save one model, in two tiers. No fact has a second saved copy.** The Library holds definitions, and the maps hold placements.
   - A saved one-to-one copy of each Aseprite file would keep everything in the file, but it would store each fact twice, and a sync step would have to choose a winner on every edit.
   - A plugin can store data only in the place, so the copy would also travel in every save and backup.
   - The source file stays the full copy. You pick its source set again to reimport.
   - An import record's base value is not a second copy. It records what the file said, which is a different fact.
2. **Every reader returns proposed Library records, and they live only while an import runs.** Each fact carries the reader that gave it. [The bridge](#the-bridge-import-and-reimport) lists the readers.
   - Only the Library has a field for every Library fact. Aseprite has no terrain set and no sort origin, so a model shaped like an Aseprite document had nowhere to put Tiled's terrain.
   - The merge compares qualified Library fact keys, such as `["slice","slc-tree-oak","pivot"]`.
   - So readers return Library records, and Aseprite's words stay. A new format needs only a new reader. The `studio2d.kit.v1` and Aseprite JSON readers use that same boundary.
3. **Pixels come from the source file, and a fact has three sources. A reimport merges three versions of each fact.** Studio never edits pixels. Pixels come from Aseprite or from any PNG.
   - In rising order of weight, a fact comes from the pixel reader's guess, then from the file's hints and painted collision, then from a person in Studio. [The merge](#the-merge) gives the rules.
   - A fact that nobody set is unset, and its record has no value for it. A value that a person chooses is stored, even when it is the default, such as collision `none`. Code that needs a value uses the default for an unset fact, and the merge compares stored values.
   - Explicit `none` and explicit unset must survive reimport. The separate override-intent record preserves that choice even when its value equals the previous source base.
   - "A person always wins" would make Aseprite a second-class author: after one fix in Studio, a later pivot edit in Aseprite would be ignored, and nothing would say so.
   - "The last import wins", Godot's rule for imported resources, would undo fixes made in Studio.
   - The merge stores one source base per fact and a separate override-intent marker only where Studio pins a value ([The merge](#the-merge)).
4. **IDs stay fixed, and fingerprints detect change.**
   - A page keeps the ID from its first import, whatever its form. A new page gets `sheet-` and a GUID.
   - Import makes a slice ID once, at the slice's first import, and never changes it. The ID is unique across the project: `slc-` and the slice's name, with `-2`, `-3` and so on when the ID is taken. A slice record names its page, so a state names only the slice ID.
   - A grid tile keeps its ID by column and row, an Aseprite tile by tileset and tile index, and a slice or a tag by its name.
   - [Identity](#identity) uses bidirectional one-to-one overlap matching. Ambiguous splits/merges create new IDs and preserve old records as tombstones; no silent identity transfer.
   - A slice or a tag that the file no longer has stays in the Library, marked removed, and a rename in the file is a removed slice and a new one ([Deletes and renames](#deletes-and-renames)).
   - The SHA-256 of the bytes is a fingerprint only.

   This is Godot's split between a UID and an MD5. It is needed because Aseprite can pack a sheet differently on each export. Unity's "Smart" re-slice is prior art; [Identity](#identity) defines Studio2D's split/merge policy.
5. **A state shows one slice or plays a character clip.** A change to a Library slice reaches every placed copy, as with a Photoshop smart object or a Godot scene instance. A state change swaps the art; a placed character's states play clips of its character sprite. A nonrectangular composition is a Library tile pattern or a folder of independent instances. States have exclusive slice/character variants; there is no legacy cell-state representation.
6. **Keep one hierarchy: `map.tree`.**
   - The tree holds folders, tile layers, instances, colliders and reference images. Each node holds an ID, and each record stays in its own store. One folder is the World group, which sets the bands (rule 11).
   - A follower nests under the instance that it follows, and an instance's collider nests under that instance, so `parentId` goes.
   - Eye and lock pass down the tree. Folder/instance opacity is unsupported. Together is retained with either a derived lowest base or explicit fixed anchor; its valid placement and internal order are in [Tree and depth](#tree-and-depth-contract).
   - Positions are stored in world space, as `u`, `v`, `dx` and `dy`, so cell readers and chunked storage keep working. The cost is that moving an instance rewrites the position of each of its followers, and each follower is its own patch on the wire. This map accepts that cost for the cell readers.
   - On a side-view map `v` is height, not depth ([Two views](#two-views-top-down-and-side-view)).
   - Storage and the wire keep one entry for each node. The map header reaches players as one wire entry of at most 32 KiB, and stamps and colliders already outgrew it, so a tree of every instance and collider would outgrow it too.

   One tree matches Godot's scene tree and Aseprite's layer tree. A second parent pointer would separate what moves together from what hides together.
7. **Collision follows one order. On a top-down map it is shapes in art pixels, worked out from facts on every edit, and never baked.** The first step that covers a point decides it:

   | Step | What covers the point | Result |
   | --- | --- | --- |
   | 1 | A Block collider | Blocked. Nothing opens it |
   | 2 | An Open collider, an enabled and unlocked walk exit, or a deck | Open, whatever steps 3 and 4 say |
   | 3 | A shown instance whose collision is on: its resolved shape union | Blocked |
   | 4 | A tile's shapes, or its whole cell when it has no shapes and its collision kind is solid | Blocked |

   - An instance's collision is on while its state blocks. Its override can turn collision on or off whatever the state says, and it can give the instance its own shape, as `Library.luau` (`Library.collision`) does. [Collision resolution](#collision-resolution) defines Library → state → instance inheritance.
   - "Shown" here excludes an object's gameplay `hidden` flag. The eye and locks do not change collision. Gameplay-hidden instance ancestors suppress attached colliders and followers; state blocking alone does not disable independent attached colliders.
   - A slice's hit shape comes by [reader order](#reader-order): a person, else a `<name>.hit` slice, else a painted `collision` layer or a second PNG, else the base that the pixel reader proposes.
   - Step 2 beats instances because a house's doorway must stay open through the house's base. An enabled walk exit or an Open collider holds it open.
   - Godot makes tile collision from `TileData`, and a baked copy goes stale when you paint.
   - A side-view map applies the same order to cells, and it has no colliders and no decks. Side-view maps use cell kinds, solid, platform and ladder, because side-view movement and its server check read cells only. [Two views](#two-views-top-down-and-side-view) gives their rules.
8. **Every authored edit uses the command and commit path.** Map edits from editor tools and MCP send typed `Commands` operations through `Controller:execute`, one Undo step for each authored gesture. Project commands use the shared commit boundary described below. Selection and other session-only changes are not authored edits.
   - A map operation transforms one map document. Project commands also create maps, change the start map or game camera, and activate reviewed imports. `Transactions.luau` (`Transactions:prepare`, `Transactions:commit`) validates the complete affected set and `Storage.luau` (`Storage:commit`) writes it under native history, preserving unrelated project fields. Import drafts remain in plugin memory until activation.
   - Library edits stay operations, and they run with no map open.
   - During Play, Set Dress sends its operations to the live map, and Save and Lock applies them to the saved map through `Controller:execute` after Stop ([Edits from Play](#edits-from-play)).
   - The editor UI lives only in the plugin, and the runtime only applies operations to the live map. Edit and Set Dress share the permitted map operations; import/Library/lifecycle actions remain Edit-only. A panel-only change needs no runtime install.
9. **Roblox draws a crop, a tint, a transparency, a rotation, a scale and a flip, and nothing else.**
   - Blend modes, masks, effects and adjustments are flattened in the art tool before export. Import review names unsupported features only when the selected source exposes them. A flattened PNG or JSON export cannot reveal every layer/effect that produced its pixels.
   - Opacity multiplies on each image, so overlapping art in a half-faded folder shows through itself. A `CanvasGroup` fades a group as one picture, but it costs texture memory.
   - A slice/clip frame uses one `ImageLabel`. Eligible flat, still art may be merged once visual equivalence and a Mac comparison proves the gain ([Drawing](#drawing)).
10. **Game rules stay out of the plugin.** Games read facts through the TileMap API and typed properties. A gap that a game finds becomes a generic API feature.
11. **On a top-down map, depth has three bands, and every instance sorts at its base.**
    - A layer's band comes from its place in `map.tree`, as in Photoshop's layer order. Layers above the World group are the Foreground band and always draw over players. Layers below it are the Ground band and always draw under players. Inside it, players, instances and tile layers sort by their feet, and tree order only breaks ties.
    - A tile layer's draw order and a folder's behind-or-front sort go, because each is a second home for a layer's band.
    - An instance sorts at the bottom of its base, which works like a player's feet, as `Library.luau` (`Library.sortY`) does. A shape with more than one base, such as an L-shaped house or a diagonal fence, is split into pieces with one base each.
    - Art painted as squares needs three more rules, because each square would otherwise sort at its own bottom edge, and the top of a wall would then sort as if it stood farther back: a tile's sort origin, a render-together folder, and a way through a wall that makes the wall above the way sort like the top of an arch. Instances with one base each leave these rules only for walls that are painted as tiles.
    - An arch placed as one instance needs none of them. It sorts at its base, so its top covers a player whose feet are north of that base.
    - Bridges come in three kinds:
      1. A bridge that players only walk on is floor: a deck. Its front railing is an instance of its own, with its base at the bridge's south edge. A player on the deck then walks behind the front railing and in front of the back railing. The same split works for a fence that players walk behind.
      2. A bridge that players only walk under is one instance sorted at its base. It blocks only where its supports are painted as collision.
      3. A bridge that players walk both on and under needs the level that each player is on, switched at the bridge's ends. Sorting by base cannot decide this, because a player on the deck and a player under it can have their feet at the same height on the screen, and every screen draws both. With levels, one draw order works for everyone: the ground, players below, the deck and back railing, players on top, then the front railing. The level also decides collision. Traversal levels are unsupported.
    - The [tree comparator](#tree-and-depth-contract) assigns dense ranks to the full visible draw list, so equal-depth instance count is not limited to 32 slots. The separate authoring rule keeps the 32-layer authoring limit.
    - On a side-view map, nothing sorts at its base. Layers draw in tree order, and players and instances draw at the World group: instances in ID order, then the other players, then the local player.

## Records

These types, validation, storage and behavior rules define the supported format family. Verify the installed runtime’s advertised capabilities before activation. Unsupported containers fail before their children are read. Fields outside each variant are rejected; absent optional authored facts mean unset. A computed default is never written merely by reading a record.

```luau
export type Point = { x: number, y: number }
export type Size = { w: number, h: number }
export type Rect = { x: number, y: number, w: number, h: number }
export type Kind = "prop" | "decor" | "wall" | "ground"
export type CollisionKind = "none" | "solid" | "platform" | "ladder"
export type Playback = "always" | "near" | "hold"
export type Loop = "loop" | "once" | "pingpong"
export type Properties = { [string]: string | number | boolean }
export type Json = boolean | number | string | { Json } | { [string]: Json }
export type Presence = { present: false } | { present: true, value: Json }

-- offset is the centre. Library shapes use logical owner pixels;
-- state/instance overrides use pivot pixels; map colliders use world pixels.
export type Shape =
    { shape: "rect", offset: Point, size: Size, rotation: number? }
    | { shape: "circle", offset: Point, radius: number }
export type CollisionChoice =
    { mode: "inherit" }
    | { mode: "off" }
    | { mode: "on", shapes: { Shape }?, kind: CollisionKind? }

-- size is the untrimmed logical canvas; trim is the crop's top-left in it.
-- Empty is a timed blank, not missing artwork. rect is inside one bound part.
export type Pixels =
    { kind: "crop", page: string, rect: Rect, size: Size, trim: Point }
    | { kind: "empty", size: Size }
export type Frame = { slice: string, ms: number }
export type Clip = { frames: { Frame }, loop: Loop, removed: true? }
export type CharacterClip = { facings: { [string]: { Frame } }, loop: Loop, removed: true? }
export type Alpha = { fingerprint: string, any: boolean, full: boolean }
export type Slice = {
    name: string,
    pixels: Pixels,
    pivot: Point?, -- default bottom centre of logical size
    sortOrigin: Point?, -- default pivot; art and sorting are separate facts
    center: Rect?, -- retained 9-slice metadata; no editor/rendering support
    kind: Kind?, -- default prop
    collision: CollisionKind?,
    hit: { Shape }?,
    alpha: Alpha?, -- descriptor for exact occupancy blocks, not a majority mask
    clip: Clip?,
    playback: Playback?, -- default always
    tags: { string }?,
    properties: Properties?,
    removed: true?,
}
export type CharacterSprite = {
    name: string,
    size: Size,
    pivot: Point,
    clips: { [string]: CharacterClip },
    collision: CollisionKind?, -- default solid for a placed character
    hit: { Shape }?,
    tags: { string }?,
    properties: Properties?,
    removed: true?,
}
export type Player = {
    sprite: string,
    clips: { top: { [string]: string }, side: { [string]: string } },
    body: { top: { radius: number }, side: { w: number, h: number } },
}

-- Cells reference sparse Library tiles; terrain membership is optional.
export type CellRef = {
    definitionId: string, rotation: number?, flipX: boolean?, flipY: boolean?,
    terrainId: string?, collision: CollisionKind?, -- side-view placement override
}
export type Art =
    { kind: "slice", slice: string }
    | { kind: "character", sprite: string, clip: string }
export type State = { art: Art, collision: CollisionChoice? }
export type Instance = {
    id: string, key: string, name: string,
    u: number, v: number, dx: number?, dy: number?,
    rotation: number?, scale: number?, flipX: true?, flipY: true?, zOffset: number?,
    lockMove: true?, hidden: true?, facing: string?,
    state: string, states: { [string]: State }, collision: CollisionChoice?,
    tags: { string }?, properties: Properties?,
}
export type Collider = {
    id: string, name: string?, kind: "block" | "open", geometry: Shape,
    enabled: boolean?, -- default true; independent of state blocking
}
export type ReferenceImage = {
    id: string, slice: string, x: number, y: number, -- world pivot in art pixels
    scale: number?, rotation: number?, opacity: number?,
}

-- map.tree is a dictionary. Key = kind .. "/" .. id; parent uses that key.
-- Entries never contain children or descendants. Flags have one home here.
export type Node = {
    kind: "folder" | "layer" | "object" | "collider" | "reference",
    id: string, parent: string?, order: number,
    visible: boolean?, locked: boolean?,
    name: string?, collapsed: boolean?, world: true?, -- folder only
    together: { anchorV: number? }?, -- folder only; absent means individual sorting
}

-- Imports/<id> is a folder; large dictionaries below are paged, not one JSON value.
-- Fact keys and source keys are canonical JSON arrays described under Identity.
export type ImportRecord = {
    format: number, -- 2
    fileName: string, fingerprint: string, profile: string,
    settings: { [string]: Json },
    members: { [string]: { fingerprint: string, role: string, bytes: number } },
    pages: { [string]: string }, -- qualified source key -> page ID
    names: { [string]: string }, -- qualified source key -> record/clip fact key
    base: { [string]: Presence }, -- includes a seen-but-unset value
    readers: { [string]: string }, -- winning reader per base fact, absent if unset
}
```

### Project envelope

The in-memory project is `{schemaVersion=4, revision, libraryRevision, startMapId?, camera?, library, maps}`. It is not serialized as one large JSON value. `library` contains `pages`, `tiles`, `slices`, `sources`, `terrainSets`, `characters`, optional `player`, `alpha`, `imports`, and `overrides`. `maps` is keyed by stable map ID. One map document is `{id, revision, map, tileObjects}`. It references the project's Library through its context, never a saved copy.

`map` contains `name`, positive integer `width/length` in cells, square `cellSize` in art pixels, `view` (`top` or `side`), and dictionaries `layers`, `tree`, `collision`, `referenceImages`, `spawns`, `exits`, `bindings`; optional `defaultSpawn`, `movement`, `camera`, and flat `properties`. Projection is derived from `cellSize`, never a second saved cell-size field. A tile layer is `{name, tiles, opacity?, parallax?, tags?, properties?}`; its identity, parent/order/visibility/lock and band come from its one tree node. A cell key is `u:v`; its reference uses `definitionId`, rotation and flips. No sprite-ownership/facing/legacy terrain flags are stored on cells. Terrain brush membership is `terrainId?`; resolution is derived from neighboring cell membership in the same transaction.

A page is `{name, width, height, image?, parts?, grid?}`. Dimensions are whole pixels; an image is an asset URI. `parts` maps nonoverlapping page rectangles to image URIs, replacing `image` for oversized pages. A grid is `{w,h,marginX?,marginY?,spacingX?,spacingY?}`; no redundant rows/columns are saved. A tile is `{page,col,row,name?,kind?,collision?,shapes?,sortOrigin?,clip?,playback?,alpha?,removed?,tags?,properties?}` under `<pageId>.<col>.<row>`. Its crop is derived from the page grid. Tile clips use the same frame-duration/loop semantics as slice clips, with `tile` references instead of `slice`; the legacy boolean animation codec is retired. Pages persist under `Tilesets`, and explicit tiles under their bounded `Definitions` pages.

Every Library pattern has one project-level `Sources/<sourceId>` home: `{name,width,length,cells}` with cell references. No map stamps or duplicate page-local copy. A user places a slice/character as an instance or paints a source as cells; a group composes independent instances. A project Player record is optional during setup; without it the runtime uses a geometric diagnostic marker and the documented default body. It does not create a hidden art record.

Whole-project validation checks every map and Library reference, including inactive states. Read-only runtime map contexts carry only their reachable Library records. Commands take stable IDs and a captured revision/manifest; ID allocation occurs once while preparing a plan. Storage uses project 9/resource 2/map 11/wire 10/import 2 only. Feature capabilities reflect implemented paths, not the version label. New-format recovery preserves exact authored bytes; no old-format conversion is offered.

### Gameplay and command details

Map width/length are 1–512 cells. A project has at most 64 maps. The certification workload is smaller; these are validation ceilings. The following records fill the project envelope's gameplay dictionaries:

```luau
export type Spawn = { u: number, v: number } -- whole cells inside the map
export type Exit = {
    name: string?, u: number, v: number, w: number, h: number,
    targetMap: string, targetSpawn: string,
    mode: "walk" | "interact", enabled: boolean?, objectId: string?,
    requires: { objectId: string, state: string }?,
}
export type Action =
    { kind: "state", objectId: string, state: string }
    | { kind: "move", objectId: string, x: number, y: number }
    | { kind: "show", objectId: string, visible: boolean }
    | { kind: "exit", exitId: string, enabled: boolean }
export type Binding = {
    objectId: string, trigger: "interact", radius: number?,
    requiresState: string?, once: boolean?, actions: { Action },
}
export type Camera = { cellsHigh: number? } -- 4–128; default 19; the fewest rows Play shows
export type Movement = {
    walkSpeed: number?, jumpSpeed: number?, gravity: number?,
    maxFallSpeed: number?, climbSpeed: number?,
} -- side view only; defaults 4, 10, 26, 24, 3 cells/seconds
export type TerrainSet = {
    name: string, mode: "edge" | "blob", variants: { [string]: string },
} -- decimal mask -> tile ID; 16 cardinal or 47 normalized blob masks
```

Each spawn/exit/binding key is stable. Exits use whole-cell rectangles; the whole rectangle lies inside the map. References resolve across the complete project, including target spawns and inactive instance states. There are at most 128 spawns, 128 exits and 256 bindings per map, with 1–16 actions per binding; the encoded header must still fit its byte limit. Interaction radius defaults to 1.5 cells (0.1–16). Actions execute in one server command; a failure runs none. Once flags and animation activation times are runtime state, never authored history. The map camera overrides the project camera; unset falls back to 19 cells. `cellsHigh` is the fewest rows that Play shows; [Drawing](#drawing) chooses the whole-pixel scale. Side speeds are positive, at most 64, gravity at most 256. Top-down speed is 4 cells/s.

Server and client use the same continuous top-down field and side-view swept AABB solver. Both report the actual bounded path (at most 128 endpoints). Side movement also checks speed on both axes and rise since grounded/ladder contact; clients cannot invent an alternate route between reports. The server-time credit preserves up to 0.5 seconds of unused permitted travel plus a 0.25-cell tolerance, never a fresh allowance per packet. Reports are sent at 20 Hz. Travel resets prediction; correction rebuilds pending paths through the same solver.

**Player position.** `TileMap.GetPlayerPosition(player)` and the server World facade's `GetPlayerPosition(player)` read the body that the server last accepted for that player: the arrival body after travel, then the endpoint of each accepted movement report. They return nil when the player has no actor, before the first travel or after leaving, and otherwise a new immutable `{ mapId, x, y, facing }`. `x` and `y` are cells from the map's top-left, the units of `IsClear` and `Move`. On a top-down map the point is the centre of the body circle; on a side-view map it is the bottom centre of the body box, at the feet. The player's art is drawn with its pivot at that point. An object's `GetPosition()` gives its world pivot in art pixels, so multiply `x` and `y` by the map's cell size, the third value of `GetSize()`, before comparing them, or divide the object's position by it. The built-in interaction radius and `near` playback measure the same distance in cells, from this point to an instance's world pivot. `facing` is `up`, `down`, `left` or `right`. The value trails the player's own predicted movement by the report interval and the network delay, and a rejected report leaves it unchanged. The query is server-only and read-only. Nothing is saved, and the wire is unchanged: the 20 Hz actor announcement already carries this position and facing.

**Interaction target.** `TileMap.GetInteractionTarget(player)` and the server World facade's `GetInteractionTarget(player)` return the target that one interact press from that player would select now. They return nil when the player has no actor or nothing is eligible. A press and the query select through the same server method, `Runtime/World.luau` (`Server:target`), which passes `Interactions.luau` (`Interactions.choose`) the body that the server last accepted, the map's bindings, exits and once flags, the callbacks registered with `OnInteract`, and the body height on a side-view map. Play's E press names no requested object, and neither does the query. The result is a new immutable `{ mapId, kind, id, key?, exitId? }`, where `kind` is `object` or `exit`. For an object, `id` is the instance ID, `key` is its script key, and `exitId` is an attached interact exit that is eligible now. For an unattached interact exit, `id` and `exitId` are the exit's ID. The query is server-only and read-only: it runs no action, sets no once flag, calls no callback and publishes nothing. It reports the selection before the press runs the object's binding actions and callbacks. Those can make an attached exit eligible or ineligible, so a press can travel through an exit that the query did not name, or not travel through one that it named. The input rate limit can also drop a press, and the travel cooldown can stop an exit's travel. Nothing is saved, and the wire is unchanged. A client snapshot omits bindings, and once flags and callbacks stay on the server, so a game that draws the prompt on a client sends the result through its own remote.

**Slice image.** A map handle's `GetSliceImage(sliceId)` returns the image that draws a slice, resolved as the renderer resolves it, by `Library.luau` (`Library.static`). The result is a new immutable `{ image, x, y, w, h }`. `image` is the `rbxassetid://` URI bound to the slice's page, or to the page part that holds the slice ([Pixels and parts](#pixels-and-parts)), and `x, y, w, h` is the slice's crop in that image's art pixels. A game can set them as an `ImageLabel`'s `Image`, `ImageRectOffset` and `ImageRectSize`. The query returns nil for an unknown, removed or empty slice, and for a slice on a page with no bound image. Logical size, trim, pivot and clip stay on the slice record that `GetSlice` returns; a clip's frames are slices, and each resolves the same way. Server and client handles both answer it, and a client resolves only the reachable Library definitions that `GetSlice` reads. Nothing is saved, and the wire is unchanged: the client snapshot already carries the page of each slice that it reaches.

For transactions, a field delta is `{path, before=Presence, after=Presence}`. Dictionaries are diffed by key; dense arrays and variant changes are atomic values. A semantic footprint includes the referenced owner, state and transform dependencies, not merely numerically changed leaves. Apply/Undo requires every precondition before changing any field. This supplies scoped Set Dress Undo without copying gameplay state into authored history. Revision/generation and exact storage manifests guard Edit plans; a consumed operation ID cannot be replayed after Undo.

`createMap`, `removeMap`, `setProject`, Library CRUD, `paint`, `fill`, cell selection edits, object/state/transform, tree/group, collider/reference, spawn/exit/binding, Replace and Merge all expand to these prepared commands. IDs are allocated during prepare, never during retry. Import activation takes an internally prepared proposal and review digest; arbitrary project replacement is not an external command. Source tools may construct synthetic projects through the same validators for qualification.

### Validation and ownership

All validators run on a detached candidate before a commit. JSON objects have string keys; lists are dense and ordered; numbers are finite. JSON null is not a fact value: `Presence` encodes unset explicitly. Serialized byte limits include the wire envelope and UTF-8 encoding. Unknown versions are read-only; unknown fields in a known version fail validation, so a typo cannot silently become data.

| Record | Required validation, defaults and reference rules |
| --- | --- |
| IDs and names | New page IDs are `sheet-<GUID>`; character IDs `chr-<GUID>`; instance and folder IDs use `obj-<GUID>` and `fld-<GUID>`. New slice IDs are `slc-` plus an ASCII slug of at most 80 bytes (lowercase, runs outside `[a-z0-9_-]` become `-`, empty becomes `slice`), then `-2`, `-3`, etc. Allocate after sorting qualified source keys. New IDs/keys are 1–128 ASCII bytes from `[A-Za-z0-9_.-]`; labels are 1–128 UTF-8 bytes without controls. Older project formats are refused without writes. Display-name changes never rename IDs or clip keys. Instance keys are unique per map and cannot shadow another instance's ID |
| Tile/page | Use the tile fields above and eight cell symmetries. Chosen collision `none` and playback `always` remain stored. A new page's grid has at most 4,096 positions. Resource format 2 permits 0–4,096 **explicit** definitions: absent grid coordinates are empty, never fabricated on read. Every present tile ID must match its page/column/row; referenced absent tiles are errors. Reimport retains a previously referenced definition as a tombstone rather than removing it. Tile `shapes` contains 1–4 positive axis-aligned rectangles in tile pixels; no empty list. Resource format 2 also permits `alpha` and `removed` on tiles under the slice evidence/tombstone rules. Use only the defined kind and Clip enums. Resource format 1 is refused |
| Slice/pixels | Logical size is 1–1,024 integer pixels per axis. Crop rect and trim are integer pixels; the crop lies wholly inside its page, one part, and logical size. Trim is nonnegative. Empty has no page/rect/trim. Pivot and sort origin may be outside the canvas, but each coordinate has magnitude at most 4,096 pixels. A slice's clip samples each referenced slice's static `pixels`; it never recursively plays that slice's clip. A reference to its own static frame is legal; recursive playback is not a data operation |
| Clip | 1–128 frames, 1–60,000 integer milliseconds each; `once` holds its last frame, `loop` repeats, `pingpong` visits `1..n,n-1..2` repeatedly (one frame stays still). Frame references must resolve, including empty slices and explicit tombstones. Clip frame geometry can vary; placement anchor stays fixed. A removed clip keeps its key, frames and Studio facts, and plays the missing-art placeholder. New character clip keys are 1–64 ASCII bytes from `[A-Za-z0-9_-]`, allocated by the slice slug/suffix rule within their owner; the import name map preserves the full source tag name. Library clips have no independent ID or store |
| Character/player | 1–64 named clips per sprite; facing keys are `up`, `down`, `left`, `right`. Frames of a character use the sprite's logical size and pivot; trim varies, registration does not. A placed state must resolve sprite+clip and the selected facing (default `down` on top-down, `right` on side view); no guessed fallback to another direction. Player top mappings require idle/walk and all four facings; side mappings require idle/walk/jump/fall/climb and left/right. Extra clip names are legal without implying engine events. Top body radius is 0.05–2 cells; side body width 0.1–2 and height 0.1–4 cells. Defaults are 0.17 and 0.6 × 0.9. When the project has no Player record, use the diagnostic geometric marker; setting a Player record requires a complete valid mapping. Character canvas/pivot use the slice size/coordinate bounds. The player's body comes only from this record, never sprite collision |
| Instance/state | 1–16 states, initial `state` exists. Each state has exactly one art discriminator. Art references can differ across states; facing must be valid for every character state. No redundant instance `sprite` field. State/instance absent collision and `{mode="inherit"}` both resolve by the collision contract; commands normalize inherit to absence. `on` shapes contain 1–4 primitives; explicit `none` is represented by `off`. Tags: at most 16 on instance/layer, 32 on a Library definition; no duplicates. Flat properties use `Model.luau` (`M.properties`): at most 32 fields, ASCII ID keys of at most 64 bytes, finite numbers/booleans or UTF-8 strings of at most 512 bytes. The reserved `deck` property is boolean |
| Shapes/colliders | Rect size and radius are strictly positive finite pixels; no fields from another shape variant; rotation normalized to `[-180,180)`. At most 4,096 map colliders. Shape coordinates and extents must stay within the map's bounded world rectangle plus a 4,096-pixel art margin after transform. A state/instance shape uses pivot coordinates; Library shapes use logical owner coordinates. A collider holds world coordinates and follows its parent only through tree operations |
| Reference image | Existing slice reference; scale/rotation use placement limits, opacity 0–1 (default 1). Eye/lock live in its tree node. It is editable reference art only: no collision, behavior binding, runtime dependency or player draw. Reference to removed art shows a placeholder |
| Deletion | Build reverse references across **all** maps, clips, sources, terrain sets, player and import name maps. Hard deletion requires zero references or an explicit redirect/removal plan in the same transaction. Removing a source name creates a tombstone. Tombstones keep IDs, shapes, properties and override intent; placeholder art appears immediately on activation, never an old crop of a rebound image. Dynamic string references in game scripts cannot be proven absent, so tombstones are never automatically collected |

### Stores, revisions and dependency closure

The supported family is **document schema 4, project format 9, tileset metadata format 2, map format 11, wire version 10 and import format 2**. Writers activate a version only with its reader, validator and runtime capability check in the same release. Readers refuse any unsupported container before reading children. All active maps/resources use the supported family; older containers are refused. There is no automatic rewrite on open.

| Authoritative data | Saved home under `Studio2DProject` | Paging and runtime inclusion |
| --- | --- | --- |
| Project settings and revision | `Project` StringValue | Start map and camera keep their existing fields. Add `libraryRevision`. Required runtime capabilities are derived from active formats/records and included in preflight receipts, not saved as a second feature inventory. Preserve every unrelated field on write |
| Pages and tile facts | `Tilesets/<pageId>/Metadata`, `Definitions/PageNNNN` | Resource format 2. Definitions pages contain at most 64 entries and fit the byte cap |
| Sources and terrain sets | `Sources/<sourceId>/Metadata`, `Cells/PageNNNN`; `TerrainSets/<setId>` | Every pattern has one home. Cell dictionaries are paged at 64 entries and the byte cap |
| Slices | `Slices/<sliceId>` JSON entry | One bounded definition per entry; ID is the envelope key. A removed slice remains a definition |
| Character sprite | `Characters/<spriteId>/Metadata`, `Clips/<clipKey>/Metadata`, `Facings/<facing>/PageNNNN` | Logical ownership is the character record; frame arrays are paged at at most 128 frames and the byte cap. Paging does not give clips a second ID |
| Player | `Player` StringValue | One project record; always a root of each runtime map's dependency walk when present |
| Studio override intent | `Overrides/PageNNNN` | At most 64 qualified fact keys per page, each with `true`. Value remains only on its Library owner. Presence pins even an unset or equal-to-base value. Absence follows import ownership. Editor only; no copy in map records or import bases |
| Exact alpha occupancy | `Alpha/<fingerprint>/<blockX>_<blockY>` | Descriptor on the art record; immutable blocks of at most 128 × 128 bits, row-major, low bit first, lowercase hex (4,096 bytes for a full block; 64 bytes for a 16 × 16 edge block). Derive each edge block’s dimensions from logical size; only the final byte has zero padding. Omit all-zero blocks; known empty/full descriptors need no blocks. Fingerprint hashes dimensions, flags and sorted block bytes, deduplicating equal occupancy across art. Include when reachable collision derives occupancy or a default base, or for editor pixel picking/occlusion queries; asset drawing itself does not need the blocks |
| Imports | `Imports/<importId>/Metadata`, `Members`, `Pages`, `Names`, `Base`, `Readers` | Format 2 folders; each dictionary paged at at most 64 entries and the byte cap. Source keys/fact keys are values in page entries, not Instance names. No source bytes or disk paths. Imports never travel to clients |
| Map settings, cells, play data | `Maps/<mapId>/Metadata`; `Layers/<layerId>/Metadata`, `Chunks/<chunkU>_<chunkV>/PageNNNN` | The bounded header holds map settings and play data. Cells use direct definition IDs; chunks are paged at 64 entries and the byte cap. No palette or elevation store. Tree order is the only paint order |
| Tree, instances, colliders, reference images | `Tree/<kind>_<id>`; `Objects/<chunkU>_<chunkV>/<id>`; `Colliders/<id>`; `ReferenceImages/<id>` | Tree key is `(kind,id)`; parent is a qualified key. Object chunk is `floor(u/16),floor(v/16)`, at most 256 instances per chunk . Relocation changes old/new chunk membership atomically. Reference images are editor only |

**Owner headers.** Pages, sources, characters, clips, imports, maps and layers each store one `Metadata` header and their child entries below `<owner>/`. The header is the only record that the owner exists; its children never imply an owner. Readers check owner headers before reading any record. An entry below an owner path whose `Metadata` is absent fails as a missing header for that owner, naming its kind, path and child count; the reader never reports one arbitrary child as unknown and never supplies a default header. Paths outside these layouts still fail as unknown entries. Diagnostics report the same check as `store.owner-header-missing`.

Record payloads that reach the wire are at most **28,000 bytes**, leaving space inside the **32 KiB** page envelope; tree nodes at most **2,048 bytes**. Metadata and editor-only dictionary pages are also at most 28,000 bytes. No recursively embedded descendants. A map has at most **65,536 tree nodes**, depth at most **32**, and **1–32 tile layers**; its complete runtime snapshot must also fit **512 wire pages** (16 MiB ceiling). Enforce both count and actual encoded-byte limits. PNG/ZIP intake has bounded input, inflated-byte and page-count budgets; large imports use paged facts, never relax a bound to accept an oversized entry. These are safety ceilings, not performance certification workloads.

**Capability check:** the build/installed runtime exposes supported project, tileset, map and wire version sets, plus integer feature versions `sliceArt`, `worldTree`, `continuousCollision` and `characterArt`. The supported values are 1 for each feature. Compute requirements from active records: slice art/frame references require sliceArt 1; map 11 requires worldTree 1 and, on top-down maps, continuousCollision 1; a Player/character-state reference requires characterArt 1; container versions and wire 10 must also be supported. An unknown/missing required capability refuses activation with the missing name/version. Library-only previews may exist before gameplay capability activation, but a project format upgrade still needs the matching storage reader. Partial support is never advertised as feature version 1. Prototypes remain detached until their required capability contracts pass.

A Library commit increments `libraryRevision` once and invalidates cached documents/snapshots that depend on changed records. A map commit increments that map's revision once; a project or multi-map commit increments the project revision once. Native Undo restores the saved revisions/bytes; in-memory receipt generations invalidate older plans and allocate the next revision above the session high-water mark. Every snapshot/patch names the map revision, Library revision, wire version and runtime session. Clients assemble the whole dependency patch before displaying it; a gap requests a fresh snapshot. No client combines old bindings with new geometry.

**Transient transport.** A snapshot begins at page one and captures an immutable 30-second lease: map pages, session, per-player travel epoch, body/accepted movement sequence, animation clocks and clock sequence. Later pages require its token; allow at most four starts per second per player and a bounded retry count within a lease. Travel clears the lease and increases the epoch, including return to the same map. Movement, corrections, actors and change events carry that epoch; old-map/old-epoch reports cannot affect the new visit. Clients reset prediction only on a complete snapshot, travel or a matching correction, never on each authored gesture.

Patches contain before/after manifests and bounded entry differences, with a complete clock set, map/Library revisions and clock sequence. Frame at 8,000 bytes with a 4 MiB total cap; larger changes request a snapshot. The client verifies framing, manifests, references and collision on a detached candidate before adoption. It buffers at most 8 MiB of pending changes and four incomplete messages, discards already-seen revisions, and reloads on a gap, timeout or conflicting duplicate. An editor snapshot additionally includes reference art and bindings; its patches carry the same view discriminator. Set Dress waits for the acknowledged map revision instead of restarting the entire snapshot after every gesture.

**Authoring browse.** The Studio Set Dress owner may request a read-only Library catalog, at most 32 rows/28,000 bytes per response, and one selected definition's dependency closure under a separate 30-second lease. That closure uses the same bounded wire pages and a 16 MiB ceiling. Cache only the selected definition closure in the plugin, merging it with the current map's definitions for authoring previews. Import history/override intent and other map documents never enter this browse projection. The ordinary runtime still receives only its map. Map names are a bounded 64-map catalog; destination spawns are requested for one map (at most 128 spawns/28,000 bytes). Every browse request checks the current author/session. Browse requests neither mutate nor increment the Dress journal.

Authoritative animation state is transient: activation times for instances/actors, and `{mode,position,at,rate,duration,near}` for proximity playback in seconds. Near/hold uses aggregate player proximity; near restarts on entry and plays once, hold advances while anyone is near and reverses when none is. A changing clip starts a fresh clock. Paged clock updates include map revision and monotonic clock sequence; removal IDs are entries in those bounded pages. A snapshot or patch captures the complete clock set, so late join, culling and travel do not invent a new start time. At most 64 entries/16,000 bytes per clock page and 256 pages. These leases, epochs, clocks and buffers are never saved Library or map records.

The runtime dependency walk starts with map defaults, every live/inactive instance state, every used cell reference, required gameplay sources and the **player record**. Follow tiles/terrain variants, sources, slices/static frames, all referenced clip facings, character sprite and page parts to a fixed point using visited keys. Clip frames sample static pixels, so this traversal terminates even for self-frame references. Include tombstones as typed placeholders. Exclude unused Library browsers, override intent, import bases, reference images and private behavior configuration; send only state needed for the client's current map. No-map Library editing loads definitions directly, without constructing a dummy map.

**Read boundaries.** Catalog pages also respect encoded bytes, use at most eight rows for original-page previews, and may omit an oversized thumbnail without omitting its selectable definition. Page-position picking uses the sparse-grid/innermost-slice rule, returning only a kind and ID; it never requires downloading all slices on the page. Selected-definition requests are serialized, and a superseded search/selection cannot replace the current UI. Public gameplay handles keep the map/instance's stable ID, expose immutable copies through queries and become unusable after Destroy or World shutdown. Public World access exposes only lifecycle and query/action methods, never mutable project or cache tables. State-change and player-map-entry notifications run after a successful server commit/travel; a failed operation fires neither. Remote actor interpolation is disposable display state for one travel epoch and never participates in collision or authoritative movement.

**Collection identity.** The Library's collection view groups by the existing import ID, with its file name as the display label. Equal file names use a disambiguating ID in the label; they never merge two independently owned imports. A catalog may include that collection ID/name as browse metadata, without source members, bases or override history. The collection menu's Reimport command uses that existing ID. No collection record is saved.

**Collection headings.** A collection's heading comes from its import record, never from the items listed under it, so its Reimport… cannot disappear. In Edit, each tab shows the heading of every collection that owns art listed in that tab; when all of that art is listed under "Used on this map", the heading still shows and says so. In Edit, a page with no tile or slice cut from it lists on every tab under its collection's heading, and an import that owns no page shows its heading on every tab. A page with cuts lists no row of its own; Select page, in the Properties and the right-click menu of each tile or slice cut from it, selects it. So every page stays selectable. Pages and art that no import owns sit under "Not imported", in Edit and in Set Dress, because "Library" already names the definition tier and the column. These are views of import IDs, never saved.

**Picker visibility.** Ordinary artwork choices hide imported frame-only slices unless an instance state on the current map references them directly, including inactive states. The existing `includeFrames` browse flag opts in even when `kind` is supplied; a kind filter alone does not opt in. Animation editors and Replace's From picker request frames explicitly. The painting column opts in while its search has text, so a frame stays findable by name; a picker's search does not opt in. Removed art remains excluded unless `includeRemoved` is requested. These are disposable views of the existing import names and map states, not new Library facts or dependency rules.

### Remote playback

Local prediction is drawn immediately; other players use a bounded,
delayed playback clock, not a fixed `now - 0.1` sample. Each accepted movement
report may carry its synchronized sample time for presentation only. The server
bounds that time to its preceding one second, requires it to advance, and
otherwise uses receipt time. It never reads it for movement credit, collision,
interactions, travel or correction. The server publishes up to 16 accepted poses
per actor between announcements, retaining the last pose when none arrived.
Each pose has a monotonic sequence, time, accepted position and discrete
facing/motion; each actor carries its own travel epoch. Repeated announcements
cannot re-stamp a stale pose. Overflow keeps the newest 16 poses; this display
queue is not prediction or authoritative history.

Each observer keeps at most 32 poses per actor and at most 512 actors. Delivery
age plus two report intervals chooses a target delay between 0.1 and 0.75 seconds;
the target increases promptly and decreases slowly. The playback clock advances
monotonically, with a bounded 0.9–1.1 rate adjustment towards that target, and
never extrapolates beyond received poses. Missing packets can still exhaust the
buffer; a first unexpected stall is not promised invisible. Resumption plays
retained poses instead of jumping straight to the newest. A gap over one second,
discarded history or a changed actor epoch resets that actor's playback. Departure
removes its track. Snapshot/travel resets all receiver tracks. Sample timing and
queues are transient transport/display state, never saved facts or public mutable
handles. Matching client/server runtime deployment is required. Test both uplink
and downlink delay/bursts, stops/turns, different frame rates, stale delivery,
travel and bounded long-stall recovery; observer smoothness is distinct from
local prediction and server-agreement checks.

## Placement coordinates

New instances store the **world pivot**, decomposed around the bottom centre of a grid cell. Every instance uses this convention; no support-pivot adapter is shipped. Let `c` be map cell size, `p` the active art's logical pivot, `q` a logical art point, `s` scale, `R` clockwise rotation in the screen's downward-y coordinates, and `F = diag(flipX ? -1 : 1, flipY ? -1 : 1)`:

```text
A = (c*(u+0.5)+dx, c*(v+1)+dy)       world pivot
W(q) = A + s*R*F*(q-p)               drawing, picking and Library collision
sortY = W(sortOrigin).y + zOffset     natural top-down depth
u = floor(A.x/c)                     nearest bottom-centre cell, ties toward +infinity
v = floor(A.y/c - 0.5)
dx = A.x - c*(u+0.5); dy = A.y - c*(v+1)   each in [-c/2,c/2)
```

Quantize the requested A to 1/1,024 pixel before decomposing it, so rounding cannot put dx/dy outside their half-cell interval. Use the same transform and inverse in rendering, picking and overlays. A crop pixel at local `(x,y)` represents `q=trim+(x,y)`; turning/flipping never changes the stored trim or page rect. `scale` is uniform 0.05–20; rotation accepts finite degrees and normalizes modulo 360; `zOffset` is finite, within ±4,096 art pixels. Coordinates are finite with a world margin of 4,096 pixels; whole-cell painting remains inside map bounds. Clipping off-map art is permitted; collision outside the world cannot open its boundary. Moving off the map is reported in the preview, never silently clamped.

A transform command takes an absolute world pivot. Normalize its `u/v/dx/dy` using the equations once on commit, to 1/1,024 art pixel precision; do not round per animation frame. **State, trim, size and pivot changes keep `A`, rotation, scale, flips and zOffset fixed.** A changed pivot can intentionally move art relative to `A`; review shows that effect. Repacking/trim-only changes preserve every logical point and therefore every world pixel. An instance's state/override geometry in pivot coordinates transforms as `A+s*R*F*q`. Scale never changes the player's cell-unit body.

For character animation, normalize every frame to the character's logical canvas and pivot at import, so feet do not wobble with trim. Ordinary animated slices may have an explicit per-frame pivot; it registers at the same `A`. Default physical collision and sort origin are taken from the state owner (slice or character), **not the currently displayed animation frame**. Rendering uses the sampled frame’s pivot; collision and sorting use the owner’s fixed pivot throughout the clip. Frame timing cannot turn a blocker on/off; state commands do that. Side-view default occupancy is the union of all frames, registered at their pivots.

Reparenting changes only hierarchy and preserves world transforms. When a parent transforms, derive `M = s*R*F`, then apply `A_child' = A_parent' + M_parent' * inverse(M_parent) * (A_child-A_parent)` and `M_child' = M_parent' * inverse(M_parent) * M_child` to each descendant instance and attached collider once. For derived descendant matrices, use positive scale from the first-column norm, flipY=false, flipX=(determinant<0), then recover rotation from the adjusted first column and normalize it. Direct edits may retain their requested flip axes. This gives one deterministic decomposition of a followed transform. Folders have no transform. Validate the entire moved subtree (including locks, scale bounds and chunk capacity) or reject it all. Parent state/pivot changes keep its anchor/matrix, so they do not move followers. `lockMove` prevents direct and inherited transforms; reparenting without motion is allowed if node locks permit it.

**Placing from the pointer.** The equations above say how a position is stored; this rule says how a pointer becomes one. The hover preview, a click, a drag stroke, a Library drop and Move all use it. The pointer marks the centre of the art's drawn bounds. Snap is an editor preference, on by default. It chooses coordinates and never restricts them. With Snap on, a top-down placement puts the bottom edge of the art's drawn bounds on a grid line and centres the bounds on a run of `max(1, ceil(width/c))` whole cells, so art that is a whole number of cells wide fills whole cells. A side-view placement puts the pivot on a cell's bottom centre (`dx=dy=0`), because side-view occupancy ignores `dx/dy`. Move with Snap aligns the combined drawn bounds of the moved art by the same rule; a selection with no art moves in whole cells. A click is a stroke of one stamp; a placement drag stamps copies along the drag. A stamp never overlaps the stroke's earlier stamps or an existing instance with the same art, so painting over copies does not stack them. Without Snap, the next stamp sits flush against the previous one along the drag's main axis. One stroke is one transaction and one Undo, with at most 256 stamps. The preview draws the art at half opacity where a click would put it. It is editor presentation: never saved and never picked.

## Collision resolution

A slice, character or override uses **1–4 rectangles/circles as a union**. Tiles keep 1–4 axis-aligned rectangles. Painted pixels are exactly covered by horizontal opaque runs joined vertically when their x extents match; sort rectangles by top/left/size. This deterministic cover may use more than four rectangles even when another cover would use fewer. Overflow is a review issue: keep the last accepted geometry, or explicitly accept an approximation, draw up to four primitives, or split the artwork. First import with unresolved overflow stays a draft. Never activate a box labelled as an exact opening. Pixel-only automatic base proposals are guesses and visibly labelled as such.

Resolve each field once in this order, retaining candidate geometry/kind even when a lower level disables it, so a higher on can re-enable that geometry:

1. **Library:** explicit collision kind; otherwise prop/wall default solid, decor/ground default none (a tile with no kind defaults ground). Explicit `none` disables even a present hit list. Solid uses accepted `hit`/tile shapes; absent hit uses the pixel base for top-down props and exact occupancy for side view. Unknown pixels use the logical bounds conservatively and show “collision needs review”; never infer empty from missing alpha. Platform/ladder act only on side view and are nonblocking on top-down maps.
2. **State:** absence/inherit uses the Library result. Off disables it. On enables inherited geometry; provided shapes **replace**, never append to, inherited geometry. Provided kind must be solid/platform/ladder; otherwise inherit the Library's active kind, or solid if it was none. With no available geometry, on uses logical bounds; empty art then requires explicit shapes. Instances store only the explicit inherit/off/on contract.
3. **Instance:** the same inherit/off/on rule over the state result. Therefore an instance on can override a state off. Empty shape lists are invalid: off is the one spelling for disabling. A Library edit reaches only inheriting fields.

**Edit scope from a placed copy.** The order above says how a placed copy inherits collision. This rule says which level an edit writes. A copy follows its Library definition's collision while neither the instance nor the state that shows the art sets `collision`.

- An edit made from a copy, on the canvas or in Properties, writes that copy's override with `setInstance`. Unity and Figma treat an edit to an instance the same way. The editor writes the Library from a copy only after a separate, explicit choice.
- **Apply to all copies** writes the copy's collision to its Library definition with `setLibraryFacts` and Studio ownership, and clears the copy's override, in one transaction and one Undo. `off` becomes kind `none`. `on` writes its resolved kind only when that kind differs from the Library's, and its shapes become `hit`: the same shapes, moved from pivot pixels to owner pixels by adding the owner's pivot. The applied copy draws and blocks as before, and every copy that follows the Library, on every map, changes with it. A copy that sets its own collision keeps it. This is Unity's Apply to Prefab and Figma's Push changes to main component.
- **Use Library collision** clears the copy's override, as Unity's Revert and Figma's Reset do.
- Apply needs a copy whose states all show this definition and set no collision. The override that Apply clears covers every state, so a state that showed other art, or set its own collision, would not draw and block as before. Library writes are Edit-only, so Set Dress offers only the copy's own edits.
- With these choices, and on the definition's own Properties, the editor shows how many placed copies use the definition on every map, how many follow its collision and how many set their own. A copy counts once when any of its states shows the definition. The editor works out the count when it shows it and never saves it.
- In Set Dress the client holds only its live map, so the count covers that map and says so.

An edit on the definition itself, selected in the painting column, changes every copy that follows it. Deck is outside this rule: each record's own Tags and properties dialog writes it, and the dialog names that record.

**Drawn shapes.** An edit from a placed copy writes its collision override. On a top-down map, one drag with the Collision tool draws a rectangle or a circle. The tool's mode, shown in the options bar, decides what the drag creates; the spot where the drag starts never does:

| Mode | What the drag adds to | Command |
| --- | --- | --- |
| Draw Block, Draw Open | A new map collider | `setCollider` |
| Draw on this copy | The selected placed copy: one instance, or one of its shapes | `setInstance`: the copy's resolved shapes plus the new one, as its own override |
| Draw on all copies | The selected Library slice or character | `setLibraryFacts` with Studio ownership: its resolved shapes plus the new one become `hit`. Edit-only |

- A drag for a copy must start over that copy, and a drag for a definition must start over a placed copy that follows it. A copy that does not follow would not show the shape. Otherwise the press draws nothing and the status bar says why.
- The copy under the start of the drag converts the shape. World pixels become that copy's pivot pixels through the inverse of its transform, as moving a shape does. For a definition, adding the owner's pivot then gives owner pixels.
- Provided shapes replace inherited geometry. So the new shape joins the target's current resolved shapes, including a pixel base, and they are written together. A target whose kind is none becomes solid, because a drawn shape is meant to block.
- A target whose resolved shapes need review refuses the press. The status bar says why and where to set its shapes. Those shapes are a guess from the logical bounds. Written with a drawn shape, the guess would become authored shapes and lose its review label.
- The four-primitive limit holds. A target that already has four shapes refuses the press.
- In a draw mode the selected shape shows no handles, so a press always draws. Select shape moves, resizes and turns shapes.
- Side-view maps have no shapes. There the tool paints cell kinds.
- Set Dress allows Draw Block, Draw Open and Draw on this copy, whose commands are in its allowlist. Draw on all copies is Edit-only.
- Delete removes a selected collider or copy shape, as Delete shape in Properties does. A definition's shapes are removed in its Shapes dialog.


**Review label.** Shapes guessed from the logical bounds show “collision needs review”. On a top-down map, Properties shows that label with the collision of a placed copy whose resolved shapes need review, and of a Library slice or character whose own shapes do. The label names where to set shapes: Collision details…, under More, for a copy, and Shapes for a definition. Shapes set there are provided shapes, so they replace the guess and the label goes.

An instance is gameplay-shown only when it and its instance ancestors are not `hidden`. Hidden instances contribute no art, default collision or deck; attached colliders and follower subtrees also deactivate. Eye/lock are authoring/presentation flags and never affect collision. An attached collider otherwise depends only on its own enabled flag, **not** on its parent's state blocking; use state collision for a door that opens. Deleting a parent requires an explicit cascade or detach plan; detached colliders keep world geometry and their own enabled flag. No orphan parent reference survives.

For top-down maps, let `B` be enabled Block colliders, `O` Open colliders plus enabled/unlocked walk exits and shown decks, and `S` active instance/tile solids. The occupied set is:

```text
E = outsideMap union B union (S minus O)
blocked(feet,r) = the interior of disk(feet,r) intersects E
```

The map boundary is never opened. A deck's open region is its accepted hit/shapes, or its logical rectangle when no shape was specified; `properties.deck=true` explicitly declares that footprint walkable. A thin doorway cannot admit a body merely because its **centre** is in O. Open subtraction happens before expanding solids for the body. Tangency is allowed with a shared 1/1,024-pixel tolerance; the same rules run in editor overlays, client prediction and server validation.

**Deck and bounds clarification.** An instance's explicit boolean `properties.deck` overrides its active Library owner's value; absence inherits. The deck footprint uses the explicitly resolved Library/state/instance shapes even when solid collision is off, or the owner's logical rectangle when there are no explicit shapes. A guessed prop base is never a deck footprint. Side-view maps refuse an effective deck on any used tile or instance state; an explicit instance `deck=false` can remove the inherited fact. Validate transformed collision extents, including inactive states and attached colliders, against each axis of the map plus its 4,096-pixel margin. Side-view collision uses its grid anchor for this check.

**Interaction selection.** One interact input chooses one eligible nearby target. Compare distance in cells, then target kind and stable ID; a requested object restricts the search to that object and its attached exits. On that object, run the first eligible binding by stable binding ID as one atomic action list and invoke only that object's registered callbacks. An attached interact exit may run afterward if it is eligible at that point, including one that the binding's actions or the callbacks made eligible; another nearby object's callback or exit never runs from the same press. Unattached interact exits participate as targets. Walk exits remain automatic and use their own enabled/state/visibility checks. Callback connections use the resolved instance ID, including when registered by instance key.

**Implementation algorithm:** broad-phase index primitive AABBs in the existing spatial hash. For the swept-body query box, form the boundary of E from candidate line segments/circle arcs: split at all intersections, test both sides of each resulting segment against the precedence predicate, keep only edges separating solid/free, and include containment cases with no intersections. Cache derived boundaries by affected geometry revisions, not as authored data. Distance to those segments/arcs plus an inside test gives clearance. Find the first continuous contact analytically: a swept disk meets a segment's offset lines/end circles or an arc's offset circles/end circles. Keep only roots on the bounded segment/arc that enter penetration; tangency alone is allowed. This replaces conservative advancement, whose zero-clearance case needs special handling to slide along a wall. Never sample only endpoints or march a fixed step. At contact, project remaining motion on the free tangent and allow at most four slides; along a concave circular boundary use a chord inside the allowed offset circle and sweep it against the same field. Stop on an exhausted budget rather than advance unchecked. Server report segments use the same sweep plus existing speed/time checks. Narrow-phase work is capped at 4,096 candidate primitives, 262,144 potentially intersecting boundary pairs and 65,536 boundary pieces per query; on overflow stop/reject that move with a diagnostic, and qualification must show no overflow on supported workloads. Unit cases include overlapping opens, a hole wholly inside a solid, touching edges and rotated/circular boundaries. A gameplay edit that encloses a player does not teleport it: permit only movement that decreases penetration until free; the server uses the same rule.

For side view, use the existing solid/platform/ladder solver and body AABB; do not run top-down CSG. Evaluate instance occupancy at `Agrid=(c*(u+0.5),c*(v+1))`, with its logical pivot, **ignoring dx/dy/rotation/scale/flips**. A cell is occupied if any nonzero-alpha pixel square or explicit shape overlaps its interior; union clip frames. Movement of `u/v` moves the occupancy. Solid beats ladder beats platform when cells overlap (the existing `Collision.luau` priority); enabled/unlocked walk exits open cells under the existing exit rule. No colliders/decks; switching view must remove/resolve those facts in the same previewed transaction. Side-view free-transform tools display the unchanged collision grid.

**Side-view cell editing.** A painted `CellRef.collision` is an optional per-placement override of its Library tile's kind: solid/platform/ladder/none. Absence inherits the Library. This is the side-view Collision tool's map edit and is allowed in Set Dress; it never changes every use of the tile. It occupies that whole cell, and cannot cancel a higher-priority overlapping blocker from another layer/instance. `setCellCollision` takes a layer and unique occupied cell keys, plus a kind or explicit clear-to-inherit. Moving/copying/turning/pasting cells preserves it; repainting a cell replaces the reference, including its override. A Library pattern may retain overrides but can only be placed into a side-view map. Top-down maps refuse these overrides, and switching to top-down requires their explicit removal in the same transaction. Empty cells have no independent collision store; use authored tile cells on side-view maps.

**Movement reports.** The top-down client reports the actual straight segments produced by each continuous sweep/slide since its previous report, as a dense list of at most 128 endpoint pairs in cell units. The start is the server's last accepted position; the final endpoint must equal the reported position. The server checks every segment with the same body radius, collision field and decreasing-penetration rule, and charges the **sum** of segment lengths against the server-time budget at 4 cells per second. A missing path means one straight segment, never an invented route around an obstacle. Malformed, oversized or discontinuous reports fail before movement. Empty paths describe a stationary player only. At capacity, the client waits for its scheduled report instead of dropping segments or exceeding the report-rate limit. Height/ramp traversal is unsupported. These are transient movement reports on `Transport.World`, not a new saved record or map-wire format.

**Movement delivery and reconciliation.** One transient budget belongs to each server actor. It starts with 0.25 cell per checked axis, replenishes only from elapsed server time, and holds at most 0.5 seconds of permitted travel plus that tolerance. Top-down consumes total path length at 4 cells/s; side view consumes horizontal and vertical path lengths separately at its existing maximum permitted axis speeds. Successful validation debits the actual lengths once. Rejected, duplicate and old-generation reports grant no credit; snapshots/corrections never reset the budget. A separate server-time report bucket allows 20 reports/s with a burst of 10, so ordinary ordered delivery batches are processed, not discarded by a minimum inter-arrival gate. Excess work is refused before collision checking.

Each movement report names its travel epoch, movement `generation`, increasing `sequence`, and `baseSequence` (the previous report on which its path starts). The server consumes a current-generation report once. A mismatched base or failed validation leaves the accepted body unchanged, increments the generation and returns a correction naming the rejected sequence, last accepted sequence, authoritative body and new generation. Further old-generation reports cannot move the actor or cause additional correction generations. The existing 20 Hz actor announcement repeats a pending correction until a new-generation report is accepted, and otherwise acknowledges the last accepted sequence. A fresh snapshot also advances the movement generation and captures it with body/sequence, invalidating movement based on its previous baseline without affecting the travel epoch.

The client retains at most 256 input steps until acknowledgment. A correction consumes the rejected report and discards inputs through its sequence; it restores the supplied body and replays newer pending inputs through the shared solver against its current collision field. Their paths are rebuilt and sent as one new-generation report based on the rejected sequence, never translated endpoints or duplicated server movement. The unsent input tail is included. Replay is bounded by 0.5 seconds of simulated input and the same 128 path endpoints; exhausted history or an oversized replay blocks further movement and requests a fresh snapshot rather than sending a partial path. Complete snapshots and travel discard prediction history. Corrections/acknowledgments from another epoch or older generation cannot change the new baseline. Full-world rollback and authoritative input-command simulation are not introduced. Stored formats, authored coordinates and gameplay scripts are unchanged; matching runtime client/server code is required.

**Move and Place are separate tools.** The editor's one active tool owns the next canvas gesture. Choosing a slice or character from the Library, or sampling an instance, selects Place, never Move with a hidden placement flag. Place uses the shared placement preview and bounded stamp stroke. Move changes the selected instances' existing transforms and IDs; only an explicit Duplicate command or Alt/Option held on the pointer press makes copies. Pointer modifiers come from that press, not remembered keyboard events. Choosing another tool cancels an unfinished gesture and invalidates pending Library choices, so a late response cannot put the editor back in Place. Selecting an existing map item while in Place returns to Move. Completing a placement stroke selects the new copies and returns to Move as well; the brush stays available for another Place. None of this session state is saved; commands, formats and runtime behavior are unchanged.

## Tree and depth contract

**Disposable performance state.** A Move gesture may retain one detached,
copy-on-write preview and one hierarchy index for its captured document. Only moved
records and their followers change in that preview, using the same transform equations
as commands. It is never a transaction candidate: release prepares the ordinary commands
against the captured revision, with full validation, locks, capacity checks and one Undo.
Cancellation discards it. Derived drawing indexes may reuse unchanged art and bounds;
unknown document/Library replacement invalidates them. Known validated transitions may
retain unchanged dependencies under the cache rules below. Spatial queries must preserve the complete
tree comparator, Together units, animated bounds and parallax. GUI property writes and
panel rebuilds may be skipped only when their inputs are unchanged. Library panel inputs
include the map's derived artwork-usage set, including inactive states and terrain
references; transform-only changes need not rebuild it. Long tree views may materialize
only visible rows while retaining logical selection, reveal and drop order. Decoded PNGs
share the bounded [reader-session cache](#pixels-and-parts); the active working image
survives repeated reads even when it exceeds the reusable-cache budget. None of these
caches is authored data or a replacement for validation. Native frame-time evidence is separate
from detached operation counts and timings.

**Dependency-scoped runtime caches.** A validated immutable baseline may share
unchanged map structure and records with a detached existing-object update. The shared
commands remain authoritative; every changed object is validated, including all states,
geometry and chunk capacity. An incremental validator must prove unchanged membership,
identity, state definitions and structural dependencies; otherwise it runs full map
validation. A frozen table alone is not proof that its contents were validated.

Derived tree, collision and drawing state may survive a known document transition when
its actual inputs did not change. Hidden ancestors, followers, attached colliders,
state-dependent exits, Together groups and animation bounds are dependencies, not
optional invalidations. Collision query caches survive only while the relevant geometry
is unchanged. Rendering an older retained document must still produce its own result.
Caches are disposable, owned by live contexts or weak immutable keys; retaining a new
generation must not retain a chain of every prior document. Mutable previews and unknown
replacements take their existing conservative paths. No cache changes authored bytes.

Wire-entry hashes may be reused only for immutable, byte-identical entries. Whole-map
manifests and complete patch clocks remain required; cached fingerprints must
still equal the full canonical computation. This eliminates repeated hashing of unchanged
payloads, not the remaining sorted root-manifest work. Count residual scans, copies and
allocations explicitly in performance evidence; do not claim constant-time updates or
native readiness from cache-hit counts.

Store nodes flat with one canonical parent and sibling order. Order is a positive integer; siblings must have distinct orders (gaps allowed). A move assigns or renumbers orders in one transaction; it never creates an unbounded child-ID array. Root nodes have no parent. Node keys are `kind/id`; every tile layer, instance, collider and reference image has exactly one node, and no node points at a missing record. Folders own their name/flags directly. Derived recursive views and indexes are disposable.

Exactly one **World folder is a root**. It cannot be deleted, nested, duplicated or grouped inside another folder. It may move among root siblings, with a band-change preview. Folders may hold folders, tile layers, instances, colliders and references; instance nodes hold only follower instances and colliders; leaves hold no children. Reject cycles, duplicate keys, depth/count/byte overflow and invalid parent kinds. Effective visibility is ancestor AND; lock is ancestor OR. Collapsed is editor presentation only. `removeNodes` removes an empty folder; removing a populated folder requires the explicit cascade/detach choice. Ungroup preserves child world positions and relative order. Removing an instance with children must explicitly cascade or detach, include affected bindings/exits, and respect locks.

Storage order is bottom to top; the panel displays it in reverse, under one heading for each band ([editor guide](studio2d-guide.md#collision-and-depth)). Root subtrees below World are Ground, those above are Foreground, all descendants of World are World. Tile layer draw-order/band fields, folder behind/front, instance `renderPlane`, `objectLayerId` and record-level parent/eye/lock duplicates are forbidden. The tree owns those facts. A side-view map requires its instances inside World; tile layers inside World draw in tree order before the instance block, then remote players by user ID, then local player. Ground/Foreground layers surround that block normally.

Inside top-down World, a folder may keep **Together**. `together={}` uses the maximum natural sortY of its drawable descendants; `together={anchorV=n}` uses fixed world y=`n*c` for painted walls. Empty folders contribute no unit. Together cannot be nested, used on World itself, or used outside top-down World. All children then form one draw unit, retaining their internal tree/composition order; players cannot interleave. This is a depth grouping fact, not a second band. `anchorV` exists only inside Together. Separate instances remain preferable for objects with different bases.

Sort all visible draw units by the tuple **(band, depth, tree rank, within-unit order, stable ID)**. Ground/Foreground have no depth component: tree paint order decides. World depth is sortY, with each tile's sort origin applied; Together gives a painted wall one base. At an equal depth, art precedes remote players (user ID ascending), then the local player; players receive synthetic ranks after all art tree ranks. Tree rank is the full bottom-to-top traversal rank, not a 32-slot packing. A cell's final stable ID includes layer ID and numeric v/u; an instance uses its ID. Derive dense logical ranks from this list and pick in its reverse order. The renderer may cache monotonically increasing, gapped ZIndex values for those ranks, insert a changed drawable into a free gap and rebalance a contiguous run when needed. Only changed assignments reach GUI properties; cached/static order need not be sorted again every frame. No ZIndex allocation is saved as authored data. Use one shared comparator for rendering/picking; insertion order is never a tie-breaker. Retain the 32-layer authoring limit, but no longer use it to bound the number of instances at a depth.

Maps use only this World tree. Reparenting, bands and Together are validated before commit; no retained legacy planes, cell ownership or old tree remain.

**New layers in the editor.** The contract above says which parents are valid; this rule says which one the editor picks for a new layer. A new tile layer goes above the selected layer, in the same band. A new instance goes into the **active placement folder**, as painting goes into the active tile layer. Selecting a folder, or an instance inside one, makes that folder active on its map, and each placement makes the folder that it used active. World is never the placement folder, and on a side-view map neither is a folder outside World, because side-view instances belong inside World. With no active folder, or once it no longer exists, placements use the topmost folder directly inside World that is not Together and already holds an instance, directly or in a folder inside it. The editor finds that folder by its place in the tree and its contents, never by its name, because a node's identity is its key and a folder's name is a label that the author can change. So a later session or Set Dress still finds a renamed folder, and an empty folder named `Objects` receives nothing. The folder found can be one that the author made for other instances; the status bar names it before the click, and selecting another folder changes it. On a map without such a folder, the first placement creates one named `Objects` with `addFolder`, collapsed, in the same transaction and Undo step, and makes it active. It is not Together, so each instance in it keeps sorting by its own base. The hover preview, a click, a drag stroke and a Library drop use the same folder, so one stroke lands in one folder. If that folder or an enclosing folder is locked or hidden, the editor places nothing and the status bar names the folder. The active folder is editor session state, kept for each map and never saved. `createInstance` is unchanged: without `parent` it adds the instance at the top of World, and agents pass `parent` as they pass `layerId` to `paint`. Existing instances stay where they are; Group moves selected ones into a folder.

## Project transactions

One controller, prepared commands, store adapter and native history implement the common transaction path. A project transaction is a prepared immutable change over its complete read/write set, not a loop of per-map commits. Library commands work with zero maps.

1. **Prepare:** resolve an operation list against frozen project/Library/map snapshots. Capture project/root identity, revisions, exact source tokens, map membership when scope is “all maps”, and every dependency read. Allocate IDs once. Return `planId`, command digest, affected records/maps, reference redirects, deletions, collision/picture changes, recovery preimages, encoded sizes and required capabilities. Revision/token capture happens before yielding for files or image probes.
2. **Validate:** validate every changed definition and every dependent map against the combined candidate Library, including inactive states/player. Run reference closure, lock/bounds/format/size and wire checks. Prepare every new image binding first: source fingerprint, intended asset ID, dimensions and loadability. When permitted pixel access exists, also compare pixels; otherwise show that matching dimensions cannot prove pixel identity and require the import review's explicit image association. New geometry and its association activate together. A pending/failed binding keeps the old active import/Library and a draft; bases do not advance.
3. **Commit:** immediately recheck all tokens/revisions and plan digest, begin one native recording, and apply pre-encoded staged writes/removals without yielding. Publish one receipt only after success. Increment each affected revision once. Preserve unrelated Project fields, including camera and future supported settings; never rebuild a Project record from a hand-picked subset.
4. **Failure/cancel:** before commit, discard candidate state without writes; during commit or failed history finish, restore exact preimage bytes, Instance membership and IDs, and cancel the recording. Stale plans return changed IDs/revisions and require a fresh preview. No partial success, import-base advancement or partial receipt.
5. **Undo/recovery:** native Undo/Redo covers the whole affected set and import/override metadata. Before a multi-record bulk save, stage the exact preimage and before/after manifest hashes under `ServerStorage.Studio2DBackups/<transactionId>`. Keep at most eight completed Studio2D transaction backups; retain pending recovery data and unrelated owner backups. A second complete postimage is unnecessary: its manifest identifies the committed bytes. A `PendingCommit` marker points there before active writes and is removed last. Readers reject an unfinished marker and can load the prior snapshot read-only; recovery restores its preimages through the same guarded command path. This is process-local atomicity plus recoverable interrupted writes, not a claim that Roblox guarantees crash-atomic multi-Instance disk writes.

**Backup restore.** Studio2D writes the store only through this boundary, but Explorer, scripts, collaboration and Studio history can still change it. When the store cannot be read and no `PendingCommit` marker exists, Recovery reviews each complete backup against the current entries: what a restore would remove, put back and change. A backup is restorable only when its preimage still matches its recorded `before` manifest, it saved an existing project, and its entries pass the reader and validators. Restore rechecks the reviewed current manifest, stages the current store as its own complete backup (`restoredFrom` names the source backup), and replaces the project with that exact preimage in one native recording. One Undo returns the current bytes. Studio2D never merges entries from different states and never rebuilds a header. If Studio's newest undoable step is not a Studio2D recording, Recovery names it, because undoing an outside deletion restores its exact bytes without discarding later commits. Reviews and staged stores are recovery data, not authored facts.

**Studio's own commands.** The store has a second writer: Studio's built-in commands act on Studio's selection. Delete, Cut, Duplicate, Group, Group as a Folder, Union and Paste Into remove, copy or move whatever Explorer has selected, and several of them share keys with editor shortcuts. A key that misses the plugin window runs the Studio command instead. Two rules close this:

1. **Selection guard.** When a Studio2D editor surface takes pointer input (the canvas, the World tree or a panel), and after a native Undo or Redo of a Studio2D step, Studio2D clears Studio's whole selection. It clears everything, not only Studio2D storage, because a key aimed at the editor must never delete, duplicate, group or rotate anything in Explorer, Studio2D cannot judge which other selected items are safe, and a storage-only filter would miss a selected ancestor folder. Studio's selection is presentation state: clearing it writes no authored data and records no Undo step. Studio2D never reads the selection for its own work.
2. **Outside-change detection.** In Edit, Studio2D watches `ServerStorage.Studio2DProject` and the membership of `Studio2DBackups` through instance events, never by polling. After a change it compares the store with the state that Studio2D last wrote or accepted: its own commits, recovery and restore, and native Undo or Redo of its own steps. Any other difference is an outside change: a removed, added, renamed or changed entry, a replaced project folder, or a removed or added backup. Studio2D stops editing at once and names the change. While native Undo still holds the step, one Cmd+Z (Ctrl+Z on Windows) restores it, and editing resumes when the store matches the accepted state again. If the store still reads, the author may instead acknowledge the change and continue. If it does not read, Recovery applies. Acknowledgment is a human judgment in the editor; agents see the state through `diagnostics`. Watch state, baselines and messages are transient editor state, never saved.

A successful receipt contains transaction ID, command digest, before/after revisions, affected IDs and resulting manifest hash. Within the plugin session, retries of the same ID/digest return that receipt; a different digest with the same ID fails. Keep at most 128 receipts plus pending plans; plans expire after 5 minutes or any relevant token change. An undone transaction remains consumed for that session and cannot be reapplied by a delayed retry. Across restart, compare the persisted bulk manifest and current bytes; return already-applied only on an exact postimage, otherwise require a new plan. The authoring endpoint exposes receipts through bounded responses/result artifacts; installed `describe` advertises only implemented commands.

**Automation delivery.** The endpoint serializes at most 32 admitted requests. `describe` reports the current editor session and next sequence; every other request includes that session and the next positive integer sequence. The operation identity is `(editorSession, sequence)`; `requestId` is a stable correlation label. Identical retries replay one of the last 128 responses. An older sequence whose response expired is refused and remains consumed, including after Undo. A conflicting duplicate fails. Native-history contention retries the same prepared plan for at most 30 seconds, without allocating IDs again. Keep at most eight prepared plans (oldest previews expire first), sixteen source inputs totaling at most 128 MiB, and four result artifacts totaling at most 64 MiB; source inputs expire after five minutes. Cancellation releases the corresponding plan/input/import resources. No successful authored receipt precedes commit.

**Automation during Play.** Each authoring endpoint is transient and non-Archivable. Edit exposes it under `ServerStorage.Studio2DAuthoring`; a test client exposes its own under `PlayerGui.Studio2DAuthoring`. The Play endpoint calls the same controller as the plugin UI for live selection, map switching, map edits and scoped Undo/Redo. It cannot create a second journal or acquire a different owner. Describe advertises only the operations available in that context. Play `apply` returns the same review report when required; the next request supplies its `reviewDigest`, which the server checks against current semantic preconditions. Prepared storage transactions, imports, Library edits, recovery and setup remain Edit-only. Endpoint request sequences and the server's Dress journal sequences are distinct transient delivery counters, each owned by its existing coordinator. No new saved representation is introduced.

### Command surface

These operations use `Commands.luau` (`Commands.apply`). UI and automation share validation and transactions; live game scripts use the separate runtime API. The [agent protocol](studio2d-agent-protocol.md#typed-operations) lists the available operations.

| Command | Required input and effect |
| --- | --- |
| `setLibraryFacts` | Qualified owner and allowed fact paths; each edit is `{path, value=Presence, ownership="studio"}` or `{path, ownership="file"}`. Studio pins intent even for equal values/unset. File removes the override and applies the last accepted source base (or unset when no base exists). Geometry/clip groups validate as one unit; computed alpha is never editable as an arbitrary fact |
| `createSlice`, `createCharacterSprite`, `setPlayer` | Complete validated record, allocated stable ID when creating, exact expected Library revision. `setPlayer` can explicitly clear the optional player record to the diagnostic marker |
| `setReferenceImage`, `removeNodes` | Set a reference by map ID, record ID and validated record. Delete its `reference/<id>` node through `removeNodes`; the record and its node change atomically |
| `replaceArtwork` | From/to `{kind="tile" or "slice", id}`, equal kinds, and scope: explicit selection, subtree/layer, map or project. Details under Requested bulk edits |
| `mergeTileLayers` | Map ID, bottom-to-top layer IDs, and digest of the reviewed discard/reference report. Details under Requested bulk edits |
| `transformCells`, `pasteCells` | Each command addresses one map/layer plus unique cell keys; a shared multi-layer selection expands to these commands in one transaction. Move/copy/quarter-turn/flip/extract operates on a detached capture of those references; overlapping moves cannot erase their own source. The selection's top-left stays fixed for turns/flips, then whole-cell offsets apply. Compose the eight tile symmetries, retain terrain membership and resolve affected neighbors. Paste takes a bounded transient `{width,length,cells}` pattern and a destination cell. Extract creates one adjacent sibling layer with matching opacity/parallax. Refuse any locked source/destination, out-of-map result or invalid reference; one gesture is one transaction. The clipboard is editor session state |
| Import activation | Internal typed plan from reader, exact candidate digest and base receipts. No arbitrary JSON overwrite command; editor and agent both review the same result |

Transform/state/tree/collider operations use the records' validators. An unknown operation or unsupported capability fails before writes. A Library operation refuses any incompatible project before writes.

**Cell selection in the editor.** One canonical session value is `selection.cells[layerId][cellKey]=true`, with at most 32 layers and 65,536 selected layer/cell pairs. Select can use the active tile layer or all visible tile layers, including locked ones; a modifying command refuses the whole selection if a participating layer is locked. A multi-layer gesture expands to existing per-layer commands in one transaction, preserving layer membership. Optional transient `transformCells.bounds={u,v,width,length}` pads each capture to the shared selection bounds, so turns/flips use one origin across layers. It must contain every selected cell and stay within the map. Command reports return the same selection shape. The clipboard keeps detached per-layer patterns and their common origin; single-layer paste targets the active layer, while multi-layer paste preserves its original layers in the same map or asks for distinct destination layers. It never silently flattens overlapping layers. Saving a Library pattern chooses one layer because a pattern has one tile per cell. No selection, clipboard or extra collision grid is saved in the project.

**A cell selection bounds the cell tools.** While a cell selection exists, Paint, Erase, Fill (all three modes), terrain and pattern brushes and side-view Collision change only the selected cells of the layers that the selection includes. On any other layer they change nothing. Without a cell selection, the map is the bound. The selection actions already target the selection: Fill selection, Erase selection, copy, cut, transforms and Replace with Selection scope. Paste and Library drops put content at the pointer, as Photoshop's paste and place do, and are not bounded; paste reports its cells as the new selection. Terrain resolution can still change the variant of an adjacent member cell outside the selection, because a variant follows its neighbours' membership; membership changes only inside the selection. `fill.keys` carries the bound as cell keys of its layer: the flood starts on one of them and visits no other cell. Commands receive the bound as detached data and never read editor state, so an agent that passes the selected keys gets the same result as the canvas.

## The bridge: import and reimport

### Readers

**Bounded acquisition:** individual PNG/JSON members are at most 8 MiB; PNG decoding is at most 4,096 pixels per axis and 16,777,216 pixels. ZIP input is at most 64 MiB, 2,048 entries, and 128 MiB inflated selected PNG/JSON data. Decoded working images follow the bounded reader-session lifetime; source and decode ceilings are unchanged. Invalid paths, duplicate normalized members, damaged required members and ambiguous identity block activation. Unsupported unrelated files are listed as skipped. These intake limits are separate from the Library page and image-part limits.

Each reader returns proposed Library records, and each fact carries its reader:

- the pixel reader for any PNG;
- the collision image reader, for a separate same-layout PNG;
- the Aseprite JSON reader;
- `kit.json` from `packs.py`;

Direct `.aseprite` and Tiled scene intake are unsupported ([supported features](studio2d-tech-spec.md#supported-features)). Any additional reader must emit these same normalized records.

A PSD enters through Aseprite. This is an art-tool conversion, not a promise of lossless support for arbitrary Photoshop effects, smart objects or adjustment layers. The supported profile must compare the exported pixels and metadata. Python is not required for the plugin import flow.

### Generating compatible artwork

**External generation brief.** The [artwork guide](studio2d-art-prompts.md#compatible-artwork-brief)
holds a provider-neutral brief and a small `studio2d.kit.v1` example for ground tiles
and independent decor. The plugin has no brief screen. Subject, style and tile
dimensions are the person's choices, not new project facts. The brief is text outside
the project; generation and pixel cleanup remain external. The optional
atlas-generation skill uses the same brief. It verifies actual output geometry before
describing it, rather than claiming that a requested layout was achieved. PNG alone
remains supported through normal cut review.

Kit grids become existing page grids and sparse tiles; named rectangles become
ordinary slices. Stable names retain import identity and explicit collision `none`
remains source intent. A generator's manifest is source metadata, not a saved atlas
document or a second set of cuts. Pixels do not imply terrain adjacency, collision,
depth or grouping. The basic brief creates paintable ground, not a terrain set;
auto-connecting terrain requires the existing explicit, verified topology mapping.
The kit reader does not currently accept terrain-set mappings. Metadata geometry
must be visually reviewed; initial metadata cut overrides remain unsupported, so
incorrect metadata is corrected externally or the PNG is imported without it for
cut review. These are the same import/activation paths for people and agents.

### Aseprite conversion boundary

**Acquisition details:** at most 4,096 source timeline frames; hash filenames use unique zero-based indices with no gaps. Character frame identity uses the original source frame, including when a reverse or repeated tag visits it more than once. Explicit user metadata resolves after inferred or painted geometry, so an explicit collision `none` is preserved. The accepted kit adapter reads the existing `studio2d.kit.v1` sheets, tile facts, sources, slices and frame records; it normalizes them into these same records and refuses unresolved character-facing assignments rather than guessing them.

**Supported profile `aseprite-json-v1`:** one JSON array/hash export and its named RGBA PNG page, exported at scale 1, unrotated, flattened visible art, with frame durations, `sourceSize`, `spriteSourceSize`, and slices/tags when present. Pick the JSON and PNG together or one ZIP containing both. Hash exports require unique keys plus an explicit numeric frame index (Aseprite's `{frame}` filename template); sort by that index, never by JSON object order or lexical filename. Arrays use array order. A hash with ambiguous indices is refused with “export JSON Array or include {frame} in the filename.” Multi-page files are separate qualified source members. Ignore Empty is off in the supported export recipe. Omitted trailing frames or hidden features that leave no metadata cannot be detected from flattened JSON alone; the profile is a declared export precondition, not a claim to reconstruct missing source data. No plugin-side PSD interpretation, layer blending, resizing or pixel cleanup.

Supported trim is a translation: `rotated=false`, `frame.w/h == spriteSourceSize.w/h`, and trimmed source bounds inside `sourceSize`. Extrusion/border pixels outside `frame` are ignored. Rotated packing, scaled exports, missing durations, detected gaps in numeric frame indices or out-of-range tags, conflicting dimensions and unresolvable page names are refused with an export-setting diagnostic. Fully flattened exports can be accepted as image art, but cannot prove which Photoshop/Aseprite effects produced them. Direct `.aseprite` binary/tilemap parsing is unsupported; a proposed reader must produce this same normalized Library contract.

An Aseprite cel belongs to a layer and a frame; it does not instantiate a slice. For each named slice at each timeline frame, take its latest key at or before that frame. No key yet, or a zero-width/height key, means an **empty** frame. It uses the last nonempty key’s logical size/pivot; before the first such key use that first key, and if none exists use sourceSize/default pivot. Frame/tag/key indices are zero-based in the file and must be in range; internal arrays are one-based. Repeated identical bounds may share one static frame slice. Frame IDs come from the qualified slice name plus original numeric frame index, never packed coordinates. An ordinary slice has one `clip`. Each source tag therefore creates a separately named slice owner for that clip, sharing the static frame slices with the other tag owners; it does not add a second clip dictionary to Slice. An explicitly mapped character instead owns multiple named clips in its existing `clips` dictionary. The qualified tag name maps to the owning clip fact and preserves its ID/key on reimport. Overlapping tags share frame slices. Without slices, the logical sprite canvas is the single owner. Without tags, import is static/frame Library art until the user groups frames; do not guess gameplay clips.

Let `S` be slice bounds in source-canvas pixels, `T=spriteSourceSize`, and `P=frame` in page pixels. Intersect `I=S∩T`. For a nonempty intersection:

```text
pixels.rect = (P.x+I.x-T.x, P.y+I.y-T.y, I.w, I.h)
pixels.size = (S.w, S.h)
pixels.trim = (I.x-S.x, I.y-S.y)
pivot = the slice key's slice-local pivot, or the logical default
```

For `P=(100,200,…)`, `T=(8,16,…)`, `S=(12,20,8,16)`, a fully contained slice becomes `(104,204,8,16)`. Clipping never moves the pivot; it changes only crop/trim. No intersection becomes `pixels.kind="empty"`, preserving logical size and frame duration. A 9-slice centre may be retained as optional slice `center:Rect` metadata in logical coordinates, constrained inside logical size. Map drawing does not invoke `ScaleType.Slice`, and no 9-slice editing UI is implemented. An empty frame draws no label; a removed/missing frame draws a placeholder. These are different states.

For character facings, import review maps explicit tag names/files to clip+facing; no suffix heuristic silently chooses them. Normalize to a common character canvas/pivot before accepting the character. Source pixels, their final composed alpha and collision evidence must agree for each normalized frame.

**Timing:** forward uses source order; reverse reverses it; unbounded ping-pong uses the Clip rule (reverse ping-pong reverses its base array). Tag repeat 0 means unbounded. Finite forward/reverse repeats expand into a `once` clip only when the result fits 128 frames. Thus 64 × 3 is refused before commit, with “expand/split this tag to at most 128 frames”; no truncation and no change to loop. Finite ping-pong tags are refused by this first profile unless exported as explicit forward frame sequences, because their endpoint/repeat semantics need a separate golden-export qualification. One-shot clocks start at authoritative state activation; loops use the shared epoch; culling/late join never restarts a clip. Near/hold triggers remain server-owned; a clip with near/hold uses a forward once track, so combining those modes with ping-pong is invalid.

### Reader order

Resolve reader proposals **before** comparing to Studio ownership. Priority is: explicit slice/tile user data and `<name>.hit`; painted collision; `kit.json`; pixel guess. Tiled is not a current reader. A `.hit` rectangle names exactly the qualified owner in its source member. It cannot resolve a same-named slice from another entry. At equal priority, identical values coalesce; differing values are a review conflict with both sources shown. There is no filesystem-order winner. Empty painted collision is an explicit off; absence of a collision input means no proposal.

### Identity

A source set is the chosen import record and all its selected members. Normalize member names to relative POSIX separators and remove `./`; reject absolute paths, `..`, controls and duplicate normalized names. Names are case-sensitive UTF-8 byte strings, with no lossy Unicode/case folding. The set fingerprint is SHA-256 of a canonical length-prefixed, byte-sorted list of `(memberName, byteLength, SHA256(bytes))`. Reader profile/version and settings are recorded separately and participate in the plan digest, so unchanged bytes with new settings still require review.

Encode source keys as canonical JSON arrays `[importId, memberName, kind, ownerName, localName]`; kinds distinguish page, grid tile, slice, frame, tag and character. Tag keys include their owner. Encode fact keys as canonical JSON arrays `[recordKind, recordId, pathComponent1, …]`; character clip names/facings are path components, never concatenated with dots. The imported name map binds each source key to one stable record/fact key. Sources use `["source",sourceId,…path]` at their one project home. These encodings avoid collisions from punctuation, `idle` in two ZIP entries, or a tag and slice with the same name.

Match exact qualified names first. For unnamed slices, use positive-area rectangle overlap in the **previous accepted source layout**, within the same member and unchanged slicing basis. Build a bipartite graph of old/new candidates; reuse an ID only when both endpoints have degree exactly one. Splits, merges, repacking of unnamed art, changed grids and ambiguous overlaps receive new IDs and tombstones for unmatched old IDs. Never greedily reuse an old ID twice. Named slices can move across page rectangles in the same qualified source without changing identity; changing their source member or name is removal plus addition because no explicit identity-remapping UI is implemented.

One definition is owned by one import source key. Identical PNG bytes can reuse an upload binding and decode cache, but **do not automatically share mutable definitions** across independent imports/settings. Reimport reuses the existing import ID; Import as new allocates new IDs even for equal bytes. Content sharing never silently grants two sources ownership of a page's facts.

### Cutting a page

The pixel reader uses the gutters, the transparent gaps between sprites, wherever it can. It follows the order that Godot and Unity use:

1. A JSON or `kit.json` that lists rectangles wins, because it is exact.
2. Gutters that repeat at a steady spacing give a grid. The reader proposes the cell size, the margin and the spacing, and a person confirms them. Godot calls these Margins and Separation, and Unity calls them Offset and Padding. Only cells that hold pixels become tiles, as Godot's "Create Tiles in Non-Transparent Texture Regions" does.
3. Sprites that sit off any grid are cut pixel by pixel along the transparent gaps. Parts within a small gap join one sprite, so a tree and a shadow near it stay together. Godot's Auto Slice grows each rectangle by 1.5 pixels, and Unity's Automatic slice cuts along the same transparent gaps. One-pixel components are retained by default; any cleanup is a visible review action.
4. A person merges, splits or draws rectangles in Import review.
5. On reimport, use the qualified identity and one-to-one overlap policy in [Identity](#identity).

**Changing cuts after import.** First import and later **Edit cuts…** use one visual workspace. Import proposes cuts from a picked source; Edit cuts opens the current Library page and its current cuts without picking or uploading a file. Reimport source remains a separate file-acquisition operation. A tile's ID is its page, column and row, so prepare still refuses a grid change that moves a tile used by a map, pattern, terrain set or clip. Outside source-backed activation it also refuses moving a measured tile's grid. Give used tiles a new grid by importing as new and explicitly replacing references, never by moving their identities.

The bound image is sufficient for displaying and manually choosing rectangles, not for claiming source-pixel evidence. `AssetService:CreateEditableImageAsync` has ownership/sharing and memory restrictions; readable asset bytes alone do not prove source equivalence. Automatic source analysis still needs decoded source pixels or sufficient previously accepted evidence. Studio never edits pixels.

**Reviewed Studio cuts.** Current rectangles remain ordinary Library slice `pixels` facts. Post-import edits pin Studio intent through `Overrides`; source bases, source fingerprints, names and upload bindings do not change. New pieces are Studio-authored slices, not invented source names. Their collection is derived from their page's import association when they have no direct source owner; this does not give the import ownership of their facts. No second cut document or membership store exists. An unchanged reimport retains these edits. Geometry review includes every slice using a changed page, including Studio-authored slices, so rebinding/repacking cannot silently pair new pixels with old manual geometry.

One-to-one edits retain IDs. Split/merge allocate fresh IDs, preserve originals that have known map/clip/character uses, and retire unused originals without reusing their IDs. Retiring an imported definition is an explicit Studio `removed` override, not a source deletion. Script strings cannot be proven unused; retirement never hard-deletes records. No placement, state, clip sequence or behavior binding is automatically redirected. The review reports preserved and affected uses. A reviewed geometry command validates the complete candidate and exact baseline, then commits once through native Undo. It does not expose arbitrary alpha editing or unreviewed binding changes.

Geometry changes invalidate crop-dependent evidence. Rebuild alpha only when accepted evidence proves both exact occupancy and the new full-opacity flag: occupied bits alone cannot prove full opacity. Otherwise omit the descriptor, retain unknown-pixel behavior, and show collision review when relevant. Preserve the page-space registration of one-to-one edits; new pieces have explicit None collision until chosen otherwise. Existing collision, trim, pivot and clip registration must remain coherent in the same review; never silently copy stale local geometry. Every crop still fits one bound part. Source analysis/repartitioning that needs unavailable pixels explicitly requests source acquisition; ordinary manual cut editing does not.

### Defaults from pixels alone

The pixel reader proposes geometry and defaults; it cannot infer every semantic Library fact. Import asks whether bare art contains Tiles, Objects or Animation. This is a reviewed reader recipe, not another Library kind. Tiles create existing sparse tiles; Objects create independent slice definitions; Animation creates existing static frame slices and a slice-owned clip. Metadata supplies defaults and retains supplied collision. Every guess stays editable.

**Mixed sheets.** One page may supply tiles, independent objects and animation frames together. A grid recipe's optional `roles` dictionary assigns a source-grid ordinal to `tiles`, `objects`, `animation` or `skip`; absent ordinals use the page's selected content. Grid cells may have prospective `cutEdits` for name, pivot and collision without changing tile coordinates. Independent rectangles may coexist with that grid, or supply an Objects/Animation page without a grid; each rectangle may select Objects, Animation or Skip. Tiles always retain the page's single grid and `(page, column, row)` identity. Merging or splitting selected non-tile grid cells skips their original slots and creates independent rectangles; it never moves tile IDs. Objects and static frames use the same page through existing crop records. Clips reference only chosen frames; a row/column without chosen frames produces no clip, and off-grid frames require explicit one-clip grouping. All geometry, timing, pivots and accepted facts retain their existing source-base homes. Omit `cutEdits` and rectangles from saved settings and reconstruct them from accepted bases; rectangle roles are reconstructed from qualified slice/frame identities. Changing a recipe must not silently discard mixed uses or retarget reviewed animation frames.

- the kind, by the rules of `sources.py` (`DECOR_COVERAGE`) and `packs.py` (`MAX_SPRITE_CELLS`): a fully opaque island is ground, a single square under 35 percent coverage is decor, anything else is a prop, and a prop over 256 squares becomes ground ([Units](#units));
- the pivot: the bottom center of the lowest opaque row;
- the suggested collision: the base under the lowest three opaque rows, as `sources.py` (`BASE_ROWS`) counts them. Bare art visibly starts at **None**, stored as explicit `collision="none"` when review is accepted. Suggested geometry is opt-in; its overflow never blocks an explicitly noncolliding import. Supplied metadata and manual per-cut shapes keep their existing reader priority. Library inheritance for previously authored unset collision is unchanged. On a side-view map a chosen default is worked out when the instance is used ([Two views](#two-views-top-down-and-side-view)).

Pixels alone cannot tell a wall from a prop, match tiles to terrain transitions, or group frames into a clip. Tags, an atlas JSON, a Tiled file, `kit.json`, a published template or a person give those facts. Studio never edits pixels, so generated art must arrive with a transparent background and whole pixels. Import review flags a page that has no transparent pixels. Cleanup, such as background removal and pixel snapping, happens in the art pipeline before import.

The plugin pixel reader (`PixelReader.luau`) reads the pixels that `PixelPNG.luau` (`PNG.decode`) decodes from the picked file's bytes, so decoding and geometry inference need no `EditableImage`. It implements the constants below. The optional offline `sources.py` / `packs.py` helpers preserve their art-pipeline contract; the plugin normalizes their `kit.json` through the same Library records and does not execute Python at import.

### Alpha evidence

Import from decoded source pixels computes two different facts. Occupancy is alpha **greater than zero** (any pixel can matter to side-view collision); full opacity means **every** pixel is alpha 255, including transparent logical trim margins. Preserve exact occupancy in the bounded Alpha blocks from Records, registered in logical owner coordinates. Empty slices have known-empty occupancy. Unknown/inaccessible source pixels have no descriptor and are never treated as empty or fully opaque.

A derived 4 × 4 majority mask may guide the player-occlusion cue only. An all-one majority mask can describe art that is half transparent. It cannot prove exact occupancy or make Merge destructive without a warning. For animation, compute evidence per static frame; side collision takes the pivot-registered union, and full-opacity proof requires every possible frame to be full. Pixel-only kind uses exact alpha coverage, not that mask.

Pixel reader constants are explicit: connected nonzero-alpha components use 4-neighbour connectivity; optional gap joining expands component bounds by 1.5 pixels before grouping and is shown as a proposal. Keep isolated one-pixel components by default (no automatic speck deletion). For grid proposals, collect transparent horizontal/vertical runs of at least one pixel, test constant-spacing sequences containing at least three gutters on each inferred axis, and retain candidates with positive cells and at most 4,096 positions. Rank by number of fully transparent repeated boundaries, then occupied cells covered; ties or a missing axis require manual grid review. These proposals never commit a grid by themselves. For Animation, a separate editable frame-size suggestion tests integer divisors of the page dimensions, at most 128 positions, including a full axis for a single strip. Rank by the sum of fractions of occupied adjacent pixel pairs crossed by repeated boundaries on each axis, adding 0.25 for an axis with no repeated boundary; ties prefer more frames, then width/height. Show at most eight, always as guesses. The user chooses one clip, clips by row/column, or edits explicit frame lists; pixels never decide clip grouping. Explicit rectangles win. Exact opaque art is ground; a footprint no larger than one 16 × 16 square with coverage below 35% is decor; otherwise prop, with footprint over 256 such squares proposed as ground. Review can override every semantic guess. For top-down prop base proposals, use occupied pixels in the lowest three art-pixel rows (y ≥ lowestOccupiedY − 2); apply the bounded shape-cover rule and flag approximations/overflow. The pivot is the bottom-centre extent of the lowest occupied pixel row. This refines the old Python cell heuristic without pretending pixels identify walls, terrain rules or clips.

### Collision from files

Art files can carry collision through a `collision` layer in a future `.aseprite` reader, a second same-layout PNG, or a qualified `<name>.hit` slice. Collision PNGs use a transparent background and nonzero alpha as painted collision, with no implicit color/luminance code; an opaque background means the whole region is painted and the preview says so. The collision image must match the art’s source layout/dimensions and frame registration. The plugin reads it and never uploads it. Use bounded compound geometry and explicit overflow handling from [Collision resolution](#collision-resolution). Aseprite JSON alone exposes no hidden layer pixels: export the collision PNG separately. Side view reads this geometry as occupied cells.

### Pixels and parts

Each page revision is uploaded and bound by ID, and every tile, slice and frame is a crop of its page. A page too large for one image binds as parts ([Images](#images)). A slice lies inside one part, because one `ImageLabel` crops one image. So when the plugin lists a page's parts, it puts each cut where no slice crosses it, at a cell start or, on a page with no grid, at any pixel, where such a cut exists. Import review flags a slice that still crosses a cut, and that slice cannot be placed until the art moves. When supplied through `kit.json`, a tile pattern becomes a Library source that you paint. Future direct Aseprite tilemap reading must use the same source record; it never imports a playable map.

**Reviewed upload.** Prepare exact parts **after** slicing, with the existing limit of 1024 pixels per axis and 64 parts per page. Every active crop fits one part. Copy the source RGBA pixels at integer coordinates; never resize art to make it uploadable. The draft's upload manifest names each qualified source member, its byte fingerprint, page ID, part rectangle and exact RGBA digest. Its digest is included in the reviewed import report. Starting a job freezes that reviewed source, recipe, fact choices, parts and creator consent. The five-minute lifetime and full project baseline still protect activation transactions and the compatibility `import_upload` step; they do not expire consent to publish unchanged source parts in a running job.

**Plugin-first import.** Acquisition, analysis, visual review, exact-pixel part preparation, publishing, binding and activation belong to the plugin. Humans and agents steer the same controller jobs. The ordinary workflow is a page list, persistent pixel canvas and contextual inspector: select Tiles, Objects or Animation before component analysis; metadata supplies its existing defaults. Show excluded/invalid members and required dependencies. Cuts, pivots, collision and a frame filmstrip with playback are visual controls; numeric precision remains available. Bare art starts at visible None collision. One Import action publishes in the background, validates bindings and automatically activates one Library transaction, then selects the collection. No second Apply action, unpublished placed art, mandatory companion, external cropper or dedicated MCP uploader is required. Asset Manager binding is an optional recovery path. Local plugin installation and the Studio **CreateAssetAsync Luau API** beta are prerequisites; an advertised adapter does not prove native API availability. Do not silently enable the beta or publish a test asset.

The versioned job interface provides `import_pick`, `import_start`, `import_status` and `import_resume`, with bounded summaries and the existing review/cancel/reconcile paths. `import_prepare` accepts initial recipes; legacy full-report and one-part `import_upload` remain compatible. Source transfer is deterministic tooling, not model-authored byte loops. The plugin runs one native upload at a time, at no more than 30 requests per minute, yielding between work units. One batch contains at most 128 parts, matching receipt retention. A native request already in flight cannot be revoked; record its result before cancellation takes effect. Release every temporary image instance, including on failure. Upload itself writes no Library, map, import base or Undo entry.

Before activation, reprepare against the current project with the returned bindings and revalidate all dependent maps. Keep frozen fact choices only when their reviewed nonbinding effects remain equivalent; changes to affected Library facts or newly affected consumers require grouped review with Keep Studio as the default. Unrelated map edits and elapsed upload time do not restart uploads. Binding readiness must come from image-bearing `ImageLabel` instances passed to `ContentProvider:PreloadAsync`, shared with editor diagnostics, as well as the existing dimensions and accessible source-pixel checks. Readable pixels alone do not establish rendering success.

Show the target creator before publishing. Default to the experience's User or Group owner, falling back to the logged-in Studio user only for an unsaved place with no owner. Explicit creator selection participates in receipt identity. Report engine permission and publishing failures beside the page; never fall back silently to another creator. Asset Manager and reviewed existing-ID binding remain available.

Bounded receipts in local plugin settings record the **external upload outcome**, not authored page ownership. Keep at most 128 receipts and 192 KiB, containing digests, rectangles, creator, outcome, returned asset ID and timestamp; no pixels or absolute disk paths. Persist an in-flight marker before publishing. A successful receipt can recover its ID after reselection of the same source and parts, for the same creator. Pending markers left by restart and uncertain engine outcomes require explicit reconciliation against Creator Hub or a verified existing ID; never retry them blindly, expire them or evict them automatically. Evict the oldest successful or definitely failed receipt when necessary, protecting every receipt selected by the active batch. Receipt storage failure stops publishing. Cancellation and native Undo never delete Roblox assets. A receipt does not establish asset delivery or moderation approval.

**Reader session.** Multiple picked files and folder ZIPs enter the same draft; the documented picker has no native folder selection. Preserve normalized ZIP directory identities, list unsupported and excluded members with reasons, and let review exclude pages. A required metadata dependency cannot be excluded silently. Excluding a previously imported page is a reviewed source removal with the existing tombstone rules. Retain bounded analysis in the draft: acquisition once, the decoded-image cache below, and at most 1,024 geometry/evidence results totaling 8 MiB, keyed by source and reader settings. Recompute affected results when settings change; release them on cancellation. Grid dimensions, margins, spacing, manual cuts, animation order and timing are editable. Accepted animation frames/timing and manual rectangles live in their existing source bases and Library records; omit those values from saved settings and reconstruct them for reimport, as for manual cuts.

**Decoded reader images.** The immutable acquired source batch owns one
shared cache for intake and its preview. Keep the active working image (within
the PNG decode ceiling, at most 64 MiB RGBA) and an LRU of reusable images totaling
at most 8 MiB RGBA and 32 entries. An active small image is the same buffer as its
LRU entry, not a copy. An oversized active image is not inserted in the LRU, but
repeated reads of that image reuse it until another image is requested. Release
the active reference before decoding a cache miss; failed decodes never become
cache hits. Scope keys to one immutable source batch, never reuse filename-only
entries after source replacement. Standalone preparation uses the same policy
for its own lifetime. Cancel/unload releases the owning cache with the draft.
These are retained-buffer limits, not a claim about all transient decoder,
caller or engine memory; the geometry/evidence budget is separate. Decode and
analysis may yield: overlapping completions for one key reuse an already retained
result and never double-count that key, its bytes or its eviction-order entry.
This applies to both decoded images and geometry/evidence results. Source-byte and pixel limits still apply.

### Picking the file

An import review retains its allocated IDs while settings, bindings and choices change. Apply accepts only an unexpired, ready plan with its reviewed digest and exact project baseline; it revalidates every dependent map and wire closure before a write. A draft retains source bytes only in plugin memory, within the intake budgets. Stored import settings omit the rectangles already owned by accepted source `Base` facts; manual cuts on reimport are reconstructed from those facts. Removed character clips retain their complete last accepted frames with `removed=true`. Changing an unnamed source ordinal to a new ID tombstones the old ID even when the ordinal string remains.

Studio gives the plugin a picked file's name and bytes, and no path. So a name cannot find a renamed file, and a fingerprint cannot find a changed one:

- Reimport is a command on an import in the painting column. It asks for the file and updates that import's record.
- Import of the exact source batch of an unfinished import job opens that job ([Draft and job lifetime](#picking-the-file)).
- Otherwise, Import of a file whose name matches an import record offers to reimport into it or to import it as new.
- The file's fingerprint says whether anything changed. The record keeps one entry for each page that the file gives, such as a ZIP entry, an Aseprite tileset or the sheet PNG.

**Draft and job lifetime.** Unstarted editor reviews retain discard confirmation for changed drafts and release their files on close. Once Import starts, dismissing progress does not cancel the job; explicit Cancel stops future upload and activation. There is no job list. A job's import window shows its progress and its next action: Resume, Retry upload, Reconcile or Cancel. Import opens an unfinished job's window before it picks files, so a person can still cancel a job whose exact batch has changed or is gone. It does so for the editor's own job, for a job with no draft, such as one a Studio restart interrupted, and, while the journal holds three unfinished jobs, for the oldest of them. A job with no draft has no review to show, so its window names the job's source members from its journal identities and offers Choose files… and Cancel import. The status line reports when a job finishes or stops, including a job that a Studio restart interrupted. Retain the one editor/two agent draft admission limits; an agent cannot consume the editor's slot. Unload releases pixels and file handles. A bounded local resume journal (at most three jobs and 512 KiB total) stores source fingerprints/qualified names, prospective recipe choices, stable draft identities, creator and progress, never pixels, credentials or absolute paths. It is not authored Library data. Picking a job's exact source batch again with Import reopens the job; after a restart it restores the job once the batch verifies. Changed sources start a new review. Reuse definite successful upload receipts; never replay uncertain outcomes. Completed/cancelled journals may be removed, but receipt uncertainty follows the upload receipt rules and cannot be discarded by cancelling a job. Accepted crops/animation/overrides still live only in the existing Library and import bases; the prospective journal is removed after activation.

### The merge

The Library owns the current value. `Imports.Base` owns the last reviewed source value. `Overrides` owns the separate fact that a Studio edit intentionally pins a value. Every explicit human/agent fact edit sets that intent, even when equal to the base or when deliberately clearing a fact. “Use file value” clears it and applies the last accepted base. Never infer intention from value inequality alone.

Base entries are `Presence`: `{present=false}` is a known source omission; a missing base entry means **no history**. Visit the union of proposed fact keys, prior base keys and explicit override keys; do not materialize every possible default for every tile. A source-provided default is still present. Compare structural values without dictionary-order sensitivity, including presence. Merge dependent geometry (page binding, crop, trim, logical size, frame registration and alpha) as a validated group; never independently accept a crop against an old image.

| Base/history | Studio intent/value | New file value | Result |
| --- | --- | --- | --- |
| Known | No override | Same or changed | Follow the new file value, including unset |
| Known | Override | File unchanged | Keep Studio without a conflict |
| Known | Override | Changed, equals Studio | Keep the value **and override intent**; no conflict |
| Known | Override | Changed, differs from Studio | Review conflict with Keep Studio selected; taking File explicitly clears intent |
| No history | Override | Any | Keep Studio; show differing proposed source facts |
| No history | No override, absent Studio value | Any | Proposed source value, listed in first-import review |
| No history | No override, equal stored value | Equal | Keep it; follow-file ownership may begin when review applies |
| No history | No override, different stored value | Different | Keep Studio selected in review; choosing it creates override intent |

Page `image` and `parts` are the exception: a binding that differs from the reviewed one blocks Apply until review binds it, whatever its override.

After Apply, advance each reviewed base to the source value even when the person chose Keep Studio; this records what was reviewed and prevents the same conflict repeating. Cancel, failed validation, stale plan or pending binding advances **nothing**. The source fingerprint, all accepted/rejected fact choices, overrides, tombstones and bindings activate in one project transaction. When a reader stops giving a fact, try lower-priority readers; if none gives it, the proposed value is known-unset. A deleted source record is handled as a tombstone before merging its fields.

Group proposed changes by source, fact and effect (e.g. “184 previously unset props become solid”), with counts, usage and drill-down. Never ask for 69,001 independent confirmations. Nonchanging rows remain collapsed; changing collision, geometry, removed art and Studio conflicts are expanded. The user can keep Studio for a group, which pins those facts—including intentional unset—or take file for a group. This is the import review's Apply action, not an additional approval protocol for ordinary edits.

**Geometry decisions in review.** Import review groups image binding, page grid/dimensions, tile coordinates/alpha, slice pixels/alpha/pivot and character frame registration by connected source pages. A group may follow the file or keep its current Studio geometry; mixing differing old/new members refuses activation even when the resulting rectangles happen to fit. A group containing new art may have no valid old geometry, in which case Keep Studio remains a draft and the diagnostic asks for File or Cancel. The existing Overrides store can pin these import-owned facts through a reviewed group choice; direct fact-edit commands still cannot fabricate pixels or alpha. Source bases advance only on the accepted transaction. Manual-cut settings are reconstructed from those bases, with optional semantic/collision choices retained there. Review exposes every fact through pagination, exact qualified page identities, explicit character/tag/facing/variant choices, and safe part-boundary suggestions. Reader labels distinguish pixel guesses, supplied geometry, collision images and explicit metadata.

**Bindings outside review.** An imported page is one that an import record's `Pages` maps. Its `image` and `parts` change only through Import review's image association, or back to the import's reviewed value. Prepare refuses every other change to them, from the editor or an agent, and names the reviewed path. A reimport reuses only the binding recorded in the import's `Base`, never the page's current binding. When the current binding differs from that reviewed one, review blocks Apply until the page is bound explicitly in review. That association becomes the reviewed binding and clears any Studio pin on the page's `image` and `parts`, so an older pin cannot keep the unreviewed image. A page that no import owns has nothing to review, so its binding stays a direct edit.

Other paths can still change a binding or a grid outside review, and each has its own boundary:

- Outside writes to the store stop editing; if the author continues, a changed binding blocks the next reimport, but a changed grid is not checked again.
- Native Undo and Redo, and Recovery's restore, return the store to bytes that Studio2D committed earlier, together with their import records.
- A direct grid edit that the grid guard allows, because it moves no used or measured tile, such as a grid on an imported page that has no tiles yet.
- Properties' Create a slice… and Create tiles from grid… add cuts without pixel evidence on any page; they change neither the binding nor the grid.

### Deletes and renames

A removed slice, tile or clip retains its stable ID/key, last accepted metadata and Studio intent. New missing-art placeholders activate with the transaction; no tombstone draws arbitrary pixels from a newly packed page. Referenced pages/alpha needed for collision stay reachable. A rename produces a tombstone plus a new record; no script/instance bindings transfer automatically. Replace can redirect compatible slice/tile references; replacing a clip is an explicit state/character mapping edit. Hard deletion follows the reference rules in Records. Tombstone previews list every known consumer and any facts that would become unused.

### Record keys in Aseprite

They sit in the `studio2d` user-data group. They are for art that a machine makes, and nobody types them by hand:

- a slice's kind, collision kind (none, solid, platform or ladder), playback and clip;
- `role` on a layer;
- `shapes` on a tileset tile.

Collision can also come from a `collision` layer or a `<name>.hit` slice.

## Requested bulk edits

The editor provides dialogs for [Replace and Merge](studio2d-guide.md#replace-artwork-and-merge-layers).
`Commands.luau` implements the operations defined here.

**Derived review facts.** Replace and Merge report the resolved collision contribution of each affected placement before and after, using the runtime's resolver: kind defaults, overrides, fitted and transformed shapes, deck footprints, and side-view cell occupancy. A difference warns about a changed contribution; overlapping art or an Open may leave the final map's blocked area unchanged. Include the art transform, sort point, animation and inactive-state effects. List indirect tile clips and terrain variants as well as slice/character clips and patterns as excluded Library dependencies. These are disposable preview results, never saved collision or art records. A presentation listener failure after commit cannot change a successful transaction into a failed receipt.

A tile's sort origin uses its crop's fit to the map cell and the placement's rotation/flips; absent origin means the tile's bottom centre. The renderer and preview use the same derived world point. Side-view ordering remains independent of this point.

- **Replace (`replaceArtwork`).** From/to are the same record kind (tile or slice) and both IDs resolve; the destination is active and bound. Scope resolves to explicit selection references, a tree subtree/layer, one map or all maps. Replace direct instance-state slice references in **all states** within scope, retaining IDs, keys, names, tags, properties, bindings, exits and world pivot `A`. Tile replacement changes matching cells, preserving transforms. A scope-limited Replace never mutates a shared Library clip/source because that would change unselected maps; indirect clip/source matches are reported as excluded dependencies, with the dedicated Library editor as their action. Inheriting collision follows the replacement; explicit state/instance overrides survive. Preview affected/inactive states, dimensions/pivots, collision, removed art, out-of-bounds extents and exclusions. Any locked affected record or invalid dependency rejects the whole selected scope; it is never silently skipped. One project commit/Undo covers the scope.
- **Merge (`mergeTileLayers`).** Select at least two adjacent sibling tile layers, supplied bottom to top, with the same parallax, effective band/Together context, visibility, and opacity. The bottom survivor retains ID, name and settings. At each local cell coordinate take the topmost present tile reference; transforms remain part of that reference. This drops cells; it does not flatten pixels. Preview every discarded tile and losing layer's tags/properties/presentation facts. An overlap warns unless exact alpha proves the top crop fully opaque, unanimated and at effective opacity 1; a majority mask never suffices. Changes to collision/sort/animation still appear even if pixels are opaque. Refuse noncontiguous layers, locks, incompatible settings, or surviving references to removed layer IDs. Reference redirection is allowed only when no duplicate layers or art-ownership conflicts result, and is part of the same preview. User Apply acknowledges the report digest; a stale digest re-prepares, without writes. Remove losing nodes/layers atomically and select the survivor. No silent merge of incompatible depth/composition.

## Roblox mapping

This section gives the storage, drawing, collision and input details behind the lifecycle table. The tech spec Section 3 lists every Instance.

### Storage

- The project is JSON in StringValues under `ServerStorage.Studio2DProject`, in chunks. Each write is one ChangeHistoryService recording.
- The map header holds settings and play data. Tree nodes, colliders, objects and cell chunks are separately bounded.
- The Stores table is the complete layout; no legacy palettes or elevation folders are emitted.
- Import records live in editor-only `Imports` format 2 folders with bounded pages.

### Runtime copy

- Game setup builds `ReplicatedStorage.Studio2D` from `Shared`, `Runtime`, `TileMap`, `World` and `Transport`. `Transport` holds the `Request` RemoteFunction and the `Changed` and `World` RemoteEvents.
- It copies `Studio2DSession` into `ServerScriptService` and `Studio2DClient` into `StarterPlayer.StarterPlayerScripts`. The server bootstrap turns off `CharacterAutoLoads`.
- The server sends each client only the map that it is on. `ReplicatedStorage` replicates, so every client also receives the code of the server half of `World` and `TileMap`, though never the project. Checks execute on the server and do not depend on code secrecy.
- Game setup runs when a person opens the plugin in a place with no engine, after one yes: "Make this a Studio2D game? This adds the engine and turns off Roblox avatars." After that, it installs or updates the engine whenever the saved maps need a newer one, and it shows a note. Roblox also asks once for each plugin for the Script Injection permission. The installer never replaces a folder that it did not create, or a script that someone edited. Normal use asks once.

**Readiness.** A matching version attribute is insufficient. Compare the installed runtime's complete names/classes/source inventory, enabled boot scripts and capability values with the package templates; missing, extra, disabled or changed code cannot report ready. Ordinary checks compare source identity without rehashing every script on each gesture. Before replacement, verify ownership and the recorded source hash of every existing script; edited/developer-owned content is preserved with a diagnostic. Failed setup restores the exact prior targets and cancels history. Boot failures and readiness timeouts display a client diagnostic, as well as logging details. Plugin DataModel selection follows the documented Test-connection branch before the Edit-connection branch. A delivery/allocation error cannot leave the automation worker running forever or permit an already executed operation to run again. Retained Set Dress recovery drafts are explicitly described as plugin memory until a project commit succeeds.

**Initialization.** A failed server or client startup releases its acquired connections, remotes and GUI before reporting failure. Server shutdown restores the prior avatar-autoload setting. The first player request passes only the start-map ID into travel; the optional spawn remains unset.

**Native transport lookup.** Server and client resolve `Request`, `Changed` and `World` with explicit child lookup and validate their RemoteFunction/RemoteEvent classes before acquiring callbacks or views. `Transport.Changed` is the Folder's inherited property signal in Roblox, so member indexing cannot identify the same-named RemoteEvent. Resolved handles are transient runtime references. The names, wire protocol and authored formats stay unchanged. Coordinator tests must preserve this native name collision and cover both server publication and client receipt; native startup remains a separate check.

**Editor read/lifetime boundaries.** Properties shows resolved defaults without saving them: an unset tile sort origin displays the crop's bottom centre, matching drawing and bulk review. A Library selection has one session owner; changing tabs, refreshing a panel or destroying the editor invalidates pending selection work and releases drag listeners. Yielding pickers/imports cannot restore a closed panel or mutate through an unloaded controller. These are disposable editor resources, never saved project facts.

**Partial construction.** A failed editor or dialog constructor releases every acquired widget, connection and preview image. Dialog cleanup belongs to that dialog, runs once, and cannot close a newer dialog. Closing the editor invalidates pending work before releasing resources. Import cut drags retain only the active gesture's listeners; focus loss cancels the gesture without adding a cut. These guarantees apply to error paths as well as ordinary close/unload.

**Gesture steps.** Release a gesture's resources when a panel, a dialog or the editor closes. This rule covers a step that fails while the gesture runs. A canvas gesture runs as steps: the press, which can run a first step at once; one step for each frame while the button is held; and the release. Dragging layers has frame and release steps.

- Each step runs inside the editor's error boundary, which catches the error and shows its first line on the status bar.
- A step that fails ends its gesture at once. The editor releases the gesture's input listeners, drops its preview and writes nothing, so the project is unchanged and the next press starts a new gesture.
- A commit that fails after the release writes nothing, by the transaction rule.
- A refusal that the editor expects is not a failure. A Fill click outside the map fills nothing, the gesture goes on, and the status bar says why.

The Import review's cut drag already releases its listeners before it reads the release, and its frame step only draws. These are editor session rules; no record, command or stored format changes.

### Drawing

Use culling and bounded pooling. A slice/static clip frame uses one crop with its logical trim and pivot transform. A crop must fit one bound image part. Empty frames allocate no image, tombstones/unavailable assets show placeholders, the editor names an image that does not load ([Images](#images)), and 9-slice UI rendering is unsupported. All drawables use the tree comparator for draw/pick consistency.

**Whole screen pixels.** Pixel art holds still only when each art pixel covers the same whole screen pixels in every frame. A `UDim2` offset holds a whole number, so Roblox cuts a fractional position or size, and it cuts the position and the size of one label separately. So the renderer gives Roblox only whole pixels:

1. **Play scale.** Play uses the largest whole number of screen pixels per art pixel that still shows `cellsHigh` rows: `max(1, floor(viewHeight / (cellsHigh × cellSize)))`. A view at least `cellsHigh × cellSize` pixels high shows at least `cellsHigh` rows and fewer than twice as many. A shorter view uses 1 and shows fewer rows, because a scale under 1 drops art pixels. The rule rounds down, not to the nearest whole scale, so every authored row stays visible; the nearest scale could hide a quarter of them.
2. **One snapped origin.** The camera origin is a whole screen pixel. The Play camera rounds the local player's anchor to a whole pixel, subtracts half the view rounded down, and clamps the result to the map. A map smaller than the view is centred on whole pixels. A parallax layer's origin is the camera origin times its parallax, rounded to a whole pixel.
3. **Whole edges.** The renderer rounds each edge of a label's unturned rectangle to a whole screen pixel, as `floor(edge × scale + 0.5)` with the edge first rounded to 1/1,024 art pixel, and subtracts the layer's origin. The label's size is the difference between its edges, and its AnchorPoint is (0, 0), so it covers exactly those pixels. Two tiles that share an edge round the same world value, so that edge lands on the same screen pixel at every camera position and zoom. They never leave a gap or overlap.
4. **Actors.** A player or another actor rounds its anchor first, then each edge's offset from that anchor. So its art moves as one piece and keeps its size. The Play camera centres the same rounded anchor, so the local player holds still on the screen while the map moves in whole pixels. The occlusion cue is a whole-pixel rectangle on that anchor.
5. **Turns and scale.** Roblox turns a label about its centre, and the renderer places that centre from the pivot transform, so no pivot Frame is needed. The unturned rectangle of a turned label has whole-pixel edges. A quarter turn of art whose sides differ by an odd number of screen pixels sits half a pixel off the pixel grid, and a free turn has no grid to sit on; both still move only in whole pixels. A scaled instance gets whole-pixel edges, so some of its texels can draw one pixel wider than others.
6. **Only drawing rounds.** Movement, collision, server checks and stored positions stay continuous. Culling uses the snapped camera. The rule uses the existing label path and adds no compositing and no Instances.
7. **Editor.** The editor keeps free zoom. Its canvas and its outlines (the map border, grid, selection, and the collision boxes that Collision mode shows) round in the same way, so tiles share edges at every zoom and a collision box covers its tile's pixels. At a fractional zoom some texels draw one pixel wider than others, and they stay fixed while the view pans. Walk preview keeps the editor's zoom and centres the walking body's rounded anchor as Play does, but it does not clamp to the map. Set Dress draws the live map with the editor's camera, and the Play camera returns when Set Dress ends. Transform handles mark points, not art edges, and keep their placement. Picking maps the pointer with the exact camera, so it is within one screen pixel of the drawn art.

**Unsupported optimization:** the current renderer does not merge chunks. Any proposed merged-chunk cache must prove equivalence and a measured benefit on macOS. It must satisfy these eligibility rules:

- Ground/Foreground art only, static throughout the clip/state, in a **contiguous interval** of the final draw order; no interleaved animated layer, player, World item or unrelated drawable.
- One parallax transform; integer art-pixel placement and grid-preserving rotations/flips; no unrepresented cross-chunk overhang. Clip overhang per chunk without double-compositing or fall back.
- Compose each input's tint and opacity **before** blending, in the same order as individual labels. Applying one opacity after merging overlapping art is not equivalent. Qualification must compare engine alpha/color behavior; unsupported combinations fall back.
- Accessible source pixels matching active bindings, enabled image APIs and successful allocations. An image that can draw by asset ID may still be inaccessible to `EditableImage`; preserve the crop renderer in that case.

A 16-cell chunk uses `16c × 16c` pixels and `1,024c²` RGBA bytes: 256 KiB at c=16. At c>64 it exceeds `EditableImage`'s 1024-pixel side limit and falls back. Permit at most four compatible draw groups per chunk; split groups around interleaved animation or leave those cells unmerged. “One image per chunk and band” is not an output guarantee.

Initial scheduler bounds: **8 MiB output pixels, 8 MiB source-pixel cache, 4 MiB scratch**, with engine overhead separately measured. Use LRU eviction and at most one 1024² scratch image; refuse/fall back before exceeding a bound. Nine chunks in two bands at c=16 already cost 4.5 MiB of output before source/cache overhead. Roblox documents one displayed editable-image update per frame: schedule at most one newly displayed/update result per frame, prioritize visible chunks, and keep labels until the matching revision is ready. An edited merged group switches to labels immediately; stale jobs are discarded by map/Library revision. Do not show a stale composite while waiting.

Required comparison scenes include interleaved animation, partial opacity, changed parallax, an edit while a job is queued, chunk seams, source access failure, allocation failure and repeated travel. Enable merging by default only if the Mac certification workload improves p95 frame time against the 16.7 ms requirement while keeping bounded resident memory; otherwise ship the equivalent label path. `CanvasGroup` is a separate screen-space composition mechanism with its own memory/resolution behavior, not a substitute for this proof.

### Collision

Roblox physics is not used. The client and the server's check share the rules of the map's view. A top-down map moves with `Movement.luau` (`Movement.top`) against `CollisionField.luau` and the order of rule 7. A side-view map moves with `Movement.luau` (`Movement.side`) against cell kinds.

### Player input

Play and the editor's Walk preview turn keys into the same movement intent. One shared table names the player's actions and their keys, and one rule says when a key is held. Movement code reads keys only through that table, `PlayerInput.luau` (`PlayerInput.bindings`, `PlayerInput.intent`).

| Action | Keys | Use |
| --- | --- | --- |
| Move | Up: W or Up. Down: S or Down. Left: A or Left. Right: D or Right | Intent x is right minus left and y is down minus up, each −1, 0 or 1. `Movement.luau` (`Movement.top`) scales a diagonal to length 1 |
| Jump | Space | Side view jumps when the hold begins (`Movement.luau` (`Movement.side`)) |
| Interact | E | Each new press sends one interaction, in Play only |

A key is held from the press that begins it until that same press ends:

1. A press is one `InputObject` from its `Begin` state to `End` or `Cancel`. Roblox can deliver one press to more than one GUI object, and it can use the same keyboard `InputObject` again for a later press of the same key. A second delivery of a held press counts once. A new `Begin` after the press ends is a new press. Object identity alone never decides this.
2. An end clears a key only while the ending object holds it. A late end of an earlier press cannot clear a newer press of the same key.
3. Focus loss clears every held key. Play also clears them on travel and when Set Dress turns on or off.
4. Play reads `UserInputService.InputBegan` and `InputEnded`. It ignores processed input and input while a text box has focus.
5. The Walk preview reads `GuiObject.InputBegan` on the editor window and each press's `InputObject.Changed`. A plugin widget does not get `UserInputService` keys, because that service expects the game window to have focus. Neither path polls `UserInputService:IsKeyDown`.

The keys are code, not saved data. The Player record keeps clips and bodies only, and the editor has no rebinding UI. A later rebinding feature, for example Input Action System instances that the runtime installs, moves this one home; it never adds a second. Roblox's guide shows the Input Action System (`InputContext`, `InputAction`, `InputBinding`) in game clients during Play. The pages checked do not describe its action state in Edit or in a plugin widget, so the Walk preview cannot depend on it.

### Edits from Play

Set Dress is Studio-only and has one authoring owner for a Play session. The plugin owns the UI; the server owns validation and the accepted journal. Other test clients can play/view the edits but cannot write that journal. Concurrent Team Create authoring is not qualified.

1. At Play start the Edit plugin captures baseline project/Library/map revision tokens and a manifest fingerprint. A handshake ties a fresh session ID to the place, plugin session and selected author client. The Studio-only bridge acknowledges protocol version/capabilities before any tool becomes writable. Prove this with one transform and return receipt before relocating panels.

   The native lifecycle authority is `StudioTestService.EditModeActive`, which observes whether a test is running from the Edit DataModel. `RunService:IsEdit()` alone describes the calling DataModel. Capture on leaving Edit, retry a lost hello, and permit the return commit only once `EditModeActive` is true. A disappearing client or lost final Stop message cannot grant write permission. A complete received draft is acknowledged as received; “saved” requires the Edit transaction receipt.
2. Maintain an **authoring overlay** from baseline plus dress operations separately from the live gameplay document. Each accepted gesture records sequence/operation IDs, semantic read/write field paths, authoring before/after values, observed live before/after values, affected node IDs and scoped inverses (the overlay restores its authoring before-values; the live map restores its own observed before-values). Whole live-document snapshots are not dress Undo records. The overlay is ephemeral derived state, not another saved model.
3. Apply only the gesture's changed fields to the live document, conditional on the observed live values. Gameplay changes to other fields survive. If gameplay or another dress action changed a touched field, return a conflict; do not overwrite or rewind it. Undo applies the scoped inverse with the same checks; Redo reapplies its delta. For example, undoing a prop move leaves a separately opened door open. Parent moves include each affected follower/collider in the gesture footprint once.
4. Replayable dress commands are pure existing map authoring operations (transforms, cells, states, tree and collision). Import, image binding, Library definition edits, map creation/deletion and installation remain Edit-only; the same panels show their unavailable state during Play. A state chosen solely to preview gameplay is a preview, not an authored command. Only an explicit authored initial-state edit enters the journal.
5. **Save and Lock** freezes the journal and sends format 2: session ID, author ID, save sequence, payload hash, baseline revisions/fingerprint, normalized authoring operations and field preconditions by map. At most 4 MiB/1,024 accepted gestures per draft; hitting the limit requires saving/stopping or undoing, never truncation. `Framing.luau` (`Framing.split`, `Framing.accept`) carries part index/count, total bytes and SHA-256; missing/duplicate/reordered parts are buffered/validated before acknowledgement. Retry the same ID/hash; a different hash is refused. No request can write Edit while Play is running.
6. After Stop, compare against the Edit baseline. Disjoint changes may rebase by field precondition; changed/deleted touched records, changed Library semantics or version/geometry changes are conflicts and preserve the draft. Validate all maps together, then commit through one project transaction. A native Undo reverts the entire save. Advance the saved journal boundary only after the commit receipt; a partial map save never succeeds. A delayed retry cannot reapply a saved/undone journal.
7. Stop without Save and Lock, cancel, a lost bridge or an incomplete payload changes no authored Project bytes. An unsaved draft may be offered from plugin memory after Stop; it is not automatically persisted into the project. Plugin unload discards unacknowledged in-memory drafts and never claims they were saved. A fully received Save draft may be kept under editor-only `ServerStorage.Studio2DDrafts/<sessionId>` for recovery, with its baseline and hash; it is never a runtime Library/map or a payload made from gameplay state. The transaction receipt removes it after success.

**Set Dress toggle.** The plugin runs in the Edit DataModel and in each playtest client; its copy in the playtest server does nothing. The client copy owns Set Dress, so only that copy turns it on and off, and only during Play. Three routes reach it:

1. The Studio2D toolbar button. In Play it reads Set Dress, and it is the visible home.
2. Cmd+Shift+8 on macOS or Ctrl+Shift+8 on Windows, in the game view or the editor window. The check reads the modifiers from the key's own `InputObject` (`IsModifierKeyDown`), and it also accepts the modifiers that the editor holds.
3. A Toggle Set Dress plugin action. Only the client copy creates it, so its ID cannot collide with the Edit copy, and the editor releases it when it closes. Studio has no API for a plugin's default shortcut. A person binds one under File › Customize Shortcuts while a playtest runs, and Studio keeps the binding by action ID.

When a person binds the same chord to the action, one press can arrive by two routes, so the toggle ignores a second request within 0.25 seconds from any route, even a new press (`Editor.luau` (`Editor:dressKey`, `Editor:toggleDress`)); this is the one exception to the shared held-key rule. F8 is not used: it is Studio's Run shortcut, and on Apple keyboards it is the Play/Pause media key unless Fn is held. Turning Set Dress on or off writes nothing.

The server exposes the SetDress RemoteFunction only under `RunService:IsStudio()`. Every request checks the handshake owner, session, sequence, command allowlist and current receipts; published play has no dress endpoint. `PluginConnectionService` delivery and native recording behavior still require their named implementation tests. The contract is decided; those tests are not passed by this document.

**Delivery recovery.** Edit accepts only a complete draft received through its current bridge, or a retained receipt. Hold one prepared save plan while native history is busy; retry that plan without allocating a new transaction. Retain at most 128 save receipts; an evicted draft cannot be replayed without a currently received pending draft. Clear that pending draft only on a commit receipt. Runtime network publication happens after the authoritative commit and cannot turn it into a failed authoring result. Actor updates carry the current travel epoch, map revision and animation-clock sequence; a client reloads a snapshot when an announced change remains missing, including a lost final patch or travel notification. Failed initial snapshot load closes the incomplete client view and reaches the visible startup diagnostic. These are transient delivery records only.

### Images

- Each page is uploaded with the locally loaded plugin's `AssetService:CreateAssetAsync(EditableImage, Enum.AssetType.Image, creator)` or with Asset Manager, and bound by ID. Roblox moderates images; Studio2D does not claim to read moderation status.
- Studio2D's import/binding baseline is 1024 pixels per part, at most 64 parts. Reviewed slicing precedes exact-pixel part preparation, and a slice lies inside one part. This is not a universal Roblox upload limit: Roblox's texture specifications describe support up to 4096 × 4096, while `EditableImage` is limited to 1024 × 1024.
- Roblox differs from Godot in three places, and none of them is the cut itself:
  - pixels are uploaded and moderated, and Studio2D currently binds parts at its 1024-pixel baseline;
  - Roblox cannot watch a file for changes, so reimport means picking the file again;
  - uploads create new immutable bindings through reviewed intake; combining unrelated images into a new atlas and replacing asset versions in place remain unsupported. An external art tool packs an atlas before import.

**An image that does not load.** Roblox can refuse to deliver a bound asset, and Studio cannot read an asset's moderation status. So the editor asks Roblox for each image and part that a page binds, once for each asset ID in a plugin session, with `ContentProvider:PreloadAsync` on temporary image-bearing `ImageLabel` instances, not bare URI strings. Intake uses the same adapter, and every instance is destroyed after success or failure. The callback reports the final `AssetFetchStatus`; accessible pixel bytes alone do not establish delivery. For `Failure` or `TimedOut`, the canvas still draws the missing-art placeholder, and the editor names the image:

- The status bar names the page, the part when the page has parts, the asset ID and the status. It gives the next action: check the asset's moderation status in Creator Hub, or select the page (Select page, on anything cut from it) and rebind it, with Binding and grid… › Adjust binding… for an imported page or Binding and grid… for any other page.
- Properties of the page, and of each Library item cut from it, shows the same text. In the painting column, each item cut from that image, and the page itself when nothing is cut from it, says that its image did not load.
- `diagnostics` returns the same findings, so agents see them.

A rebind to another asset ID is checked again. The result is plugin session state: no record, command or stored format changes. A published game's client draws only the placeholder.

### Menus

Menus, pause screens and a HUD are the game's own ScreenGuis, drawn above `PlayerGui.Studio2DMap`. The plugin supplies no pause/menu system. A developer’s local menu does not pause the shared server world. A HUD reads the facts that it shows through the [gameplay API](studio2d-tilemap-api.md), for example an interact press's target and a slice's image ([query details](#gameplay-and-command-details)).

## Persistence and compatibility

### Persistence

No general scene converter or unsupported-format migration is implemented. Refuse unsupported containers without writes. Test exact pack/unpack and wire round-trips, dependency closure, stale/failed transaction rollback, native Undo/Redo and interrupted-write recovery of the supported formats. Change a format only when a demonstrated data requirement needs it.

**External-scene assessment.** A read-only inventory may classify an external scene and propose salvage into these records. It is not a runtime reader or an advertised conversion capability. Any eventual adapter must emit ordinary Library/map records through the existing validation and transaction boundary, account for every source item, and explicitly resolve facts the source does not contain. Conversion provenance belongs in its bounded import/assessment receipt; it must not introduce a second saved object, collision or hierarchy representation. A scene’s visual resemblance to a known example is not evidence that its data format is compatible.


## How to change this map

Update the relevant rule before implementing a changed behavior or record. Keep one
home for each fact, and explain conflicts with existing rules in the PR. Fixes that
implement an existing rule need a regression, not a new model rule.

Changes to this page or the architecture's [Supported features](studio2d-tech-spec.md#supported-features)
and [Editor principles](studio2d-tech-spec.md#editor-principles) sections include a
short explanation in the PR: the concrete problem, sections searched, why existing
rules are insufficient, rules preserved or replaced, where each fact lives, and
related cases checked. Wording or consolidation changes explain how they preserve
the rules. No separate historical log is required.

Keep test results in the PR, not in this reference.

## Appendix: prior art

### What each tool gives the model

The plugin reads PNG/ZIP, Aseprite JSON and `kit.json`. Direct `.aseprite` and Tiled scene files are unsupported. Photoshop, Godot, Unity and LDtk are design references: Studio2D copies their ideas and reads none of their files. Nothing from any of them loads at Play.

| Tool or format | Import | Edit | Play |
| --- | --- | --- | --- |
| Aseprite | The source with the most facts: slices, pivots, 9-slice centers, tags, frame durations, tilesets, tile user data and a painted `collision` layer. It is optional, because any PNG works. A PSD enters through Aseprite | Its words name the Library: tileset, tilemap layer, slice, tag, cel, group and user data | — |
| Photoshop | — | How composing feels: the layer list, groups, the eye and the lock, layer opacity, and moving, turning and scaling a placed object. A tile layer is a pixel layer. "Extract to new artwork layer" is Layer via Cut. The layer model follows ag-psd's `Layer` and psd-tools' layer kinds. An instance is a smart object layer, one source with many placed copies, and it can lock its position. An active selection bounds painting and filling, as it does in Photoshop. Studio takes no pixel tool | — |
| Godot | The grid cut, with margins and separation, and the grid proposed from the gutters, with a tile only where a cell holds pixels. A fixed ID beside a content fingerprint, as in the `.import` file | Data on each tile (`TileData`) and its sort point (`y_sort_origin`). One scene tree in which a child follows its parent (`Node2D`). Collision from each tile's and each object's own shapes | — |
| Unity | The Sprite Editor's cut for sprites off a grid, and its overlap rule that keeps their IDs when the image changes. It adds no record | — | — |
| Tiled | Reference for tiles, properties, terrain, collision and animation; no direct importer | — | — |
| LDtk | — | Reference for typed entity fields and limits; typed character definitions are unsupported | — |
| `kit.json` | Tile facts and Library sources, and slices. It is the art pipeline's contract, `studio2d.kit.v1` | — | — |
| Roblox | Image assets | Storage in the place, and Undo | Everything that runs. [The lifecycle](#the-lifecycle-import-edit-play) gives each Instance |

### Prior-art concept map

"—" means that the tool has no counterpart. Photoshop has no counterpart for one object's state: a layer comp is a snapshot of the whole document's layers.

| Concept | Aseprite | Photoshop | Godot |
| --- | --- | --- | --- |
| Project | — | — | Project |
| Import record | `.aseprite`, or its sheet PNG and JSON | `.psd`, opened in Aseprite | Source file and its `.import` file |
| Page | Sprite-sheet PNG export | — | `Texture2D` |
| Tile | Tileset tile and its user data | — | Atlas tile and its `TileData` |
| Slice | Keyframed annotation: bounds, optional 9-slice center and pivot; converted to page crops | Smart object source, a linked file | `AtlasTexture.region` with a sprite offset/pivot policy |
| Library source | A region of a tilemap layer | — | `TileMapPattern` |
| Collision | A `collision` layer, or a slice named `<name>.hit` | — | `CollisionShape2D`, and tile physics polygons |
| Clip | Tag: from, to, direction, repeat, and frame durations | Timeline frames | `SpriteFrames` animation |
| Character sprite | A tag for each clip, or one file for each clip and facing, as the Ruined Temple pack has (`Cultist1_Walk.png` is 6 frames by 4 rows) | Timeline frames | `SpriteFrames`, the whole library, played by `AnimatedSprite2D` |
| Terrain set | Tile user data, as a hint | — | Terrain set and peering bits |
| Map | Sprite canvas | Document, or one artboard | Scene |
| Map settings | — | — | `Camera2D` for the camera. `CharacterBody2D.motion_mode` is a movement analogy: Floating for top-down, Grounded for side view; it does not determine rendering |
| Platform and ladder | — | — | A one-way collision polygon on `TileData` for a platform. No ladder type |
| Tree | The layer tree | The Layers panel | The scene tree |
| Folder | Group layer | Group | `Node` |
| Tile layer | Tilemap layer, with flip and diagonal bits | Pixel layer | `TileMapLayer` with cell atlas transform flags; `Parallax2D` for scrolling |
| Instance | Cel placement is an analogy only: a cel belongs to a layer/frame and does not instantiate a slice | Placed layer, a smart object copy, and its transform | `Sprite2D`, or an instanced scene |
| Follower | — | Linked layers (`linkGroup`) | Child `Node2D` |
| State | A tag or a slice for each state | — | `AnimationPlayer` animation |
| Opacity and tint | Layer and cel opacity | Opacity, fill | `modulate` |
| Lock | Editable, Lock movement | `protected`: transparency, pixels, position | Lock, in the editor |
| Spawn | — | — | `Marker2D` |
| Player | — | — | The player's scene: `CharacterBody2D`, `AnimatedSprite2D`, a collision shape and a script |
| Exit | — | — | `Area2D` that changes the scene |
| Behavior binding | — | — | A signal connected to a method |
| Collider | — | — | Block: `StaticBody2D` with a `CollisionShape2D`. Open: — |
| Blend modes, masks, effects | 19 blend modes | Blend modes, masks, effects, adjustment layers | Materials |
| Properties | User data, the `studio2d` group | — | Custom data layers |
| Tags | — (Aseprite's tag is a clip) | — | Groups (`Node.add_to_group`) |
| Character type | — | — | A scene script's `@export` fields, and a group |
| Reference image | Reference layer | — | — |
| Edit and Undo | Undo history | History panel | Editor undo |
| Edit during Play | — | — | Remote scene tree |

## References

- **Aseprite:** the [file format spec](https://github.com/aseprite/aseprite/blob/main/docs/ase-file-specs.md), [JSON exporter](https://github.com/aseprite/aseprite/blob/main/src/app/doc_exporter.cpp), [PSD reader](https://github.com/aseprite/aseprite/blob/main/src/app/file/psd_format.cpp), and [command-line reference](https://www.aseprite.org/docs/cli/), for `--sheet`, `--data` and `--sheet-pack`. [The supported profile](#aseprite-conversion-boundary) bounds interoperability; these links alone do not establish lossless conversion.
- **ag-psd:** [`src/psd.ts`](https://github.com/Agamnentzar/ag-psd/blob/master/src/psd.ts): `Layer`, `LayerAdditionalInfo`, `PlacedLayer`.
- **psd-tools:** the [layer API reference](https://psd-tools.readthedocs.io/en/latest/reference/psd_tools.api.layers.html).
- **Photoshop:** Adobe's page on [smart objects](https://helpx.adobe.com/photoshop/using/create-smart-objects.html), which covers Replace Contents, and a Photoshop shortcut reference for Layer via Cut.
- **Selections:** Adobe's [selection basics](https://helpx.adobe.com/ph_fil/photoshop/how-to/selection-tools-basics.html) tutorial says that with a selection active, adjustments affect only the selected area of that layer, and "the same is true if you were to apply a filter, paint, fill, copy, or make other edits." Aseprite's [Edit menu](https://github.com/aseprite/docs/blob/main/edit-menu.md) documents Fill as filling the active selection, apart from its Paint Bucket tool. These are design references.
- **Godot stable documentation:** the class reference for [`TileData`](https://docs.godotengine.org/en/stable/classes/class_tiledata.html), [`TileMapPattern`](https://docs.godotengine.org/en/stable/classes/class_tilemappattern.html), [`CharacterBody2D`](https://docs.godotengine.org/en/stable/classes/class_characterbody2d.html) and [`SpriteFrames`](https://docs.godotengine.org/en/stable/classes/class_spriteframes.html), and for `TileSet`, `TileMapLayer`, `Marker2D`, `Area2D`, `Parallax2D` and `StaticBody2D` on the same site; the [import process](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/import_process.html); [Using TileSets](https://docs.godotengine.org/en/stable/tutorials/2d/using_tilesets.html) and [Using TileMaps](https://docs.godotengine.org/en/stable/tutorials/2d/using_tilemaps.html); [GDScript exported properties](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_exports.html); and the Auto Slice code in [`texture_region_editor_plugin.cpp`](https://github.com/godotengine/godot/blob/master/editor/scene/texture/texture_region_editor_plugin.cpp).
- **Unity:** the Sprite Editor's [automatic slicing](https://docs.unity3d.com/Manual/sprite/sprite-editor/automatic-slicing.html): Automatic, Grid By Cell Size, and the Smart method.
- **Tiled:** the manual pages on [editing tilesets](https://doc.mapeditor.org/en/stable/manual/editing-tilesets/) and on [terrain](https://doc.mapeditor.org/en/stable/manual/terrain/).
- **LDtk:** the editor reference page on [entities](https://ldtk.io/docs/general/editor-components/entities/) and their custom fields.
- **Roblox:** the engine reference for [`AssetService`](https://create.roblox.com/docs/reference/engine/classes/AssetService), [`EditableImage`](https://create.roblox.com/docs/reference/engine/classes/EditableImage), [`CanvasGroup`](https://create.roblox.com/docs/reference/engine/classes/CanvasGroup), [`PluginConnectionService`](https://create.roblox.com/docs/reference/engine/classes/PluginConnectionService) and [`File`](https://create.roblox.com/docs/reference/engine/classes/File), which has a name, a size and its bytes, and no path; and the DevForum announcement [Introducing Plugin Script Modification Permissions](https://devforum.roblox.com/t/introducing-plugin-script-modification-permissions/877312), the permission that Studio's Plugin Management calls Script Injection.

- **Editable image access:** the creator-docs source for [`EditableImage`](https://github.com/Roblox/creator-docs/blob/main/content/en-us/reference/engine/classes/EditableImage.yaml) lists who may load an image asset with `CreateEditableImageAsync` and says the call throws otherwise; [`AssetService`](https://github.com/Roblox/creator-docs/blob/main/content/en-us/reference/engine/classes/AssetService.yaml) says the call returns `nil` when the editable memory budget is spent; the DevForum announcement [EditableMesh and EditableImage Now Support Shared Assets](https://devforum.roblox.com/t/editablemesh-and-editableimage-now-support-shared-assets/4578818) added explicitly shared assets. These sources describe permission, not pixel identity.

For [Player input](#player-input): Roblox's [Build Studio widgets](https://create.roblox.com/docs/studio/build-studio-widgets) (Gather user input), the [Input Action System](https://create.roblox.com/docs/input/input-action-system) guide, and the engine reference for [`InputObject`](https://create.roblox.com/docs/reference/engine/classes/InputObject), [`InputBinding`](https://create.roblox.com/docs/reference/engine/classes/InputBinding) and [`UserInputService`](https://create.roblox.com/docs/reference/engine/classes/UserInputService). Anaminus's note [Keyboard InputObjects](https://anaminus.github.io/blog/briefs/202306272255/) (2023-06-27) reports that keyboard objects are reused per key while one input source has focus. It is a third-party observation, not Roblox documentation.

Roblox's [texture specifications](https://create.roblox.com/docs/art/modeling/texture-specifications) describe a general texture limit distinct from the `EditableImage` limit.
