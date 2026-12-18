"""Meadow: the macro patches that break up Kit_grass across Green Hills (30 to 40
macro ground patches a field). Kit_grass's grammar a step up the grass ramp (tools/paint_world.py, m_grass()):
small tufts of one-texel blades, each a lit stroke with a dark stroke beside it to the right and an olive tip, on calm
open ground of the ramp's 3 (Kit_grass's is its 2), light from the upper left. Taller grass gathers in drifts, each
one clump lit on its upper left with its roots dark along its near edge, and wildflowers stand in small bouquets of
yellow, white and lavender.

The carpet thins where the lawn is lit and thickens in its shade, so open ground shows between the tufts as it does
on Kit_grass and the two patch together without a seam of style. Painted as the field camera sees the ground (image
top far, TOP): blades rise toward image top, and every ground motif (a drift, a bouquet, a shade pocket) runs about
1.8 times longer along image Y than across, so it reads round from the 15.9-degree pitch. Every shadow is a stroke, a
short segment or a band two rows deep, never a wide one-row bar: at 0.93 screen pixels a texel in depth a wide
one-row bar shows as a scanline.
"""
from __future__ import annotations

import numpy as np
from PIL import Image

from surfaces.common import RAMPS, ramp

TEXELS = 256
SEED = 170
BASE = "LeafyGrass"
TOP = True
ABOUT = "Meadow: Kit_grass a step lighter, with tall-grass drifts and wildflower bouquets; Green Hills' macro patches."

# Ground motifs are drawn this much longer along image Y (depth) than across.
DEPTH = 1.8
# The flowers, from the world palette: the accents' yellow and lavender, and the limestone's lightest for white
# (Kit_grass's white), chosen for a bouquet in about these shares.
YELLOW, WHITE, LAVENDER = RAMPS["accents"][5], RAMPS["limestone"][5], RAMPS["accents"][2]
FLOWER_SHARE = {1: 0.45, 2: 0.35, 3: 0.20}
# What painted a texel: nothing (the ground), a carpet blade, tall grass, a shadow.
GROUND, CARPET, TALL, SHADE = 0, 1, 2, 3
# A carpet tuft's blades, left to right, as (feet, tip) levels of the grass ramp, by the lawn's tone: light and
# middle on the ground's 3, shade on a pocket of 2. No blade's feet match its ground, so every blade shows; the left
# blade is the lit one and the right one falls toward its own shadow.
SPRIGS = {
    1: ((4, 5), (4, 5), (2, 4)),
    0: ((4, 5), (3, 4), (2, 4)),
    -1: ((3, 4), (3, 3), (1, 3)),
}
# The lawn's lit and shaded shares of the tile (its highest and lowest tones). At most a fifth each, so the tile's
# repeat shows no lattice of light or dark blobs at game scale.
LIT_SHARE, SHADE_SHARE = 0.17, 0.19
# The carpet: one tuft at most in each cell of this many texels (deep, across), and the chance a cell holds one by
# the lawn's tone. Lit lawn is mostly open ground, shade is thick with grass.
CELL = (7, 5)
FILL = {1: 0.45, 0: 0.7, -1: 0.9}
# The chance a tuft's lit blade ends in a tip of the ramp's 6 (its top texel only), and its middle blade, by tone:
# Kit_grass sparkles with such tips, and the meadow keeps them.
SPARKLE = {1: (1.0, 0.6), 0: (0.95, 0.3), -1: (0.45, 0.0)}
# Tall drifts stand this far apart at least (texels), so no two merge into one landmark that repeats with the tile;
# bouquets stand this far apart.
DRIFT_GAP = 28
BED_GAP = 20


def patches(rng, n: int, down: int, across: int) -> np.ndarray:
    """Soft patches (-1 to 1) that wrap: a random grid `down` cells by `across`, upsampled bicubically. Fewer cells
    down than across stretches each patch along image Y, the ground's depth."""
    field = np.tile(rng.random((down, across)), (3, 3))
    image = Image.fromarray((field * 255).astype(np.uint8)).resize((3 * n, 3 * n), Image.BICUBIC)
    return np.asarray(image, dtype=float)[n : 2 * n, n : 2 * n] / 255 * 2 - 1


