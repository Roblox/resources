"""Read a whole art pack into one kit of facts: sprites, collision, masks,
playback and characters.

    python3 studio2d/tools/artkit/packs.py --pack local/<pack folder> --out local/kits/<kit name>

The human steps match Unity's and Godot's: pick the pack, then review one
summary. Every fact has a default, as Unity's Aseprite importer and Godot's
"create tiles automatically" do:

- Every PNG sheet is sliced by alpha islands (`sources.py`): each island's
  base, whether it blocks, its 16-bit masks, and whether the pack's Tiled
  maps place it whole (a prop) or in pieces (a structure).
- An island that the pack's maps draw only on surface layers (named ground,
  floor, road, grass and so on, and not wall, fence or brick) is ground: it
  never blocks and is not a sprite. Ground and path tile sets have soft edges,
  so without this a road edge reads as a structure, as a fence does.
- An island placed in pieces is a structure, whose tiles block one by one,
  only where the maps draw it on a wall layer (wall, fence, brick). A fully
  opaque island that the maps draw on a wall layer is a structure however it
  is placed: a brick face or a cliff strip. Elsewhere,
  such as a big tree drawn over two layers, it is a sprite that blocks at its
  base.
- An island of more than 256 cells (16 x 16) is terrain, such as a whole
  coastline, not a sprite.
- Islands that appear only as later frames of a Tiled clip are animation
  frames, not sprites. A PNG laid out differently from its Tiled sheet takes
  each island's facts from the island with the same pixels there.
- Sheets of effects, ground detail, water and animals (smoke, fire, cracks,
  spots, grass, water, birds, cats) never block.
- An animated sheet whose name says it holds trees rustles when a player comes near
  (`near`), and doors, chests and levers open while a player is near
  (`hold`). Everything else keeps looping.
- Tiled tile animations become clips, and tiles of one island that step in
  lockstep form one clip.
- Aseprite files under `Characters/` become characters: the file name gives
  the character, the state and the facing, the file gives the durations, and
  a layer named `shadow` becomes an on-or-off variant. The pivot is the
  bottom centre, Unity's default. Other Aseprite files become animated props.
- `Objects_separately/*.png` are one sprite each, with numbered variants
  grouped by name.

The kit holds facts, not pixels. Sheets keep the pages the plugin's pack
import made (an import never repacks pages), and
the kit names each sheet by its file name and pixel size. A character's
frames point into the pack's own PNG export, which the Aseprite frames must
match; a state with no matching export is listed under `skipped`.

Do not commit a pack's pixels, which can be third-party art: write the kit under
local/, which git ignores.
"""

import argparse
import hashlib
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

import numpy as np
from PIL import Image

import aseprite
import sources

FORMAT = "studio2d.kit.v1"
FACINGS = ("front", "back", "left", "right")
SHADOW = "shadow"
PLAYBACK = (("tree", "near"), ("door", "hold"), ("chest", "hold"), ("lever", "hold"))
DECOR = ("decorative", "crack", "spot", "smoke", "fire", "grass", "water", "bird", "cat", "trap", "spike")
SURFACE = ("ground", "floor", "road", "path", "grass", "spot", "plate", "surface", "detail", "water", "bridge", "stair", "site", "pool")
WALL = ("wall", "fence", "brick", "column", "statue", "house", "box", "elevated", "cliff", "roof", "platform")
MAX_SPRITE_CELLS = 256


def words(stem):
    return [word for word in re.split(r"[_\s]+", stem) if word]


def character_name(path):
    """(character, state, facing) from `Cultist1_Walk_front.aseprite`."""
    parts = words(path.stem)
    facing = parts.pop().lower() if parts[-1].lower() in FACINGS else "front"
    return parts[0], "_".join(parts[1:]).lower() or "idle", facing


def variant_group(stem):
    """`Bones_shadow1_12` and `Bones_shadow1_4-1` are variants of `Bones_shadow1`."""
    return re.sub(r"_\d+(-\d+)?$", "", stem)


def plain_key(stem):
    return sources.sheet_key(re.sub(r"_without_shadow$", "", stem))


def plugin_key(stem):
    """The plugin's sheet key (KitFacts `Kit.key`): underscores to spaces,
    trimmed, ASCII lowercase, as Luau's string.lower does."""
    text = stem.replace("_", " ").strip(" \t\n\r\f\v")
    return "".join(c.lower() if c.isascii() else c for c in text)


