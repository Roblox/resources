"""Layout guides for the art prompts in docs/studio2d-art-prompts.md.

Each guide is a PNG to attach to a ChatGPT Images prompt, plus a JSON file that
says what every tile or frame box means, for normalize to read later.

    python3 studio2d/tools/artkit/templates.py [--out DIR]
"""

import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw

SCALE = 4
TILE = 16 * SCALE
MAGENTA = (255, 0, 255)
BLACK = (0, 0, 0)
GUIDE = {
    "grass": (96, 168, 72),
    "dirt": (166, 118, 70),
    "cobblestone": (150, 150, 160),
    "soil": (104, 66, 44),
    "water": (64, 128, 210),
}
FACINGS = ["down", "left", "right", "up"]

# One patch of the upper material in a field of the lower one. Its 5 x 5 tiles
# hold all 16 corner kinds, and the extra 9 are variants. Of the 188 grass-bordered
# maps that hold all 16, this one has the shortest boundary.
CORNERS = [
    [0, 0, 0, 0, 0, 0],
    [0, 0, 1, 1, 0, 0],
    [0, 1, 1, 1, 0, 0],
    [0, 1, 0, 1, 1, 0],
    [0, 0, 1, 0, 0, 0],
    [0, 0, 0, 0, 0, 0],
]
WANG_TILES = len(CORNERS) - 1


def corner_bits(row, col):
    c = CORNERS
    return f"{c[row][col]}{c[row][col + 1]}{c[row + 1][col]}{c[row + 1][col + 1]}"


assert len({corner_bits(r, c) for r in range(WANG_TILES) for c in range(WANG_TILES)}) == 16


def wang_block(image, origin, lower, upper):
    """Paint a corner Wang patch. Corner 1 is the upper material."""
    ox, oy = origin
    side = WANG_TILES * 16
    art = Image.new("RGB", (side, side))
    for y in range(side):
        for x in range(side):
            col, row = x // 16, y // 16
            fx, fy = (x % 16 + 0.5) / 16, (y % 16 + 0.5) / 16
            nw, ne = CORNERS[row][col], CORNERS[row][col + 1]
            sw, se = CORNERS[row + 1][col], CORNERS[row + 1][col + 1]
            top = nw + (ne - nw) * fx
            bottom = sw + (se - sw) * fx
            art.putpixel((x, y), GUIDE[upper] if top + (bottom - top) * fy >= 0.5 else GUIDE[lower])
    image.paste(art.resize((side * SCALE, side * SCALE), Image.NEAREST), (ox * TILE, oy * TILE))
    tiles = []
    for row in range(WANG_TILES):
        for col in range(WANG_TILES):
            tiles.append({"cell": [ox + col, oy + row], "corners": corner_bits(row, col)})
    return {"kind": "wang", "lower": lower, "upper": upper, "cornerOrder": "NW NE SW SE", "tiles": tiles}


def fill_block(image, origin, material, size=3):
    ox, oy = origin
    ImageDraw.Draw(image).rectangle(
        [ox * TILE, oy * TILE, (ox + size) * TILE - 1, (oy + size) * TILE - 1], fill=GUIDE[material]
    )
    return {"kind": "fill", "material": material, "cells": [ox, oy, size, size]}


def terrain(name, wangs, fills):
    image = Image.new("RGB", (1024, 1024), MAGENTA)
    blocks = [wang_block(image, origin, lower, upper) for origin, lower, upper in wangs]
    blocks += [fill_block(image, origin, material) for origin, material in fills]
    return image, {"template": name, "scale": SCALE, "tilePixels": TILE, "blocks": blocks}


def frames(name, rows, gutter=8 * SCALE):
    """Magenta frame boxes on black. rows is a list of (clip, count, width, height) lists in cells."""
    image = Image.new("RGB", (1024, 1024), BLACK)
    draw = ImageDraw.Draw(image)
    clips, y = [], gutter
    for row in rows:
        x, height = gutter, 0
        for clip, count, w, h in row:
            rects = []
            for i in range(count):
                rect = [x, y, w * TILE, h * TILE]
                draw.rectangle([x, y, x + w * TILE - 1, y + h * TILE - 1], fill=MAGENTA)
                rects.append(rect)
                x += w * TILE + gutter
            clips.append({"clip": clip, "frameCells": [w, h], "frames": rects})
            x += gutter
            height = max(height, h * TILE)
        y += height + gutter
    assert y <= 1024, f"{name} is taller than 1024"
    return image, {"template": name, "scale": SCALE, "tilePixels": TILE, "clips": clips}


def character():
    rows = [[(f"idle_{f}", 2, 1, 2), (f"walk_{f}", 4, 1, 2)] for f in FACINGS]
    return frames("K-character", rows)


def loops():
    rows = [
        [("water", 4, 2, 2)],
        [("waterfall", 4, 2, 3)],
        [("fountain", 4, 2, 2)],
        [("lamp_flame", 4, 1, 1), ("campfire", 4, 1, 1)],
        [("chimney_smoke", 6, 1, 2), ("banner", 4, 1, 2)],
    ]
    return frames("L-loops", rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", type=Path, default=Path(__file__).resolve().parents[3] / "local/artkit/templates")
    out = parser.parse_args().out
    out.mkdir(parents=True, exist_ok=True)
    sheets = {
        "T1-paths": terrain(
            "T1-paths",
            [((1, 1), "grass", "dirt"), ((8, 1), "grass", "cobblestone")],
            [((1, 8), "grass"), ((5, 8), "dirt"), ((9, 8), "cobblestone")],
        ),
        "T2-farm-water": terrain(
            "T2-farm-water",
            [((1, 1), "grass", "soil"), ((8, 1), "grass", "water")],
            [((1, 8), "soil"), ((5, 8), "water")],
        ),
        "K-character": character(),
        "L-loops": loops(),
    }
    for name, (image, layout) in sheets.items():
        image.save(out / f"{name}.png")
        (out / f"{name}.json").write_text(json.dumps(layout, indent=1) + "\n")
        print(out / f"{name}.png")


if __name__ == "__main__":
    main()
