#!/usr/bin/env python3
"""Recolour page images into a variant with the same geometry.

  python3 recolor.py RULES.json SRC_DIR OUT_DIR

RULES.json:
  "map":   {"#rrggbb": "#rrggbb", ...}  colour for colour. List every palette colour, with
                                        unchanged ones mapped to themselves, so that an
                                        unlisted blend follows its true nearest neighbour.
  "near":  48                           an unlisted colour within this RGB distance of a
                                        listed one moves with it and keeps its difference;
                                        a farther colour stays as it is
  "pages": ["a.png", ...]               pages to write (default: every PNG in SRC_DIR)
  "snow":  {"pages": [...], "rows": ["#rrggbb", ...]}
                                        paints the top rows of each opaque run whose
                                        pixel above is fully transparent
  "keep":  {"a.png": [[x, y, w, h], ...]}
                                        rectangles that keep their source pixels, such as
                                        art that an interior also draws

Alpha is never changed, so a variant keeps every cut, trim and alpha fact of its base.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image


def rgb(text: str) -> tuple[int, int, int]:
    h = text.lstrip("#")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def remap(pixels: np.ndarray, alpha: np.ndarray, table: dict, near: float) -> np.ndarray:
    keys = np.array(list(table.keys()), dtype=np.int32).reshape(-1, 3)
    values = np.array(list(table.values()), dtype=np.int32).reshape(-1, 3)
    out = pixels.copy()
    visible = alpha > 0
    colours, inverse = np.unique(pixels[visible].reshape(-1, 3), axis=0, return_inverse=True)
    mapped = colours.astype(np.int32)
    for i, colour in enumerate(colours.astype(np.int32)):
        distance = np.sqrt(((keys - colour) ** 2).sum(axis=1))
        k = int(distance.argmin())
        if distance[k] == 0:
            mapped[i] = values[k]
        elif distance[k] <= near:
            mapped[i] = np.clip(values[k] + (colour - keys[k]), 0, 255)
    out[visible] = mapped[inverse.reshape(-1)].astype(np.uint8)
    return out


def snow(pixels: np.ndarray, alpha: np.ndarray, rows: list[str]) -> None:
    solid = alpha == 255
    run = np.zeros_like(solid)
    run[1:] = solid[1:] & (alpha[:-1] == 0)
    for colour in rows:
        pixels[run] = rgb(colour)
        below = np.zeros_like(run)
        below[1:] = run[:-1]
        run = below & solid


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__)
        return 2
    rules = json.loads(Path(argv[0]).read_text())
    src, out = Path(argv[1]), Path(argv[2])
    out.mkdir(parents=True, exist_ok=True)
    table = {rgb(k): rgb(v) for k, v in rules["map"].items()}
    near = float(rules.get("near", 0))
    pages = rules.get("pages") or sorted(p.name for p in src.glob("*.png"))
    capped = set(rules.get("snow", {}).get("pages", []))
    for name in pages:
        image = np.array(Image.open(src / name).convert("RGBA"))
        pixels, alpha = image[..., :3], image[..., 3]
        pixels = remap(pixels, alpha, table, near)
        if name in capped:
            snow(pixels, alpha, rules["snow"]["rows"])
        for x, y, w, h in rules.get("keep", {}).get(name, []):
            pixels[y:y + h, x:x + w] = image[y:y + h, x:x + w, :3]
        image = np.dstack([pixels, alpha])
        Image.fromarray(image).save(out / name)
        print(name, "written")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