def has_word(key, words_to_find):
    """Whole words or their plurals: "trees" matches tree, "catacomb" is not cat."""
    found = {word.rstrip("0123456789") for word in re.split(r"[^a-z0-9]+", key.lower())}
    return any(word in found or word + "s" in found or word + "es" in found for word in words_to_find)


def surface_layer(name):
    """A Tiled layer players walk on: named as a surface, and not as a wall."""
    return has_word(name, SURFACE) and not has_word(name, WALL)


def surfaces(pack):
    """(map, layer) pairs that are surfaces. A layer with Tiled's default name
    ("Tile Layer 6") says nothing, so its place decides: below the map's first
    wall layer it is a surface, as a rug on the floor is."""
    result = set()
    for tmx in sorted(pack.glob("Tiled_files/*.tmx")):
        names = [layer.get("name") or "" for layer in ET.parse(tmx).getroot().iter("layer")]
        first_wall = next((i for i, name in enumerate(names) if has_word(name, WALL)), len(names))
        for index, name in enumerate(names):
            unnamed = re.fullmatch(r"(tile )?layer \d+", name.strip().lower()) is not None
            if surface_layer(name) or (unnamed and index < first_wall):
                result.add((tmx.stem, name))
    return result


def surface_cells(placed, surface_layers):
    """Sheet cells that the pack's maps draw only on surface layers."""
    layers = {}
    for map_name, _u, _v, column, row, *rest in placed:
        layers.setdefault((column, row), set()).add((map_name, rest[0] if rest else ""))
    return {cell for cell, names in layers.items() if names <= surface_layers}


def decor_sheet(key):
    """Effects, ground detail, water and animals never block."""
    return has_word(key, DECOR)


def playback(key):
    for word, mode in PLAYBACK:
        if has_word(key, [word]):
            return mode
    return None


def source_id(text):
    return re.sub(r"[^A-Za-z0-9_.-]+", "_", text).strip("_") or "sprite"


def mask_hex(alpha):
    """Every cell's 16-bit mask, 4 hex digits per cell, rows from the top. An
    empty cell is 0000, so a clear cell never hides a player."""
    rows, cols = alpha.shape[0] // sources.CELL, alpha.shape[1] // sources.CELL
    found = sources.masks(alpha)
    return {
        "columns": cols,
        "rows": rows,
        "hex": "".join(f"{found.get(f'{c}:{r}', 0):04x}" for r in range(rows) for c in range(cols)),
    }


def rgba(png):
    with Image.open(png) as image:
        return np.asarray(image.convert("RGBA"))


def clips(pack):
    """Tiled tile animations per sheet key: {sheet: {tile id: [(tile id, ms)]}}."""
    found = {}
    files = sorted(pack.glob("Tiled_files/*.tsx")) + sorted(pack.glob("Tiled_files/*.tmx"))
    for path in files:
        if "копия" in path.name:
            continue
        root = ET.parse(path).getroot()
        for tileset in root.iter("tileset"):
            name = tileset.get("name")
            if name is None:
                continue
            for tile in tileset.iter("tile"):
                animation = tile.find("animation")
                if animation is None:
                    continue
                frames = [(int(f.get("tileid")), int(f.get("duration"))) for f in animation.iter("frame")]
                found.setdefault(sources.sheet_key(name), {})[int(tile.get("id"))] = frames
    return found


