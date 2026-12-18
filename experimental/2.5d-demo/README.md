# 2.5D Demo

A 2.5D pixel-art RPG on Roblox: pixel sprites and pixel-art textures in a lit 3D diorama, with a fixed field camera,
turn-based battles with a dodge-and-parry timing bar, co-op for up to four players, weather, and an end-of-demo switch
to a painted storybook look. It is built on Roblox's own 3D engine, not a 2D engine, so every character is a
billboard in the 3D world, and most of the work is making those flat sprites look like they belong in a lit scene.

Its characters play on **AnimatedImage** and **AnimationPlayer** instead of a scripted flipbook, and it compares three
ways to light a sprite side by side:

- **Unlit billboard**: an AnimatedImage on a BillboardGui, drawn as painted.
- **Baked light**: the same AnimatedImage, with each frame also painted lit by a campfire from the front, back, left
  and right (from the sprite's normal maps). The client blends those paintings by where the fire stands, frame-locked
  to the base clip, and casts each character's silhouette along the ground.
- **Lit quads**: the sprite's sheet on a MeshPart with a SurfaceAppearance and a normal map, lit by the engine.

AnimatedImage and AnimationPlayer are in Early Access. Where the client has no AnimationPlayer (the mobile app, for
now), characters draw as lit quads, the billboard step steps the sheets' frames instead, and baked light can't show.

The battle effects are made in three.js and baked to flipbooks (`tools/fx/three`), which play on the game's own
flipbook player, since AnimationPlayer cannot mirror a clip yet.

## Open it

Build the place from this folder and open `2.5D-Demo.rbxl` in Studio:

```sh
rojo build place.project.json -o 2.5D-Demo.rbxl
```

The file is the whole game, and nothing in it is tied to the original experience (no place or group ids, data
stores or purchases), so you can publish it to your own account as it is. It names the Roblox Resources group's
asset ids (see [Art and asset ids](#art-and-asset-ids)). In Edit the lighting is Studio's default: the game sets each
area's light from `src/shared/Look.json` when it runs.

To edit the scripts live, open the place, run `rojo serve` from this folder (port 34875, set in
`default.project.json`) and connect from Studio's Rojo plugin.

Press **Play**. Pick a class at the start, then:

| Key | What it does |
|---|---|
| 7 | Go to the painted strip (a concept painting cut into parallax layers) |
| 8 | Go to the campfire cave, the lighting comparison |
| 9 | Back to the starting town |
| 0 | Step every sprite through unlit billboard, baked light and lit quads (the caption names each) |
| B | The bag |
| T | The tour: travel to any area and switch the sprite lighting (or tap Tour at the top right) |

A goblin in the fields that sees you shows a "!" and gives chase; when it touches you, a battle starts. Stairs, the
brook or a long run lose it. In a battle, press when a line sweeps into the gold zone to parry or strike hard.

Your turn starts on the stage: pick a goblin or an ally first, then the command list opens for it. Flee leaves the
battle; after a flight or a defeat the party stands back from the goblin, out of its sight.

| | Keyboard | Gamepad | Touch |
|---|---|---|---|
| Pick a target | Left / Right, then Space | D-pad or stick, then A | Tap a goblin or an ally |
| Choose a command | Up / Down, Space; Q goes back | D-pad or stick, A; B goes back | Tap a row; tap Back or the stage to go back |
| Strike | Space as each line crosses the gold | A | Tap as each line crosses the gold |
| Defend | F parries in the gold, Space dodges in the blue | RB parries, B dodges | Tap anywhere; the lower-left button switches Dodge to Parry for that attack |

The game plays on a phone: the battle layout shrinks to fit, and the Dodge/Parry button shows only while a goblin
attacks you (it goes back to Dodge for each attack).

## What's here

| Path | What it is |
|---|---|
| `src/client`, `src/server`, `src/shared` | The game. `client/AnimatedSprites`, `SpriteView` and `BakedLight` are the sprite and lighting code. |
| `src/shared/Battle`, `src/shared/Adventure` | The battle rules and the demo's systems (classes, quest, bag, crafting), pure Luau. |
| `areas/` | The world's areas, dressed by hand in Studio. |
| `place/snapshot/` | The rest of the place: the sprite quads and the post effects. |
| `assets.json` | Every asset id the place names: its type, a name, and the file it was uploaded from or what made it. |
| `art/` | The source art behind those ids, and the generators' inputs. |
| `tools/` | The generators that paint the rest of the art (`tools/build_art.py` runs them) and the effects bake (`tools/fx`). |

## Art and asset ids

The assets are owned by the Roblox Resources group and are **Open Use**, so you can use the ids in `assets.json` in
your own experiences; the third-party sounds keep their creators' terms.

177 of the art files (the world's surface maps, the soft twins, the UI pieces and portraits, the character
atlases and AnimatedImage files) are painted by generators, so they are not in git. Build them with:

```sh
python3 tools/build_art.py          # Python 3 with Pillow and numpy; about a minute
python3 tools/build_art.py --check  # builds into a scratch folder and compares with art/generated.json
```

They come out pixel for pixel as uploaded. The battle effects' sheets (`art/fx`, not in git either) come from a
three.js bake, which needs Node and Chrome and takes about ten minutes:

```sh
cd tools/fx/three && npm ci && node shoot.mjs --bake all && cd ../../..
python3 tools/fx/flipbooks.py       # packs art/fx and the layout in src/shared/FxArt.json
```

A fresh bake matches the uploaded sheets to within 2 of 255, a GPU's rounding. The game plays the uploaded ids in
`FxArt.json`, which the packer keeps as they are. The rest of `art/` is source: the characters' sprite sheets and
their normal maps (`art/sprites/<character>/quad`, which the atlases, the AnimatedImage and the baked light are made
from), the prop cards and surface tiles the generators start from (`art/kit`), the portrait busts, the world palette,
the canopy's shadow mask, the vignette and the storybook textures. So are `areas/` and `place/snapshot/`, which were
made in Studio: the areas, the sprite quad prefabs and the post effects.

## How it was made

The code and tools were written with an AI coding agent working against a live Studio, with a developer directing,
playtesting and dressing the areas by hand.

## Credits

The weather is ported from Roblox's
[Weather Island](https://github.com/Roblox/resources/tree/main/experiences/weather-island) sample (MIT), credited in
each ported file. The battle effects are drawn with [three.js](https://threejs.org) (MIT). The sounds are from the Pro
Sound Effects, APM and DistroKid libraries in the Creator Store, under their creators' terms.
