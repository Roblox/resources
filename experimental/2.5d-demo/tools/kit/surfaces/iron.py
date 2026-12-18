"""Iron: dark wrought iron plate for lamp posts, door straps and hinges, the anvil and the arena gate's bands.

Dark and calm, as the concepts' anvil and lamp brackets read: plate in the iron ramp's second step over about four
fifths of the tile, worked all over by twenty hammer dents. Each dent is a round hollow 0.8 to 1.5 studs across with a
flat floor and a short wall, drawn in two tones as the light from the upper left finds it: its upper-left wall faces
away and takes the ramp's first step as a thin dark arc, its lower-right wall faces the light and takes the third step
as a lit arc (the fourth on its brightest few texels), and its floor is plate. Deep dents show both arcs whole, shallow
ones only a short lit stroke, so the field is not a pattern of one mark; an arc piece under six texels goes back to
plate, so nothing reads as a fleck. The colour and the normal map come from the same height (dent walls tilt 3 to 11
degrees), so a lamp deepens what the paint already says. Dents are spread by best-candidate sampling, overlap a
little and wrap across the tile's edges.

Rivet heads two texels square sit in rows every 16 texels (1.6 studs), every other row shifted, one place of each row
empty and a third of them worn flat, each on a flat boss of plate that the dents stop at; rust runs in thin streaks
below three of them. 64 texels over 6.4 studs.

A variant's tiling starts at the part's corner, so a strap, a post or a band 4 to 10
texels wide shows the tile's first (or last) texels only. No rivet sits where the edge of such a strip, from either
corner, would cut its head, and no rivet, shadow or stain crosses the tile's wrap.
"""
from __future__ import annotations

import numpy as np

from surfaces.common import RAMPS

TEXELS = 64
SEED = 128
BASE = "Metal"
TOP = False
ABOUT = "Dark wrought iron plate: two-tone hammer dents all over, staggered rivets every 1.6 studs, a little rust"

IRON = RAMPS["iron"]
# Rust is terracotta's two darkest steps: the darker only where it touches a rivet's shadow, the other (about the
# plate's own value) for the streak, so the stain reads as a change of hue and not as a hole.
RUST = RAMPS["terracotta"][:2]
PLATE = 0.6

# The hammer dents: COUNT of them, each RADIUS texels, at least SPACING times the sum of two radii apart (so they
# touch and overlap a little, and plate shows between), and at least CLEAR of its radius plus two texels from a rivet.
# Each is the best of CANDIDATES throws (the one with the most room), so the dents spread evenly and leave no bare
# patch that would repeat across the tiles. Each is pressed DEPTH below the plate: its floor is flat out to FLOOR of
# its radius, and its wall rises from there to the plate along a smoothstep.
COUNT = 20
RADIUS = (4.0, 7.5)
SPACING = 0.8
CLEAR = 0.6
CANDIDATES = 24
DEPTH = (0.05, 0.18)
FLOOR = 0.45
# The share of the tile whose wall faces the light most (the lit arcs, IRON[2]) and least (the dark arcs, IRON[0]),
# and of the lit arcs' brightest texels, in pairs or more, that take IRON[3]. With the rivets' shadows the dark step
# holds about 7 percent and the lit steps about 14, so luma p10 is the plate and p90 the lit step (a spread of 22).
LIT = 0.13
SHADE = 0.065
GLINT = 0.012
# The smallest arc piece kept, in texels.
SPECK = 6

