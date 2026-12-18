#!/usr/bin/env python3
"""Paints the creek's caustic ripples (art/kit/cards/water_ripple.png) and records the card in
art/kit/cards/cards.json: the bright network of light lines that sun makes through moving water, tileable, in
four alpha steps so it keeps the kit's pixel look. It lies over the brook's water as a second
scrolling Texture (src/client/TextureScroll.luau), so the two layers shimmer against each other.

    python3 tools/kit/paint_water.py
"""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
CARDS = ROOT / "art/kit/cards"
TEXELS = 128
SCALE = 2
STUDS = 6.0
COLOUR = (214, 242, 252)


def cell_edges(rng: np.random.Generator, points: int, width: float) -> np.ndarray:
    """1 on the borders between Worley cells, fading to 0 within `width`. The plane is warped by waves of
    whole periods, so the borders curve as caustics do and the tile still wraps."""
    seeds = rng.random((points, 2))
    v, u = np.mgrid[0:TEXELS, 0:TEXELS] / TEXELS
    u = u + 0.035 * np.sin(2 * np.pi * (2 * v + 0.3)) + 0.02 * np.sin(2 * np.pi * (3 * v + 0.7))
    v = v + 0.035 * np.sin(2 * np.pi * (2 * u + 0.1)) + 0.02 * np.sin(2 * np.pi * (3 * u + 0.5))
    nearest = np.full((TEXELS, TEXELS), np.inf)
    second = np.full((TEXELS, TEXELS), np.inf)
    for sx, sy in seeds:
        for ox in (-1, 0, 1):
            for oy in (-1, 0, 1):
                d = np.hypot(u - (sx + ox), v - (sy + oy))
                second = np.where(d < nearest, nearest, np.minimum(second, d))
                nearest = np.minimum(nearest, d)
    return np.clip(1 - (second - nearest) / width, 0, 1) ** 2


def main():
    rng = np.random.default_rng(31)
    lines = cell_edges(rng, 14, 0.04)
    # Three steps and no faint wash: below the first step a texel is clear.
    alpha = np.where(lines < 0.2, 0, np.round(lines * 3) / 3) * 0.8
    image = np.zeros((TEXELS, TEXELS, 4), dtype=np.uint8)
    image[..., :3] = COLOUR
    image[..., 3] = (alpha * 255).astype(np.uint8)
    out = Image.fromarray(image).resize((TEXELS * SCALE, TEXELS * SCALE), Image.NEAREST)
    out.save(CARDS / "water_ripple.png")
    record_path = CARDS / "cards.json"
    record = json.loads(record_path.read_text())
    record["water_ripple"] = {
        "flat": True,
        "opaque": False,
        "scale": SCALE,
        "source": "tools/kit/paint_water.py (caustic ripples)",
        "studs": [STUDS, STUDS],
        "texels": [TEXELS, TEXELS],
    }
    record_path.write_text(json.dumps(record, indent=1, sort_keys=True) + "\n")
    print(f"wrote water_ripple.png ({TEXELS * SCALE} px, {STUDS} studs), {float(alpha.mean()):.3f} mean alpha")


if __name__ == "__main__":
    main()
