"""Cobble: the town street (Kit_cobble). Rounded cobbles in loose rows along the walk, each a calm mid-tone face with a
short lit rim, a texel thick, on its upper-left corner and a shaded lower right two texels deep at its near edge, in
dark joints that open into darker pockets where the rounded corners meet. It replaces the earlier 64-texel cobble.

Sizes in studs first. A cobble is 0.7 to 1.0 stud across and, as a ground motif is drawn, about 1.8 times as
long along image Y (world depth): 7 to 10 texels across (8.1 on average) and 11 to 18 deep (15.3; deep over across,
median 1.88), about 24 to 34 by 10 to 17 pixels on screen at the field camera (a texel across shows 3.4 pixels, one
deep 0.93). The rows run along X, as the street does: 8 a tile, each a slot 15 to 17 texels deep holding 14 cobbles
with a texel of head joint to the right of each. Each cobble's top sits up to 2 rows above or below its row's line and
its foot stops 0 to 2 short of the next, and where two cobbles meet the lower gives way to a texel of joint, so the
rows run loose and nest. The bond is settled by annealing: every head joint stands at least STAGGER texels from those
in the rows either side, no four joints step down the same way (a rake), a joint's nearest neighbour below lies left
as often as right, and few joints stack exactly on one two rows down. It stays a loose running bond, as setts are
laid: most head joints sit within a texel of one two rows down.

The tile is 128 texels over 12.8 studs (x8), so the street's motif repeats every 435 pixels, not the old tile's 175.
Its highlights are under half the old tile's: a lit rim about four texels long and
a texel thick on each cobble's upper-left corner (none on a pale one), and no lit cap. Its shade is a texel on the lower
right and a second texel over the middle of the near edge, so a cobble shows its rounded near side on screen (one texel
deep shows 0.93 pixels, two about 2, as the darker foot of each of the reference's setts does). The height is a groove: every
cobble texel flush and the joints a step below, the pockets lower; so the normal map lights the edge of each cobble
that faces the light, shades the edge that faces away, and leaves each joint as flat as a face (a joint's normal comes
from the two cobble texels either side of it, now level), so no joint faces the light more than the faces do.

Four cobbles in five are limestone's mid step, so the street reads as one hue family, as the reference's setts do, with its
variation in each cobble's shade and at the joints; the rest are a step lighter (pale, one in twenty) or a step darker
(dusk, one in seven), each kept apart from its own kind on screen so no cluster marks the repeat. Only the pale face is
lighter than the mid one, and no face is cool: the cool greys are the joints (lights warm, shadows cool), between rows
iron's second step, the head joints (3.4 pixels wide on screen to a row joint's 1 to 2) a step lighter, and the pockets
iron's darkest: 6 colours. The joints alone keep a quarter of the street's pixels cool-hued on screen (T20).
"""
from __future__ import annotations

import numpy as np

from .common import RAMPS

TEXELS = 128
SEED = 211
BASE = "Slate"
TOP = True
ABOUT = "Rounded cobbles in loose rows with dark joints, for the town streets."

ROWS = (15, 17)  # a row's slot depth (texels), 8 rows a tile
ACROSS = (7, 10)  # a cobble's width (texels); its slot is a texel wider for the joint
A_ROW = 14  # cobbles a row: 8.1 texels across on average
STAGGER = 3  # nearest a head joint may stand to one in the row above or below (texels)
STACK = 4  # the bond's cost of a joint in line with one two rows below
SETTLE, TRIES = 4000, 3  # nudges a try while settling the bond, and the most tries
ROUND = (3.0, 4.0)  # a cobble's superellipse exponent: lower is rounder (2 an ellipse, which the pixels point)
LUMP = 0.06  # how far a cobble's outline strays from its superellipse
# Where a cobble's top sits below its row's line (-1: a row above it, into the row above's joint or its cobbles' rounded
# corners), and how many rows its foot stops short of the next row's line, with their odds; where two cobbles meet, the
# one laid first keeps the texels and a texel of joint is cut between them. So the rows run loose, as a street's do.
TOP_GAP = ((-2, -1, 0, 1, 2), (0.15, 0.25, 0.35, 0.17, 0.08))
FOOT_GAP = ((0, 1, 2), (0.35, 0.45, 0.2))

