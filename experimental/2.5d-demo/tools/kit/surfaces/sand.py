"""Sand: the floor of the Arena's pit (44 x 22 studs, seen whole from the field camera). Packed warm sand, raked
between bouts and trodden since; a calm mid-tone grain over all of it, its marks where the rake and the fighters went.

Four steps of one warm ramp carry it, each a level: DEEP 0 (earth[3]), TROD 1 (earth[4]), SAND 2 (earth[5], the base)
and PALE 3 (plaster[2], the same hue lighter). Nothing is an outline: no cell or crack network, so nothing reads as
cracked mud.

- The grain, and the soft patches it makes: specks of TROD and PALE, each 1 to 2 texels wide and 2 to 3 rows tall
  (3.4 to 6.8 by 1.9 to 2.8 screen pixels), over the SAND base. How dense they lie follows the floor's soft swells
  (SWELLS, 16 x 8 a tile, each about as deep on the ground as it is wide): PALE on the slopes that face the light from
  the upper left, TROD on those that face away, so a swell reads as a soft lit hump in the grain's density, never a
  shape with an edge; a broad tone field (about 8 x 4 features a tile) tips the balance toward TROD or PALE. Each
  32 x 32 block is evened to 11 to 19 percent of each, its marks counted, so no block is bare or crowded. Specks may
  touch, but no cluster grows wider or taller than SHAPE texels. The swells are in the normal map too, so the game's
  light agrees with the grain. (The pit's large variation is the Arena's scuff blobs, so the
  tile carries little of it.)
- The raking arcs: up to 14 strokes of a rake with three or four tines 4 texels apart, each an arc about the raker
  (hypot(dx, dy / 1.8), so it reads round on screen), over the lighter ground, opening down or up by region so
  neighbours nest. A stroke may lie over earlier ones by at most a tenth of its band, no 32-row band of the tile is more
  than RAKED_ROWS raked and the whole tile at most RAKED, so the bands cover about a quarter of the floor and the rest
  is grain. A stroke turns at most TURN from straight down or up and sweeps at most SPAN either side, so no tine runs
  steeper than 34 degrees on the ground (a steeper one stair-steps into a ladder of dashes on screen). It grooves its
  band a level down with a lip a level up on the row below each groove (the wall that faces the light from the upper
  left), and smooths the grain off its band; the grain comes back over EDGE texels outside it, so a band has no hard
  outline. Tines end unevenly; sand has slumped back into some of a fresh stroke's grooves and more of an old one's.
- Trodden ground, mostly where the grain is dark, cutting the rake lines: three trails of footprints, each in its own
  direction (ovals along the stride, 1.8 times longer along image Y than flat), and six skid marks near image X, each a
  trough that widens to its head with the sand it pushed heaped past it. A print or a trough is a dent: a level down,
  its upper-left wall a level lower, its lower-right wall a level up. The grain keeps a texel clear of a mark, so its
  lit wall never joins a speck.
- Nine pebbles spread evenly and away from the prints, 2 x 4 and 3 x 6 texels (1.8 times longer along image Y), each
  on plain sand with its shadow to the lower right: two thirds of them flint (a limestone[2] body under a limestone[4]
  top), the rest limestone[3] (the sand's lightness, greyer) with a single limestone[4] glint on the upper left. None
  is lighter than the PALE grain, so none reads as a white bead or a sparkle.

Seven colours; the normal map takes the grooves, dents and pebbles a step deep, the grain a third of one and the swells
half of one.
"""
from __future__ import annotations

from collections import deque

import numpy as np
from PIL import Image

from .common import RAMPS

TEXELS = 256
SEED = 142
BASE = "Sand"
TOP = True
ABOUT = "Packed arena sand: a calm grain in soft patches, raking arcs, footprints, skids, a few pebbles (the pit)"

