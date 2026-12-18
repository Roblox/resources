"""Shared helpers for kit v2's surface painters (tools/kit/surfaces/__init__.py): the world palette's ramps, tiling
noise, a normal from a height field, lighting and ramp lookup. Everything wraps across the tile's edges."""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[3]
WORLD = ROOT / "art" / "palette" / "world_v2.json"
# Light from the screen's upper left, as on every kit surface (tools/paint_world.py).
LIGHT = np.array([-0.5, 0.5, 0.71])


def _ramps() -> dict:
    record = json.loads(WORLD.read_text())
    return {
        name: [tuple(int(h[i : i + 2], 16) for i in (1, 3, 5)) for h in ramp["hex"]]
        for name, ramp in record["ramps"].items()
    }


# The world palette's ramps by name, each dark to light: grass, foliage, earth, limestone, timber, terracotta,
# plaster, straw, water, iron, accents and lime (art/palette/world_v2.json).
RAMPS = _ramps()


def grid(n: int) -> tuple[np.ndarray, np.ndarray]:
    """The tile's texel coordinates Y and X, 0 to 1."""
    y, x = np.mgrid[0:n, 0:n] / n
    return y, x


def waves(rng, n: int, count: int = 4, top: int = 4) -> np.ndarray:
    """Low-frequency noise (-1 to 1) that repeats exactly across the tile: waves of whole frequencies."""
    y, x = grid(n)
    out = np.zeros((n, n))
    for _ in range(count):
        fx, fy = rng.integers(0, top + 1, 2)
        if fx == 0 and fy == 0:
            fy = 1
        out += np.sin(2 * np.pi * (fx * x + fy * y) + rng.uniform(0, 2 * np.pi))
    return out / count


def blobs(rng, n: int, cells: int) -> np.ndarray:
    """Round patches (-1 to 1) that repeat exactly across the tile: a wrapped random grid upsampled bicubically."""
    field = rng.random((cells, cells))
    wrapped = np.tile(field, (3, 3))
    image = Image.fromarray((wrapped * 255).astype(np.uint8)).resize((3 * n, 3 * n), Image.BICUBIC)
    return np.asarray(image, dtype=float)[n : 2 * n, n : 2 * n] / 255 * 2 - 1


def normal_of(height: np.ndarray, strength: float = 2.2) -> np.ndarray:
    """A tangent-space normal (OpenGL, green up) per texel from a height field, by wrapped central differences."""
    gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) / 2
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / 2
    normal = np.dstack([-gx * strength, gy * strength, np.ones_like(height)])
    return normal / np.linalg.norm(normal, axis=2, keepdims=True)


def lit(height: np.ndarray, strength: float = 2.2) -> np.ndarray:
    """How much each texel faces the light, about -0.3 to 1 (0.71 on a flat face)."""
    return normal_of(height, strength) @ LIGHT


def ramp(colours, level: np.ndarray) -> np.ndarray:
    """Each texel's colour from a ramp (dark to light) at a level, rounded to the nearest step and clamped."""
    colours = np.array(colours, dtype=float)
    return colours[np.clip(np.round(level), 0, len(colours) - 1).astype(int)]


def wrap_stamp(field: np.ndarray, y: int, x: int, patch: np.ndarray, mode: str = "max") -> None:
    """Writes `patch` into `field` with its top left at (y, x), wrapping across the tile's edges."""
    n = field.shape[0]
    h, w = patch.shape
    ys = (np.arange(h) + y) % n
    xs = (np.arange(w) + x) % n
    region = field[np.ix_(ys, xs)]
    field[np.ix_(ys, xs)] = np.maximum(region, patch) if mode == "max" else patch


def voronoi(rng, n: int, cells: int, jitter: float = 0.8) -> tuple[np.ndarray, np.ndarray]:
    """A tiling Voronoi of about cells x cells sites: each texel's cell id and its distance to the cell's edge
    (texels; 0 on an edge). For flagstones, pebbles and stone faces."""
    gy, gx = np.mgrid[0:cells, 0:cells]
    sites = (np.dstack([gy, gx]).reshape(-1, 2) + 0.5 + rng.uniform(-jitter / 2, jitter / 2, (cells * cells, 2))) * (n / cells)
    yy, xx = np.mgrid[0:n, 0:n] + 0.5
    best = np.full((n, n), np.inf)
    second = np.full((n, n), np.inf)
    ids = np.zeros((n, n), dtype=int)
    for i, (sy, sx) in enumerate(sites):
        dy = np.abs(yy - sy)
        dx = np.abs(xx - sx)
        dy = np.minimum(dy, n - dy)
        dx = np.minimum(dx, n - dx)
        d = np.hypot(dy, dx)
        closer = d < best
        second = np.where(closer, best, np.minimum(second, d))
        ids = np.where(closer, i, ids)
        best = np.where(closer, d, best)
    return ids, (second - best) / 2
