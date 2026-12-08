"""Generates the horizon glow's texture for Landscape.client.

At dusk Roblox dims the skybox, so the sky low over the forest is almost as dark as its trees and they barely read.
Landscape.client lays this glow along the horizon behind the forest, additive and mirrored under the ice, so the
trees and hills stand out against it as silhouettes.

Beam textures map image X across the beam's width and image Y along its length; Landscape.client lays the width
upright, so here X runs up from the ice, which sits just past MARGIN clear columns, and every row is the same. The
glow is white, brightest at the ice and falling away with height, and Landscape.client colors it.

Writes tools/out/horizon_glow.png (upload it as an Image asset).
"""

import math
import pathlib
import struct
import zlib

OUT = pathlib.Path(__file__).parent / "out"
ACROSS = 1024
ALONG = 8
# Clear columns at either edge: beams wrap their texture across their width, so without them the bright base bleeds
# into the top edge as a thin line, and they have to outlast the much smaller copies the glow is drawn from at its
# distance. Landscape.client widens the beam by the same share so the glow keeps its place
MARGIN = 64
# Height, as a share of the glow, at which it falls to 1/e of its brightness at the ice
SPREAD = 0.45
# Share of the glow over which it eases to nothing at the top
TAPER = 0.15


def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def write_png(path, width, height, rows, color_type):
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(b"".join(b"\x00" + row for row in rows), 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def alpha(column):
    """The glow's opacity at a column, 0 at the ice line to 1 at the top of the clear area."""
    x = (column + 0.5 - MARGIN) / (ACROSS - 2 * MARGIN)
    if x < 0 or x > 1:
        return 0.0
    return math.exp(-((x / SPREAD) ** 2)) * clamp((1 - x) / TAPER)


def main():
    OUT.mkdir(exist_ok=True)
    row = bytes(b for column in range(ACROSS) for b in (255, 255, 255, round(alpha(column) * 255)))
    write_png(OUT / "horizon_glow.png", ACROSS, ALONG, [row] * ALONG, 6)
    print("wrote", OUT / "horizon_glow.png")


if __name__ == "__main__":
    main()
