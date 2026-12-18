#!/usr/bin/env python3
"""Paints the world's pixel-kit surfaces, one set of maps for every MaterialVariant in
MaterialService.KitMaterials, as new art owned by the place's owner.

    python3 paint_world.py OUT_DIR [--only a,b] [--sheet PREVIEW.png]

The rules come from the project's look spec and from pixel-art practice:
- 10 texels a stud at the variant's own tile (64, 128 or 256 texels for 6.4, 12.8 or 25.6 studs),
  pre-scaled with nearest-neighbour by a whole number to at most 1024 pixels, because Roblox filters.
- Shading baked from the image's upper left, plus tangent-space normal (OpenGL, green up) and roughness maps,
  so lamps model every stone as lit pixel art does.
- 4 to 6 colours a material on a hue-shifted ramp (cool shadows, warm lights, saturation highest in the
  middle tones); ground quieter than the sprites that stand on it.
- Clusters, not noise: no lone texels except chosen accents (flowers, sparkles); seamless on both axes;
  a slow tint across the whole tile (Acquire's gradient colouring) so the repeat is hard to count.
Writes <name>_color.png, <name>_normal.png and <name>_rough.png, and tiles.json (studs a tile).
"""
from __future__ import annotations

import argparse
import colorsys
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

LIGHT = np.array([-0.5, 0.5, 0.71])
LIGHT = LIGHT / np.linalg.norm(LIGHT)
MAX_PIXELS = 1024


class Tile:
    def __init__(self, n: int, seed: int):
        self.n = n
        self.rng = np.random.default_rng(seed)
        self.Y, self.X = np.mgrid[0:n, 0:n] / n
        self.area = (n / 64) ** 2

    def waves(self, count=4, top=4):
        out = np.zeros((self.n, self.n))
        for _ in range(count):
            fx, fy = self.rng.integers(0, top + 1, 2)
            if fx == 0 and fy == 0:
                fy = 1
            out += np.sin(2 * np.pi * (fx * self.X + fy * self.Y) + self.rng.uniform(0, 2 * np.pi))
        return out / count

    def blobs(self, cells: int):
        """Round patches from -1 to 1 that wrap: a random grid, tiled 3 x 3 and upsampled bicubically."""
        n = self.n
        grid = self.rng.random((cells, cells))
        image = Image.fromarray((np.tile(grid, (3, 3)) * 255).astype(np.uint8)).resize((3 * n, 3 * n), Image.BICUBIC)
        return np.asarray(image, dtype=float)[n : 2 * n, n : 2 * n] / 127.5 - 1

    def voronoi(self, count: int, stretch=(1.0, 1.0), relax=2):
        """Wrapped cells: per texel the nearest point's index and the distances to the nearest two points,
        with distance measured in texels after dividing x and y by `stretch` (stretched cells)."""
        n = self.n
        pts = self.rng.random((count, 2)) * n
        ys, xs = np.mgrid[0:n, 0:n]
        flat = np.stack([xs.ravel() + 0.5, ys.ravel() + 0.5], axis=1)
        for _ in range(relax + 1):
            d1 = np.full(len(flat), np.inf)
            d2 = np.full(len(flat), np.inf)
            idx = np.zeros(len(flat), dtype=int)
            for start in range(0, count, 48):
                chunk = pts[start : start + 48]
                for ox in (-n, 0, n):
                    for oy in (-n, 0, n):
                        dx = (flat[:, None, 0] - (chunk[None, :, 0] + ox)) / stretch[0]
                        dy = (flat[:, None, 1] - (chunk[None, :, 1] + oy)) / stretch[1]
                        d = np.sqrt(dx * dx + dy * dy)
                        for j in range(d.shape[1]):
                            dj = d[:, j]
                            closer = dj < d1
                            second = (~closer) & (dj < d2)
                            d2 = np.where(closer, d1, np.where(second, dj, d2))
                            idx = np.where(closer, start + j, idx)
                            d1 = np.where(closer, dj, d1)
            if _ < relax:
                # Lloyd step: move each point to its cell's wrapped centroid.
                for k in range(count):
                    mine = flat[idx == k]
                    if len(mine):
                        ang = mine / n * 2 * np.pi
                        cx = np.arctan2(np.sin(ang[:, 0]).mean(), np.cos(ang[:, 0]).mean()) % (2 * np.pi)
                        cy = np.arctan2(np.sin(ang[:, 1]).mean(), np.cos(ang[:, 1]).mean()) % (2 * np.pi)
                        pts[k] = (cx / (2 * np.pi) * n, cy / (2 * np.pi) * n)
        return idx.reshape(n, n), d1.reshape(n, n), d2.reshape(n, n)


