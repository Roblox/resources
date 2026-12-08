"""Generates the puff of frosty breath FrostyBreath.client emits from each skater's mouth.

A soft, cloudy round of white, thickest in the middle and frayed at the edge by a few octaves of tileable value
noise, so puffs drawn at random rotations over each other don't repeat. It fades to nothing well inside the image,
and FrostyBreath.client colors it with the light where it drifts.

Writes tools/out/breath.png (upload it as an Image asset).
"""

import math
import pathlib
import random
import struct
import zlib

OUT = pathlib.Path(__file__).parent / "out"
SIZE = 128
# The puff's edge, as a share of the image's half-width; the noise frays it inward from there
EDGE = 0.92
# (cells across the image, weight) per octave of noise
OCTAVES = [(4, 0.55), (8, 0.3), (16, 0.15)]
# How much the noise thins the puff, from its middle (a little) to its edge (a lot)
THIN_MIDDLE, THIN_EDGE = 0.35, 1.0
SEED = 7


def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def write_png(path, width, height, rows, color_type):
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(b"".join(b"\x00" + row for row in rows), 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def smooth(t):
    return t * t * (3 - 2 * t)


def value_noise(cells, rng):
    """Smoothly interpolated random values on a grid `cells` across, wrapping at the edges; returns a sampler over
    the unit square."""
    grid = [[rng.random() for _ in range(cells)] for _ in range(cells)]

    def sample(u, v):
        x, y = u * cells, v * cells
        x0, y0 = int(x) % cells, int(y) % cells
        x1, y1 = (x0 + 1) % cells, (y0 + 1) % cells
        fx, fy = smooth(x - int(x)), smooth(y - int(y))
        top = grid[y0][x0] + (grid[y0][x1] - grid[y0][x0]) * fx
        bottom = grid[y1][x0] + (grid[y1][x1] - grid[y1][x0]) * fx
        return top + (bottom - top) * fy

    return sample


def main():
    OUT.mkdir(exist_ok=True)
    rng = random.Random(SEED)
    octaves = [(value_noise(cells, rng), weight) for cells, weight in OCTAVES]
    rows = []
    for py in range(SIZE):
        row = bytearray()
        for px in range(SIZE):
            u, v = (px + 0.5) / SIZE, (py + 0.5) / SIZE
            r = math.hypot(u - 0.5, v - 0.5) * 2 / EDGE
            body = smooth(clamp(1 - r)) if r < 1 else 0.0
            cloud = sum(sample(u, v) * weight for sample, weight in octaves)
            thin = THIN_MIDDLE + (THIN_EDGE - THIN_MIDDLE) * clamp(r)
            a = clamp(body * (1 - thin * (1 - cloud)) * 1.25)
            row += bytes((255, 255, 255, round(a * 255)))
        rows.append(bytes(row))
    write_png(OUT / "breath.png", SIZE, SIZE, rows, 6)
    print("wrote", OUT / "breath.png")


if __name__ == "__main__":
    main()
