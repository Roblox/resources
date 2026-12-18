#!/usr/bin/env python3
"""Writes a pre-blurred twin of a kit surface for the ground nearer than the focal band, as soften_cards.py does for
cards: Roblox's depth of field hardly blurs ground 50 to 68 studs from the field camera (its near blur reaches its cap
only by half the focus distance), so Green Hills' near ground drew as a crisp carpet over
half the frame.

    python3 tools/kit/soften_surfaces.py grass [--sigma 1.6] [--contrast 0.75] [--relief 0.25] [--suffix _soft]
    python3 tools/kit/soften_surfaces.py cobble --sigma 0.5 --contrast 0.9 --relief 0.6 --suffix _half

Reads art/kit/<name>_{color,normal,rough}.png and writes art/kit/<name><suffix>_*.png at the same size and tile: the
colour blurred by `--sigma` texels around the tile (so it still wraps) with its contrast eased toward its mean, the
normal map blurred and flattened to `--relief` of its relief, the roughness copied. Records the twin's tile in
art/kit/tiles.json and its base material in bases.json. The twin has no texel grid. `_soft` (sigma 1.6) is the far rows' and the masses' twin; `_half` (sigma 0.5) the near band's first
rows, 64 to 72 studs from the field camera.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
KIT = ROOT / "art" / "kit"
# A surface's tile when art/kit/tiles.json does not list it, and the first surfaces' base materials (the rest are in
# art/kit/bases.json).
TILE_STUDS = 6.4
BASE = {
    "cobble": "Slate",
    "brick": "Brick",
    "stone": "Limestone",
    "slab": "Slate",
    "grass": "Grass",
    "path": "Ground",
    "rock": "Rock",
    "turf": "Mud",
    "wood": "WoodPlanks",
    "water": "SmoothPlastic",
}


def wrap_blur(image: Image.Image, sigma_px: float) -> Image.Image:
    """Blurs a tile as if it repeated on every side, so the blurred tile still wraps."""
    w, h = image.size
    tiled = Image.new(image.mode, (w * 3, h * 3))
    for i in range(3):
        for j in range(3):
            tiled.paste(image, (i * w, j * h))
    return tiled.filter(ImageFilter.GaussianBlur(sigma_px)).crop((w, h, 2 * w, 2 * h))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("names", nargs="+")
    parser.add_argument("--sigma", type=float, default=1.6, help="blur in texels")
    parser.add_argument("--contrast", type=float, default=0.75, help="1 keeps the contrast, 0 flattens to the mean")
    parser.add_argument("--relief", type=float, default=0.25, help="the share of the normal map's relief kept")
    parser.add_argument("--suffix", default="_soft", help="the twin's name after the surface's: _soft or _half")
    args = parser.parse_args()
    tiles = json.loads((KIT / "tiles.json").read_text())
    bases = json.loads((KIT / "bases.json").read_text())
    for name in args.names:
        colour = Image.open(KIT / f"{name}_color.png").convert("RGB")
        tile = tiles.get(name, TILE_STUDS)
        texels = round(tile * 10)
        scale = colour.width / texels
        blurred = np.asarray(wrap_blur(colour, args.sigma * scale), dtype=float)
        mean = blurred.reshape(-1, 3).mean(axis=0)
        eased = np.clip(mean + (blurred - mean) * args.contrast, 0, 255).round().astype(np.uint8)
        twin = f"{name}{args.suffix}"
        Image.fromarray(eased).save(KIT / f"{twin}_color.png")
        normal = np.asarray(wrap_blur(Image.open(KIT / f"{name}_normal.png").convert("RGB"), args.sigma * scale * 1.5), dtype=float)
        flat = np.array([128.0, 128.0, 255.0])
        relief = (flat + (normal - flat) * args.relief).round().astype(np.uint8)
        Image.fromarray(relief).save(KIT / f"{twin}_normal.png")
        Image.open(KIT / f"{name}_rough.png").save(KIT / f"{twin}_rough.png")
        tiles[twin] = tile
        bases[twin] = bases.get(name) or BASE[name]
        print(f"{twin}: sigma {args.sigma} texels, contrast {args.contrast}, relief {args.relief}, {colour.width} px, tile {tile} studs")
    (KIT / "tiles.json").write_text(json.dumps(tiles, indent=1, sort_keys=True) + "\n")
    (KIT / "bases.json").write_text(json.dumps(bases, indent=1, sort_keys=True) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
