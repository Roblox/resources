"""Generates the aurora ribbon texture used by the Aurora client script.

Each aurora curtain is a ribbon of beams running along a curving path in the sky, with the beam's width spanning the
curtain's height. Beam textures map image X across the beam's width and image Y along its length, so here X runs
up the curtain from its lower edge (near column 0) to its top, inside a clear margin either side, and Y runs along
the curtain and repeats seamlessly.

The main curtain has a bright, slightly wavy lower edge, a soft glow above it, and rays that rise from it to uneven
heights, each leaning and bending a little so the curtain reads as folds of light rather than ruled lines. The fringe
that sits above a curtain fades in softly instead, so it doesn't draw a second edge across it. Curtains overhead are
seen so much larger that the main curtain's ripples would stand up like a range of peaks, so they have their own
texture with a few broad, shallow waves in a softer lower edge. The textures are white; the beams color them.

Writes tools/out/aurora_ribbon.png, aurora_fringe.png and aurora_overhead.png (upload each as an Image asset) and
colored previews.
"""

import math
import pathlib
import random
import struct
import zlib

OUT = pathlib.Path(__file__).parent / "out"
ACROSS = 256  # pixels across the texture
# Pixels left clear either side of the curtain: beams wrap their texture across their width as well as along it, so
# anything in the first columns bleeds into the curtain's top edge as a thin line, at every mip level up to this
# wide. Must match TEXTURE_MARGIN in Aurora.client.luau, as a fraction of ACROSS
MARGIN = 32
CURTAIN = ACROSS - 2 * MARGIN  # pixels from the curtain's lower edge to its top
ALONG = 1024  # pixels along the curtain, repeating
RAYS = 150
SEED = 7

# How each texture rises from its lower edge: over how much of its height, and how bright the band just above the
# edge, the glow above it, and the rays are; and how many times along a repeat its lower edge waves, by how much of
# the curtain's height, and how often its glow brightens and dims
STYLES = {
    "ribbon": {"rise": 0.04, "band": 0.55, "glow": 0.2, "rays": 0.5, "waves": 16, "depth": 0.047, "pulses": 12},
    "fringe": {"rise": 0.35, "band": 0.0, "glow": 0.3, "rays": 0.4, "waves": 16, "depth": 0.047, "pulses": 12},
    "overhead": {"rise": 0.07, "band": 0.55, "glow": 0.2, "rays": 0.5, "waves": 4, "depth": 0.02, "pulses": 5},
}


def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def write_png(path, width, height, rows, color_type):
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(b"".join(b"\x00" + row for row in rows), 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def periodic_noise(count, seed):
    """Smooth noise in [0, 1] repeating every count units, with one lattice point per unit."""
    rng = random.Random(seed)
    lattice = [rng.random() for _ in range(count)]

    def sample(t):
        i = math.floor(t)
        f = t - i
        f = f * f * (3 - 2 * f)
        return lattice[i % count] + (lattice[(i + 1) % count] - lattice[i % count]) * f

    return sample


def render(style):
    rng = random.Random(SEED)
    # Each ray: where it stands along the curtain, its width, strength, how high it reaches (as a fraction of the
    # curtain), how far it leans by the top, and a little wobble
    rays = [
        (
            rng.uniform(0, ALONG),
            rng.uniform(1.5, 9) if rng.random() < 0.8 else rng.uniform(10, 22),
            rng.uniform(0.3, 1.0),
            rng.uniform(0.45, 1.0),
            rng.uniform(-14, 14),
            rng.uniform(0, math.tau),
        )
        for _ in range(RAYS)
    ]
    # Low-frequency variation along the curtain: the edge's height and how brightly each stretch glows
    waves, pulses = style["waves"], style["pulses"]
    edge = periodic_noise(waves, SEED + 1)
    glow = periodic_noise(pulses, SEED + 2)

    alpha = [[0.0] * ACROSS for _ in range(ALONG)]
    for y in range(ALONG):
        # Where the lower edge sits, in pixels
        lower = MARGIN + CURTAIN * (0.03 + style["depth"] * edge(y / ALONG * waves))
        stretch = 0.55 + 0.45 * glow(y / ALONG * pulses)
        for x in range(ACROSS):
            h = (x - lower) / CURTAIN  # height above the lower edge, as a fraction of the curtain
            if h < -0.03:
                continue
            # A rise at the lower edge, then a glow fading upward
            rise = clamp((h + 0.03) / style["rise"])
            rise = rise * rise * (3 - 2 * rise)
            base = rise * (style["band"] * math.exp(-h / 0.12) + style["glow"] * math.exp(-h / 0.45)) * stretch
            streaks = 0.0
            for center, width, strength, reach, lean, wobble in rays:
                # The ray bends as it rises: it leans by `lean` pixels at the top, with a slight wobble
                c = center + lean * max(h, 0.0) ** 1.5 + 2.5 * math.sin(h * 6 + wobble)
                d = (y - c + ALONG / 2) % ALONG - ALONG / 2
                if abs(d) > 3 * width:
                    continue
                fade = math.exp(-((h / reach) ** 2) * 2.2)
                streaks += strength * math.exp(-((d / width) ** 2)) * fade
            alpha[y][x] = clamp(base + style["rays"] * rise * streaks) * clamp(1 - h) ** 0.5
    return alpha


def main():
    OUT.mkdir(exist_ok=True)
    for name, style in STYLES.items():
        alpha = render(style)
        rows = [bytes(b for x in range(ACROSS) for b in (255, 255, 255, round(alpha[y][x] * 255))) for y in range(ALONG)]
        write_png(OUT / f"aurora_{name}.png", ACROSS, ALONG, rows, 6)

        # The preview stands the curtain upright, lower edge at the bottom, tinted green
        preview = []
        for x in range(ACROSS - 1, -1, -1):
            row = bytearray()
            for y in range(ALONG):
                a = alpha[y][x]
                row += bytes((round(40 * a), round(255 * a), round(150 * a)))
            preview.append(bytes(row))
        write_png(OUT / f"aurora_{name}_preview.png", ALONG, ACROSS, preview, 2)
        print("wrote", OUT / f"aurora_{name}.png")


if __name__ == "__main__":
    main()