# The colours, by index: iron 0 to 2, limestone 1 to 3.
LIME = RAMPS["limestone"]
IRON = RAMPS["iron"]
COLOURS = [IRON[0], IRON[1], IRON[2], LIME[1], LIME[2], LIME[3]]
POCKET, JOINT, HEAD = 0, 1, 2
# Each kind of cobble: its share, its face, its lit rim (None: none), its shade and the nearest any of its own kind may
# stand on screen (pixels; a texel shows 3.4 across and 0.93 deep), so the accents spread evenly and no cluster marks
# the tile's repeat every 435 pixels. Faces keep near limestone's mid step, so the street reads as one calm tone from
# the camera; a pale cobble is already light and takes no lit rim. The accents are a fifth of the cobbles. A cool kind
# (iron 3, one in twelve) reads as blue confetti at game scale even below the mid face, so the cool is left to the
# joints.
KINDS = (
    ("mid", None, 4, 5, 3, 0),  # limestone 2, lit 3, shaded 1: the rest
    ("pale", 0.05, 5, None, 4, 80),  # limestone 3, shaded 2
    ("dusk", 0.15, 3, 4, 2, 45),  # limestone 1, lit 2, shaded iron 2
)
SCREEN = np.array([0.93, 3.4])  # screen pixels a texel, down and across
# Heights: every cobble texel, the joints and the pockets. A groove and no bevel: the cobble texels next to a joint take
# its slope (lit on the upper left, shaded on the lower right) and the joint takes none.
FACE, JOINT_LEVEL, POCKET_LEVEL = 1.0, 0.9, 0.85
# The lit rim's arc on a cobble's outline, by angle about its middle in its own proportions (degrees, image axes: -90
# straight up, -180 left, -135 the upper-left corner): about four texels (three to six). A wider (-157, -125) draws
# five, and with the dusk cobbles' rims brings the street's highlight to 0.496 of the old tile's; this arc leaves 0.42.
ARC = (-152, -125)
SHADE_ARC = (15, 110)  # the shaded rim's arc (0 right, 90 down: the near edge)
NEAR_ARC = (55, 125)  # the middle of the near edge, where the shade is a second texel deep


def partition(rng, total: int, count: int, low: int, high: int) -> list[int]:
    """`count` whole numbers in [low, high] that sum to `total`, in random order."""
    parts = list(rng.integers(low, high + 1, count))
    while sum(parts) != total:
        i = int(rng.integers(count))
        step = 1 if sum(parts) < total else -1
        if low <= parts[i] + step <= high:
            parts[i] += step
    return parts


def row_joints(rng, n: int) -> tuple[int, list[int]]:
    """One row's cobbles: the x of its first slot and each slot's width (a cobble and its head joint)."""
    return int(rng.integers(n)), partition(rng, n, A_ROW, ACROSS[0] + 1, ACROSS[1] + 1)


def heads(start: int, widths: list[int], n: int) -> np.ndarray:
    """The x of each head joint in a row (the column right of each cobble)."""
    return (start + np.cumsum(widths) - 1) % n