def blade(level, relief, marks, y: int, x: int, segments, lean: int, kind: int) -> None:
    """One blade, rising from (y, x) toward image top: vertical runs of (texels, level). The blade steps `lean` across
    for its last two runs as a pixel-art blade bends at the tip. `relief` takes its rise over the ground (low, so the
    normal map stays calm) and `marks` its kind."""
    n = level.shape[0]
    top = sum(t for t, _ in segments)
    k = 0
    for i, (texels, value) in enumerate(segments):
        for _ in range(texels):
            yy, xx = (y - k) % n, (x + (lean if i > 0 else 0)) % n
            level[yy, xx] = value
            relief[yy, xx] = max(relief[yy, xx], 0.06 + 0.12 * k / top)
            marks[yy, xx] = kind
            k += 1


def stroke(level, marks, y: int, x: int, texels: int, value: int) -> None:
    """A blade's shadow: a vertical stroke `texels` long rising from (y, x), laid only on bare ground (a shadow never
    covers a blade) and never lighter than what is there."""
    n = level.shape[0]
    for k in range(texels):
        yy, xx = (y - k) % n, x % n
        if marks[yy, xx] in (GROUND, SHADE):
            level[yy, xx] = min(level[yy, xx], value)
            marks[yy, xx] = SHADE


def sprig(rng, level, relief, marks, y: int, x: int, tone: int) -> None:
    """A carpet tuft, Kit_grass's size: two or three blades one texel wide and four to six long from one base, the
    outer ones bending out at the tip, in the lawn's `tone` (SPRIGS). The lit blade's top texel is often the ramp's 6
    (SPARKLE). Each blade's lower part has a dark stroke one column to its right, two steps under the ground and
    reaching a texel below the root, as a shadow falls away from the light: Kit_grass's lit-and-dark pair. The last
    blade stands a column off, so the stroke beside the one before it shows too."""
    count = 2 if rng.random() < 0.55 else 3
    blades = SPRIGS[tone] if count == 3 else SPRIGS[tone][::2]
    # Two steps under the lawn's ground: the ramp's 1 on the lawn, its 0 in a shade pocket.
    dark = 0 if tone < 0 else 1
    feet_runs = []
    for i, (feet, tip) in enumerate(blades):
        lean = -1 if i == 0 else (1 if i == count - 1 else 0)
        length = int(rng.integers(4, 6)) + (1 if lean == 0 else 0)
        column = x + i + (1 if i == count - 1 else 0)
        chance = SPARKLE[tone][0] if i == 0 else (SPARKLE[tone][1] if i < count - 1 else 0)
        top = 6 if rng.random() < chance else tip
        blade(level, relief, marks, y, column, [(length - 2, feet), (1, tip), (1, top)], lean, CARPET)
        feet_runs.append((column, length - 2, feet))
    for column, texels, feet in feet_runs:
        if feet > dark:
            stroke(level, marks, y + 1, column + 1, texels + 1, dark)


# Roles in a drift, before its light is known.
GAP, ROOT_GAP, BODY_R, BODY_L, TIP = 1, 2, 3, 4, 5


