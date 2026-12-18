"""Roof tiles in overlapping courses, for every pitched roof in the towns, painted near-neutral so one paint takes each
house's tint: terracotta (232, 150, 120), brown (176, 130, 104) or slate (150, 160, 178) (a
tint only darkens, so the paint is mid-bright and nearly grey). A roof slope faces the camera and shows the image as
painted, its top toward the ridge.

A course is 8 texels (0.8 stud, about a fifth of a character), so its rows read from the field camera as the concepts'
roofs do: a calm mid-tone face, a lit lip along each tile's lower edge, then a dark band where the lip overhangs the
course below. Tiles are 8 to 12 texels wide with a 1-texel dark gap; each course sits half a tile off the one above.
The greys follow the palette's rule, shadows cool and lights warm: the band, the joints and most faces are iron's blue
greys, the lit lips and the sunlit third of the tiles limestone's warm ones, so under any tint the light side warms and
the shade side cools. The light catches the lips unevenly: each lip's lit length is its own, its rounded shoulder on the
sunlit tiles carries a short glint (limestone's brightest step), and the band under each tile of the course above is
one texel deep or two, so the shadow reads as cast tile by tile. A few replaced tiles are a warmer, older grey, and
lichen grows in small clusters by the joints and under the lips.
"""
from __future__ import annotations

import numpy as np

from .common import RAMPS, blobs, ramp

TEXELS = 128
SEED = 114
BASE = "ClayRoofTiles"
TOP = False
ABOUT = "Near-neutral roof tiles in overlapping courses, 0.8 stud a course, tinted per house: every pitched roof."

COURSE = 8
# Each row's height in a course, top to bottom. The lip of the course above drops through rows 0 and 1 (they face
# down, so the normal map darkens them as the colour does), then the tile rises toward its own lip at row 7, which
# stays level with row 0 below it so the lit lip does not read as facing down.
PROFILE = np.array([0.62, 0.2, 0.3, 0.4, 0.5, 0.58, 0.66, 0.8])
IRON, LIME = RAMPS["iron"], RAMPS["limestone"]
# The roof's own ramp, dark to light by luma (Rec. 709): iron's greys for the shade side (42, 86, 110, 134) and
# limestone's for the lit side (157, 191, 226). Every step's saturation is 0.11 to 0.19 and the paint's mean colour is
# nearly grey; a tint supplies the hue. A terracotta tint keeps about 0.65 of a grey's luma, so these steps land where
# the old clay ramp's did (face 134 to about 87, lip 191 to 124), with the band's top row darker, for the dark line
# under each course.
STEPS = (IRON[0], IRON[2], IRON[3], IRON[4], LIME[3], LIME[4], LIME[5])
DARK, SHADE, BARREL, FACE, LIGHT_FACE, LIP, GLINT_STEP = range(7)
JOINT = SHADE  # a joint down the face, as deep as the band's second row
# Lichen: grass's olive, with one texel of its next step down on each cluster's lower right for volume. Under the
# terracotta tint it reads as the orange crust such roofs carry, under the slate as a grey-green one.
LICHEN = (RAMPS["grass"][4], RAMPS["grass"][3])
# Its clusters, (row, column, shaded) from the top left: irregular blobs of three or four texels (two over one, two
# over one shifted right, two over two shifted left, one over two), each with its shaded texel at the lower right.
TUFTS = (
    ((0, 0, 0), (0, 1, 0), (1, 0, 0), (1, 1, 1)),
    ((0, 0, 0), (0, 1, 0), (1, 1, 0), (1, 2, 1)),
    ((0, 1, 0), (0, 2, 0), (1, 0, 0), (1, 1, 0), (1, 2, 1)),
    ((0, 0, 0), (1, 0, 0), (1, 1, 0), (1, 2, 1)),
)
# A replaced tile: a warmer grey (limestone's middle step) beside the cool faces, a little darker, so under any tint it
# reads as another tile and not a hole; its top row, barrel and lip keep a mid tile's steps.
OLD_TILE = LIME[2]
REPLACED = 0.03  # share of tiles of the warmer grey (replaced ones)
LIGHTER = 0.34  # share of tiles a step lighter (sunlit), the only ones whose glints reach the brightest step
PATCHES = 0.5  # how far the broad patches tip a tile toward the lighter share
SHALLOW = 0.4  # share of tiles whose lip casts a 1-texel band on the course below, not 2
GLINT = 0.5  # a lighter lip's glint, as a share of its lit length (2 to 4 texels)
SHOULDER = 0.9  # a lip's bright shoulder, as a share of its lit length (2 to 6 texels; a texel less on the lower row)
REACH = (0.5, 0.8)  # a lip's lit length, as a share of its tile's width


def widths(rng, n: int, count: int, low: int, high: int) -> np.ndarray:
    """`count` tile widths between low and high (each with its gap) that add up to n."""
    w = rng.integers(low, high + 1, count)
    while w.sum() != n:
        i = rng.integers(count)
        if w.sum() > n and w[i] > low:
            w[i] -= 1
        elif w.sum() < n and w[i] < high:
            w[i] += 1
    return w


