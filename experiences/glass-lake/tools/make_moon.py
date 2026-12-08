"""Generates the moon's textures for Landscape.client.

The sky's own moon is turned off: it sits partly below the horizon, shows through the transparent ice, and has no
reflection. Landscape.client draws this one instead, above the forest's clearing and mirrored under the ice, as an
opaque disk with an additive glow around it.

Beam textures map image X across the beam's width and image Y along its length; Landscape.client lays the width
upright, so here X runs up the moon from the bottom (column 0) and Y runs across it from left to right. Both images
leave a clear margin around the moon, since beams wrap their texture at the edges.

Writes tools/out/moon_disk.png and moon_glow.png (upload each as an Image asset) and a preview of the two together.
"""

import math
import pathlib
import random
import struct
import zlib

OUT = pathlib.Path(__file__).parent / "out"
SIZE = 256
# The disk's diameter as a share of its image; must match MOON_DISK_FILL in Landscape.client
DISK_FILL = 200 / 256
# The glow's image spans this many disk diameters; must match MOON_GLOW_SCALE in Landscape.client
GLOW_SCALE = 3
COLOR = (236, 239, 248)
# How much the dark seas darken the surface, and how much the rim darkens toward the edge
SEAS = 0.24
LIMB = 0.2
SEED = 5


def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def write_png(path, width, height, rows, color_type):
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(b"".join(b"\x00" + row for row in rows), 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def value_noise(seed, cells):
    """Smooth noise in [0, 1] over the unit square, on a cells-by-cells lattice."""
    rng = random.Random(seed)
    lattice = [[rng.random() for _ in range(cells + 1)] for _ in range(cells + 1)]

    def sample(u, v):
        x, y = u * cells, v * cells
        i, j = min(int(x), cells - 1), min(int(y), cells - 1)
        fx, fy = x - i, y - j
        fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        top = lattice[j][i] + (lattice[j][i + 1] - lattice[j][i]) * fx
        bottom = lattice[j + 1][i] + (lattice[j + 1][i + 1] - lattice[j + 1][i]) * fx
        return top + (bottom - top) * fy

    return sample


def disk():
    """The moon upright, as rows from the top: (r, g, b, a) per pixel."""
    broad, fine = value_noise(SEED, 4), value_noise(SEED + 1, 11)
    radius = SIZE * DISK_FILL / 2
    image = []
    for py in range(SIZE):
        row = []
        for px in range(SIZE):
            dx, dy = (px + 0.5 - SIZE / 2) / radius, (py + 0.5 - SIZE / 2) / radius
            r = math.hypot(dx, dy)
            alpha = clamp((1 - r) * radius + 0.5)  # a one-pixel soft edge
            if alpha <= 0:
                row.append((255, 255, 255, 0))
                continue
            u, v = (dx + 1) / 2, (dy + 1) / 2
            seas = clamp((0.65 * broad(u, v) + 0.35 * fine(u, v) - 0.5) / 0.18)
            shade = (1 - SEAS * seas) * (1 - LIMB + LIMB * math.sqrt(max(0.0, 1 - r * r)))
            row.append(tuple(round(c * shade) for c in COLOR) + (round(alpha * 255),))
        image.append(row)
    return image


def glow():
    """The glow upright: white, its alpha falling away from the disk's edge."""
    radius = SIZE / 2 / GLOW_SCALE  # the disk's radius in this image
    image = []
    for py in range(SIZE):
        row = []
        for px in range(SIZE):
            r = math.hypot(px + 0.5 - SIZE / 2, py + 0.5 - SIZE / 2)
            a = math.exp(-((r / radius) ** 2) / 2.5) * clamp((SIZE / 2 - 10 - r) / 30)
            row.append((255, 255, 255, round(clamp(a) * 255)))
        image.append(row)
    return image


def as_beam_texture(image):
    """Rows along the beam (left to right across the moon), columns up it from the bottom."""
    return [
        bytes(b for py in range(SIZE - 1, -1, -1) for b in image[py][px])
        for px in range(SIZE)
    ]


def main():
    OUT.mkdir(exist_ok=True)
    moon, halo = disk(), glow()
    write_png(OUT / "moon_disk.png", SIZE, SIZE, as_beam_texture(moon), 6)
    write_png(OUT / "moon_glow.png", SIZE, SIZE, as_beam_texture(halo), 6)

    # The disk over a third of its glow, on a dark sky, at the glow's scale
    preview = []
    for py in range(SIZE):
        row = bytearray()
        for px in range(SIZE):
            g = halo[py][px][3] / 255 * 0.5
            sky = [12 + 200 * g, 12 + 205 * g, 28 + 220 * g]
            mx = round((px - SIZE / 2) * GLOW_SCALE * DISK_FILL + SIZE / 2)
            my = round((py - SIZE / 2) * GLOW_SCALE * DISK_FILL + SIZE / 2)
            if 0 <= mx < SIZE and 0 <= my < SIZE:
                r, gr, b, a = moon[my][mx]
                a /= 255
                sky = [s * (1 - a) + c * a for s, c in zip(sky, (r, gr, b))]
            row += bytes(round(clamp(s, 0, 255)) for s in sky)
        preview.append(bytes(row))
    write_png(OUT / "moon_preview.png", SIZE, SIZE, preview, 2)
    print("wrote", OUT / "moon_disk.png", "and", OUT / "moon_glow.png")


if __name__ == "__main__":
    main()