def angle_lerp(a: float, b: float, t: float) -> float:
    d = ((b - a + 180) % 360) - 180
    return (a + d * t) % 360


def ramp(hue: float, sat: float, v0: float, v1: float, steps: int = 6, shift: float = 0.22):
    """A hue-shifted ramp from dark to light: shadows turn toward blue-violet, lights toward warm yellow,
    and saturation peaks in the middle tones."""
    out = []
    for i in range(steps):
        t = i / (steps - 1)
        h = angle_lerp(hue, 250, (0.5 - t) * 2 * shift) if t < 0.5 else angle_lerp(hue, 55, (t - 0.5) * 2 * shift)
        s = np.clip(sat * (0.8 + 0.4 * np.sin(np.pi * t)) * (1 - 0.25 * t * t), 0, 1)
        v = v0 + (v1 - v0) * t
        r, g, b = colorsys.hsv_to_rgb(h / 360, s, v)
        out.append((round(r * 255), round(g * 255), round(b * 255)))
    return out


def normal_of(height, strength):
    gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) / 2
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / 2
    normal = np.dstack([-gx * strength, gy * strength, np.ones_like(height)])
    return normal / np.linalg.norm(normal, axis=2, keepdims=True)


def clean_orphans(index, keep=None, passes=2):
    """Replaces a texel whose four neighbours all differ from it by its most common neighbour, so the
    texture is made of clusters. `keep` marks accents that may stand alone."""
    index = index.copy()
    for _ in range(passes):
        nb = np.stack([np.roll(index, 1, 0), np.roll(index, -1, 0), np.roll(index, 1, 1), np.roll(index, -1, 1)])
        lonely = np.all(nb != index[None], axis=0)
        if keep is not None:
            lonely &= ~keep
        if not lonely.any():
            break
        ys, xs = np.nonzero(lonely)
        for y, x in zip(ys, xs):
            values, counts = np.unique(nb[:, y, x], return_counts=True)
            index[y, x] = values[np.argmax(counts)]
    return index


def finish(t: Tile, palette, level, extra=None, keep=None):
    """Quantizes `level` onto the palette (plus extra colours named by index >= len(palette)), cleans
    orphans, and returns the RGB image."""
    colours = np.array(list(palette) + list(extra or []), dtype=float)
    index = np.clip(np.round(level), 0, len(palette) - 1).astype(int)
    if keep is not None:
        index = np.where(keep >= 0, keep, index)
    index = clean_orphans(index, keep=None if keep is None else keep >= 0)
    return colours[index].astype(np.uint8)


def tint(t: Tile, amount=0.45):
    """The slow tint across the tile that hides its repeat."""
    return amount * t.blobs(3) + 0.5 * amount * t.blobs(6)


def lit_level(normal, gain):
    return ((normal @ LIGHT) - LIGHT[2]) * gain


# --- Layouts -------------------------------------------------------------------------------------------

