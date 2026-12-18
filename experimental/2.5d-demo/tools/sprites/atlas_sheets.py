#!/usr/bin/env python3
"""Packs each lit character's sheets (art/sprites/<character>/quad) into one colour atlas
and one normal atlas, so the character is one texture pack: a lit quad's maps reach the GPU only when something draws
them, one sheet at a time (src/client/TextureResidency), so a character spread over nine to nineteen sheets showed a
white or blurred frame at each first clip and facing. No pixel changes: every frame's cell is copied as it is.

    python3 tools/sprites/atlas_sheets.py [CHARACTER ...]

Cells keep the sheets' size (64 art pixels at x4, 256 texture pixels). The grid is the smallest of LAYOUTS that holds
the character's frames: field frames in clip, facing and frame order; battle cells in battleQuad's order. RS without
sheets of its own keeps LS's cell on the mirrored mesh, as now. Writes art/sprites/<character>/atlas/<character>_atlas.png
and <character>_atlas_n.png, which the characters' prefabs in ReplicatedStorage.SpriteQuads draw from.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
RECORD = ROOT / "src" / "shared" / "Sprites.json"
# Grids the shared quad meshes exist for (the SpriteQuads prefab), smallest first.
LAYOUTS = [(4, 2), (8, 3), (8, 5)]


def sheet(character: str, name: str) -> Image.Image:
    return Image.open(ROOT / "art" / "sprites" / character / "quad" / f"{name}.png").convert("RGBA")


def frames(name: str, character: dict) -> list[tuple[str, str, str, int, int, int]]:
    """(part, colour sheet, normal sheet, columns, rows, index on the sheet) for every distinct frame."""
    out = []
    quad = character.get("quad")
    if quad:
        for clip in sorted(quad["clips"]):
            info = quad["clips"][clip]
            for facing in sorted(info["sheets"]):
                source = info["sheets"][facing]
                for k in range(info["frames"]):
                    out.append((f"{clip}_{facing}_{k}", source["color"], source["normal"], info["columns"], info["rows"], k))
    battle = character.get("battleQuad")
    if battle:
        on_page: dict[int, int] = {}
        for cell in battle["cells"]:
            index = on_page.get(cell["page"], 0)
            on_page[cell["page"]] = index + 1
            page = battle["pages"][cell["page"] - 1]
            out.append((f"battle_{cell['row']}_{cell['column']}", page["color"], page["normal"], page["columns"],
                        page["rows"], index))
    return out


def pack(name: str, character: dict) -> dict:
    items = frames(name, character)
    layout = next(((c, r) for c, r in LAYOUTS if c * r >= len(items)), None)
    if layout is None:
        raise SystemExit(f"{name}: {len(items)} frames do not fit the largest layout")
    columns, rows = layout
    cache: dict[str, Image.Image] = {}
    cell = None
    parts: dict[str, list] = {}
    colour = normal = None
    for index, (part, colour_name, normal_name, sheet_columns, sheet_rows, k) in enumerate(items):
        for key in (colour_name, normal_name):
            if key not in cache:
                cache[key] = sheet(name, key)
        source = cache[colour_name]
        size = source.width // sheet_columns
        if source.width != size * sheet_columns or source.height != size * sheet_rows:
            raise SystemExit(f"{name}: {colour_name} is {source.size}, not {sheet_columns} x {sheet_rows} square cells")
        if cell is None:
            cell = size
            colour = Image.new("RGBA", (columns * cell, rows * cell), (0, 0, 0, 0))
            # Unused cells take the normal sheet's own empty colour.
            normal = Image.new("RGBA", (columns * cell, rows * cell), cache[normal_name].getpixel((0, 0)))
        elif size != cell:
            raise SystemExit(f"{name}: {colour_name} has {size} px cells, not {cell}")
        box = ((k % sheet_columns) * cell, (k // sheet_columns) * cell)
        box = (*box, box[0] + cell, box[1] + cell)
        at = ((index % columns) * cell, (index // columns) * cell)
        colour.paste(cache[colour_name].crop(box), at)
        normal.paste(cache[normal_name].crop(box), at)
        parts[part] = [index, False]
    # A battle sheet drawn facing away from the stage (battleQuad.mirror) draws on the mirrored meshes.
    battle = character.get("battleQuad")
    if battle and battle.get("mirror") is True:
        for spot in battle["cells"]:
            parts[f"battle_{spot['row']}_{spot['column']}"][1] = True
    quad = character.get("quad")
    if quad:
        for clip, info in quad["clips"].items():
            if "RS" not in info["sheets"] and "LS" in info["sheets"]:
                for k in range(info["frames"]):
                    parts[f"{clip}_RS_{k}"] = [parts[f"{clip}_LS_{k}"][0], True]
    out = ROOT / "art" / "sprites" / name / "atlas"
    out.mkdir(parents=True, exist_ok=True)
    colour.save(out / f"{name}_atlas.png")
    normal.save(out / f"{name}_atlas_n.png")
    return {"layout": f"{columns}x{rows}", "cell": cell, "parts": parts}


def main() -> int:
    record = json.loads(RECORD.read_text())
    names = sys.argv[1:] or [n for n, c in record["characters"].items() if c.get("quad") or c.get("battleQuad")]
    for name in names:
        packed = pack(name, record["characters"][name])
        print(f"{name}: {len(packed['parts'])} parts on {packed['layout']} cells of {packed['cell']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