COLOURS = np.array(
    [
        RAMPS["earth"][3],  # DEEP: the bottom of a mark on dark grain, a print's heel, a pebble's shadow (L* 48)
        RAMPS["earth"][4],  # TROD: dark specks, grooves, prints, scuffs (L* 57)
        RAMPS["earth"][5],  # SAND: the tan base (L* 66)
        RAMPS["plaster"][2],  # PALE: light specks, lips, pushed-up sand (L* 76)
        RAMPS["limestone"][2],  # FLINT: a flint's body (L* 52)
        RAMPS["limestone"][3],  # GREY: a pale pebble's body (L* 65, the sand's own lightness, only greyer)
        RAMPS["limestone"][4],  # STONE: a flint's lit top, a pale pebble's one glint (L* 77)
    ],
    dtype=float,
)
DEEP, TROD, SAND, PALE, FLINT, GREY, STONE = range(len(COLOURS))
FLOOR = 0.5
STEP = 0.12
# Ground motifs are drawn 1.8 times longer along image Y, so they read round at the camera's 15.9-degree pitch.
DEPTH = 1.8


def rank(a: np.ndarray) -> np.ndarray:
    """A field's values replaced by their rank, 0 to 1, so a threshold is a share of the tile."""
    out = np.empty(a.size)
    out[np.argsort(a.ravel(), kind="stable")] = np.arange(a.size) / a.size
    return out.reshape(a.shape)


def field(rng, n: int, across: int, down: int) -> np.ndarray:
    """Smooth noise that repeats exactly across the tile, `across` x `down` features a tile (a wrapped random grid
    upsampled bicubically), as ranks 0 to 1."""
    grid = np.tile(rng.random((down, across)).astype(np.float32), (3, 3))
    image = Image.fromarray(grid).resize((3 * n, 3 * n), Image.BICUBIC)
    return rank(np.asarray(image, dtype=float)[n : 2 * n, n : 2 * n])


def grow(mask: np.ndarray, by: int) -> np.ndarray:
    """The mask grown by `by` texels (4-connected), wrapping."""
    for _ in range(by):
        mask = mask | np.roll(mask, 1, 0) | np.roll(mask, -1, 0) | np.roll(mask, 1, 1) | np.roll(mask, -1, 1)
    return mask


def box(n: int, y: int, x: int, h: int, w: int, margin: int = 0):
    """Indices of a wrapped box with a margin all round."""
    return np.ix_(np.arange(y - margin, y + h + margin) % n, np.arange(x - margin, x + w + margin) % n)


# The grain: (tone rank, share of the open floor in specks) for TROD and for PALE, interpolated, before the swells
# double a share on one slope and clear it on the other. PALE must stay over an eighth of the floor (with the rake's
# lips) so the colour map's p90 is PALE, and TROD with DEEP between a seventh and a fifth so its p10 is TROD: a p10 to
# p90 spread of 51 (at least 30).
DARK_GRAIN = ([0.0, 1.0], [0.20, 0.08])
LIGHT_GRAIN = ([0.0, 1.0], [0.18, 0.26])
# A speck's width (texels) and height (rows), and the widest or tallest a cluster of touching specks may grow.
SPECK_W, SPECK_H = (1, 2), (2, 3)
SHAPE = 10
# The tone field: about 8 x 4 features a tile, broken by a finer one (16 x 8) at this weight.
TONE_FINE = 0.3
# The swells: features a tile (across, down), how far a slope that faces the light moves the grain toward PALE (and
# one that faces away toward TROD), and their height in the normal map.
SWELLS = (16, 8)
RELIEF = 1.0
SWELL_HEIGHT = 0.06
# Every BLOCK x BLOCK block's share of PALE, and of TROD with DEEP, that the grain evens toward (the review's limits are
# 5 and 25 percent), over LAYS lays of the specks.
BLOCK = 32
GRAIN_BLOCK = (0.11, 0.19)
LAYS = 3
# How many texels outside a raked band the grain takes to come back to its full density.
EDGE = 3
# A cluster's neighbours: corners count, so a diagonal chain of specks is one shape.
AROUND = [(sy, sx) for sy in (-1, 0, 1) for sx in (-1, 0, 1) if sy or sx]