def courses(t: Tile, heights, widths, round_share=0.15, jag=0.0, gap=1.0):
    """Rows of blocks that wrap: per texel the block id (-1 in joints) and the distance inside the block."""
    n = t.n
    ids = np.full((n, n), -1, dtype=int)
    inside = np.zeros((n, n))
    y, block = 0, 0
    rows = []
    while y < n:
        h = int(t.rng.integers(heights[0], heights[1] + 1))
        if n - (y + h) < heights[0]:
            h = n - y
        rows.append((y, h))
        y += h
    for y0, h in rows:
        x = int(t.rng.integers(0, widths[1]))
        stop = x + n
        while x < stop:
            w = int(t.rng.integers(widths[0], widths[1] + 1))
            if stop - (x + w) < widths[0]:
                w = stop - x
            radius = min(w, h) * round_share * t.rng.uniform(0.7, 1.2)
            inset_top = t.rng.uniform(0, jag * h)
            inset_bot = t.rng.uniform(0, jag * h)
            for dx in range(w):
                for dy in range(h):
                    px, py = dx + 0.5 - w / 2, dy + 0.5 - h / 2
                    hy = h / 2 - gap / 2 - (inset_top if py < 0 else inset_bot) * (abs(px) / (w / 2)) ** 2
                    qx = abs(px) - (w / 2 - gap / 2 - radius)
                    qy = abs(py) - (hy - radius)
                    outside = np.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - radius
                    if outside < -0.1:
                        ty, tx = (y0 + dy) % n, (x + dx) % n
                        ids[ty, tx] = block
                        inside[ty, tx] = -outside
            x += w
            block += 1
    return ids, inside