def drift(rng, level, relief, marks, cy: float, cx: float, rx: float) -> None:
    """A drift of tall grass: one clump on a footprint `rx` across (half) and DEPTH times that deep, its blades in
    ranks from far to near, each nearer rank standing in front of the one behind. A blade is two columns wide (a lit
    left column, a shaded right one) with a pointed one-texel tip, so the clump reads as paired strokes and never as a
    one-column hatch: two blades side by side at most, then one gap column of the ramp's 2 (its 1 at the roots), and
    the clump's inside the ramp's 2 wherever no blade covers it. The clump's light is one form from the upper left:
    tips of 5 over its upper-left 40 percent with one or two of 6, tips of 4 elsewhere; blade bodies of 4 and 3 above,
    3 and 2 at their feet; and a band of roots two rows deep along its near edge, the ramp's 1 with its right third
    the ramp's 0."""
    n = level.shape[0]
    ry = rx * DEPTH
    tall = int(rng.integers(7, 11))
    half_w = int(np.ceil(rx)) + 3
    top_pad = tall + 3
    h = int(np.ceil(2 * ry)) + top_pad + 4
    w = 2 * half_w + 2
    oy, ox = int(round(cy - ry)) - top_pad, int(round(cx)) - half_w
    role = np.zeros((h, w), dtype=int)
    rise = np.zeros((h, w))
    lx0 = cx - ox
    yr = cy - 0.75 * ry
    while yr <= cy + 0.85 * ry:
        depth = np.sqrt(max(0.0, 1 - ((yr - cy) / ry) ** 2))
        across = rx * depth
        if across >= 1.5:
            left = lx0 - across + rng.uniform(0, 1.5)
            # Two blades side by side at most, then a gap: so no row alternates light and dark column by column
            # for more than three swaps.
            starts, step = [], 3
            while left + 1 <= lx0 + across:
                starts.append(int(round(left)))
                step = 2 if step == 3 and rng.random() < 0.5 else 3
                left += step
            # A dome: the middle blades of the middle ranks tallest.
            heights = []
            for s in starts:
                side = (s + 1 - lx0) / rx
                dome = tall * (1 - 0.4 * side * side) * (0.65 + 0.35 * depth)
                heights.append(max(4, int(round(dome + rng.integers(-1, 2)))))
            root = int(round(yr - oy))
            # The gaps first, so the blades lie over them: from the roots up to three texels under the shorter tip,
            # and only where no blade of a rank behind shows through.
            for (a, ha), (b, hb) in zip(zip(starts, heights), zip(starts[1:], heights[1:])):
                if b - a == 3:
                    for k in range(min(ha, hb) - 2):
                        if role[root - k, a + 2] in (0, GAP, ROOT_GAP):
                            role[root - k, a + 2] = ROOT_GAP if k < 2 else GAP
            for s, height in zip(starts, heights):
                side = (s + 1 - lx0) / rx
                # Outer blades fan out: one column over above half their height, the outermost two over.
                lean = -1 if side < -0.5 else (1 if side > 0.5 else 0)
                bends = (height // 3, 2 * height // 3) if abs(side) > 0.85 else (height // 2, height + 1)
                foot = root + int(rng.integers(0, 2))
                for k in range(height):
                    c = s + lean * ((k >= bends[0]) + (k >= bends[1]))
                    if k == height - 1:
                        # The pointed tip: one texel, on the side the blade leans to.
                        role[foot - k, c + (1 if lean > 0 else 0)] = TIP
                        rise[foot - k, c + (1 if lean > 0 else 0)] = k / height
                        continue
                    role[foot - k, c] = TIP if k == height - 2 else BODY_L
                    role[foot - k, c + 1] = BODY_R
                    rise[foot - k, c : c + 2] = k / height
        yr += int(rng.integers(4, 6))
    # The clump is dark inside: in each column, every texel between its highest blade body and its lowest texel that
    # no blade covers is the ramp's 2, so the blades stand out of one mass and only their tips break its outline.
    for c in range(w):
        body = np.nonzero((role[:, c] == BODY_L) | (role[:, c] == BODY_R))[0]
        if len(body):
            span = role[body[0] : np.nonzero(role[:, c])[0][-1] + 1, c]
            span[span == 0] = GAP
    mask = role > 0
    if not mask.any():
        return
    yy, xx = np.mgrid[0:h, 0:w]
    rows = yy[mask]
    mid_y = (rows.min() + rows.max()) / 2
    span_y = max(1.0, (rows.max() - rows.min()) / 2)
    # The light across the clump: highest on its upper left.
    light = -0.45 * (xx - lx0) / rx - 0.55 * (yy - mid_y) / span_y
    lit = mask & (light >= np.quantile(light[mask], 0.6))
    value = np.zeros((h, w), dtype=int)
    value[role == GAP] = 2
    value[role == ROOT_GAP] = 1
    # Each blade is shaded at its foot, down in the clump, and lit above: its left column the ramp's 3 under and 4
    # over, its right column 2 under and 3 over; the lit side's blades take the light lower down.
    over = rise >= np.where(lit, 0.3, 0.45)
    value[role == BODY_R] = np.where(over, 3, 2)[role == BODY_R]
    value[role == BODY_L] = np.where(over, 4, 3)[role == BODY_L]
    value[role == TIP] = np.where(lit, 5, 4)[role == TIP]
    # One or two tips of 6, the clump's brightest, where its light is highest.
    tips = np.argwhere((role == TIP) & lit)
    if len(tips):
        order = np.argsort(-light[tips[:, 0], tips[:, 1]])
        for ty, tx in tips[order[: int(rng.integers(1, 3))]]:
            value[ty, tx] = 6
    # The roots: along the clump's near edge (the columns whose lowest texel lies within three rows of its lowest) the
    # two lowest texels, the ramp's 1 and its 0 under the right third; a blade standing out at the sides ends in one
    # texel of 1.
    bottoms = [np.nonzero(mask[:, c])[0] for c in range(w)]
    front = max(b[-1] for b in bottoms if len(b))
    for c, column in enumerate(bottoms):
        if len(column) < 3:
            continue
        if column[-1] >= front - 3:
            for r in column[-2:]:
                value[r, c] = 0 if c - lx0 > rx / 3 else 1
        else:
            value[column[-1], c] = min(value[column[-1], c], 1)
    for r, c in zip(*np.nonzero(mask)):
        gy, gx = (oy + r) % n, (ox + c) % n
        level[gy, gx] = value[r, c]
        relief[gy, gx] = max(relief[gy, gx], 0.02 + 0.14 * rise[r, c] if role[r, c] >= BODY_R else 0.02)
        marks[gy, gx] = TALL


def drift_sites(rng, n: int, field: np.ndarray, count: int) -> list:
    """Up to `count` drift centres where the drift field is high, at least DRIFT_GAP apart across the wrap (a Poisson
    disc), so each drift stands alone in open meadow."""
    sites = []
    for _ in range(4000):
        if len(sites) >= count:
            break
        y, x = rng.uniform(0, n, 2)
        if rng.random() > 0.05 + 0.95 * (field[int(y), int(x)] > 0):
            continue
        if all(apart(s, (y, x), n) >= DRIFT_GAP for s in sites):
            sites.append((y, x))
    return sites


def bouquet(rng, level, marks, flower, y: int, x: int, hue: int) -> int:
    """A bed of wildflowers: four to eight heads packed round the middle of a box four texels across and seven deep
    with its top left at (y, x), most of them one across and two deep (3.4 by 1.9 screen pixels), touching only at
    corners, so the bed reads as one bouquet and not as sprinkled glitter. One colour, and now and then a head of a
    second. Under it a single shadow, the ramp's 1, two or three texels wide at its lower right. Returns the heads it
    painted."""
    n = level.shape[0]
    heads = []
    want = int(rng.choice([4, 5, 6, 7, 8], p=[0.03, 0.07, 0.15, 0.3, 0.45]))
    second = int(rng.choice(list(FLOWER_SHARE))) if rng.random() < 0.1 else hue
    # Every head the box holds, nearest its middle first (with a little chance), so the heads gather into a bouquet.
    spots = [(r, c, deep) for deep in (1, 2) for r in range(8 - deep) for c in range(4)]
    score = [((r + deep / 2 - 3.5) / 3.5) ** 2 + ((c - 1.5) / 2) ** 2 + rng.uniform(0, 0.5) - 0.5 * (deep == 2)
             for r, c, deep in spots]
    for i in np.argsort(score):
        if len(heads) >= want:
            break
        r, c, deep = spots[i]
        cells = [((y + r + k) % n, (x + c) % n) for k in range(deep)]
        ring = [((cy + dy) % n, (cx + dx) % n) for cy, cx in cells for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0))]
        if any(flower[p] for p in cells + ring) or any(marks[p] == TALL for p in cells):
            continue
        colour = second if heads and rng.random() < 0.3 else hue
        for p in cells:
            flower[p] = colour
        heads.append((y + r + deep - 1, x + c))
    if not heads:
        return 0
    low = max(hy for hy, _ in heads)
    right = max(hx for hy, hx in heads if hy >= low - 1)
    for dx in range(-int(rng.integers(1, 3)), 1):
        sy, sx = (low + 1) % n, (right + 1 + dx) % n
        if not flower[sy, sx] and marks[sy, sx] != TALL:
            level[sy, sx] = min(level[sy, sx], 1)
            marks[sy, sx] = SHADE
    return len(heads)