def extent(mask: np.ndarray, y: int, x: int, limit: int) -> bool:
    """Whether the shape of `mask` through (y, x), corners touching, fits within `limit` texels across and `limit`
    rows down (a flood fill on the wrapped tile that stops as soon as it does not)."""
    n = mask.shape[0]
    seen = {(y, x)}
    todo = deque([(0, 0)])
    lo_y = hi_y = lo_x = hi_x = 0
    while todo:
        dy, dx = todo.popleft()
        lo_y, hi_y, lo_x, hi_x = min(lo_y, dy), max(hi_y, dy), min(lo_x, dx), max(hi_x, dx)
        if hi_y - lo_y >= limit or hi_x - lo_x >= limit:
            return False
        for sy, sx in AROUND:
            ny, nx = dy + sy, dx + sx
            key = ((y + ny) % n, (x + nx) % n)
            if key not in seen and mask[key]:
                seen.add(key)
                todo.append((ny, nx))
    return True


def specks(rng, n: int, share: np.ndarray, avoid: np.ndarray) -> np.ndarray:
    """A grain of specks (SPECK_W texels wide, SPECK_H rows tall) covering about `share` of the floor at each texel,
    none over `avoid`. Seeds fall at random at the rate that covers `share` (overlaps counted), in a random order; a
    speck that would grow its cluster past SHAPE is left out, so the grain never gathers into a lump."""
    area = np.mean(SPECK_W) * np.mean(SPECK_H)
    rate = -np.log(1 - np.clip(share, 0, 0.9)) / area
    seeds = np.argwhere(rng.random((n, n)) < rate)
    seeds = seeds[rng.permutation(len(seeds))]
    widths = rng.integers(SPECK_W[0], SPECK_W[1] + 1, len(seeds))
    heights = rng.integers(SPECK_H[0], SPECK_H[1] + 1, len(seeds))
    mask = np.zeros((n, n), dtype=bool)
    for (y, x), w, h in zip(seeds, widths, heights):
        where = box(n, int(y), int(x), int(h), int(w))
        if avoid[where].any():
            continue
        before = mask[where].copy()
        mask[where] = True
        if not extent(mask, int(y), int(x), SHAPE):
            mask[where] = before
    return mask


def swells(rng, n: int) -> tuple[np.ndarray, np.ndarray]:
    """The floor's soft swells, SWELLS features a tile (each about as deep on the ground as it is wide): their height
    (-1 to 1) and how far each texel's slope faces the light, as ranks 0 (away) to 1 (toward the upper left)."""
    across, down = SWELLS
    grid = np.tile(rng.random((down, across)).astype(np.float32), (3, 3))
    image = Image.fromarray(grid).resize((3 * n, 3 * n), Image.BICUBIC)
    rise = np.asarray(image, dtype=float)[n : 2 * n, n : 2 * n]
    rise = (rise - rise.mean()) / np.abs(rise - rise.mean()).max()
    # A slope faces the upper left where the ground rises toward the lower right (rows count 1 / DEPTH).
    gx = (np.roll(rise, -1, 1) - np.roll(rise, 1, 1)) / 2
    gy = (np.roll(rise, -1, 0) - np.roll(rise, 1, 0)) / 2 * DEPTH
    return rise, rank(gx + gy)


def blocks(a: np.ndarray) -> np.ndarray:
    """Each BLOCK x BLOCK block's mean of a field."""
    k = a.shape[0] // BLOCK
    return a.reshape(k, BLOCK, k, BLOCK).mean((1, 3))


