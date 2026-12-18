# Hollowmere

A small top-down action RPG built on Studio2D: a village, the Elder's house, a wood and a
cave, with NPCs, quests, four kinds of monster and a boss, XP and levels. Every image is drawn by
the Python in `art/`; nothing comes from an outside pack.

![Hollowmere in Play](hollowmere.png)

| Folder | Contents |
| --- | --- |
| `project/Hollowmere.Studio2DProject.rbxm` | The saved Studio2D project: the Library and the four maps |
| `game/` | The game's scripts (Rojo project): quests, NPCs, monsters, combat, HUD |
| `art/` | The art: `make_art.py` paints every page and writes `art/out/hollowmere.kit.json` |
| `art/seasons/` | Palette rules that recolour the pages for autumn, winter and spring |
| `maps/` | The map builders: each map is Python that writes Studio2D operations |
| `tools/` | Drives Studio's MCP bridge for the map builders |

The game uses only the public [gameplay API](../../docs/studio2d-tilemap-api.md). Its rules
live in `game/`, never in the plugin.

## Play it

1. Install the plugin ([Getting started](../../studio2d/README.md)).
2. Open a new place. Right-click `ServerStorage`, choose **Insert from File** and pick
   `project/Hollowmere.Studio2DProject.rbxm`.
3. Open Studio2D and run **Game setup**. It installs the runtime under
   `ReplicatedStorage.Studio2D`.
4. Sync `game/` with Rojo (`rojo serve game/default.project.json`) and connect.
5. Press Play.

The project's images belong to the group that uploaded them. If the maps draw placeholders
in your place, give your place its own copy of the art: in Studio2D, choose **Reimport** on
the Hollowmere import and pick `art/out/hollowmere.kit.json` and the six `rpg-*.png` pages.
The plugin uploads them as your place's owner and rebinds the pages. Every map, slice and
character keeps its ID.

## Change it

- **Art:** edit the painters in `art/` and run `python3 art/make_art.py` (needs numpy and
  Pillow). Reimport as above. Pivots, collision and depth come from `hollowmere.kit.json`;
  edits you make in Studio survive a reimport ([the merge](../../docs/studio2d-data-model.md#the-merge)).
- **Maps:** paint and place in the Studio2D editor, or edit the builders in `maps/`. A builder
  run needs Studio's MCP bridge and a Library dump from your own place:
  1. `export STUDIO2D_STUDIO=<id from python3 tools/studio_mcp.py list>`
  2. `python3 tools/studio_mcp.py request '{"command":"project"}'` returns an artifact; fetch
     it with `tools/fetch_artifact.py` into `state/project-1.full.json`.
  3. `python3 tools/write_ids.py`, then `python3 maps/build.py preview` (offline images) and
     `python3 maps/build.py send`.
- **Game rules:** edit `game/src`. Each kind of value has one file:
  - `shared/Config.luau` holds the numbers: hearts, levels, swords, each monster's stats,
    the boss fight and the quest rewards.
  - `shared/Constants.luau` holds the names that the scripts compare, such as quest steps
    and the keys of map objects. The keys must match the saved maps.
  - `shared/Types.luau` holds the types that more than one script uses.
  - `server/DialogueLines.luau` holds what the villagers say, and `server/Messages.luau`
    holds the other words that the HUD shows.

## What it does not do

- Nothing is saved between sessions: XP, gold and quest progress last one server session.
  A game that keeps them writes its own DataStore code.
- No phone or touch input; Studio2D is desktop-only.