def jitter(rng, starts: np.ndarray, n: int, low: int = 8, high: int = 12) -> np.ndarray:
    """Moves a course's joints by a texel here and there, keeping every tile low to high wide, so the bond is not
    ruled straight."""
    starts = starts.copy()
    for i in range(len(starts)):
        step = rng.choice([-1, 0, 0, 0, 1])
        if step == 0:
            continue
        moved = starts.copy()
        moved[i] = (moved[i] + step) % n
        span = np.diff(np.append(np.sort(moved), np.sort(moved)[0] + n))
        if span.min() >= low and span.max() <= high:
            starts = moved
    return np.sort(starts)


def layout(rng, n: int):
    """Each texel's tile, its column inside the tile and its tile's width, and each tile's course, left column and
    width. The even courses share one partition, the odd courses joint at the middles of its tiles, so every course
    sits half a tile off its neighbours and the courses wrap (16 courses, an even count)."""
    # About a stud a tile, a little wider than its course is tall, as the concepts' tiles stand beside a character.
    base = widths(rng, n, 13, 9, 11)
    even = np.cumsum(np.append(0, base[:-1])) + int(rng.integers(0, n))
    odd = even + base // 2
    ids = np.zeros((n, n), dtype=int)
    col = np.zeros((n, n), dtype=int)
    width = np.zeros((n, n), dtype=int)
    tiles = []
    for c in range(n // COURSE):
        starts = jitter(rng, np.sort((even if c % 2 == 0 else odd) % n), n)
        rows = c * COURSE + np.arange(COURSE)
        for i, x0 in enumerate(starts):
            w = int((starts[(i + 1) % len(starts)] - x0) % n)
            cols = (x0 + np.arange(w)) % n
            ids[np.ix_(rows, cols)] = len(tiles)
            col[np.ix_(rows, cols)] = np.arange(w)[None, :]
            width[np.ix_(rows, cols)] = w
            tiles.append((c, int(x0), w))
    return ids, col, width, np.array(tiles)


def near(tiles: np.ndarray, a: int, b: int, n: int, reach: float, rows: int = 1) -> bool:
    """Whether tiles a and b lie within `rows` courses of each other (across the wrap) with their middles within
    `reach` texels."""
    courses = n // COURSE
    ca, xa, wa = tiles[a]
    cb, xb, wb = tiles[b]
    dc = abs(ca - cb)
    dx = abs((xa + wa / 2) - (xb + wb / 2))
    return min(dc, courses - dc) <= rows and min(dx, n - dx) < reach


def scatter(rng, tiles: np.ndarray, count: int, n: int, reach: float, rows: int = 1, avoid=()) -> list[int]:
    """`count` tiles, none near another of them (nor within a course and 3 tiles of `avoid`), so they never gather."""
    picked: list[int] = []
    for t in rng.permutation(len(tiles)):
        if len(picked) >= count:
            break
        clear = not any(near(tiles, t, o, n, 32) for o in avoid)
        if clear and not any(near(tiles, t, o, n, reach, rows) for o in picked):
            picked.append(int(t))
    return picked


def lichen(rng, tiles: np.ndarray, n: int, avoid: list[int]) -> list[tuple[int, str, int]]:
    """Three patches of lichen, each shared by two or three neighbouring tiles: a seed tile (by its right joint), the
    next one along its course and sometimes the tile below their joint (both just under the lip's shadow), where the
    run-off from the joint holds. The patches stand four courses or more apart, so the tile's repeat does not line them
    up in a band. Each tile comes with where its cluster sits on it and, for the tile below, the joint's column in it
    (0 for the others)."""
    courses = n // COURSE
    grown: list[tuple[int, str, int]] = []
    for seed in scatter(rng, tiles, 3, n, n, 3, avoid):
        c, x0, w = tiles[seed]
        joint = (x0 + w) % n
        grown.append((seed, "joint", 0))
        right = [t for t in range(len(tiles)) if tiles[t][0] == c and tiles[t][1] == joint]
        grown.extend((t, "under", 0) for t in right)
        if rng.random() < 0.5:
            below = [t for t in range(len(tiles)) if tiles[t][0] == (c + 1) % courses
                     and (joint - tiles[t][1]) % n < tiles[t][2] - 3]
            grown.extend((t, "under", int((joint - tiles[t][1]) % n)) for t in below[:1])
    return grown


def paint(rng, n):
    ids, u, w, tiles = layout(rng, n)
    count = len(tiles)
    r = np.broadcast_to((np.arange(n) % COURSE)[:, None], (n, n))
    gap = u == w - 1
    last = w - 2
    corner = (r == 7) & ((u == 0) | (u == last))
    barrel = (u == last) & (r >= 3) & (r <= 6)
    # Each tile's face is iron's lightest grey or, on the lighter third, limestone's next step up. The lighter ones
    # gather in two or three broad patches, 3 to 4 studs across, where the sun has bleached the tiles; a few tiles,
    # spread apart, are a warmer grey (replaced).
    cy, cx = np.nonzero((r == COURSE // 2) & (u == w // 2))
    patch = np.zeros(count)
    patch[ids[cy, cx]] = blobs(rng, n, 3)[cy, cx]
    # The lighter third by draw, the patches tipping it, so the share holds whatever the patches' mean.
    draw = rng.random(count) - PATCHES * patch
    lighter = draw <= np.quantile(draw, LIGHTER)
    replaced = scatter(rng, tiles, round(REPLACED * count), n, 32)
    old = np.zeros(count, dtype=bool)
    old[replaced] = True
    lighter[old] = False
    face = np.where(lighter, LIGHT_FACE, FACE)
    # Each course steps from dark to light, top to bottom, as an overlapping tile does: the band under the course
    # above (its lip's underside, then its shadow), the face rising out of it, and the tile's own lit lip. That sawtooth
    # is what tells a roof from a brick wall, whose courses are boxed alike on every side. The face carries the roof
    # in mid-tones, as the reference's surfaces do; only a lighter tile's top row sinks a step into the band's shadow.
    tone = face[ids]
    level = tone.copy()
    level[r == 0] = DARK
    level[r == 1] = SHADE
    level[(r == 2) & (tone == LIGHT_FACE)] = FACE
    # The band's second row is the shadow of the tile above, so it follows that tile: under a shallow one (its lip sits
    # closer, 4 in 10) only row 0 is dark, and the band's depth changes halfway along each tile below, under the joint
    # above. A replaced tile keeps its dark top row so its face stays framed.
    above = np.roll(ids, 2, axis=0)  # the tile of the course above whose lip overhangs row 1
    shallow = rng.random(count) < SHALLOW
    lifted = (r == 1) & shallow[above] & ~old[ids]
    level[lifted] = FACE
    # The lip, rows 6 and 7, catches the light on its left for a length of its own (0.5 to 0.8 of the tile), a step
    # over its face. Its shoulder, the first nine tenths of the lit length (2 to 6 texels), is limestone's bright step
    # on every tile, so a long lip fades a step at its end; the upper row, which faces the light, runs a texel further
    # than the lower, which rolls under, so the edge reads round. On a sunlit tile the first half of the upper row's lit
    # length (2 to 4 texels) glints at the brightest step.
    reach = rng.uniform(*REACH, count)[ids] * (w - 1)
    lip = (r >= 6) & (u < reach - (r == 7))
    shoulder = lip & (u < np.clip(np.round(SHOULDER * reach), 2, 6) - (r == 7))
    level[lip] = tone[lip] + 1
    level[shoulder] = LIP
    glint = lip & (r == 6) & (u < np.clip(np.round(GLINT * reach), 2, 4)) & (tone == LIGHT_FACE)
    level[glint] = GLINT_STEP
    # Each tile is a shallow barrel: its last face column turns from the light, below the face from row 3 to the lip.
    level[barrel] = np.where(tone[barrel] == LIGHT_FACE, FACE, BARREL)
    # The joints: deepest where the courses overlap (rows 0, 1, 6, 7), a step lighter down the face, so the courses
    # lead and the joints recede.
    level[gap] = np.where((r[gap] >= 2) & (r[gap] <= 5), JOINT, DARK)
    level[corner] = DARK
    colour = ramp(STEPS, level)
    # A replaced tile's face, rows 2 to 7 inside its joints and off its lip and barrel, is the warmer grey.
    warm = old[ids] & (r >= 2) & ~gap & ~corner & ~lip & ~barrel
    colour[warm] = OLD_TILE
    # Lichen: a small cluster where run-off holds, on the face's lower rows by the tile's right joint (clear of the
    # barrel), or just under the lip's shadow; the tile below a joint takes it under that joint.
    for t, where, under in lichen(rng, tiles, n, replaced):
        c, x0, tw = tiles[t]
        tuft = TUFTS[int(rng.integers(len(TUFTS)))]
        span = max(dx for _, dx, _ in tuft) + 1
        if where == "joint":
            y0, x = c * COURSE + 4, tw - 2 - span
        else:
            # Under the joint above when there is one (its run-off), else a little in from the tile's left.
            y0 = c * COURSE + 2
            x = int(np.clip(under - span // 2 if under else rng.integers(1, 3), 1, tw - 2 - span))
        for dy, dx, shaded in tuft:
            colour[(y0 + dy) % n, (x0 + x + dx) % n] = LICHEN[shaded]
    # Height: the course's profile, a slight dome across each tile, the gaps and the rounded corners low; where the
    # band is shallow its second row stands as high as the face below it.
    across = (u + 0.5) / np.maximum(w - 1, 1) * 2 - 1
    height = PROFILE[r] + 0.08 * (1 - across**2)
    height[lifted] = PROFILE[2]
    height[corner] = 0.3
    height[gap] = 0.1
    rough = np.where(gap | (r == 0), 255, np.where(r >= 6, 190, 205)).astype(np.uint8)
    return colour, height, rough