# The rivet lattice. A head is two texels and its shadow a third, right and below; a strip from either corner of the
# part, 4 to 10 texels wide, cuts a head starting at texel 3 to 9 or 53 to 59, and one at 62 or 63 would wrap its
# shadow. So rows sit at 1, 17, 33 and 49; even rows' heads at 1, 17, 33 and 49, odd rows' at 10, 26, 42 and 60 (about
# half a pitch over, the last one pushed to the far edge); each may move a texel right or down, never left or up.
ROWS = (1, 17, 33, 49)
COLUMNS = ((1, 17, 33, 49), (10, 26, 42, 60))
# A rivet's head and its shadow, (dy, dx, step of IRON): the head's top-left texel lit, its body a step down, and the
# shadow a texel right of it and below it. A worn head has lost its lit texel.
HEAD = ((0, 0, 3), (0, 1, 2), (1, 0, 2), (1, 1, 2), (0, 2, 0), (1, 2, 0), (2, 0, 0), (2, 1, 0), (2, 2, 0))
WORN = 4
BUMP = np.array([[0.25, 0.2], [0.2, 0.1]])
FLAT = np.full((2, 2), 0.1)
# Rust under a rivet, (dy, dx, step of RUST) from the head's top-left texel: a one-texel streak three or four tall
# below the shadow, its top (touching the shadow) the darker step, and a texel or two hugging the shadow's corner.
# Each rusty rivet takes a different one, 14 texels in all.
STAINS = (
    ((3, 1, 0), (4, 1, 1), (5, 1, 1), (2, 3, 1)),
    ((3, 0, 0), (4, 0, 1), (5, 0, 1), (6, 0, 1), (2, 3, 1)),
    ((3, 2, 0), (4, 2, 1), (5, 2, 1), (1, 3, 1), (2, 3, 1)),
)
RUSTY = 3


def wrapped_distance(n: int, a, b) -> float:
    """The distance between two texel positions across the tile's wrap."""
    dy, dx = abs(a[0] - b[0]), abs(a[1] - b[1])
    return float(np.hypot(min(dy, n - dy), min(dx, n - dx)))


def rivets(rng, n: int) -> tuple[list, list, list]:
    """The rivets' top-left texels, the worn ones and the rusty ones. One position of each row is left empty (each row
    a different column, so a post cut from either corner always keeps a head a tile); a third of the rest are
    worn flat; rust hangs under three in the tile's middle rows and columns, away from both corners' strips."""
    side = len(ROWS)
    empty = rng.permutation(side)
    heads, places = [], []
    for row, y in enumerate(ROWS):
        for col, x in enumerate(COLUMNS[row % 2]):
            if col == empty[row]:
                continue
            heads.append((y + int(rng.integers(0, 2)), x + int(rng.integers(0, 2))))
            places.append((row, col))
    worn = [heads[i] for i in rng.choice(len(heads), WORN, replace=False)]
    # Rows 1 and 2, and not the first column of the even rows or the last of the odd ones.
    middle = [i for i, (row, col) in enumerate(places) if row in (1, 2) and (row, col) not in ((1, 3), (2, 0))]
    # Side by side only when the empty positions leave no other choice.
    rusty = []
    for strict in (True, False):
        for i in rng.permutation(middle):
            row, col = places[i]
            apart = all(not (places[j][0] == row and abs(places[j][1] - col) == 1) for j in rusty)
            if len(rusty) < RUSTY and int(i) not in rusty and (apart or not strict):
                rusty.append(int(i))
    return heads, worn, [heads[i] for i in rusty]


def dents(rng, n: int, heads: list) -> np.ndarray:
    """How far the hammer has pressed each texel below the plate (0 on plate). Dents are thrown at random and kept
    when they lie far enough from the others and clear of every rivet's boss; where two overlap, the deeper press
    holds."""
    yy, xx = np.mgrid[0:n, 0:n] + 0.5
    bosses = [(y + 1.0, x + 1.0) for y, x in heads]
    placed = []
    for _ in range(COUNT):
        best, gap = None, -np.inf
        for _ in range(CANDIDATES):
            centre = tuple(rng.uniform(0, n, 2))
            r = rng.uniform(*RADIUS)
            if any(wrapped_distance(n, centre, boss) < CLEAR * r + 2 for boss in bosses):
                continue
            gaps = (wrapped_distance(n, centre, (oy, ox)) - SPACING * (r + other) for oy, ox, other in placed)
            room = min(gaps, default=n)
            if room >= 0 and room > gap:
                best, gap = (*centre, r), room
        if best is not None:
            placed.append(best)
    press = np.zeros((n, n))
    for cy, cx, r in placed:
        dy = np.abs(yy - cy)
        dx = np.abs(xx - cx)
        rr = np.hypot(np.minimum(dy, n - dy), np.minimum(dx, n - dx)) / r
        t = np.clip((rr - FLOOR) / (1 - FLOOR), 0, 1)
        press = np.maximum(press, rng.uniform(*DEPTH) * (1 - t * t * (3 - 2 * t)))
    return press