def lockstep(animated, columns, islands):
    """Group animated tiles of one island whose frames move together.

    Two tiles step in lockstep when they have the same durations and every
    frame of one is the same offset from its tile as the other's. Tiles that
    are empty in the first frame, such as the cells an opening lid rises into,
    form one run with the touching empty tiles that step the same way. A run
    joins the clip beside it that steps the same way, when there is exactly
    one such clip; beside two clips or none, the run is a clip of its own."""
    owner = {}
    for number, island in enumerate(islands):
        for c, r in island["cells"]:
            owner[(c, r)] = number
    steps = {}
    for tile, frames in animated.items():
        c, r = tile % columns, tile // columns
        shifts = tuple((f % columns - c, f // columns - r) for f, _ in frames)
        steps[(c, r)] = (shifts, tuple(ms for _, ms in frames))
    parent = {cell: cell for cell in steps}

    def root(cell):
        while parent[cell] != cell:
            parent[cell] = parent[parent[cell]]
            cell = parent[cell]
        return cell

    first = {}
    for cell, step in steps.items():
        if cell in owner:
            parent[root(cell)] = root(first.setdefault((owner[cell], step), cell))
    def beside(c, r):
        return ((c + 1, r), (c, r + 1), (c - 1, r), (c, r - 1))

    alone = [cell for cell in steps if cell not in owner]
    for c, r in alone:
        for near in beside(c, r):
            if near in steps and near not in owner and steps[near] == steps[(c, r)]:
                parent[root(near)] = root((c, r))
    runs = {}
    for cell in alone:
        runs.setdefault(root(cell), []).append(cell)
    for run_root, cells in runs.items():
        clips_beside = {root(near) for c, r in cells for near in beside(c, r)
                        if near in owner and steps.get(near) == steps[run_root]}
        if len(clips_beside) == 1:
            parent[run_root] = clips_beside.pop()
    groups = {}
    for cell, step in steps.items():
        groups.setdefault((root(cell), *step), []).append(cell)
    result = []
    for (_, shifts, durations), cells in groups.items():
        cells.sort(key=lambda cell: (cell[1], cell[0]))
        result.append({
            "cells": [f"{c}:{r}" for c, r in cells],
            "shifts": [list(shift) for shift in shifts],
            "durations": list(durations),
        })
    result.sort(key=lambda clip: clip["cells"][0])
    return result


def pivot(frames):
    """Bottom centre of the lowest opaque row over all frames (Unity's Pivot Bottom)."""
    lowest = 0
    for pixels in frames:
        rows = np.nonzero(pixels[:, :, 3].any(axis=1))[0]
        if len(rows):
            lowest = max(lowest, int(rows[-1]) + 1)
    return [frames[0].shape[1] / 2, lowest]


def locate(frames, candidates):
    """Where each frame sits in one of the candidate exports, on its own grid.

    Returns (png, [[x, y, w, h]]) for the first export that holds every
    frame within 1 of 255 per channel, or None."""
    h, w = frames[0].shape[:2]
    for png in candidates:
        image = rgba(png).astype(int)
        rects = []
        for pixels in frames:
            want = pixels.astype(int)
            spot = None
            for y in range(0, image.shape[0] - h + 1, h):
                for x in range(0, image.shape[1] - w + 1, w):
                    if np.abs(image[y : y + h, x : x + w] - want).max() <= 1:
                        spot = [x, y, w, h]
                        break
                if spot:
                    break
            if spot is None:
                break
            rects.append(spot)
        if len(rects) == len(frames):
            return png, rects
    return None


def sheet_name(pack, png):
    with Image.open(png) as image:
        return {"key": plugin_key(png.stem), "file": str(png.relative_to(pack)), "size": list(image.size)}


def read_aseprite(pack, kit):
    """Characters and animated props. Returns the sheet keys their art covers."""
    covered, people = set(), {}
    exports = sorted(p for p in pack.glob("**/*.png") if "Objects_separately" not in p.parts)
    by_key = {}
    for png in exports:
        by_key.setdefault(sources.sheet_key(png.stem), []).append(png)
    for path in sorted(pack.glob("ASEPRITE/**/*.aseprite")):
        sprite = aseprite.read(path)
        names = {layer["name"].lower() for layer in sprite.layers}
        where = str(path.relative_to(pack))
        if "Characters" in path.parts:
            name, state, facing = character_name(path)
            owners = path.parts[path.parts.index("Characters") + 1 : -1]
            key = sources.sheet_key(f"{name}_{state}")
            variants = {"shadow": ((), by_key.get(key, []))}
            if SHADOW in names:
                variants["plain"] = ((SHADOW,), by_key.get(f"{key} without shadow", []) + by_key.get(key, []))
            entry = people.setdefault(name, {"name": name, "size": [sprite.width, sprite.height], "states": {}, "frames": []})
            record = {"durations": sprite.durations, "variants": {}}
            for variant, (skip, candidates) in variants.items():
                frames = [aseprite.frame(sprite, n, skip) for n in range(len(sprite.durations))]
                entry["frames"] += frames
                found = locate(frames, candidates)
                if found is None:
                    kit["skipped"].append({"file": where, "why": f"no PNG export holds the {variant} frames"})
                    continue
                png, rects = found
                record["variants"][variant] = {"sheet": sheet_name(pack, png), "frames": rects}
            if record["variants"]:
                entry["states"].setdefault(state, {})[facing] = record
                covered.add(key)
                covered.update(f"{owner.lower()} *" for owner in (name, *owners))
        else:
            frames = [aseprite.frame(sprite, n) for n in range(len(sprite.durations))]
            key = sources.sheet_key(path.stem)
            found = locate(frames, by_key.get(key, []))
            if found is None:
                kit["skipped"].append({"file": where, "why": "no PNG export holds its frames; its sheet imports as tiles"})
            else:
                covered.add(key)
                png, rects = found
                kit["props"].append({
                    "name": path.stem,
                    "sheet": sheet_name(pack, png),
                    "frames": rects,
                    "durations": sprite.durations,
                    "pivot": pivot(frames),
                    "tags": sprite.tags,
                })
        if sprite.blends:
            kit["skipped"].append({"file": where, "why": f"blend modes {sorted(sprite.blends)} drawn as normal"})
    for entry in people.values():
        entry["pivot"] = pivot(entry.pop("frames"))
        kit["characters"].append(entry)
    return covered


def is_covered(stem, covered):
    """Covered by name, or by a character's art such as `Cultists_shadow`."""
    key = plain_key(stem)
    return key in covered or f"{key.split(' ')[0]} *" in covered


def island_hash(pixels, island):
    c0, r0, w, l = island["rect"]
    crop = pixels[r0 * sources.CELL : (r0 + l) * sources.CELL, c0 * sources.CELL : (c0 + w) * sources.CELL]
    return hashlib.sha256(bytes([w, l]) + crop.tobytes()).hexdigest()


def frame_cells(animated, columns):
    """Cells that appear only as later frames of a clip: animation frames, not sprites."""
    bases = {(tile % columns, tile // columns) for tile in animated}
    frames = {(f % columns, f // columns) for tiles in animated.values() for f, _ in tiles[1:]}
    return frames - bases


def classify(png, placed, animated, columns, surface_layers=frozenset()):
    """The sheet's islands without animation frames, with surface islands as ground."""
    found = sources.describe(png, placed)
    frames = frame_cells(animated, columns)
    found = [island for island in found if not all(tuple(cell) in frames for cell in island["cells"])]
    surface = surface_cells(placed, surface_layers)
    drawn, walls = set(), set()
    for _map, _u, _v, column, row, *rest in placed:
        drawn.add((column, row))
        if rest and has_word(rest[0], WALL):
            walls.add((column, row))
    for island in found:
        used = [tuple(cell) for cell in island["cells"] if tuple(cell) in drawn]
        if used and all(cell in surface for cell in used):
            island["kind"] = "ground"
        elif island["kind"] == "structure" and not any(cell in walls for cell in used):
            island["kind"] = "prop"
        elif island["full"] and any(cell in walls for cell in used):
            island["kind"] = "structure"
        if island["kind"] == "prop" and len(island["cells"]) > MAX_SPRITE_CELLS:
            island["kind"] = "ground"
    return found


def read_sheet(pack, png, placed, animated, group=None, twins=None, surface_layers=frozenset()):
    pixels = rgba(png)
    alpha = pixels[:, :, 3] >= sources.ALPHA
    key = sources.sheet_key(png.stem)
    found = classify(png, placed, animated, pixels.shape[1] // sources.CELL, surface_layers)
    for island in found:
        twin = (twins or {}).get(island_hash(pixels, island))
        if twin:
            c0, r0 = island["rect"][:2]
            island.update({
                "kind": twin["kind"],
                "support": twin["support"],
                "decor": twin["decor"],
                "solid": {f"{c0 + dc}:{r0 + dr}": value for (dc, dr), value in twin["solid"].items()},
            })
    sheet_decor = decor_sheet(key)
    sheet = sheet_name(pack, png)
    sheet.update({
        "cell": sources.CELL,
        "sources": [],
        "solid": [],
        "mask": mask_hex(alpha),
        "clips": lockstep(animated, pixels.shape[1] // sources.CELL, found),
        "playback": None,
    })
    if sheet["clips"] or "animation" in key:
        sheet["playback"] = playback(key)
    if group is not None:
        cells = sorted({cell for island in found for cell in island["cells"]}, key=lambda cell: (cell[1], cell[0]))
        base = pivot([pixels])[1]
        rows = np.nonzero(alpha[max(base - sources.BASE_ROWS, 0) : base].any(axis=0))[0]
        left, right = int(rows[0]) // sources.CELL, int(rows[-1]) // sources.CELL
        sheet["object"] = group
        sheet["sources"].append({
            "id": source_id(png.stem),
            "name": png.stem.replace("_", " "),
            "cells": [[c, r] for c, r in cells],
            "support": [left, (base - 1) // sources.CELL, right - left + 1, 1],
            "decor": False,
        })
        return sheet
    for number, island in enumerate(found):
        if island["kind"] == "prop":
            c0, r0 = island["rect"][:2]
            sheet["sources"].append({
                "id": source_id(f"{key}_{number}"),
                "name": f"{png.stem.replace('_', ' ')} {number}",
                "cells": [[c - c0, r - r0] for c, r in island["cells"]],
                "origin": [c0, r0],
                "support": island["support"],
                "decor": island["decor"] or sheet_decor,
            })
        elif island["kind"] == "structure" and not sheet_decor:
            sheet["solid"] += [cell for cell, solid in island["solid"].items() if solid]
    sheet["solid"].sort()
    return sheet


def twin_index(png, placed, animated, surface_layers=frozenset()):
    """The facts of each island of a Tiled sheet, by its pixels, for copies laid out another way."""
    pixels = rgba(png)
    index = {}
    for island in classify(png, placed, animated, pixels.shape[1] // sources.CELL, surface_layers):
        c0, r0 = island["rect"][:2]
        index[island_hash(pixels, island)] = {
            "kind": island["kind"],
            "support": island["support"],
            "decor": island["decor"],
            "solid": {(int(k.split(":")[0]) - c0, int(k.split(":")[1]) - r0): v for k, v in island["solid"].items()},
        }
    return index


def read_sheets(pack, kit, covered):
    placed = sources.usage(pack, "Tiled_files/*.tmx")
    animated = clips(pack)
    surface_layers = surfaces(pack)
    seen, twins = {}, {}
    for png in sorted(pack.glob("Tiled_files/*.png")):
        key = sources.sheet_key(png.stem)
        twins.setdefault(key, {}).update(
            twin_index(png, placed.get(key, []), animated.get(key, {}), surface_layers)
        )
    for png in sorted(pack.glob("Tiled_files/*.png")) + sorted(pack.glob("PNG/**/*.png")):
        where = str(png.relative_to(pack))
        if "Objects_separately" in png.parts:
            continue
        if is_covered(png.stem, covered):
            kit["skipped"].append({"file": where, "why": "an Aseprite file has the same art"})
            continue
        digest = hashlib.sha256(rgba(png).tobytes()).hexdigest()
        if digest in seen:
            kit["skipped"].append({"file": where, "why": f"the same pixels as {seen[digest]}"})
            continue
        seen[digest] = where
        key = sources.sheet_key(png.stem)
        tiled = png.parent.name == "Tiled_files"
        if tiled:
            kit["sheets"].append(
                read_sheet(pack, png, placed.get(key, []), animated.get(key, {}), surface_layers=surface_layers)
            )
        else:
            kit["sheets"].append(read_sheet(pack, png, [], {}, twins=twins.get(key, {})))
    for png in sorted(pack.glob("PNG/Objects_separately/*.png")):
        kit["sheets"].append(read_sheet(pack, png, [], {}, variant_group(png.stem)))


def import_pack(pack, out, library=None):
    pack, out = Path(pack), Path(out)
    out.mkdir(parents=True, exist_ok=True)
    kit = {"format": FORMAT, "pack": pack.name, "sheets": [], "characters": [], "props": [], "skipped": []}
    if library:
        kit["library"] = library
    covered = read_aseprite(pack, kit)
    read_sheets(pack, kit, covered)
    for path in sorted(pack.glob("PSD/**/*.psd")):
        kit["skipped"].append({"file": str(path.relative_to(pack)), "why": "PSD files are not read"})
    kit["summary"] = {
        "sheets": len(kit["sheets"]),
        "sprites": sum(len(sheet["sources"]) for sheet in kit["sheets"]),
        "solid": sum(len(sheet["solid"]) for sheet in kit["sheets"]),
        "characters": len(kit["characters"]),
        "props": len(kit["props"]),
        "skipped": len(kit["skipped"]),
    }
    (out / "kit.json").write_text(json.dumps(kit, ensure_ascii=False, separators=(",", ":")) + "\n")
    return kit


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--pack", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--library", help="the pack's libraryId in the project, as atlas shows it")
    args = parser.parse_args()
    kit = import_pack(args.pack, args.out, args.library)
    print(json.dumps(kit["summary"]))


if __name__ == "__main__":
    main()
