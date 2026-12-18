# Studio2D editor guide

New to the plugin? Start with [installation and your first map](../studio2d/README.md).
This guide covers editing, limitations and troubleshooting.

## One Library, independent placements

The **Library** holds artwork shared by all maps. A **page** is an imported image,
a **tile** is one grid cell, and a **slice** is a named rectangle such as a chair.
Characters add animation clips and facings.

Placing art creates an independent **instance**. Two chairs can use the same slice
while having different positions and states. Editing the shared slice changes its
copies; moving a chair changes only that chair. A map's **Layers** tree organizes
tile layers, instances, folders, colliders, and reference images.

## Find and place artwork

Use Terrain, Objects, and Characters to choose an art type. Search narrows the
Library by name, tag, or collection, and accepts multiple words. A search also
lists the animation frames it matches. Collections identify imported source sets;
their arrows collapse or expand them without changing your selection, and a search
temporarily reveals matches. Widen the Library column to fit more cards in a row.

Properties holds the commands for the selected art. A page with nothing cut from
it lists under its collection. To reach a page that has cuts, select a tile or
slice cut from it and choose **Select page**. The page's Properties hold
**Binding and grid…**, **Create a slice…** and **Create tiles from grid…**.
Select a page, or a tile or slice cut from it, and choose **Edit cuts…** to cut
the page visually. Select a tile and choose
**New terrain set…**, or select a slice and choose **New character…** to make it
the character's first frame.

Choose **Organize artwork…** in Properties, or right-click artwork, to label the
selected Library items or the source artwork of selected placed copies. These
groups use artwork tags, so one item can belong to several groups without
duplicating its art or changing its import source. They are separate from folders
of placed layers. Search for a group's name to list its artwork.

Choose a tile, pattern, or terrain set to paint. Choose an object or character and
use **Place** to add copies. Use **Move (V)** to select an existing copy; drag from
empty canvas to select several. **Snap** is optional for object placement.
Folders organize placed layers; they are not a second copy of the Library.

| Task | Shortcut |
| --- | --- |
| Select and move objects | V |
| Select painted cells | M, in Terrain |
| Paint / erase / fill | B / E / G |
| Sample artwork | I |
| Edit collision | C |
| Pan / zoom | WASD or H / Z; Space-drag temporarily pans; Shift speeds up WASD |
| Frame current selection | F; fits selected content inside half the viewport |
| Undo / redo | Cmd/Ctrl+Z / Shift+Cmd/Ctrl+Z |
| Duplicate | Cmd/Ctrl+J; Alt/Option-drag also duplicates |
| Group / ungroup | Cmd/Ctrl+G / Shift+Cmd/Ctrl+G |
| Fit map / actual-size view | Cmd/Ctrl+0 / Cmd/Ctrl+1 |
| Copy / cut / paste painted cells | Cmd/Ctrl+C / X / V; Shift+Cmd/Ctrl+V pastes in place |
| Deselect | Cmd/Ctrl+D |
| Move selected cells to a new layer | Shift+Cmd/Ctrl+J |
| Transform handles | Cmd/Ctrl+T |
| Merge selected tile layers | Cmd/Ctrl+E |
| Move layers down / up | Cmd/Ctrl+[ / ] |
| Smaller / larger brush | [ / ] |
| Nudge selection | Arrows; Shift moves ten units |
| Zoom out / in | Cmd/Ctrl+minus / plus |
| Hide / show panels | Tab |
| Cancel gesture or leave current mode | Esc |

The **?** control lists shortcuts. Text fields keep their normal editing keys.
Delete applies to the current selection: selecting collision deletes the shape,
not its artwork. Each authored gesture is one Undo step.
Studio2D clears Explorer's selection when you use its editor, so Studio shortcuts
cannot accidentally delete project storage. If another tool changes that storage,
editing stops and explains how to Undo or review the change.

## Import and reimport

**Import**, the first row of the Library list, accepts PNGs, ZIPs, kits, and
Aseprite JSON with its PNG pages. Select related files together. The plugin prepares and uploads image parts after you
review the cuts and upload creator; no separate uploader is required.

Use **Tiles** for regular grids, **Objects** for props, and **Animation** for frame
sequences. Suggestions are starting points, not knowledge of what a building or
character is. Before importing, check cut boundaries, pivots, animation order, and
collision. Keep collision at **None** when you do not want the art to block movement.

You can correct cuts on that same screen. After an import, the Library list shows
the new collection, expanded. To return to the cut workspace later, choose
**Edit cuts…** in the Properties of the page, or of a tile or slice cut from it. Draw or resize rectangles, split or merge
cuts, and review the effect on existing placements before applying. This changes
the cut definitions, not the uploaded image.

Drag a selected cut's yellow edges or corners to resize it. **New cut** starts a
separate rectangle: drag across the artwork, release, then adjust its handles.
Split shows a divider before you click; both pieces stay selected. Esc cancels an
unfinished gesture. Precision fields are available for exact rectangles.

