#!/usr/bin/env python3
"""Paints kit v2's surfaces (tools/kit/surfaces/<name>.py, one module each) into the kit's maps.

    python3 tools/kit/paint_surfaces.py [NAME ...] [--out art/kit] [--preview output/kit_preview] [--no-palette]

For each surface: seeds its module's paint() with [SEED, REVISION], maps the colour onto the world palette
(art/palette/world_v2.json, surfaces/common.py's WORLD), turns a ground tile (TOP) 180 degrees, makes the normal map (OpenGL, green up) from the
height, and writes <name>_color.png, <name>_normal.png and <name>_rough.png at the kit's pre-scale (x4 for 256
texels, x8 below; at most 1024 pixels), its tile in studs into art/kit/tiles.json and its base material into
art/kit/bases.json. --preview also writes <name>_3x3.png, the colour map tiled 3 x 3
at x2, shaded by its normal map under the kit's light, for review.
"""
from __future__ import annotations

import argparse
import importlib
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, PngImagePlugin

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "art"))
from palette import load as load_palette, snap  # noqa: E402
from surfaces.common import LIGHT, WORLD, normal_of  # noqa: E402

# Seeds every surface's layout and is written into every PNG (identical
# pixels get the same asset id, so a new revision gives a refused map a fresh id).
REVISION = "1"
MAX_PIXELS = 1024


def modules() -> list[str]:
    return sorted(p.stem for p in (HERE / "surfaces").glob("*.py") if p.stem not in ("__init__", "common"))


def png_info(name: str) -> PngImagePlugin.PngInfo:
    info = PngImagePlugin.PngInfo()
    info.add_text("Source", f"tools/kit/surfaces/{name}.py")
    info.add_text("Revision", REVISION)
    return info


def paint(name: str, palette) -> dict:
    module = importlib.import_module(f"surfaces.{name}")
    n = module.TEXELS
    rng = np.random.default_rng([module.SEED, int(REVISION)])
    colour, height, rough = module.paint(rng, n)
    colour = np.clip(np.round(np.asarray(colour, dtype=float)), 0, 255).astype(np.uint8)
    if palette is not None:
        colour = snap(colour, palette)
    normal = normal_of(np.asarray(height, dtype=float), getattr(module, "STRENGTH", 2.2))
    rough = np.asarray(rough, dtype=np.uint8)
    if getattr(module, "TOP", False):
        # A top face shows its image turned 180 degrees to the field camera; so does its normal map, whose X and Y
        # turn with it.
        colour = np.rot90(colour, 2)
        rough = np.rot90(rough, 2)
        normal = np.rot90(normal, 2) * np.array([-1.0, -1.0, 1.0])
    return {"module": module, "colour": colour, "normal": normal, "rough": rough}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("names", nargs="*", help="surfaces to paint (default: every module)")
    parser.add_argument("--out", type=Path, default=Path("art/kit"))
    parser.add_argument("--preview", type=Path, help="also write a shaded 3 x 3 preview of each surface here")
    parser.add_argument("--no-palette", action="store_true", help="keep each module's own colours")
    args = parser.parse_args()
    names = args.names or modules()
    palette = None if args.no_palette else load_palette(WORLD)
    args.out.mkdir(parents=True, exist_ok=True)
    tiles_path, bases_path = args.out / "tiles.json", args.out / "bases.json"
    tiles = json.loads(tiles_path.read_text()) if tiles_path.exists() else {}
    bases = json.loads(bases_path.read_text()) if bases_path.exists() else {}
    for name in names:
        made = paint(name, palette)
        module = made["module"]
        n = module.TEXELS
        scale = min(4 if n >= 256 else 8, MAX_PIXELS // n)
        normal_rgb = ((made["normal"] * 0.5 + 0.5) * 255).round().astype(np.uint8)
        for kind, data, mode in (("color", made["colour"], "RGB"), ("normal", normal_rgb, "RGB"), ("rough", made["rough"], "L")):
            Image.fromarray(np.ascontiguousarray(data)).convert(mode).resize((n * scale, n * scale), Image.NEAREST).save(
                args.out / f"{name}_{kind}.png", pnginfo=png_info(name)
            )
        tiles[name] = n / 10
        bases[name] = module.BASE
        colours = len(np.unique(made["colour"].reshape(-1, 3), axis=0))
        print(f"{name}: {n} texels, {n / 10} studs, x{scale} = {n * scale} px, {colours} colours, base {module.BASE}")
        if args.preview:
            args.preview.mkdir(parents=True, exist_ok=True)
            shade = np.clip(made["normal"] @ LIGHT / 0.71, 0.6, 1.25)[..., None]
            shaded = np.clip(made["colour"].astype(float) * shade, 0, 255).astype(np.uint8)
            tiled = np.tile(shaded, (3, 3, 1))
            Image.fromarray(tiled).resize((tiled.shape[1] * 2, tiled.shape[0] * 2), Image.NEAREST).save(
                args.preview / f"{name}_3x3.png"
            )
    tiles_path.write_text(json.dumps(tiles, indent=1, sort_keys=True) + "\n")
    bases_path.write_text(json.dumps(bases, indent=1, sort_keys=True) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
