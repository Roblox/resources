"""Generates the six twilight skybox faces used by Lighting.TwilightSky.

The sky has a warm glow toward the sun's heading at ClockTime 17.9, a faint pink "belt of Venus" opposite it,
and violet deepening to near-black overhead and toward the moon. A faint field of stars reaches down close to the
horizon on the dark side and fades out toward the sunset, behind the bright stars Stars.client draws. The lower half mirrors the upper half (slightly dimmed)
so the transparent ice reflects the whole sky.

Face orientation matches PixelColorApproximation's Utils.getSkyboxFaceAndCoords, which the glass HUD
uses to sample the sky, so the HUD and the rendered sky agree.

Writes tools/out/sky_{Bk,Dn,Ft,Lf,Rt,Up}.png (upload each as an Image asset) and an
equirectangular preview.
"""

import math
import pathlib
import random
import struct
import zlib

OUT = pathlib.Path(__file__).parent / "out"
# About one sky pixel per screen pixel through the film camera's 90-degree lens, so stars stay single points
SIZE = 1024

# Lighting:GetSunDirection() at ClockTime 17.9, GeographicLatitude 0
SUN = (-0.917, 0.026, -0.399)
SUN_H = (SUN[0] / math.hypot(SUN[0], SUN[2]), SUN[2] / math.hypot(SUN[0], SUN[2]))

# Elevation in degrees and color: away from the sun only a thin twilight glow stays low, for silhouettes
AWAY = [(0, (120, 86, 135)), (4, (84, 64, 124)), (12, (44, 35, 94)), (28, (19, 17, 52)), (90, (7, 7, 22))]
SUNWARD = [(0, (255, 175, 110)), (4, (250, 135, 105)), (12, (190, 95, 130)), (25, (85, 55, 128)), (45, (30, 24, 72)), (90, (7, 7, 22))]
BELT = 0.3  # strength of the pink band opposite the sun
REFLECTION_DIM = 0.85

# A faint field of stars behind the bright ones Stars.client draws, which are reflected properly
STARS = 9000
STAR_SCALE = 0.4
LOWEST_STAR = 3  # degrees of elevation; stars fade in over the next STAR_FADE_IN degrees
STAR_FADE_IN = 9
BRIGHT_STARS = 0  # share of stars that are bright; they and the brighter of the rest get a little glow


def ramp(stops, e):
    for (e0, c0), (e1, c1) in zip(stops, stops[1:]):
        if e <= e1:
            t = (e - e0) / (e1 - e0)
            t = t * t * (3 - 2 * t)
            return tuple(a + (b - a) * t for a, b in zip(c0, c1))
    return stops[-1][1]


def normalize(d):
    n = math.sqrt(d[0] ** 2 + d[1] ** 2 + d[2] ** 2)
    return (d[0] / n, d[1] / n, d[2] / n)


def sky_color(d):
    x, y, z = d
    below = y < 0
    y = abs(y)
    e = math.degrees(math.asin(min(1.0, y)))
    hn = math.hypot(x, z) or 1e-6
    hx, hz = x / hn, z / hn
    facing = hx * SUN_H[0] + hz * SUN_H[1]
    sunward = max(0.0, facing) ** 4
    antisun = max(0.0, -facing) ** 2

    base = ramp(AWAY, e)
    warm = ramp(SUNWARD, e)
    r, g, b = (a + (w - a) * sunward for a, w in zip(base, warm))

    belt = antisun * math.exp(-((e - 6) / 5) ** 2) * BELT
    r, g, b = r + (205 - r) * belt, g + (125 - g) * belt, b + (165 - b) * belt

    cos_sun = x * SUN[0] + y * SUN[1] + z * SUN[2]
    ang = math.degrees(math.acos(max(-1.0, min(1.0, cos_sun))))
    halo = math.exp(-ang / 9) * 0.45
    r, g, b = r + (255 - r) * halo, g + (195 - g) * halo, b + (150 - b) * halo

    if below:
        r, g, b = r * REFLECTION_DIM, g * REFLECTION_DIM, b * REFLECTION_DIM
    return [r, g, b], e, sunward