Animation previews play locally before upload, with Play/Pause, scrubbing, timing
and frame ordering. The bottom action is **Import**, **Reimport** or **Save cuts**.
Draft Undo/Redo affects only the review; saving makes one project Undo step. Splits
and merges preserve originals that existing placements still use and report them.

If kit or Aseprite metadata supplies incorrect initial cuts, correct that metadata
or import the PNG alone for visual cutting. Imported cuts can be adjusted afterward.

Use **Reimport…** when the source artwork itself has changed. Select the source
files again, review differences, and preserve intentional Studio overrides.
Removed source art keeps its identity as a placeholder instead of silently
becoming a different object.

Closing the import window does not cancel a running upload. The status line
reports when it finishes or stops. To return to it, choose **Import**: the
import window opens again before you pick any files, and shows **Resume**,
**Retry upload** or **Reconcile…** when the upload needs one. After Studio
restarts, **Import** opens **Unfinished import**, which names the files. Choose
**Choose files…** and pick the same files to resume, or **Cancel import** if the
files changed or are gone. Cancel and Undo do not delete assets already
published to Roblox. Keep originals for reimport or recovery.
See the [artwork contract](studio2d-art-prompts.md) for preparing sheets and kits.

## Collision and depth

A top-down map has three depth bands:

- **Ground:** below the World folder; always beneath players.
- **World:** objects sort with players by their bases or feet.
- **Foreground:** above the World folder; always over players.

Drag a layer to change its position in the tree. An object nested under another
object follows its parent's movement. **Together** keeps an eligible World folder
in one depth group. Leave objects with unrelated bases separate.

Use **Collision (C)** to edit Block and Open shapes independently of the art.
Block always blocks; Open clears underlying instance or tile collision, but does
not cancel a Block shape. Eye and lock controls do not switch collision off.
Side-view collision uses occupied cells rather than top-down shapes.

Editing collision on a placed copy changes only that copy. **Use Library collision**
removes its override; **Apply to all copies** changes the shared definition after
checking all of that copy's states. Properties shows how many copies follow the
definition. **Collision needs review** means shapes are guessed from bounds; use
**Shapes** on the definition or **Collision details…** on the copy to review them.
Choose Draw Block, Draw Open, Draw on this copy or Draw on all copies before dragging.

For an arch, put blocking shapes on the supports, leave room for the player's
whole body, and set the artwork's base at ground contact. The top will cover a
player behind the arch. Walking both on and under the same bridge is not supported.

## Replace artwork and merge layers

**Replace** on the contextual task bar swaps a tile for another tile, or a slice
for another slice. Choose the selection, a layer, this map or every map. Review
the affected count, geometry and collision changes before Apply. Placements keep
their identity and behavior; references inside shared clips or patterns are listed
separately rather than changed outside your chosen scope.

**Merge layers** combines selected tile layers. Review overlapping cells and any
layer settings that would be lost. Incompatible settings or references prevent the
merge. Both actions apply their entire scope as one Undo step.

## Characters, behavior and travel

Select **Player** at the top of **Characters**, then choose the player sprite,
movement clips, facings, and body size in Properties. **Walk (P)** previews movement and collision in the editor;
Studio **Play** runs the actual game.