def nearest(a: np.ndarray, b: np.ndarray, n: int) -> tuple[np.ndarray, np.ndarray]:
    """For each x in a, the nearest x in b (its index) and the signed, wrapped offset to it."""
    d = (b[None, :] - a[:, None] + n // 2) % n - n // 2
    j = np.abs(d).argmin(axis=1)
    return j, d[np.arange(len(a)), j]


def bond_cost(rows: list, n: int) -> float:
    """How far a layout's head joints are from a good bond: 30 for each joint nearer than STAGGER to one in the row
    below; 20 for each rake of three steps (a joint whose nearest neighbour below lies 3 to 10 texels off, that one's
    the same way, and that one's again: four joints on a slant); STACK for each joint within a texel of one two rows
    below (a running bond, every other joint in line down the street); and twice the difference between the joints
    whose nearest neighbour below lies left and those whose lies right."""
    joints = [heads(start, widths, n) for start, widths in rows]
    count, cost, sides = len(joints), 0.0, 0
    for k in range(count):
        a, b, c, e = (joints[(k + i) % count] for i in range(4))
        j1, d1 = nearest(a, b, n)
        j2, d2 = nearest(b, c, n)
        _, d3 = nearest(c, e, n)
        d2, d3 = d2[j1], d3[j2[j1]]
        rake = [(np.abs(d) >= 3) & (np.abs(d) <= 10) for d in (d1, d2, d3)]
        slant = rake[0] & rake[1] & rake[2] & (np.sign(d1) == np.sign(d2)) & (np.sign(d2) == np.sign(d3))
        _, two = nearest(a, c, n)
        cost += 30 * np.sum(np.abs(d1) < STAGGER) + 20 * np.sum(slant) + STACK * np.sum(two == 0)
        sides += np.sum(d1 > 0) - np.sum(d1 < 0)
    return cost + 2 * abs(sides)


def nudge(rng, row: tuple[int, list[int]], n: int) -> tuple[int, list[int]]:
    """A row a little changed: drawn afresh (one time in five), shifted a texel or two, or one joint moved a texel."""
    start, widths = row
    pick = rng.random()
    if pick < 0.2:
        return row_joints(rng, n)
    if pick < 0.5:
        return (start + int(rng.choice([-2, -1, 1, 2]))) % n, widths
    widths = list(widths)
    i = int(rng.integers(len(widths)))
    j = (i + 1) % len(widths)
    step = int(rng.choice([-1, 1]))
    if ACROSS[0] + 1 <= widths[i] + step <= ACROSS[1] + 1 and ACROSS[0] + 1 <= widths[j] - step <= ACROSS[1] + 1:
        widths[i] += step
        widths[j] -= step
    return start, widths


def layout_rows(rng, n: int, rows: int) -> list[tuple[int, list[int]]]:
    """Each row's slots, settled so no head joint runs on down the tile and the rows do not rake (bond_cost): drawn at
    random, then annealed a nudge at a time (SETTLE steps, the temperature falling from 40 to 0.3), afresh until the
    bond costs at most 10 (no fault, the sides within five joints of even), keeping the best of at most TRIES."""
    best, best_cost = None, np.inf
    for _ in range(TRIES):
        chosen = [row_joints(rng, n) for _ in range(rows)]
        cost = bond_cost(chosen, n)
        for step in range(SETTLE):
            heat = 40 * (0.3 / 40) ** (step / SETTLE)
            r = int(rng.integers(rows))
            trial = chosen[:r] + [nudge(rng, chosen[r], n)] + chosen[r + 1 :]
            trial_cost = bond_cost(trial, n)
            if trial_cost <= cost or rng.random() < np.exp((cost - trial_cost) / heat):
                chosen, cost = trial, trial_cost
                if cost < best_cost:
                    best, best_cost = chosen, cost
        if best_cost <= 10:
            break
    return best


def stone(rng, w: int, d: int) -> np.ndarray:
    """A cobble's mask in its w x d box: a superellipse with a slightly lumpy outline."""
    y, x = np.mgrid[0:d, 0:w] + 0.5
    u, v = (x - w / 2) / (w / 2), (y - d / 2) / (d / 2)
    p = rng.uniform(*ROUND)
    angle = np.arctan2(v, u)
    reach = 1 + LUMP * (np.cos(angle - rng.uniform(0, 2 * np.pi)) + np.cos(2 * angle - rng.uniform(0, 2 * np.pi))) / 2
    return np.abs(u) ** p + np.abs(v) ** p <= reach**p


def kinds(rng, middle: np.ndarray, n: int) -> np.ndarray:
    """Each cobble's kind: KINDS' accents in turn, each at its share, placed in random order where none of its own kind
    stands nearer than its `apart` on screen; the mid kind takes the rest."""
    count = len(middle)
    kind = np.zeros(count, dtype=int)
    for k, (_, share, _, _, _, apart) in enumerate(KINDS):
        if share is None:
            continue
        placed = []
        for i in rng.permutation(count):
            if len(placed) >= round(share * count):
                break
            if kind[i] != 0:
                continue
            d = np.abs(middle[placed] - middle[i]) % n if placed else np.zeros((0, 2))
            d = np.minimum(d, n - d) * SCREEN
            if np.all(np.hypot(d[:, 0], d[:, 1]) >= apart):
                kind[i] = k
                placed.append(i)
    return kind


def shifted(mask: np.ndarray, dy: int, dx: int) -> np.ndarray:
    """The mask moved by (dy, dx), wrapping: True where the texel (y - dy, x - dx) is."""
    return np.roll(mask, (dy, dx), axis=(0, 1))


def layout(rng, n: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The cobbles: each texel's cobble (-1 in the joints), and each cobble's middle (y, x) and half size (down,
    across), in texels."""
    rows = partition(rng, n, 8, *ROWS)
    tops = np.concatenate([[0], np.cumsum(rows)[:-1]]) + int(rng.integers(n))
    ids = np.full((n, n), -1)
    count = 0
    middle, size = [], []
    for top, depth, (start, widths) in zip(tops, rows, layout_rows(rng, n, len(rows))):
        x = start
        for slot in widths:
            above = int(rng.choice(TOP_GAP[0], p=TOP_GAP[1]))
            below = int(rng.choice(FOOT_GAP[0], p=FOOT_GAP[1]))
            w, d = slot - 1, depth - above - below
            mask = stone(rng, w, d)
            ys = (np.arange(d) + top + above) % n
            xs = (np.arange(w) + x) % n
            region = ids[np.ix_(ys, xs)]
            ids[np.ix_(ys, xs)] = np.where(mask & (region < 0), count, region)
            middle.append(((top + above + d / 2) % n, (x + w / 2) % n))
            size.append((d / 2, w / 2))
            count += 1
            x += slot
    # A texel of joint between any two cobbles that touch, side by side or at a corner.
    for dy, dx in ((1, 0), (0, 1), (1, 1), (1, -1)):
        other = np.roll(ids, (-dy, -dx), axis=(0, 1))
        ids = np.where((ids >= 0) & (other >= 0) & (other != ids), -1, ids)
    return ids, np.array(middle), np.array(size)


def paint(rng, n):
    ids, middle, size = layout(rng, n)
    kind = kinds(rng, middle, n)
    face = np.array([k[2] for k in KINDS])[kind]
    lit = np.array([-1 if k[3] is None else k[3] for k in KINDS])[kind]
    shade = np.array([k[4] for k in KINDS])[kind]

    inside = ids >= 0
    joint = ~inside
    # The outline: cobble texels with a joint texel among their eight neighbours (so a rim is 4-connected). Each
    # outline texel's angle about its cobble's middle, in the cobble's own proportions, picks its rim: lit on a short
    # arc of the upper left, shaded on the lower right and the near edge, which faces the camera.
    ring = inside & ~np.logical_and.reduce([shifted(inside, dy, dx) for dy in (-1, 0, 1) for dx in (-1, 0, 1)])
    yx = np.argwhere(ring)
    owner = ids[ring]
    v = (yx[:, 0] + 0.5 - middle[owner, 0] + n / 2) % n - n / 2
    u = (yx[:, 1] + 0.5 - middle[owner, 1] + n / 2) % n - n / 2
    angle = np.degrees(np.arctan2(v / size[owner, 0], u / size[owner, 1]))
    lit_rim = np.zeros((n, n), dtype=bool)
    shade_rim = np.zeros((n, n), dtype=bool)
    lit_rim[ring] = (angle >= ARC[0]) & (angle <= ARC[1]) & (lit[owner] >= 0)
    shade_rim[ring] = (angle >= SHADE_ARC[0]) & (angle <= SHADE_ARC[1])
    # The second texel of shade: the cobble texel over its near edge's middle, where the rounded side faces the camera.
    near = np.zeros((n, n), dtype=bool)
    near[ring] = (angle >= NEAR_ARC[0]) & (angle <= NEAR_ARC[1])
    deep = shifted(near, -1, 0) & inside & ~ring & (np.roll(ids, -1, 0) == ids)

    safe = np.maximum(ids, 0)
    colour = np.where(lit_rim, lit[safe], np.where(shade_rim | deep, shade[safe], face[safe]))
    # The joints: between rows iron's second step; a head joint (a cobble left and right of it) a step lighter, as it
    # shows 3.4 pixels wide on screen to a row joint's 0.9 to 1.9; and the pockets, a joint texel with no cobble left,
    # right, above or below, iron's darkest.
    near_stone = shifted(inside, 1, 0) | shifted(inside, -1, 0) | shifted(inside, 0, 1) | shifted(inside, 0, -1)
    pocket = joint & ~near_stone
    head = joint & shifted(inside, 0, 1) & shifted(inside, 0, -1)
    colour = np.where(joint, np.where(pocket, POCKET, np.where(head, HEAD, JOINT)), colour)

    # Height: a groove, the cobbles flush, the joints a step below and the pockets lower (FACE ... POCKET_LEVEL).
    height = np.where(inside, FACE, np.where(pocket, POCKET_LEVEL, JOINT_LEVEL))
    rough = np.where(joint, 250, 200).astype(np.uint8)
    return np.array(COLOURS, dtype=float)[colour], height, rough
