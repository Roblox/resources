#!/usr/bin/env python3
"""Writes a softened copy of kit cards for the foreground: the look blurs what stands nearer than the focus,
and Roblox's depth of field does not blur a clear part's Decal there, so the blur
is baked into the card. Blurs colour premultiplied by alpha, so edges do not darken, by `--sigma` texels.

    python3 tools/kit/soften_cards.py bush grass_tuft --sigma 1.5 [--suffix _soft]

Writes art/kit/cards/<name><suffix>.png and records it in cards.json with the same size in studs.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
CARDS = ROOT / "art" / "kit" / "cards"


def soften(image: Image.Image, sigma_px: float) -> Image.Image:
    rgba = np.asarray(image.convert("RGBA")).astype(float) / 255
    alpha = rgba[..., 3:4]
    pad = int(np.ceil(sigma_px * 3))
    premult = np.concatenate([rgba[..., :3] * alpha, alpha], axis=2)
    premult = np.pad(premult, ((pad, pad), (pad, pad), (0, 0)))
    channels = []
    for c in range(4):
        layer = Image.fromarray((premult[..., c] * 255).astype(np.uint8))
        channels.append(np.asarray(layer.filter(ImageFilter.GaussianBlur(sigma_px))).astype(float) / 255)
    out = np.stack(channels, axis=2)
    a = out[..., 3:4]
    colour = np.where(a > 1e-3, out[..., :3] / np.maximum(a, 1e-3), 0)
    result = np.concatenate([np.clip(colour, 0, 1), a], axis=2)
    return Image.fromarray((result * 255).round().astype(np.uint8))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("names", nargs="+")
    parser.add_argument("--sigma", type=float, required=True, help="blur in texels of the card")
    parser.add_argument("--suffix", default="_soft")
    args = parser.parse_args()
    record_path = CARDS / "cards.json"
    record = json.loads(record_path.read_text())
    for name in args.names:
        info = record[name]
        image = Image.open(CARDS / f"{name}.png")
        sigma_px = args.sigma * info.get("scale", 1)
        soft = soften(image, sigma_px)
        # The blur spreads past the card's edges, so the card grows by the padding on each side.
        grow_w = soft.width / image.width
        grow_h = soft.height / image.height
        out = f"{name}{args.suffix}"
        soft.save(CARDS / f"{out}.png")
        record[out] = {
            "studs": [round(info["studs"][0] * grow_w, 3), round(info["studs"][1] * grow_h, 3)],
            "texels": [round(info["texels"][0] * grow_w), round(info["texels"][1] * grow_h)],
            "scale": info.get("scale", 1),
            "opaque": False,
            "source": f"{name}.png",
            "soft_sigma": args.sigma,
            "base_offset": round(info["studs"][1] * (grow_h - 1) / 2, 3),
        }
        print(f"{out}: sigma {args.sigma} texels, {soft.width} x {soft.height} px")
    record_path.write_text(json.dumps(record, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
