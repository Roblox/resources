"""Generates the star textures for Stars.client.

The stars are drawn on bands of beams wrapped around the player, each band spanning a range of elevation and made of
beams that each cover ARC degrees of azimuth. Beam textures map image X across the beam's width and image Y along its
length, so here X runs from a band's lower edge (column 0) up to its top, and Y runs along the band in azimuth.
Pixels cover the same angle both ways, so stars are round; they're widened along the band by how much the band's
circle shrinks with height, so they stay round on screen too.

Each band has SLOTS textures that alternate around it, so its pattern repeats only every SLOTS * ARC degrees, and
each texture's stars are split into two sets, each in its own image: the strongest stars (set 0) and the rest (set 1).
Stars.client twinkles the sets apart and lets the strongest stars keep showing near the sunset and the aurora while
the rest fade, so most stars show in the dark sky between them. Stars are spread evenly over the sky, few of them
strong, and thin out toward the horizon. Each star's core spans a couple of pixels, so it stays a crisp, bright
point once the texture is drawn smaller than it is. The textures are white with a slight tint per star; the beams
make them bright enough to bloom.

Writes tools/out/stars_{band}_{slot}_{set}.png (upload each as an Image asset).
"""

import math
import pathlib
import random
import struct
import zlib

OUT = pathlib.Path(__file__).parent / "out"
# Elevations in degrees; must match Stars.client
BANDS = [(3, 14), (14, 27), (27, 42), (42, 60)]
ARC = 90
SLOTS = 2
SETS = 2
PIXELS_PER_DEGREE = 1024 / ARC
DENSITY = 1 / 2  # stars per square degree of sky
HORIZON_FADE = (3, 9)  # stars fade in between these elevations
SEED = 17
TINTS = [(255, 255, 255), (205, 222, 255), (255, 238, 215), (225, 230, 255)]


def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def write_png(path, width, height, rows):
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(b"".join(b"\x00" + row for row in rows), 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def magnitude(rng):
    """How bright a star is, whether it glows, and whether it's among the strongest: most are faint, a few strong."""
    roll = rng.random()
    if roll < 0.05:
        return rng.uniform(0.9, 1.0), True, True
    if roll < 0.15:
        return rng.uniform(0.65, 0.9), False, True
    if roll < 0.4:
        return rng.uniform(0.45, 0.65), False, False
    return rng.uniform(0.25, 0.45), False, False


def main():
    OUT.mkdir(exist_ok=True)
    rng = random.Random(SEED)
    along = round(ARC * PIXELS_PER_DEGREE)
    for b, (low, high) in enumerate(BANDS):
        across = round((high - low) * PIXELS_PER_DEGREE)
        area = ARC * math.degrees(math.sin(math.radians(high)) - math.sin(math.radians(low)))
        for slot in range(SLOTS):
            sets = [[[[0.0, 0.0, 0.0, 0.0] for _ in range(across)] for _ in range(along)] for _ in range(SETS)]
            for _ in range(round(area * DENSITY)):
                # Even over the sphere: sine of the elevation is uniform
                e = math.degrees(math.asin(rng.uniform(math.sin(math.radians(low)), math.sin(math.radians(high)))))
                azimuth = rng.uniform(0, ARC)
                strength, bright, strong = magnitude(rng)
                strength *= clamp((e - HORIZON_FADE[0]) / (HORIZON_FADE[1] - HORIZON_FADE[0]))
                tint = rng.choice(TINTS)
                image = sets[0 if strong else 1]
                if strength <= 0:
                    continue
                x = (e - low) * PIXELS_PER_DEGREE
                y = azimuth * PIXELS_PER_DEGREE
                stretch = 1 / math.cos(math.radians(e))
                core = 0.95 if strong else 0.8
                halo = 1.8 if bright else 0
                reach = 5 if bright else 3
                # Clear of the image's edges, so no star is cut off where one beam meets the next, or wraps
                # round to the band's other edge
                clear_up = reach + 1 <= x <= across - reach - 2
                clear_along = (reach + 1) * stretch <= y <= along - (reach + 2) * stretch
                if not (clear_up and clear_along):
                    continue
                for dx in range(-reach, reach + 1):
                    for dy in range(-round(reach * stretch), round(reach * stretch) + 1):
                        px, py = int(x) + dx, int(y) + dy
                        if not (0 <= px < across and 0 <= py < along):
                            continue
                        ox, oy = px + 0.5 - x, (py + 0.5 - y) / stretch
                        d2 = ox * ox + oy * oy
                        v = strength * math.exp(-d2 / (2 * core * core))
                        if halo:
                            v += strength * 0.12 * math.exp(-d2 / (2 * halo * halo))
                        pixel = image[py][px]
                        for c in range(3):
                            pixel[c] += tint[c] * v
                        pixel[3] += v
            for s, image in enumerate(sets):
                rows = []
                for py in range(along):
                    row = bytearray()
                    for px in range(across):
                        r, g, bl, a = image[py][px]
                        if a > 0:
                            row += bytes((round(r / a), round(g / a), round(bl / a), round(clamp(a) * 255)))
                        else:
                            row += bytes((255, 255, 255, 0))
                    rows.append(bytes(row))
                write_png(OUT / f"stars_{b}_{slot}_{s}.png", across, along, rows)
        print(f"band {b} ({low} to {high} degrees): {across} by {along} pixels, {round(area * DENSITY)} stars per texture")


if __name__ == "__main__":
    main()
