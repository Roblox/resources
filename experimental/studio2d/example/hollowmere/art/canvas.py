"""A small RGBA pixel canvas on numpy. One array pixel is one art pixel."""
from __future__ import annotations

import math
import random

import numpy as np
from PIL import Image, ImageDraw

from palette import rgb

INK = rgb("ink1")


def mix(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


class Canvas:
    def __init__(self, w: int, h: int):
        self.w, self.h = w, h
        self.a = np.zeros((h, w, 4), np.uint8)

    @classmethod
    def ascii(cls, rows, key):
        h, w = len(rows), max(len(r) for r in rows)
        c = cls(w, h)
        for y, row in enumerate(rows):
            assert len(row) == w, f"ascii row {y} is {len(row)} wide, expected {w}: {row!r}"
            for x, ch in enumerate(row):
                if ch not in ". ":
                    c.put(x, y, key[ch])
        return c

    def copy(self):
        c = Canvas(self.w, self.h)
        c.a = self.a.copy()
        return c

    def inside(self, x, y):
        return 0 <= x < self.w and 0 <= y < self.h

    def put(self, x, y, col, alpha=255):
        x, y = int(x), int(y)
        if self.inside(x, y):
            self.a[y, x, :3] = rgb(col) if isinstance(col, str) else col
            self.a[y, x, 3] = alpha

    def get(self, x, y):
        return tuple(int(v) for v in self.a[y, x])

    def opaque(self, x, y):
        return self.inside(x, y) and self.a[y, x, 3] > 0

    def rect(self, x, y, w, h, col, alpha=255):
        for yy in range(int(y), int(y + h)):
            for xx in range(int(x), int(x + w)):
                self.put(xx, yy, col, alpha)

    def hline(self, x0, x1, y, col):
        for x in range(int(x0), int(x1) + 1):
            self.put(x, y, col)

    def vline(self, x, y0, y1, col):
        for y in range(int(y0), int(y1) + 1):
            self.put(x, y, col)

    def ellipse(self, cx, cy, rx, ry, col, alpha=255):
        for y in range(int(cy - ry - 1), int(cy + ry + 2)):
            for x in range(int(cx - rx - 1), int(cx + rx + 2)):
                if ((x + 0.5 - cx) / rx) ** 2 + ((y + 0.5 - cy) / ry) ** 2 <= 1.0:
                    self.put(x, y, col, alpha)

    def line(self, x0, y0, x1, y1, col):
        x0, y0, x1, y1 = int(x0), int(y0), int(x1), int(y1)
        dx, dy = abs(x1 - x0), -abs(y1 - y0)
        sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
        err = dx + dy
        while True:
            self.put(x0, y0, col)
            if x0 == x1 and y0 == y1:
                return
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x0 += sx
            if e2 <= dx:
                err += dx
                y0 += sy

    def poly(self, points, col):
        mask = Image.new("L", (self.w, self.h), 0)
        ImageDraw.Draw(mask).polygon([tuple(p) for p in points], fill=255)
        m = np.array(mask) > 0
        self.a[m, :3] = rgb(col) if isinstance(col, str) else col
        self.a[m, 3] = 255

    def blit(self, src: "Canvas", x, y):
        x, y = int(x), int(y)
        for sy in range(src.h):
            ty = y + sy
            if not 0 <= ty < self.h:
                continue
            for sx in range(src.w):
                tx = x + sx
                if 0 <= tx < self.w and src.a[sy, sx, 3] > 0:
                    sa = src.a[sy, sx, 3] / 255.0
                    if sa >= 1 or self.a[ty, tx, 3] == 0:
                        self.a[ty, tx] = src.a[sy, sx]
                    else:
                        da = self.a[ty, tx, 3] / 255.0
                        oa = sa + da * (1 - sa)
                        for i in range(3):
                            self.a[ty, tx, i] = int((src.a[sy, sx, i] * sa + self.a[ty, tx, i] * da * (1 - sa)) / oa)
                        self.a[ty, tx, 3] = int(oa * 255)

    def flipx(self):
        c = self.copy()
        c.a = c.a[:, ::-1].copy()
        return c

    def shift(self, dx, dy):
        c = Canvas(self.w, self.h)
        c.blit(self, dx, dy)
        return c

    def crop(self, x, y, w, h):
        c = Canvas(w, h)
        c.a = self.a[y:y + h, x:x + w].copy()
        return c

    def flash(self, col="wh3"):
        c = self.copy()
        m = c.a[:, :, 3] > 0
        c.a[m, :3] = rgb(col)
        return c

    def outline(self, darken=0.6, ink=INK, diagonal=False):
        """Selective outline: each new edge pixel is its neighbour darkened toward ink."""
        out = self.copy()
        offs = [(1, 0), (-1, 0), (0, 1), (0, -1)]
        if diagonal:
            offs += [(1, 1), (-1, 1), (1, -1), (-1, -1)]
        for y in range(self.h):
            for x in range(self.w):
                if self.a[y, x, 3] > 0:
                    continue
                for dx, dy in offs:
                    nx, ny = x + dx, y + dy
                    if self.inside(nx, ny) and self.a[ny, nx, 3] > 128:
                        base = tuple(int(v) for v in self.a[ny, nx, :3])
                        out.a[y, x, :3] = mix(base, ink, darken)
                        out.a[y, x, 3] = 255
                        break
        return out

    def recolor(self, mapping):
        """mapping: {old palette name: new palette name}."""
        c = self.copy()
        for old, new in mapping.items():
            o, n = np.array(rgb(old)), np.array(rgb(new))
            m = (c.a[:, :, 3] > 0) & np.all(c.a[:, :, :3] == o, axis=2)
            c.a[m, :3] = n
        return c

    def bbox(self):
        ys, xs = np.nonzero(self.a[:, :, 3])
        if len(xs) == 0:
            return None
        return int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1

    def image(self, scale=1):
        im = Image.fromarray(self.a, "RGBA")
        return im.resize((self.w * scale, self.h * scale), Image.NEAREST) if scale != 1 else im


def rng(*seed):
    return random.Random("|".join(str(s) for s in seed))


BAYER4 = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def dither(x, y, t):
    """True when ordered dithering puts the lighter color at (x, y) for level t in [0, 1]."""
    return BAYER4[y % 4][x % 4] < t * 16


def shade_ramp(ramp, t):
    """Pick from a list of palette names by t in [0, 1]."""
    i = max(0, min(len(ramp) - 1, int(round(t * (len(ramp) - 1)))))
    return ramp[i]


def periodic_noise(seed, period=16, cells=4):
    """Smooth value noise that tiles every `period` pixels."""
    r = rng("noise", seed)
    grid = [[r.random() for _ in range(cells)] for _ in range(cells)]
    step = period / cells

    def at(x, y):
        gx, gy = (x % period) / step, (y % period) / step
        x0, y0 = int(gx) % cells, int(gy) % cells
        x1, y1 = (x0 + 1) % cells, (y0 + 1) % cells
        fx, fy = gx - int(gx), gy - int(gy)
        fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        top = grid[y0][x0] * (1 - fx) + grid[y0][x1] * fx
        bot = grid[y1][x0] * (1 - fx) + grid[y1][x1] * fx
        return top * (1 - fy) + bot * fy

    return at


def smoothstep(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


__all__ = ["Canvas", "rng", "dither", "shade_ramp", "periodic_noise", "smoothstep", "mix", "math"]