def apart(a, b, n: int) -> float:
    """The distance between two points across the tile's wrap."""
    d = np.abs(np.subtract(a, b))
    return float(np.hypot(*np.minimum(d, n - d)))


def paint(rng, n):
    grass = RAMPS["grass"]
    # The ground: the grass ramp's 3 (Kit_grass's ground is its 2). Flat patches of another step read as stains that
    # repeat with the tile, so the meadow's broad light and shade come from its grass: a thin carpet on open ground
    # where `lawn` is high, a thick carpet in pockets of the ramp's 2 where it is low (each at most a fifth of the
    # tile, so the tile's repeat shows no lattice of light blobs), and the tall drifts where `field` is high. Both
    # fields are rounder than the motifs, so no band runs the tile's length.
    lawn = 0.6 * patches(rng, n, 4, 5) + 0.4 * patches(rng, n, 7, 9)
    field = patches(rng, n, 4, 5)
    floor = np.full((n, n), 3, dtype=int)
    marks = np.zeros((n, n), dtype=int)
    height = 0.3 + 0.06 * lawn
    relief = np.zeros((n, n))

    # The carpet: Kit_grass's small tufts on a jittered grid (calmer than a scatter), thin on lit lawn and thick in
    # shade (CELL, FILL).
    lit, shade = np.quantile(lawn, [1 - LIT_SHARE, SHADE_SHARE])
    sprigs = []
    cell_y, cell_x = CELL
    for gy in range(0, n, cell_y):
        for gx in range(0, n, cell_x):
            y, x = gy + rng.uniform(0, cell_y), gx + rng.uniform(0, cell_x)
            light = lawn[int(y) % n, int(x) % n]
            tone = 1 if light > lit else (-1 if light < shade else 0)
            if rng.random() < FILL[tone]:
                sprigs.append((y, x, tone))
    # Grass is dark at its roots: each shaded sprig sits in a pocket of the ground a step down, so the lawn's shade is
    # built of sprig-sized clusters and its edge is ragged as grass is, never a smooth stain; a sprig in the middle
    # lawn sits in a small one, three or four rows deep and leaning to the lower right, away from the light. Lit lawn
    # has none. Each pocket as (tone, rows, columns, middle, radii) about the sprig's root.
    pockets = {}
    for tone, rows, cols, middle, radii in (
        (-1, (-6, 3), (-3, 6), (-2.0, 1.0), (4.4, 3.4)),
        (0, (-4, 2), (-2, 6), (-0.8, 1.6), (2.2, 3.0)),
    ):
        grid_y, grid_x = np.mgrid[rows[0] : rows[1], cols[0] : cols[1]]
        pockets[tone] = (np.hypot((grid_y - middle[0]) / radii[0], (grid_x - middle[1]) / radii[1]) < 1, rows, cols)
    for y, x, tone in sprigs:
        if tone in pockets:
            shape, rows, cols = pockets[tone]
            region = np.ix_((int(y) + np.arange(*rows)) % n, (int(x) + np.arange(*cols)) % n)
            floor[region] = np.where(shape, np.minimum(floor[region], 2), floor[region])
    level = floor.copy()
    # Far tufts first, so nearer ones stand in front.
    for y, x, tone in sorted(sprigs):
        sprig(rng, level, relief, marks, int(y) % n, int(x) % n, tone)

    # Tall grass, in drifts (0.5 to 0.9 stud across, 0.9 to 1.6 deep) where the drift field is high, each standing
    # alone so open meadow lies between them, over the carpet; far drifts first.
    yy, xx = np.mgrid[0:n, 0:n] + 0.5
    for y, x in sorted(drift_sites(rng, n, field, 30)):
        rx = rng.uniform(5, 9)
        ry = rx * DEPTH
        dy, dx = (yy - y + n / 2) % n - n / 2, (xx - x + n / 2) % n - n / 2
        # A low mound under each drift, for the normal map.
        height += 0.22 * np.clip(1 - np.hypot(dy / ry, dx / rx), 0, 1) ** 1.5
        drift(rng, level, relief, marks, y, x, rx)

    # Wildflowers in bouquets at least BED_GAP apart, on open meadow, until they cover about 2 percent of the tile.
    flower = np.zeros((n, n), dtype=int)
    beds = []
    hues = list(FLOWER_SHARE)
    # The colours dealt from a shuffled bag of twenty in FLOWER_SHARE's shares, so the tile keeps them however few
    # beds it holds.
    bag = [hue for hue, share in FLOWER_SHARE.items() for _ in range(round(20 * share))]
    for _ in range(6000):
        if (flower > 0).sum() >= 0.02 * n * n:
            break
        y, x = (int(v) for v in rng.integers(0, n, 2))
        box = np.ix_((y + np.arange(7)) % n, (x + np.arange(4)) % n)
        if (marks[box] == TALL).any():
            continue
        if any(apart(b, (y, x), n) < BED_GAP for b in beds):
            continue
        if len(beds) % len(bag) == 0:
            rng.shuffle(bag)
        hue = bag[len(beds) % len(bag)]
        if bouquet(rng, level, marks, flower, y, x, hue):
            beds.append((y, x))

    colour = ramp(grass, level)
    for value, rgb in zip(hues, (YELLOW, WHITE, LAVENDER)):
        colour[flower == value] = rgb
    height = height + relief + np.where(flower > 0, 0.1, 0)
    height = np.where(level <= 2, height - 0.06, height)
    rough = np.where(flower > 0, 200, 220).astype(np.uint8)
    return colour, height, rough
