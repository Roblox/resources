"""Find the sprites in a pack's sheets, and where each one stands and blocks.

A sprite is an island of opaque pixels. Its base is the cells under its
lowest opaque pixel rows, so a tree stands on its trunk and a shelf on its
whole width. The pack's Tiled maps say how each island is used: an island
placed whole is a prop, and an island placed in pieces, such as a fence or
a wall set, is a structure whose tiles block one by one.

    python3 studio2d/tools/artkit/sources.py --pack /tmp/route --out local/demo/sources

Do not commit a pack's pixels, which can be third-party art: the output goes under
local/, which git ignores.
"""

import argparse
import json
import xml.etree.ElementTree as ET
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

CELL = 16
ALPHA = 128
BASE_ROWS = 3
DECOR_COVERAGE = 0.35
PROP_COVERAGE = 0.6
SOLID_COVERAGE = 0.25


def sheet_key(name):
    return name.lower().replace("_", " ").strip()


def islands(mask):
    """Groups of cells whose opaque pixels touch, corners included."""
    rows, cols = mask.shape[0] // CELL, mask.shape[1] // CELL
    cells = mask[: rows * CELL, : cols * CELL].reshape(rows, CELL, cols, CELL)
    filled = cells.any(axis=(1, 3))
    parent = {}

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    def join(a, b):
        parent[find(a)] = find(b)

    for r in range(rows):
        for c in range(cols):
            if filled[r, c]:
                parent[(c, r)] = (c, r)
    for r in range(rows):
        for c in range(cols):
            if not filled[r, c]:
                continue
            x, y = c * CELL, r * CELL
            if c + 1 < cols and filled[r, c + 1]:
                left, right = mask[y : y + CELL, x + CELL - 1], mask[y : y + CELL, x + CELL]
                if (left & (right | np.roll(right, 1) | np.roll(right, -1))).any():
                    join((c, r), (c + 1, r))
            if r + 1 < rows and filled[r + 1, c]:
                top, bottom = mask[y + CELL - 1, x : x + CELL], mask[y + CELL, x : x + CELL]
                if (top & (bottom | np.roll(bottom, 1) | np.roll(bottom, -1))).any():
                    join((c, r), (c, r + 1))
            for dc in (-1, 1):
                if 0 <= c + dc < cols and r + 1 < rows and filled[r + 1, c + dc]:
                    corner = x + CELL - 1 if dc == 1 else x
                    other = x + CELL if dc == 1 else x - 1
                    if mask[y + CELL - 1, corner] and mask[y + CELL, other]:
                        join((c, r), (c + dc, r + 1))
    groups = {}
    for cell in parent:
        groups.setdefault(find(cell), []).append(cell)
    return [sorted(group, key=lambda cell: (cell[1], cell[0])) for group in groups.values()]


def masks(mask):
    """Each non-empty cell's opacity as 16 bits: 4 x 4 blocks, bit row * 4 + column
    from the top left, set where the block is at least half opaque."""
    rows, cols = mask.shape[0] // CELL, mask.shape[1] // CELL
    block = CELL // 4
    blocks = mask[: rows * CELL, : cols * CELL].reshape(rows, 4, block, cols, 4, block).mean(axis=(2, 5))
    result = {}
    for r in range(rows):
        for c in range(cols):
            bits = 0
            for y in range(4):
                for x in range(4):
                    if blocks[r, y, c, x] >= 0.5:
                        bits |= 1 << (y * 4 + x)
            if mask[r * CELL : (r + 1) * CELL, c * CELL : (c + 1) * CELL].any():
                result[f"{c}:{r}"] = bits
    return result


def usage(pack, pattern="*/Tiled_files/*.tmx"):
    """For each sheet key, every placed cell: (map, u, v, column, row, layer name)."""
    used = {}
    for tmx in sorted(pack.glob(pattern)):
        if "копия" in tmx.name:
            continue
        root = ET.parse(tmx).getroot()
        sets = []
        for tileset in root.iter("tileset"):
            first = int(tileset.get("firstgid"))
            if tileset.get("source"):
                tileset = ET.parse(tmx.parent / tileset.get("source")).getroot()
            sets.append((first, sheet_key(tileset.get("name")), int(tileset.get("columns"))))
        sets.sort()
        for layer in root.iter("layer"):
            data = layer.find("data")
            if data is None or data.get("encoding") != "csv":
                continue
            chunks = data.findall("chunk") or [data]
            for chunk in chunks:
                x0, y0 = int(chunk.get("x", 0)), int(chunk.get("y", 0))
                width = int(chunk.get("width", layer.get("width")))
                tokens = [token.strip() for token in (chunk.text or "").split(",") if token.strip()]
                for index, token in enumerate(tokens):
                    gid = int(token) & 0x1FFFFFFF
                    if gid == 0:
                        continue
                    first, key, columns = max(entry for entry in sets if entry[0] <= gid)
                    local = gid - first
                    used.setdefault(key, []).append(
                        (
                            tmx.stem,
                            x0 + index % width,
                            y0 + index // width,
                            local % columns,
                            local // columns,
                            layer.get("name") or "",
                        )
                    )
    return used