# Inverse of Utils.getSkyboxFaceAndCoords; u right, v down
FACES = {
    "Rt": lambda u, v: (-1, 1 - 2 * v, 1 - 2 * u),
    "Lf": lambda u, v: (1, 1 - 2 * v, 2 * u - 1),
    "Up": lambda u, v: (1 - 2 * v, 1, 1 - 2 * u),
    "Dn": lambda u, v: (2 * v - 1, -1, 1 - 2 * u),
    "Ft": lambda u, v: (2 * u - 1, 1 - 2 * v, -1),
    "Bk": lambda u, v: (1 - 2 * u, 1 - 2 * v, 1),
}


def face_and_uv(d):
    x, y, z = d
    ax, ay, az = abs(x), abs(y), abs(z)
    if ax > ay and ax > az:
        if x < 0:
            face, u, v = "Rt", 1 - (z / ax + 1) / 2, (y / ax + 1) / 2
        else:
            face, u, v = "Lf", (z / ax + 1) / 2, (y / ax + 1) / 2
    elif ay > az:
        if y > 0:
            face, u, v = "Up", 1 - (z / ay + 1) / 2, (x / ay + 1) / 2
        else:
            face, u, v = "Dn", 1 - (z / ay + 1) / 2, 1 - (x / ay + 1) / 2
    else:
        if z < 0:
            face, u, v = "Ft", (x / az + 1) / 2, (y / az + 1) / 2
        else:
            face, u, v = "Bk", 1 - (x / az + 1) / 2, (y / az + 1) / 2
    return face, u, 1 - v


def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def write_rgb_png(path, width, height, raw):
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def main():
    images = {}
    for name, to_dir in FACES.items():
        px = []
        for j in range(SIZE):
            row = []
            for i in range(SIZE):
                d = normalize(to_dir((i + 0.5) / SIZE, (j + 0.5) / SIZE))
                row.append(sky_color(d)[0])
            px.append(row)
        images[name] = px

    random.seed(11)
    for _ in range(STARS):
        zc = random.uniform(math.sin(math.radians(LOWEST_STAR)), 1)
        phi = random.uniform(0, math.tau)
        rr = math.sqrt(1 - zc * zc)
        d = (rr * math.cos(phi), zc, rr * math.sin(phi))
        _, e, sunward = sky_color(d)
        visibility = min(1.0, (e - LOWEST_STAR) / STAR_FADE_IN) * (1 - 0.95 * sunward)
        if visibility <= 0:
            continue
        bright = random.random() < BRIGHT_STARS
        brightness = (random.uniform(0.85, 1) if bright else random.random() ** 1.1) * visibility * STAR_SCALE
        for mirrored in (False, True):
            dd = (d[0], -d[1], d[2]) if mirrored else d
            face, u, v = face_and_uv(dd)
            i, j = min(SIZE - 1, int(u * SIZE)), min(SIZE - 1, int(v * SIZE))
            scale = REFLECTION_DIM if mirrored else 1.0
            tint = random.choice([(255, 255, 255), (200, 220, 255), (255, 235, 210)])
            for di, dj, w in [(0, 0, 1.0), (1, 0, 0.35), (-1, 0, 0.35), (0, 1, 0.35), (0, -1, 0.35)]:
                if w < 1 and not bright and brightness < 0.6:
                    continue
                ii, jj = i + di, j + dj
                if 0 <= ii < SIZE and 0 <= jj < SIZE:
                    p = images[face][jj][ii]
                    a = brightness * w * scale
                    for c in range(3):
                        p[c] = p[c] + (tint[c] - p[c]) * a

    OUT.mkdir(exist_ok=True)
    for name, px in images.items():
        raw = b"".join(b"\x00" + bytes(max(0, min(255, int(round(c)))) for p in row for c in p) for row in px)
        write_rgb_png(OUT / f"sky_{name}.png", SIZE, SIZE, raw)

    width, height = 1024, 512
    raw = bytearray()
    for j in range(height):
        raw.append(0)
        lat = math.pi / 2 - (j + 0.5) / height * math.pi
        for i in range(width):
            lon = (i + 0.5) / width * math.tau - math.pi
            d = (math.cos(lat) * math.cos(lon), math.sin(lat), math.cos(lat) * math.sin(lon))
            face, u, v = face_and_uv(d)
            p = images[face][min(SIZE - 1, int(v * SIZE))][min(SIZE - 1, int(u * SIZE))]
            raw += bytes(max(0, min(255, int(c))) for c in p)
    write_rgb_png(OUT / "sky_preview.png", width, height, bytes(raw))
    print("wrote six faces to", OUT)


if __name__ == "__main__":
    main()