def facing(height: np.ndarray) -> np.ndarray:
    """How much each texel's slope turns it toward the light from the upper left (wrapped central differences): its
    height rising to the right and down."""
    gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) / 2
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / 2
    return gx + gy


def pieces(mask: np.ndarray) -> list:
    """The 4-connected pieces of a mask, wrapping across the tile's edges, each a list of (y, x)."""
    n = mask.shape[0]
    seen = np.zeros(mask.shape, dtype=bool)
    found = []
    for start in zip(*np.nonzero(mask)):
        if seen[start]:
            continue
        seen[start] = True
        stack, piece = [start], []
        while stack:
            y, x = stack.pop()
            piece.append((y, x))
            for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                near = ((y + dy) % n, (x + dx) % n)
                if mask[near] and not seen[near]:
                    seen[near] = True
                    stack.append(near)
        found.append(piece)
    return found


def tidy(level: np.ndarray) -> np.ndarray:
    """Arc pieces smaller than SPECK texels go back to plate: a stray texel or pair reads as a fleck at 3.4 screen
    pixels, not as part of a dent."""
    for tone in (0, 2):
        for piece in pieces(level == tone):
            if len(piece) < SPECK:
                for texel in piece:
                    level[texel] = 1
    return level


def paint(rng, n):
    heads, worn, rusty = rivets(rng, n)
    height = PLATE - dents(rng, n, heads)
    # Each texel's tone: 0 a dark arc, 1 plate, 2 a lit arc, 3 a glint.
    face = facing(height)
    level = np.ones((n, n), dtype=int)
    level[face >= np.quantile(face, 1 - LIT)] = 2
    level[face <= np.quantile(face, SHADE)] = 0
    # Each rivet's boss: plate a texel round its head and shadow, flat, so no arc runs into a head.
    for y, x in heads:
        level[max(y - 1, 0) : y + 4, max(x - 1, 0) : x + 4] = 1
        height[max(y - 1, 0) : y + 4, max(x - 1, 0) : x + 4] = PLATE
    level = tidy(level)
    # Glints: the lit arcs' most lit texels, kept only in pairs or more.
    glint = (level == 2) & (face >= np.quantile(face, 1 - GLINT))
    same = np.zeros_like(glint)
    for shift in ((0, 1), (0, -1), (1, 0), (-1, 0)):
        same |= np.roll(glint, shift, (0, 1))
    level[glint & same] = 3
    colour = np.array(IRON, dtype=float)[level]
    rough = np.choose(level, [190, 175, 160, 140]).astype(float)

    for y, x in heads:
        flat = (y, x) in worn
        height[y : y + 2, x : x + 2] += FLAT if flat else BUMP
        for dy, dx, step in HEAD:
            step = 2 if flat and step == 3 else step
            colour[y + dy, x + dx] = IRON[step]
            rough[y + dy, x + dx] = 125 if step >= 2 else 190
    for (y, x), stain in zip(rusty, rng.permutation(len(STAINS))):
        for dy, dx, step in STAINS[stain]:
            colour[y + dy, x + dx] = RUST[step]
            rough[y + dy, x + dx] = 235
    return colour, height, rough.astype(np.uint8)