def spread(grid: np.ndarray, n: int) -> np.ndarray:
    """A per-block grid spread over the tile: each block's value over its block, its edges eased over BLOCK / 4 texels
    either side by two wrapped box blurs."""
    k = n // grid.shape[0]
    out = np.kron(grid, np.ones((k, k)))
    width = BLOCK // 4
    for _ in range(2):
        for axis in (0, 1):
            out = sum(np.roll(out, s, axis) for s in range(-width // 2, width // 2)) / width
    return out


def evened(rng, n: int, share: np.ndarray, avoid: np.ndarray, fixed: np.ndarray) -> np.ndarray:
    """Specks at about `share`, laid LAYS times: after each lay the share of each block, with the `fixed` marks of the
    same colour, is measured and the share rescaled smoothly toward GRAIN_BLOCK, and the lay that strays least outside
    it is kept. So no block is bare or crowded however the rake, the marks and the tone fell on it."""
    low, high = GRAIN_BLOCK
    marks = blocks(fixed)
    best, worst = None, np.inf
    for _ in range(LAYS):
        mask = specks(rng, n, share, avoid)
        laid = blocks(mask)
        total = laid + marks
        stray = float(np.maximum(low - total, total - high).max())
        if stray < worst:
            best, worst = mask, stray
        want = np.clip(total, low, high) - marks
        share = share * spread(np.clip(want / np.maximum(laid, 0.01), 0.4, 4.0), n)
    return best


def grain(rng, n: int, tone: np.ndarray, facing: np.ndarray, smooth: np.ndarray, avoid: np.ndarray,
          dark_marks: np.ndarray, light_marks: np.ndarray) -> np.ndarray:
    """The floor's level under its marks: TROD and PALE specks on SAND, none on the raked bands (`smooth`) or `avoid`
    (around the marks), TROD the denser where the tone is dark and on slopes that face away from the light, PALE where
    it is light and on slopes that face the light (`facing`, a rank), each evened per block with the marks of its colour
    counted. The grain thins over the EDGE texels outside a band, so a band has no hard outline."""
    lean = RELIEF * (2 * facing - 1)
    fade = np.ones((n, n))
    ring = smooth
    for step in range(EDGE):
        grown = grow(ring, 1)
        fade[grown & ~ring] = (step + 1) / (EDGE + 1)
        ring = grown
    avoid = avoid | smooth
    dark = evened(rng, n, np.interp(tone, *DARK_GRAIN) * (1 - lean) * fade, avoid, dark_marks)
    light = evened(rng, n, np.interp(tone, *LIGHT_GRAIN) * (1 + lean) * fade, avoid | dark, light_marks)
    level = np.full((n, n), SAND)
    level[dark] = TROD
    level[light] = PALE
    return level


# A rake: TINES grooves SPACING texels apart (ground units: along X, or 1.8 rows along Y), each GROOVE wide.
TINES = (3, 4)
SPACING = 4.0
GROOVE = 1.0
RADIUS = (45.0, 110.0)
SPAN = (14.0, 26.0)  # half the angle a stroke sweeps, degrees
TURN = 8.0  # how far a stroke's middle turns from straight down or straight up, degrees
STROKES = 14
OVERLAP = 0.10  # the most of a stroke's band that may lie on earlier bands (grown by 2 texels)
RAKED_ROWS = 0.38  # the most of any 32-row band of the tile that the raked bands may cover
RAKED = 0.29  # the most of the whole tile that the raked bands may cover
RAKE_TONE = 0.35  # a stroke's middle lies where the tone field's rank is above this
SLUMP = (0.15, 0.4, 0.3)
TRAILS, SCUFFS, PEBBLE_COUNT, SPREAD = 3, 6, 9, 28


def stroke(rng, py: float, px: float, opens_down: bool):
    """One rake stroke whose middle is at (py, px): its box (rows, columns), its band in that box (all it smooths) and
    the tines' grooves in it, before any slump."""
    phi = np.radians((90.0 if opens_down else 270.0) + rng.uniform(-TURN, TURN))
    r0 = rng.uniform(*RADIUS)
    tines = int(rng.integers(TINES[0], TINES[1] + 1))
    half = np.radians(rng.uniform(*SPAN))
    cy, cx = py - DEPTH * r0 * np.sin(phi), px - r0 * np.cos(phi)
    # The band's own box, from points along its edges (the raker stands outside it).
    t = np.linspace(phi - half, phi + half, 24)
    rr = np.array([r0 - SPACING, r0 + tines * SPACING + 1])
    ey = cy + DEPTH * np.outer(rr, np.sin(t))
    ex = cx + np.outer(rr, np.cos(t))
    by = np.arange(int(ey.min()) - 2, int(ey.max()) + 3)
    bx = np.arange(int(ex.min()) - 2, int(ex.max()) + 3)
    dy = (by + 0.5 - cy)[:, None] / DEPTH
    dx = (bx + 0.5 - cx)[None, :]
    d = np.hypot(dx, dy)
    a = (np.arctan2(dy, dx) - phi + np.pi) % (2 * np.pi) - np.pi
    band = (d >= r0 - SPACING * 0.6) & (d < r0 + (tines - 1) * SPACING + GROOVE + 0.6) & (np.abs(a) <= half)
    lines = np.zeros_like(band)
    for j in range(tines):
        lo, hi = -half + np.radians(rng.uniform(0, 6)), half - np.radians(rng.uniform(0, 6))
        ring = (d >= r0 + j * SPACING) & (d < r0 + j * SPACING + GROOVE)
        lines |= ring & (a >= lo) & (a <= hi)
    return by, bx, band, lines


def rake(rng, n: int, groove, smooth, where, facing, slump, strokes: int) -> None:
    """Rake strokes, each an arc about the raker: its band (marked in `smooth`) smooths the grain and clears older
    grooves, then its tines groove (`groove`). Each stroke is the one of 24 tries (their middles where `where` holds)
    whose middle lies farthest from the strokes placed, among those that lie over earlier bands by at most OVERLAP of
    their own and keep every 32-row band of the tile within RAKED_ROWS raked. A stroke opens down where `facing` holds
    and up elsewhere, so neighbouring strokes nest instead of crossing. Sand has slumped back into a stroke's grooves
    where `slump` (ranks) is highest: SLUMP[0] of a fresh stroke's length, SLUMP[1] of an old one's, and SLUMP[2] of
    the strokes are old."""
    ys, xs = np.nonzero(where)
    placed: list[tuple[float, float]] = []
    for _ in range(strokes):
        near = grow(smooth, 2)
        best, best_gap = None, -1.0
        for k in rng.integers(len(ys), size=24):
            py, px = ys[k] + 0.5, xs[k] + 0.5
            by, bx, band, lines = stroke(rng, py, px, bool(facing[ys[k], xs[k]]))
            at = np.ix_(by % n, bx % n)
            if (near[at] & band).sum() > OVERLAP * band.sum():
                continue
            after = smooth.copy()
            after[at] |= band
            if after.mean() > RAKED or after.reshape(n // 32, 32, n).mean((1, 2)).max() > RAKED_ROWS:
                continue
            if placed:
                p = np.array(placed)
                dy, dx = np.abs(py - p[:, 0]), np.abs(px - p[:, 1])
                gap = float(np.hypot(np.minimum(dx, n - dx), np.minimum(dy, n - dy) / DEPTH).min())
            else:
                gap = 0.0
            if gap > best_gap:
                best, best_gap = (py, px, at, band, lines), gap
        if best is None:
            continue
        py, px, at, band, lines = best
        placed.append((py, px))
        groove[at] &= ~band
        smooth[at] |= band
        gone = SLUMP[1] if rng.random() < SLUMP[2] else SLUMP[0]
        groove[at] |= lines & (slump[at] < 1 - gone)
    return len(placed)


def footprints(rng, n: int, marks: np.ndarray, trails: int, where: np.ndarray) -> list:
    """Trails of prints where someone crossed the pit, each in its own direction: 4 to 6 prints a trail, a stride of
    12 to 16 texels on the ground, left and right feet 1.5 to 2.5 texels either side of the line. A print is an oval
    6.4 to 7.2 texels long along the stride and 3.6 to 4.2 across, on the ground (so 1.8 times longer along image Y
    than it would be drawn flat). Returns each print's (y, x, mask)."""
    prints = []
    ys, xs = np.nonzero(where)
    for _ in range(trails):
        k = int(rng.integers(len(ys)))
        y0, x0 = ys[k] + 0.5, xs[k] + 0.5
        theta = rng.uniform(0, 2 * np.pi)
        along, across = np.array([np.cos(theta), np.sin(theta)]), np.array([-np.sin(theta), np.cos(theta)])
        count, step, side = int(rng.integers(4, 7)), rng.uniform(12, 16), rng.uniform(1.5, 2.5)
        for j in range(count):
            gx, gy = along * step * j + across * side * (1 if j % 2 else -1) + rng.uniform(-0.5, 0.5, 2)
            cy, cx = y0 + DEPTH * gy, x0 + gx
            a, b = rng.uniform(3.2, 3.6), rng.uniform(1.8, 2.1)
            by = np.arange(int(cy - 8), int(cy + 9))
            bx = np.arange(int(cx - 5), int(cx + 6))
            dy = (by + 0.5 - cy)[:, None] / DEPTH
            dx = (bx + 0.5 - cx)[None, :]
            u, v = dx * along[0] + dy * along[1], dx * across[0] + dy * across[1]
            mask = (u / a) ** 2 + (v / b) ** 2 <= 1.0
            prints.append((int(by[0]), int(bx[0]), mask))
            marks[box(n, int(by[0]), int(bx[0]), *mask.shape)] |= mask
    return prints


def scuffs(rng, n: int, count: int, where: np.ndarray) -> list:
    """Skid marks where a foot slid sideways: a shallow trough 10 to 16 texels long on the ground, within 35 degrees of
    image X either way (steeper, on screen it would stand as a slash), widening from its tail (1.2 across) to its head
    (3 to 3.6), with the sand it pushed heaped in a crescent past its head. They are spread evenly where `where`
    holds (each the farthest of 12 tries from those placed). Returns (y, x, trough, heap) masks, drawn on the ground
    (1.8 rows a texel)."""
    out = []
    ys, xs = np.nonzero(where)
    placed: list[tuple[float, float]] = []
    for _ in range(count):
        tries = rng.integers(len(ys), size=12)
        k = int(tries[0])
        if placed:
            p = np.array(placed)
            dy = np.abs(ys[tries, None] - p[None, :, 0])
            dx = np.abs(xs[tries, None] - p[None, :, 1])
            k = int(tries[int(np.argmax(np.hypot(np.minimum(dx, n - dx), np.minimum(dy, n - dy) / DEPTH).min(1)))])
        placed.append((ys[k], xs[k]))
        cy, cx = ys[k] + 0.5, xs[k] + 0.5
        theta = np.radians(rng.uniform(-35, 35) + rng.choice([0.0, 180.0]))
        length, head = rng.uniform(10, 16), rng.uniform(1.5, 1.8)
        by = np.arange(int(cy - DEPTH * (length / 2 + 4)), int(cy + DEPTH * (length / 2 + 4)) + 1)
        bx = np.arange(int(cx - length / 2 - 4), int(cx + length / 2 + 5))
        dy = (by + 0.5 - cy)[:, None] / DEPTH
        dx = (bx + 0.5 - cx)[None, :]
        u = dx * np.cos(theta) + dy * np.sin(theta) + length / 2  # 0 at the tail, length at the head
        v = -dx * np.sin(theta) + dy * np.cos(theta)
        half = 0.6 + (head - 0.6) * np.clip(u / length, 0, 1)
        streak = (u >= 0) & (u <= length) & (np.abs(v) <= half)
        heap = (u > length) & (u <= length + 1.6) & (np.abs(v) <= head + 0.4 - 0.5 * (u - length))
        out.append((int(by[0]), int(bx[0]), streak, heap & ~streak))
    return out


# Pebbles, 1.8 times longer along image Y: G the glint (a pale pebble's one lit texel), L the lit top, s the body,
# d the shadow on the sand.
PEBBLES = [
    ["Gs", "Ls", "ss", "sd", ".d"],
    [".G.", "Lss", "Lss", "sss", "ssd", ".sd", "..d"],
]
# How far (ground texels) a pebble keeps from any print or skid, so a trail and a pebble never share a patch.
CLEAR_OF_PRINTS = 24


def pebbles(rng, n: int, busy: np.ndarray, prints: np.ndarray, count: int) -> list:
    """`count` pebbles spread evenly (each the farthest of 30 tries from those placed, and at least SPREAD texels
    apart on the ground, a row counting 1 / 1.8), at least CLEAR_OF_PRINTS from the prints and skids; two of every
    three are flint. Returns (y, x, rows, flint)."""
    py, px = np.nonzero(prints)
    placed, out = [], []
    for _ in range(count):
        for _ in range(20):
            tries = rng.integers(0, n, (30, 2))
            dist = np.full(len(tries), np.inf)
            if placed:
                p = np.array(placed)
                dy = np.abs(tries[:, None, 0] - p[None, :, 0])
                dx = np.abs(tries[:, None, 1] - p[None, :, 1])
                dist = np.hypot(np.minimum(dx, n - dx), np.minimum(dy, n - dy) / DEPTH).min(1)
            if len(py):
                dy = np.abs(tries[:, None, 0] - py[None, :])
                dx = np.abs(tries[:, None, 1] - px[None, :])
                clear = np.hypot(np.minimum(dx, n - dx), np.minimum(dy, n - dy) / DEPTH).min(1)
                dist = np.where(clear < CLEAR_OF_PRINTS, -1.0, dist)
            best = int(np.argmax(dist))
            if dist[best] < SPREAD:
                continue
            y, x = int(tries[best, 0]), int(tries[best, 1])
            rows = PEBBLES[int(rng.choice(len(PEBBLES), p=[0.6, 0.4]))]
            if busy[box(n, y, x, len(rows), len(rows[0]), 2)].any():
                continue
            placed.append((y, x))
            out.append((y, x, rows, len(out) % 3 != 2))
            break
    return out


def dent(out: np.ndarray, height: np.ndarray, level: np.ndarray, y: int, x: int, mask: np.ndarray) -> None:
    """A dent pressed into the floor (a print, a skid's trough), its top left at (y, x): a level below the floor
    around it, its upper-left wall in shadow a level lower still and its lower-right wall lit a level up."""
    n = out.shape[0]
    h, w = mask.shape
    inside = np.pad(mask, 1)
    v, u = np.mgrid[0:h, 0:w] + 0.5
    cy, cx = (v * mask).sum() / mask.sum(), (u * mask).sum() / mask.sum()
    lean = (u - cx) + (v - cy) / DEPTH
    edge = mask & ~(inside[2:, 1:-1] & inside[1:-1, 2:] & inside[:-2, 1:-1] & inside[1:-1, :-2])
    where = box(n, y, x, h, w)
    base = level[where]
    stamp = np.where(mask, np.maximum(base - 1, DEEP), out[where])
    stamp = np.where(edge & (lean < -0.8), np.maximum(base - 2, DEEP), stamp)
    stamp = np.where(edge & (lean > 0.8), np.minimum(base + 1, PALE), stamp)
    out[where] = stamp
    height[where] = np.where(mask, FLOOR - STEP, height[where])


def layers(rng, n: int) -> dict:
    """The tile's plan, as the field camera sees the ground: the tone and the swells, the rake's bands, grooves and
    lips, the prints and skids, the pebbles, and last the grain around them all. paint() draws it; a review replays it
    with the same seed."""
    tone = rank(field(rng, n, 8, 4) + TONE_FINE * field(rng, n, 16, 8))
    rise, lit = swells(rng, n)
    groove = np.zeros((n, n), dtype=bool)
    smooth = np.zeros((n, n), dtype=bool)
    facing = field(rng, n, 2, 2) > 0.5
    slump = field(rng, n, 40, 22)
    # The rake went over the lighter ground, so a raked stretch is seldom also the darkest grain.
    strokes = rake(rng, n, groove, smooth, tone > RAKE_TONE, facing, slump, STROKES)

    # Trodden ground: prints and skids cut the rake lines, mostly where the grain is dark.
    marks = np.zeros((n, n), dtype=bool)
    trod_where = tone < 0.5
    prints = footprints(rng, n, marks, TRAILS, trod_where)
    skids = scuffs(rng, n, SCUFFS, trod_where)
    for y, x, trough, heap in skids:
        marks[box(n, y, x, *trough.shape)] |= trough | heap
    groove &= ~grow(marks, 1)
    # The rake's lips: the row below a groove, where no groove is (the groove's wall that faces the light).
    lip = np.roll(groove, 1, 0) & ~groove
    stones = pebbles(rng, n, grow(marks | groove, 1), marks, PEBBLE_COUNT)

    # The grain, last: the rake smoothed it off its bands, and a print, a skid or a pebble stands on plain sand with a
    # texel clear around it, so its own lit and shadowed texels never join a speck into a larger shape.
    clear = grow(marks, 1)
    for y, x, rows, _ in stones:
        clear[box(n, y, x, len(rows), len(rows[0]), 1)] = True
    level = grain(rng, n, tone, lit, smooth, clear, groove | marks, lip)
    return {
        "level": level, "tone": tone, "rise": rise, "smooth": smooth, "groove": groove, "lip": lip,
        "marks": marks, "prints": prints, "skids": skids, "pebbles": stones, "strokes": strokes,
    }


def paint(rng, n: int):
    """The tile as the field camera sees the ground: the grain, the rake over it, then prints, skids and pebbles."""
    plan = layers(rng, n)
    level, groove, lip = plan["level"], plan["groove"], plan["lip"]
    out = np.where(groove, np.maximum(level - 1, DEEP), level)
    out = np.where(lip, np.minimum(level + 1, PALE), out)
    height = np.where(groove, FLOOR - STEP, FLOOR) + 0.04 * (level == PALE) - 0.04 * (level == TROD)
    height = height + SWELL_HEIGHT * plan["rise"]

    for y, x, mask in plan["prints"]:
        dent(out, height, level, y, x, mask)
    for y, x, trough, heap in plan["skids"]:
        where = box(n, y, x, *trough.shape)
        out[where] = np.where(heap, np.minimum(level[where] + 1, PALE), out[where])
        height[where] = np.where(heap, FLOOR + 0.06, height[where])
        dent(out, height, level, y, x, trough)

    # A lone texel of a mark goes back to the level most of its neighbours hold (a lone texel of the base between
    # specks stays, so it never bridges two specks into one shape).
    for _ in range(2):
        around = np.stack([np.roll(out, s, a) for s, a in ((1, 0), (-1, 0), (1, 1), (-1, 1))])
        lone = (around != out).all(0) & (out != SAND)
        counts = np.stack([(around == c).sum(0) for c in range(PALE + 1)])
        out = np.where(lone, counts.argmax(0), out)

    for y, x, rows, flint in plan["pebbles"]:
        codes = {"G": STONE, "L": STONE if flint else GREY, "s": FLINT if flint else GREY, "d": DEEP}
        for i, row in enumerate(rows):
            for j, c in enumerate(row):
                if c in codes:
                    out[(y + i) % n, (x + j) % n] = codes[c]
                    height[(y + i) % n, (x + j) % n] = FLOOR + STEP if c != "d" else FLOOR

    rough = np.where(height > FLOOR + 0.05, 200, np.where(height < FLOOR - 0.05, 248, 236)).astype(np.uint8)
    return COLOURS[out], height, rough