def describe(png, placed):
    rgba = np.asarray(Image.open(png).convert("RGBA"))
    mask = rgba[:, :, 3] >= ALPHA
    owner, result = {}, []
    for number, cells in enumerate(islands(mask)):
        for cell in cells:
            owner[cell] = number
        c0, r0 = min(c for c, _ in cells), min(r for _, r in cells)
        c1, r1 = max(c for c, _ in cells), max(r for _, r in cells)
        pixels = []
        for c, r in cells:
            ys, xs = np.nonzero(mask[r * CELL : (r + 1) * CELL, c * CELL : (c + 1) * CELL])
            pixels += [(c * CELL + int(x), r * CELL + int(y)) for x, y in zip(xs, ys)]
        cover = {f"{c}:{r}": float(mask[r * CELL : (r + 1) * CELL, c * CELL : (c + 1) * CELL].mean()) for c, r in cells}
        lowest = max(y for _, y in pixels)
        base = sorted({x // CELL for x, y in pixels if y >= lowest - BASE_ROWS + 1})
        result.append({
            "cells": cells,
            "rect": [c0, r0, c1 - c0 + 1, r1 - r0 + 1],
            "support": [base[0] - c0, lowest // CELL - r0, base[-1] - base[0] + 1, 1],
            "full": all(value == 1.0 for value in cover.values()),
            "decor": len(cells) == 1 and cover[f"{c0}:{r0}"] < DECOR_COVERAGE,
            "solid": {
                f"{c}:{r}": float(mask[r * CELL + CELL // 2 : (r + 1) * CELL, c * CELL : (c + 1) * CELL].mean()) >= SOLID_COVERAGE
                for c, r in cells
            },
        })
    groups = {}
    for name, u, v, column, row, *_ in placed:
        number = owner.get((column, row))
        if number is not None:
            c0, r0 = result[number]["rect"][:2]
            groups.setdefault((number, name, u - (column - c0), v - (row - r0)), set()).add((column, row))
    shares = {}
    for (number, *_), used in groups.items():
        shares.setdefault(number, []).append(len(used) / len(result[number]["cells"]))
    for number, island in enumerate(result):
        seen = sorted(shares.get(number, []))
        if island["full"]:
            island["kind"] = "ground" if not seen or seen[len(seen) // 2] < PROP_COVERAGE else "prop"
        elif seen and seen[len(seen) // 2] < PROP_COVERAGE and len(island["cells"]) > 1:
            island["kind"] = "structure"
        else:
            island["kind"] = "prop"
        island["uses"] = len(seen)
    return result


def contact(png, found, out):
    image = Image.open(png).convert("RGBA")
    scale = 3
    image = image.resize((image.width * scale, image.height * scale), Image.NEAREST)
    backdrop = Image.new("RGBA", image.size, (40, 44, 52, 255))
    backdrop.alpha_composite(image)
    draw = ImageDraw.Draw(backdrop)
    colours = {"prop": (80, 220, 120), "structure": (255, 170, 60), "ground": (150, 150, 150)}
    for island in found:
        c0, r0, w, l = island["rect"]
        box = [c0 * CELL * scale, r0 * CELL * scale, (c0 + w) * CELL * scale - 1, (r0 + l) * CELL * scale - 1]
        draw.rectangle(box, outline=colours[island["kind"]], width=2)
        if island["kind"] == "prop" and not island["decor"]:
            x, y, bw, _ = island["support"]
            left, top = (c0 + x) * CELL * scale, (r0 + y + 1) * CELL * scale - 3
            draw.rectangle([left, top, left + bw * CELL * scale - 1, top + 2], fill=(255, 60, 60))
        if island["kind"] == "structure":
            for key, solid in island["solid"].items():
                if solid:
                    c, r = map(int, key.split(":"))
                    draw.line([c * CELL * scale, (r + 1) * CELL * scale - 2, (c + 1) * CELL * scale - 1, (r + 1) * CELL * scale - 2],
                              fill=(255, 60, 60), width=2)
    backdrop.save(out)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--pack", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    placed = usage(args.pack)
    for png in sorted(args.pack.glob("*/Tiled_files/*.png")):
        key = sheet_key(png.stem)
        found = describe(png, placed.get(key, []))
        name = f"{png.parent.parent.name}-{png.stem}"
        alpha = np.asarray(Image.open(png).convert("RGBA"))[:, :, 3] >= ALPHA
        record = {"sheet": key, "png": str(png), "islands": found, "masks": masks(alpha)}
        (args.out / f"{name}.json").write_text(json.dumps(record) + "\n")
        contact(png, found, args.out / f"{name}-contact.png")
        kinds = {kind: sum(island["kind"] == kind for island in found) for kind in ("prop", "structure", "ground")}
        print(name, kinds)


if __name__ == "__main__":
    main()