def stones_shade(t: Tile, ids, inside, palette, joint_colour, dome=2.0, gain=7.0, tone=0.5, base=2.2, grain=0.0):
    joint = ids < 0
    height = np.clip(inside / dome, 0, 1) ** 0.6
    height[joint] = 0
    if grain:
        height = height + grain * t.blobs(t.n // 6) * (~joint)
    normal = normal_of(height, 2.4)
    stones = ids.max() + 2
    stone_tone = t.rng.normal(0, tone, stones)
    level = base + lit_level(normal, gain) + stone_tone[np.maximum(ids, 0)] + tint(t, 0.35)
    keep = np.where(joint, len(palette), -1)
    colour = finish(t, palette, level, extra=[joint_colour], keep=keep)
    return colour, normal, joint


# --- Materials ---------------------------------------------------------------------------------------

def m_brick(t):
    ids, inside = courses(t, (8, 8), (12, 16), 0.12)
    pal = ramp(12, 0.52, 0.27, 0.70)
    c, nrm, joint = stones_shade(t, ids, inside, pal, (66, 52, 50), tone=0.45, grain=0.08)
    return c, nrm, np.where(joint, 250, 190)


def m_stone(t):
    ids, inside = courses(t, (16, 16), (18, 28), 0.08)
    pal = ramp(40, 0.17, 0.46, 0.84)
    c, nrm, joint = stones_shade(t, ids, inside, pal, (104, 94, 82), tone=0.3, grain=0.06)
    return c, nrm, np.where(joint, 250, 200)


def m_slab(t):
    ids, inside = courses(t, (16, 16), (16, 24), 0.1)
    pal = ramp(222, 0.12, 0.27, 0.62)
    c, nrm, joint = stones_shade(t, ids, inside, pal, (44, 46, 54), tone=0.35, grain=0.05)
    return c, nrm, np.where(joint, 250, 195)


def m_cobble(t):
    # Large rounded cobbles, a little taller than wide so they read round from the low camera (look spec:
    # the reference's plaza cobbles are larger and rounder than our first kit's).
    ids, inside = courses(t, (15, 18), (12, 17), 0.42, jag=0.2, gap=1.4)
    pal = ramp(222, 0.17, 0.22, 0.66)
    c, nrm, joint = stones_shade(t, ids, inside, pal, (30, 33, 44), dome=3.2, tone=0.5, gain=8.0)
    return c, nrm, np.where(joint, 255, 160)


def m_ashlar(t):
    ids, inside = courses(t, (14, 18), (24, 44), 0.06)
    pal = ramp(36, 0.30, 0.46, 0.84)
    c, nrm, joint = stones_shade(t, ids, inside, pal, (112, 92, 70), dome=1.6, tone=0.35, grain=0.07)
    return c, nrm, np.where(joint, 250, 210)


def m_drystone(t):
    # A dry-stone wall: flat, irregular stones laid in rough courses, with deep unmortared gaps.
    ids, inside = courses(t, (5, 10), (10, 26), 0.35, jag=0.45, gap=1.4)
    pal = ramp(34, 0.13, 0.24, 0.70)
    c, nrm, joint = stones_shade(t, ids, inside, pal, (32, 30, 28), dome=1.8, tone=0.55)
    return c, nrm, np.where(joint, 255, 215)


def cells_shade(t, count, stretch, palette, joint_colour, joint_width, dome, tone, gain=6.0, base=2.3, relax=2):
    idx, d1, d2 = t.voronoi(count, stretch, relax)
    edge = d2 - d1
    joint = edge < joint_width
    inside = np.clip(edge - joint_width, 0, None)
    height = np.clip(inside / dome, 0, 1) ** 0.55
    height[joint] = 0
    normal = normal_of(height, 2.2)
    stone_tone = t.rng.normal(0, tone, count)
    level = base + lit_level(normal, gain) + stone_tone[idx] + tint(t, 0.3)
    keep = np.where(joint, len(palette), -1)
    return finish(t, palette, level, extra=[joint_colour], keep=keep), normal, joint


def m_flagstone(t):
    count = int(110 * t.area / 16)
    pal = ramp(30, 0.10, 0.40, 0.74)
    c, nrm, joint = cells_shade(t, count, (1.0, 1.35), pal, (74, 66, 54), 1.1, 3.0, 0.4)
    return c, nrm, np.where(joint, 245, 205)


def m_creekbed(t):
    count = int(150 * t.area / 4)
    pal = ramp(32, 0.26, 0.18, 0.58)
    c, nrm, joint = cells_shade(t, count, (1.0, 1.3), pal, (52, 42, 32), 0.9, 2.4, 0.6, gain=7.0, relax=1)
    return c, nrm, np.where(joint, 150, 105)


def grass_field(t, hue, flowers_per_tile, patches, palette=None, flower_colours=None):
    n = t.n
    height = 0.2 * t.blobs(n // 24)
    tip = np.zeros((n, n), dtype=bool)
    flower = np.full((n, n), -1, dtype=int)
    for _ in range(int(170 * t.area)):
        x, y = t.rng.integers(0, n, 2)
        lean = int(t.rng.choice([-1, 0, 1]))
        length = int(t.rng.integers(3, 7))
        for k in range(length):
            yy, xx = (y - k) % n, (x + (lean if k > length // 2 else 0)) % n
            height[yy, xx] = max(height[yy, xx], 0.35 + k / length * 0.65)
        tip[(y - length + 1) % n, (x + lean) % n] = True
    pal = palette or ramp(hue, 0.50, 0.17, 0.66)
    colours = flower_colours or [(232, 206, 96), (238, 232, 214), (172, 128, 204)]
    for _ in range(int(flowers_per_tile * t.area)):
        x, y = t.rng.integers(0, n, 2)
        k = int(t.rng.integers(0, len(colours)))
        flower[y % n, x % n] = len(pal) + k
        flower[y % n, (x + 1) % n] = len(pal) + k
        if t.rng.random() < 0.5:
            flower[(y - 1) % n, x % n] = len(pal) + k
    normal = normal_of(height, 2.5)
    level = 1.7 + height * 2.4 + lit_level(normal, 5.0) + patches * t.blobs(n // 40) + 0.5 * patches * t.blobs(n // 18) + tint(t, 0.2)
    level[tip] += 0.6
    colour = finish(t, pal, level, extra=colours, keep=flower)
    return colour, normal, np.full((n, n), 215)


def m_grass(t):
    return grass_field(t, 64, 6, 0.3)


def m_meadow(t):
    return grass_field(t, 70, 34, 0.35, palette=ramp(70, 0.48, 0.20, 0.70))


def m_path(t):
    n = t.n
    height = 0.2 * t.waves(4, 4)
    pebble = np.zeros((n, n))
    for _ in range(int(46 * t.area)):
        x, y = t.rng.integers(0, n, 2)
        r = t.rng.uniform(0.9, 2.0)
        for dy in range(-2, 3):
            for dx in range(-2, 3):
                d = (dx * dx + dy * dy) ** 0.5
                if d <= r:
                    yy, xx = (y + dy) % n, (x + dx) % n
                    pebble[yy, xx] = max(pebble[yy, xx], 1 - d / (r + 0.6))
    height = height + pebble * 0.9
    normal = normal_of(height, 3.0)
    pal = ramp(32, 0.38, 0.30, 0.76)
    level = 2.3 + 0.35 * t.blobs(n // 32) + 0.25 * t.blobs(n // 12) + lit_level(normal, 6.0) + pebble * 0.8 + tint(t, 0.2)
    return finish(t, pal, level), normal, np.where(pebble > 0.2, 170, 235)


def strata(t, band_h, block_w, palette, gain=7.0, tone=0.45):
    """A cliff of thick strata broken into blocky faces: each face a slab lit from the upper left, with a
    dark crack between faces and a lit ledge on each stratum's top."""
    ids, inside = courses(t, band_h, block_w, 0.18, jag=0.35, gap=1.2)
    joint = ids < 0
    height = np.clip(inside / 3.0, 0, 1) ** 0.5 + 0.12 * t.blobs(t.n // 10) * (~joint)
    height[joint] = 0
    normal = normal_of(height, 3.0)
    face_tone = t.rng.normal(0, tone, ids.max() + 2)[np.maximum(ids, 0)]
    level = 2.4 + lit_level(normal, gain) + face_tone + 0.3 * t.blobs(t.n // 20) + tint(t, 0.25)
    keep = np.where(joint, len(palette), -1)
    dark = tuple(int(c * 0.55) for c in palette[0])
    return finish(t, palette, level, extra=[dark], keep=keep), normal, np.where(joint, 250, 225)


def m_rock(t):
    return strata(t, (12, 20), (18, 40), ramp(30, 0.12, 0.24, 0.70))


def m_rockface(t):
    return strata(t, (10, 16), (12, 26), ramp(26, 0.14, 0.22, 0.68), gain=8.0, tone=0.55)


def m_turf(t):
    n = t.n
    ids, inside = courses(t, (5, 7), (8, 16), 0.2)
    joint = ids < 0
    height = np.clip(inside / 2, 0, 1) * 0.4 + 0.55 + 0.12 * t.waves(4, 5)
    height[joint] = 0.1
    normal = normal_of(height, 3.0)
    pal = ramp(28, 0.42, 0.14, 0.52)
    tone = t.rng.normal(0, 0.6, ids.max() + 2)[np.maximum(ids, 0)]
    level = 2.3 + tone + lit_level(normal, 6.0) + 0.4 * t.waves(3, 3) + tint(t, 0.25)
    moss = np.full((n, n), -1)
    top = np.roll(joint, 1, 0) & ~joint & (t.rng.random((n, n)) < 0.45)
    moss[top] = len(pal) + 1
    moss[np.roll(top, 1, 1) & ~joint] = len(pal) + 1
    moss[joint] = len(pal)
    colour = finish(t, pal, level, extra=[(26, 18, 14), (86, 96, 46)], keep=moss)
    return colour, normal, np.where(joint, 255, 230)


def m_soil(t):
    n = t.n
    height = 0.3 * t.blobs(n // 10)
    clod = np.zeros((n, n))
    for _ in range(int(60 * t.area)):
        x, y = t.rng.integers(0, n, 2)
        w, h = int(t.rng.integers(2, 4)), int(t.rng.integers(2, 3))
        for dy in range(h):
            for dx in range(w):
                clod[(y + dy) % n, (x + dx) % n] = 1
    height = height + 0.6 * clod
    normal = normal_of(height, 3.0)
    pal = ramp(24, 0.42, 0.12, 0.46)
    level = 2.2 + lit_level(normal, 6.5) + 0.35 * t.blobs(n // 16) + 0.5 * clod + tint(t, 0.2)
    return finish(t, pal, level), normal, np.where(clod > 0, 200, 240)


def m_sand(t):
    n = t.n
    ripple = np.sin(2 * np.pi * (t.Y * 18 + 0.6 * t.waves(2, 2)))
    height = 0.25 * ripple + 0.15 * t.waves(3, 3)
    grain = np.full((n, n), -1)
    pal = ramp(42, 0.30, 0.52, 0.84, steps=5)
    for _ in range(int(40 * t.area)):
        x, y = t.rng.integers(0, n, 2)
        grain[y % n, x % n] = 1
        grain[y % n, (x + 1) % n] = 1
    normal = normal_of(height, 2.0)
    level = 2.4 + lit_level(normal, 5.0) + 0.6 * ripple + tint(t, 0.35)
    return finish(t, pal, level, keep=grain), normal, np.full((n, n), 235)


def m_plaster(t):
    n = t.n
    trowel = 0.35 * t.blobs(n // 6) + 0.25 * t.blobs(n // 3)
    height = 0.12 * trowel + 0.05 * t.blobs(n // 4)
    crack = np.zeros((n, n), dtype=bool)
    for _ in range(int(3 * t.area)):
        x, y = t.rng.integers(0, n, 2)
        for k in range(int(t.rng.integers(5, 12))):
            x += int(t.rng.choice([-1, 0, 1]))
            crack[(y + k) % n, x % n] = True
    height[crack] -= 0.25
    normal = normal_of(height, 3.0)
    pal = ramp(38, 0.15, 0.60, 0.80, steps=5, shift=0.18)
    level = 2.3 + lit_level(normal, 4.0) + 0.9 * trowel + tint(t, 0.15)
    level[crack] = 0.6
    return finish(t, pal, level), normal, np.where(crack, 250, 232)


def m_roof(t):
    n = t.n
    row = 16
    height = np.zeros((n, n))
    tone = np.zeros((n, n))
    gap = np.zeros((n, n), dtype=bool)
    for r in range(n // row):
        y0 = r * row
        shift = 8 if r % 2 else 0
        x = shift
        while x < shift + n:
            w = 16
            v = t.rng.normal(0, 0.45)
            for dx in range(w):
                cx = dx + 0.5 - w / 2
                for k in range(row):
                    # A clay tile: a rounded lower edge, shaded under the row above it.
                    bottom = row - 1 - (abs(cx) / (w / 2)) ** 2 * row * 0.3
                    yy, xx = (y0 + k) % n, (x + dx) % n
                    if k <= bottom:
                        height[yy, xx] = 0.45 + 0.5 * (k / row) + 0.25 * (1 - (abs(cx) / (w / 2)) ** 2)
                        tone[yy, xx] = v
                    else:
                        gap[yy, xx] = True
                gap[(y0) % n, (x + dx) % n] = True
            x += w
    normal = normal_of(height, 2.6)
    pal = ramp(12, 0.50, 0.24, 0.68)
    level = 2.4 + tone + lit_level(normal, 6.0) + tint(t, 0.35)
    keep = np.where(gap, len(pal), -1)
    colour = finish(t, pal, level, extra=[(58, 34, 30)], keep=keep)
    return colour, normal, np.where(gap, 250, 185)


def m_iron(t):
    # Wrought iron: dark and quiet, with faint hammer marks; lamps and rails carry it, so it stays plain.
    n = t.n
    dents = t.blobs(n // 4)
    height = 0.15 * dents + 0.06 * t.blobs(n // 2)
    normal = normal_of(height, 2.0)
    pal = ramp(220, 0.14, 0.12, 0.42, steps=5)
    level = 2.0 + lit_level(normal, 5.0) + 0.45 * dents + tint(t, 0.15)
    return finish(t, pal, level), normal, np.full((n, n), 150)


def m_wood(t):
    n = t.n
    plank = 8
    height = np.zeros((n, n))
    tone = np.zeros((n, n))
    gap = np.zeros((n, n), dtype=bool)
    for r in range(n // plank):
        y0 = r * plank
        shift = int(t.rng.integers(0, n))
        length = int(t.rng.integers(24, 40))
        v = t.rng.uniform(-0.6, 0.6)
        for k in range(plank):
            height[y0 + k, :] = 0.8 - abs(k - plank / 2 + 0.5) / plank * 0.4
            tone[y0 + k, :] = v
        gap[y0, :] = True
        for x in range(0, n, length):
            gap[y0 : y0 + plank, (x + shift) % n] = True
    grain = 0.35 * np.sin(2 * np.pi * (t.X * 3 + 0.5 * t.waves(2, 2)) * 4)
    height = height + 0.15 * grain
    height[gap] = 0
    normal = normal_of(height, 2.6)
    pal = ramp(28, 0.50, 0.24, 0.72)
    level = 2.4 + tone + grain * 1.2 + lit_level(normal, 6.0) + tint(t, 0.25)
    keep = np.where(gap, len(pal), -1)
    colour = finish(t, pal, level, extra=[(42, 28, 20)], keep=keep)
    return colour, normal, np.where(gap, 255, 205)


def m_water(t):
    n = t.n
    height = 0.4 * t.waves(5, 4)
    ripple = np.zeros((n, n), dtype=bool)
    for _ in range(int(26 * t.area)):
        x, y = t.rng.integers(0, n, 2)
        for k in range(int(t.rng.integers(3, 7))):
            ripple[y % n, (x + k) % n] = True
    sparkle = np.full((n, n), -1)
    pal = ramp(196, 0.45, 0.18, 0.58)
    for _ in range(int(5 * t.area)):
        x, y = t.rng.integers(0, n, 2)
        sparkle[y % n, x % n] = len(pal)
    normal = normal_of(height, 1.6)
    level = 2.0 + height * 2.0 + tint(t, 0.3)
    level[ripple] += 1.6
    return finish(t, pal, level, extra=[(206, 228, 226)], keep=sparkle), normal, np.full((n, n), 40)


def soften(colour, normal, rough):
    """A calmer copy for the near and far layers: a third less contrast, a little blur, gentler normals."""
    img = colour.astype(float)
    blurred = np.asarray(Image.fromarray(colour).filter(ImageFilter.BoxBlur(1)), dtype=float)
    mean = img.reshape(-1, 3).mean(axis=0)
    soft = (0.5 * img + 0.5 * blurred - mean) * 0.7 + mean
    flat = normal.copy()
    flat[..., :2] *= 0.5
    flat /= np.linalg.norm(flat, axis=2, keepdims=True)
    return np.clip(soft, 0, 255).astype(np.uint8), flat, rough


# name: (painter, seed, texels, soft-of)
MATERIALS = {
    "ashlar": (m_ashlar, 101, 128, None),
    "brick": (m_brick, 102, 64, None),
    "cobble": (m_cobble, 103, 128, None),
    "creekbed": (m_creekbed, 104, 128, None),
    "drystone": (m_drystone, 105, 128, None),
    "drystone_soft": (m_drystone, 105, 128, "drystone"),
    "flagstone": (m_flagstone, 106, 256, None),
    "grass": (m_grass, 107, 256, None),
    "grass_soft": (m_grass, 107, 256, "grass"),
    "iron": (m_iron, 108, 64, None),
    "meadow": (m_meadow, 109, 256, None),
    "meadow_soft": (m_meadow, 109, 256, "meadow"),
    "path": (m_path, 110, 256, None),
    "plaster": (m_plaster, 111, 128, None),
    "plaster_soft": (m_plaster, 111, 128, "plaster"),
    "rock": (m_rock, 112, 256, None),
    "rockface": (m_rockface, 113, 128, None),
    "roof": (m_roof, 114, 128, None),
    "roof_soft": (m_roof, 114, 128, "roof"),
    "sand": (m_sand, 115, 256, None),
    "slab": (m_slab, 116, 64, None),
    "soil": (m_soil, 117, 128, None),
    "stone": (m_stone, 118, 64, None),
    "turf": (m_turf, 119, 256, None),
    "water": (m_water, 120, 64, None),
    "wood": (m_wood, 121, 64, None),
}


def paint(name):
    painter, seed, texels, soft_of = MATERIALS[name]
    t = Tile(texels, seed)
    colour, normal, rough = painter(t)
    if soft_of:
        colour, normal, rough = soften(colour, normal, rough)
    return texels, colour, normal, np.asarray(rough).astype(np.uint8)


def write(out: Path, name, texels, colour, normal, rough):
    pixels = min(MAX_PIXELS, texels * 8)
    normal_rgb = ((normal * 0.5 + 0.5) * 255).round().astype(np.uint8)
    for kind, data, mode in (("color", colour, "RGB"), ("normal", normal_rgb, "RGB"), ("rough", rough, "L")):
        Image.fromarray(data).convert(mode).resize((pixels, pixels), Image.NEAREST).save(out / f"{name}_{kind}.png")
    return pixels


def contact_sheet(out: Path, painted: dict, path: Path):
    cell, cols = 256, 6
    rows = (len(painted) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cell, rows * (cell + 18)), (20, 20, 24))
    draw = ImageDraw.Draw(sheet)
    for i, (name, (texels, colour)) in enumerate(sorted(painted.items())):
        tiled = Image.fromarray(np.tile(colour, (2, 2, 1)))
        tiled = tiled.resize((cell, cell), Image.NEAREST)
        x, y = (i % cols) * cell, (i // cols) * (cell + 18)
        sheet.paste(tiled, (x, y + 18))
        draw.text((x + 4, y + 3), f"{name} ({texels / 10:g} studs, 2x2)", fill=(230, 230, 230))
    sheet.save(path)
    # The same tiles at four screen pixels a texel, 64 x 64 texels across a seam, to judge the clusters.
    zoom = Image.new("RGB", (cols * cell, rows * (cell + 18)), (20, 20, 24))
    draw = ImageDraw.Draw(zoom)
    for i, (name, (texels, colour)) in enumerate(sorted(painted.items())):
        tiled = np.tile(colour, (2, 2, 1))
        start = texels - 32
        crop = Image.fromarray(tiled[start : start + 64, start : start + 64]).resize((cell, cell), Image.NEAREST)
        x, y = (i % cols) * cell, (i // cols) * (cell + 18)
        zoom.paste(crop, (x, y + 18))
        draw.text((x + 4, y + 3), f"{name} (seam at centre, x4)", fill=(230, 230, 230))
    zoom.save(path.with_name(path.stem + "_zoom.png"))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("out")
    parser.add_argument("--only")
    parser.add_argument("--sheet")
    args = parser.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    names = args.only.split(",") if args.only else list(MATERIALS)
    tiles, painted = {}, {}
    for name in names:
        texels, colour, normal, rough = paint(name)
        pixels = write(out, name, texels, colour, normal, rough)
        tiles[name] = texels / 10
        painted[name] = (texels, colour)
        print(f"{name:14} {texels:>4} texels  {texels / 10:>5} studs  {pixels} px  colours {len(np.unique(colour.reshape(-1, 3), axis=0))}")
    (out / "tiles.json").write_text(json.dumps(tiles, indent=1, sort_keys=True) + "\n")
    if args.sheet:
        contact_sheet(out, painted, Path(args.sheet))


if __name__ == "__main__":
    main()
