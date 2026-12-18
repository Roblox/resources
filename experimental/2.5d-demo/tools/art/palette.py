"""Reads the world palette (art/palette/<version>.json) and maps an image onto it, for the kit painters."""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np


def load(path) -> np.ndarray:
    """A palette's colours as (n, 3) bytes, from a JSON list of RGB triplets or a record with `colors_rgb`."""
    record = json.loads(Path(path).read_text())
    colors = record["colors_rgb"] if isinstance(record, dict) else record
    palette = np.asarray(colors)
    if palette.ndim != 2 or palette.shape[1] != 3 or not 1 <= len(palette) <= 256:
        raise ValueError("Palette JSON must contain 1..256 RGB triplets, optionally under colors_rgb")
    if (
        not np.isfinite(palette).all()
        or np.any(palette < 0)
        or np.any(palette > 255)
        or np.any(palette != np.round(palette))
    ):
        raise ValueError("Palette components must be integer bytes")
    return palette.astype(np.uint8)


def snap(rgb: np.ndarray, palette: np.ndarray) -> np.ndarray:
    """Each pixel's nearest palette colour (RGB distance; the first of equals)."""
    flat = rgb.reshape(-1, 3).astype(np.int32)
    colors = palette.astype(np.int32)
    mapped = np.empty_like(flat, dtype=np.uint8)
    for start in range(0, len(flat), 4096):
        distance = np.sum((flat[start : start + 4096, None] - colors[None]) ** 2, axis=2)
        mapped[start : start + 4096] = palette[distance.argmin(axis=1)]
    return mapped.reshape(rgb.shape)