Use instance states for different appearances and collision behavior. **Code
hookup** connects an instance to interactions using its stable ID. Exits connect
maps through named destination spawns. The server controls travel and gameplay
state. Use the [gameplay API](studio2d-tilemap-api.md) to write quests, combat, or
other game-specific rules in your own scripts, kept in a
[game repository](#game-repositories).

**Code mode** dims unselected art and shows bindings and unresolved references in
Properties. It changes only the view, not saved visibility or opacity. Esc returns
to normal editing while keeping the selection.

**Copy brief for an agent** is optional: it copies the selected object's context
for an assistant and sends nothing automatically. The same editing commands are
available through the UI and the [authoring protocol](studio2d-agent-protocol.md).

## Set Dress and saving

During Studio Play, click **Set Dress** on the Studio2D toolbar or press
Cmd/Ctrl+Shift+8. You can edit the live map in the same window. One client owns
those edits; other players continue playing. Import and Library changes wait for
Edit mode.

Dress Undo reverses your authored fields, not unrelated gameplay changes. To keep
the edits, choose **Save and Lock**, then stop Play. The Edit plugin checks for
conflicts and saves the affected maps together. A draft is not saved until that
commit succeeds. Ordinary Stop does not save live gameplay changes.

In Edit mode, changes are stored inside the place. Use Studio's normal Save to
save them to disk or Roblox. The map-name menu's **Recovery…** reports interrupted
transactions or retained Dress drafts; inspect its explanation before proceeding.

## Where the data lives

`ServerStorage.Studio2DProject` holds the saved Library and maps. Game setup adds
the runtime under `ReplicatedStorage.Studio2D` and two startup scripts. During
Play, each client receives only its current map and required artwork definitions.
The map is drawn as GUI images, with movement and collision calculated in Luau.

These are Studio2D records, not a conversion of arbitrary Roblox Parts or GUIs.
For an existing project, open it on a saved copy first.
For implementation details, see the [data model](studio2d-data-model.md) and
[technical reference](studio2d-tech-spec.md).

## Game repositories

Keep each game's code in its own repository, outside the Studio2D checkout. One
installed plugin can then serve several games, and no game depends on the
plugin's source tree.

Studio2D owns the instances that game setup installs, listed in
[Runtime copy](studio2d-data-model.md#runtime-copy), and the saved project in
`ServerStorage`. The rest of the place is yours. Maps and the Library stay in the
place; change them with the editor. Do not copy the runtime into your repository,
because game setup installs and checks it.

To keep scripts as files, sync them with [Rojo](https://rojo.space). Put this
`rokit.toml` in the game repository, then run `rokit install` there:

```toml
[tools]
rojo = "rojo-rbx/rojo@7.7.0"
```

This `default.project.json` adds three folders next to the Studio2D instances:

```json
{
  "name": "my-game",
  "servePlaceIds": [0],
  "tree": {
    "$className": "DataModel",
    "$ignoreUnknownInstances": true,
    "ServerScriptService": {
      "$className": "ServerScriptService",
      "$ignoreUnknownInstances": true,
      "Game": { "$path": "src/server" }
    },
    "ReplicatedStorage": {
      "$className": "ReplicatedStorage",
      "$ignoreUnknownInstances": true,
      "GameShared": { "$path": "src/shared" }
    },
    "StarterPlayer": {
      "$className": "StarterPlayer",
      "$ignoreUnknownInstances": true,
      "StarterPlayerScripts": {
        "$className": "StarterPlayerScripts",
        "$ignoreUnknownInstances": true,
        "GameClient": { "$path": "src/client" }
      }
    }
  }
}
```

- `$ignoreUnknownInstances` on the DataModel and each service keeps Rojo from
  deleting instances that the project does not list, such as the runtime and the
  saved project. Do not give a service a `$path`, and do not name a folder after a
  Studio2D instance.
- Git does not keep an empty folder, and Rojo stops with an error when a `$path`
  folder is missing. Commit at least one script in each `src` folder.
- Publish the place, then replace `0` in `servePlaceIds` with its place ID. Rojo
  then refuses to sync this project into any other place.
- Give each game a unique `name`. Rojo's **Auto Reconnect** matches a place to its
  last project by name.
- Rojo serves on port 34872 by default. To sync two games at the same time, add a
  different `servePort` to one project and enter that port in the Rojo plugin.
- Keep `*.rbxl`, `*.rbxlx` and their `.lock` files out of Git. The maps live in
  the place, which Studio saves.
- Record the Studio2D version that you tested the game with.

Start `rojo serve` in the game repository, then click **Connect** in the Rojo
plugin. With the Rojo setting **Auto Reconnect** on, later sessions connect when
the published place opens, if `rojo serve` is already running. By default, Rojo
asks you to accept the first sync of each Studio session when the place and the
files differ. To accept syncs to a place that `servePlaceIds` lists without a
prompt, set **Confirmation Behavior** to **Unlisted PlaceId**. Edit synced scripts
in their files; by default Rojo does not copy Studio edits back to disk.

If your game needs a generic feature that the [gameplay API](studio2d-tilemap-api.md)
lacks, request it for the plugin instead of copying plugin code into the game.

## Limitations

Studio2D is experimental and desktop-only. Installation currently covers macOS;
Windows, simultaneous Team Create editing and published-game performance are
untested. Test larger maps and player counts with your game. No art pack is included.
Combat, quests, HUD and menus are your own game code; the
[Hollowmere example](../example/hollowmere/README.md) shows one way to write them.

Import accepts PNG/ZIP, kits and Aseprite JSON exports, not native `.aseprite` files
or Tiled scenes. PNG publishing needs the **CreateAssetAsync Luau API** Studio beta
and permission to publish for the chosen user or group. See the architecture for
the full [supported feature list](studio2d-tech-spec.md#supported-features).

Visual artifacts have been reported after traveling between maps; the cause is
still under investigation.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| Plugin missing or update not visible | Check Studio's Plugins Folder, run `dev.py doctor` from the checkout you built, then save and restart Studio. Do not use **Save and Reload Plugin**; it can replace the new file with the old loaded copy. |
| PNG upload unavailable | Enable **CreateAssetAsync Luau API**, restart Studio, and check publishing permissions. |
| Upload interrupted | Choose **Import**. Use **Resume**, or **Reconcile…** to associate an existing upload when asked. After a restart, choose **Choose files…** and pick the same files, or **Cancel import** if they are gone. |
| Art missing in Play | Check the experience's access to the uploaded image assets. |
| Play fails to start | Check the start map and Studio Output. Open **Recovery…** for setup problems. |
| Existing project will not open | Open a saved copy and read Studio Output. Do not change format numbers or delete project containers. |
| Play edits disappeared | Use **Save and Lock** before stopping Play. Ordinary Stop discards Play changes. |

Report a problem with reproduction steps,
expected and actual behavior, Studio/OS versions and relevant Output or screenshots.
Say whether it happens in Edit, Walk or Play. Do not attach credentials, private
places or artwork you cannot redistribute.
