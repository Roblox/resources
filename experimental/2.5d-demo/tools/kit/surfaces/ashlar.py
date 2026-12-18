"""Ashlar: dressed limestone blocks in courses, for the arena's walls and gate and the bell tower's base.

Squarer than brick, at the towns' size (blocks 1.2 to 2.4 studs wide and 0.8 to 1.2 tall in mixed
lengths; the reference's stones are 0.23 to 0.5 of a 3.7-stud character): twelve courses of 10, 11 or 12 texels (1 to 1.2
studs) in a shuffled order, so the tile's 128 rows hold whole courses with no period, and six or seven blocks a course
12 to 24 wide in a broken bond, 1-texel joints in limestone's darkest. A block's face is about twice as wide as it is
tall (8-texel courses draw faces 20 by 7, a brick's 2.7 to 1, and the wall reads as brick wallpaper). Each block is a
flat face of one tone framed by a lit top and left chamfer and a shaded bottom and right, with an inner shade a step
darker along its foot and up its right side, so it pillows under the kit's upper-left light. The faces sit on
limestone's middle steps, mid-bright, and never on step 5, whose near-white would catch the bloom on a sunlit wall.

The bond is broken both ways: a head joint's nearest joint in the next course lies to its left about as often as to its
right, and never more than three times running the same way, a course apart or two, so the joints neither climb the
wall in parallel staircases (the cafe-wall tilt that leans such a wall at 3.4 screen pixels a texel) nor line every
other course up into dashed lines leaning off the vertical; and no course repeats one a few courses away, so the bond
has no period shorter than the tile.
"""
from __future__ import annotations

import math

import numpy as np

from .common import RAMPS, ramp

TEXELS = 128
SEED = 121
BASE = "Sandstone"
TOP = False
ABOUT = "Dressed limestone ashlar in staggered 1 to 1.2-stud courses: the arena's walls and gate, the bell tower's base"

# Each course's height, its bed joint included (row 0 the bed joint, 1 the lit rim, the face, the last row the shaded
# rim), in an order shuffled for each tile; they sum to the tile.
HEIGHTS = (10,) * 6 + (11,) * 4 + (12,) * 2
SAME_RUN = 2  # most courses of one height in a row, so the order shows no band of short or tall courses
WIDTHS = (12, 24)  # a block's width, its left joint column included
BLOCKS = (6, 7)  # blocks a course, 21.3 or 18.3 texels on average; half the courses take each
STAGGER = (5, 3)  # nearest a joint may fall to one in the course above or below, and to one two courses away
STACK = 3  # most courses with a joint within a texel of any x, so no joint line runs up the wall
# What the bond's annealing weighs: (courses away, nearest a joint may fall, weight a texel short). Two courses apart
# the rule only stops a joint standing straight over another; three or more apart, up to half the tile's courses either
# way, a joint within a texel of another starts a dashed line or a repeat (twelve courses settle into a six-course cycle
# that meets half the joints without it).
RULES = ((1, STAGGER[0], 10), (-1, STAGGER[0], 10), (2, STAGGER[1], 4), (-2, STAGGER[1], 4)) + tuple(
    (side * dk, 2, 1) for dk in range(3, len(HEIGHTS) // 2 + 1) for side in (1, -1)
)
# Slants: (courses apart, least and most texels a step from a joint to the nearest joint that many courses down, steps
# the same way that start to cost, what each such run costs, most joints a run may hold). A course apart, steps of 3 to
# 10 the same way climb the wall as a staircase; two courses apart, steps of 1 to 5 the same way line every other
# course's joints up into a dashed line leaning off the vertical. Two steps the same way cost nothing: a bond that must
# turn at every course closes into a cycle of four courses that repeats up the wall.
SLANTS = ((1, 3, 10, 3, 6, 4), (2, 1, 5, 3, 6, 4))
# Courses apart, and the most of the joints that may meet a joint (within a texel) that many courses down: about 0.15
# by chance; a bond whose courses repeat a few apart is wallpaper.
PERIOD = (range(3, len(HEIGHTS) - 2), 0.35)
SPLIT = (0.4, 0.6)  # share of the joints whose nearest joint in the course below lies to the left
# What the annealing aims at instead, and what each joint stepping the busier way past it costs, so the wall stands
# upright: left alone, the bond drifts to step one way more than the other.
EVEN = 0.05
LEAN_COST = 3
ANNEAL = 300000  # the annealing's moves
TRIES = 8  # annealings at most, the first that breaks no rule kept
HEAT = (15.0, 0.01)  # its temperature at the start and the end, against a texel short of STAGGER[0] costing 20
SHIFTS = (-8, -7, -6, -5, -4, -3, -2, -1, 1, 2, 3, 4, 5, 6, 7, 8)  # how far a move shifts a joint or a course
# Limestone steps (0 darkest, 4 the lightest used): the joints, and the face tones a step either way of the middle.
JOINT = 0
FACES = (2, 3, 4)
FACE_SHARE = (0.12, 0.76, 0.12)
TONED_WIDTH = 16  # the narrowest block that may take a dark or light face: a narrower one reads as a speck
# The inner shade's share of the face. A light block's lit rim cannot rise past step 4, so its top and left merge with
# its face; a deeper inner shade keeps it domed rather than a pale unbevelled slab.
PILLOW = {FACES[1]: (0.15, 0.20), FACES[2]: (0.22, 0.26)}
CHIP_CORNERS = ("top right", "bottom left")  # one broken corner of each a tile
CHIP_APART = 40  # least texels between the two breaks, across the wrap
CHIP_ROWS = ((6, 8), (4, 6), (2, 3))  # each row's length from the corner inward: the break steps back three rows
TOOLED = 0.2  # share of the blocks with a tooling stroke, one at most a block
TOOL_ROWS = (3, 5)  # least rows below the course's top and above its bottom: clear of the lit rim and the inner shade
TOOL_LENGTH = (3, 5)
TOOL_APART = 16  # least texels between two strokes' middles, across the wrap


def heights_of(rng) -> list[int]:
    """The courses' heights from the top of the tile: HEIGHTS shuffled, no more than SAME_RUN of one height in a row,
    across the wrap too."""
    count = len(HEIGHTS)
    while True:
        order = rng.permutation(HEIGHTS).tolist()
        runs = [all(order[(k + j) % count] == order[k] for j in range(SAME_RUN + 1)) for k in range(count)]
        if not any(runs):
            return order


def start(rng, n: int, blocks: int) -> list[int]:
    """One course's joints before the bond is settled: `blocks` widths from WIDTHS that sum to the tile, from a random
    x."""
    while True:
        widths = rng.integers(WIDTHS[0], WIDTHS[1] + 1, blocks)
        widths = np.round(widths * n / widths.sum()).astype(int)
        widths[-1] += n - widths.sum()
        if widths.min() >= WIDTHS[0] and widths.max() <= WIDTHS[1]:
            x = int(rng.integers(n))
            return [(x + int(s)) % n for s in np.cumsum(np.concatenate([[0], widths[:-1]]))]


def offsets(xs, n: int) -> list[int]:
    """For every x across the tile, the signed offset to the nearest of the joints xs, across the wrap."""
    d = (np.asarray(xs)[None, :] - np.arange(n)[:, None]) % n
    d = np.where(d > n // 2, d - n, d)
    return d[np.arange(n), np.abs(d).argmin(1)].tolist()


def slanted(courses, tables, a: int, n: int, gap: int, least: int, most: int, steps: int) -> int:
    """Joints of course a that start `steps` steps the same way, gap courses each: the nearest joint gap courses down
    lies least to most texels away, and so on from each joint reached, always on the same side."""
    count = len(courses)
    found = 0
    for x0 in courses[a]:
        x, k, side = x0, a, 0
        for _ in range(steps):
            d = tables[(k + gap) % count][x]
            if not least <= abs(d) <= most or (side and (d > 0) != (side > 0)):
                break
            side, x, k = d, (x + d) % n, k + gap
        else:
            found += 1
    return found


def chains(courses: list[list[int]], n: int, gap: int, least: int, most: int) -> list[int]:
    """Each joint's run down one slant: how many joints, itself included, follow it down the wall gap courses at a time,
    each least to most texels the same way from the one before."""
    count = len(courses)
    tables = [offsets(xs, n) for xs in courses]
    lengths = []
    for k0, xs in enumerate(courses):
        for x0 in xs:
            k, x, length, side = k0, x0, 1, 0
            while length < count // gap:
                d = tables[(k + gap) % count][x]
                if not least <= abs(d) <= most or (side and (d > 0) != (side > 0)):
                    break
                side, x, k, length = d, (x + d) % n, (k + gap) % count, length + 1
            lengths.append(length)
    return lengths


def leftward(courses: list[list[int]], n: int) -> float:
    """The share of the joints whose nearest joint in the course below lies to the left."""
    count = len(courses)
    tables = [offsets(xs, n) for xs in courses]
    steps = [tables[(k + 1) % count][x] for k, xs in enumerate(courses) for x in xs]
    return sum(d < 0 for d in steps) / len(steps)


def faults(courses: list[list[int]], n: int) -> int:
    """How often a bond breaks its rules: joints nearer than STAGGER, x with a joint in more than STACK courses,
    runs down a slant longer than SLANTS allow, a lean (more of the joints stepping one way than SPLIT allows), and
    courses that repeat PERIOD apart."""
    count = len(courses)
    broken = 0
    for k, xs in enumerate(courses):
        for dk, least in ((1, STAGGER[0]), (2, STAGGER[1])):
            for x in xs:
                d = np.abs(np.array(courses[(k + dk) % count]) - x)
                broken += int((np.minimum(d, n - d) < least).sum())
    near = np.zeros(n, dtype=int)
    for xs in courses:
        for x in xs:
            near[[(x - 1) % n, x, (x + 1) % n]] += 1
    broken += int((near > STACK).sum())
    for gap, least, most, _, _, longest in SLANTS:
        broken += sum(length > longest for length in chains(courses, n, gap, least, most))
    tables = [offsets(xs, n) for xs in courses]
    for dk in PERIOD[0]:
        met = [abs(tables[(k + dk) % count][x]) <= 1 for k, xs in enumerate(courses) for x in xs]
        broken += int(sum(met) > PERIOD[1] * len(met))
    return broken + int(not SPLIT[0] <= leftward(courses, n) <= SPLIT[1])


def settle(rng, n: int, count: int) -> list[list[int]]:
    """One bond of `count` courses annealed from random ones, half of BLOCKS[0] blocks and half of BLOCKS[1] in a
    shuffled order: a move shifts a joint by up to 8 texels, keeping its blocks' widths in WIDTHS, or turns a whole
    course along the wall; each costs what it breaks of RULES and STACK, what SLANTS asks for each run of steps the same
    way through the moved course, and LEAN_COST for each joint that steps the busier way past an even split by more than
    EVEN."""
    sizes = rng.permutation([BLOCKS[k % 2] for k in range(count)]).tolist()
    courses = [start(rng, n, size) for size in sizes]
    tables = [offsets(xs, n) for xs in courses]
    near = [0] * n  # joints within a texel of each x

    def mark(xs, step: int) -> None:
        for x in xs:
            for c in (x - 1, x, x + 1):
                near[c % n] += step

    def staggered(k: int, xs) -> float:
        # Joints in a course lie WIDTHS[0] apart, more than twice any rule's reach, so only the nearest can break it.
        cost = 0.0
        for dk, least, weight in RULES:
            table = tables[(k + dk) % count]
            for x in xs:
                d = abs(table[x])
                if d < least:
                    cost += (least - d + 1) * weight
        return cost

    def stacked(columns) -> float:
        return sum(max(0, near[c] - STACK) * 3 for c in columns)

    def slant(k: int) -> float:
        return sum(
            cost * sum(slanted(courses, tables, (k - j * gap) % count, n, gap, least, most, steps) for j in range(steps + 1))
            for gap, least, most, steps, cost, _ in SLANTS
        )

    def lefts(a: int) -> int:
        """Joints of course a whose nearest joint in the course below lies to the left."""
        below = tables[(a + 1) % count]
        return sum(below[x] < 0 for x in courses[a])

    joints = sum(sizes)

    def lean(tally: int) -> float:
        return LEAN_COST * max(0.0, abs(tally - joints / 2) - EVEN * joints)

    for xs in courses:
        mark(xs, 1)
    tally = sum(lefts(a) for a in range(count))  # joints stepping left to the course below
    steps = ANNEAL
    ks = rng.integers(0, count, steps)
    picks = rng.random(steps)
    turns = rng.random(steps) < 0.1
    moves = rng.choice(SHIFTS, steps)
    luck = rng.random(steps)
    for t in range(steps):
        heat = HEAT[0] * (HEAT[1] / HEAT[0]) ** (t / steps)
        k = int(ks[t])
        xs = courses[k]
        if turns[t]:
            moved = [(x + int(moves[t])) % n for x in xs]
        else:
            i = int(picks[t] * len(xs))
            moved = list(xs)
            moved[i] = (xs[i] + int(moves[t])) % n
            left, right = (moved[i] - xs[i - 1]) % n, (xs[(i + 1) % len(xs)] - moved[i]) % n
            if not (WIDTHS[0] <= left <= WIDTHS[1] and WIDTHS[0] <= right <= WIDTHS[1]):
                continue
        gone, come = [x for x in xs if x not in moved], [x for x in moved if x not in xs]
        columns = {(x + d) % n for x in gone + come for d in (-1, 0, 1)}
        before = staggered(k, gone) + stacked(columns) + slant(k)
        was = lefts((k - 1) % count) + lefts(k)
        table = tables[k]
        mark(gone, -1)
        mark(come, 1)
        courses[k], tables[k] = moved, offsets(moved, n)
        now = tally - was + lefts((k - 1) % count) + lefts(k)
        delta = staggered(k, come) + stacked(columns) + slant(k) + lean(now) - lean(tally) - before
        if delta <= 0 or luck[t] < math.exp(-delta / heat):
            tally = now
        else:
            courses[k], tables[k] = xs, table
            mark(come, -1)
            mark(gone, 1)
    return [sorted(xs) for xs in courses]


def bond(rng, n: int, count: int) -> list[list[int]]:
    """Each course's block joints (the x of each block's left joint column), wrapping the tile: no joint within
    STAGGER[0] of one in the course above or below or within STAGGER[1] of one two courses away (the courses wrap too),
    no x with a joint in more than STACK courses, no run down a slant longer than SLANTS allow, no lean past SPLIT and no
    repeat PERIOD apart, so the bond is broken, no joint line runs through the tile to repeat every 12.8 studs, and the
    wall stands upright. The first settled bond that breaks none of it, else the one that breaks least."""
    best, worst = None, math.inf
    for _ in range(TRIES):
        courses = settle(rng, n, count)
        broken = faults(courses, n)
        if broken < worst:
            best, worst = courses, broken
        if broken == 0:
            break
    return best


def blocks_of(courses: list[list[int]], heights: list[int], n: int) -> list[tuple[int, int, int, int, int]]:
    """Each block as (course, left joint column, width, top row, height), the last of a course running across the wrap
    to the first."""
    tops = np.concatenate([[0], np.cumsum(heights)[:-1]]).tolist()
    return [
        (k, x, (xs[(i + 1) % len(xs)] - x) % n, tops[k], heights[k])
        for k, xs in enumerate(courses)
        for i, x in enumerate(xs)
    ]


def touching(a, b, n: int, count: int) -> bool:
    """Two blocks share a joint: side by side in a course, or overlapping across a bed joint."""
    (ka, xa, wa), (kb, xb, wb) = a[:3], b[:3]
    if ka == kb:
        return (xb - xa) % n == wa or (xa - xb) % n == wb
    if (ka - kb) % count in (1, count - 1):
        return (xb - xa) % n < wa or (xa - xb) % n < wb
    return False


def wrapped(dy: float, dx: float, n: int) -> float:
    """A distance across the wrap from its offsets in texels."""
    dy, dx = abs(dy) % n, abs(dx) % n
    return math.hypot(min(dy, n - dy), min(dx, n - dx))


def apart(a, b, n: int) -> float:
    """How far apart two blocks' middles lie, in texels across the wrap."""
    return wrapped(a[3] + a[4] / 2 - b[3] - b[4] / 2, a[1] + a[2] / 2 - b[1] - b[2] / 2, n)


def scatter(rng, blocks, n: int, count: int, wanted: list[int], allowed) -> list[list[int]]:
    """Picks wanted[j] blocks for each of a few groups from those `allowed`, no two picks touching, each group's picks
    as far apart as the count allows: the widest spacing at which one of a few random orders fills every group."""
    groups: list[list[int]] = [[] for _ in wanted]
    for spread in (34, 30, 26, 22, 18, 14, 0):
        for _ in range(8):
            groups = [[] for _ in wanted]
            for b in rng.permutation(len(blocks)).tolist():
                if not allowed(b) or any(touching(blocks[b], blocks[o], n, count) for group in groups for o in group):
                    continue
                for j in sorted(range(len(wanted)), key=lambda g: len(groups[g]) / wanted[g]):
                    if len(groups[j]) < wanted[j] and all(apart(blocks[b], blocks[o], n) >= spread for o in groups[j]):
                        groups[j].append(b)
                        break
            if all(len(group) == w for group, w in zip(groups, wanted)):
                return groups
    return groups


def chamfers(mask: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A block's lit and shaded rims: an L of lit texels where the stone meets a joint above or to its left, an L of
    shaded ones below or to its right. The top rim runs to the right corner and the bottom rim to the left one, so both
    Ls are whole."""
    pad = np.pad(mask, 1, constant_values=False)
    up, down = ~pad[:-2, 1:-1], ~pad[2:, 1:-1]
    left, right = ~pad[1:-1, :-2], ~pad[1:-1, 2:]
    lit = mask & up
    shaded = mask & down & ~lit
    lit |= mask & left & ~shaded
    shaded |= mask & right & ~lit
    return lit, shaded


def pillow(rng, h: int, w: int, share: tuple[float, float]) -> np.ndarray:
    """The face's second tone: a shade along the foot of the face and up its right side, inside the rims, `share` of
    the face, so the block reads domed, not flat. Along the foot it is 0 to 2 rows deep, its top edge stepping a texel
    up or down every 3 to 6 texels at random, so no two blocks slope alike. It meets the shaded rim, which is the same
    step, so the block's bottom right darkens in a ragged band as the reference's castle blocks do."""
    top, bottom, left, right = 2, h - 2, 2, w - 2  # the face, inside the rims
    area = (bottom - top + 1) * (right - left + 1)
    best, miss = None, math.inf
    for _ in range(60):
        mask = np.zeros((h, w), dtype=bool)
        # The right side's shade is one or two whole columns: a stepped top to it would slant every block's end.
        side = 2 if right - left >= 16 and rng.random() < 0.4 else 1
        mask[top : bottom + 1, right - side + 1 : right + 1] = True
        level, c, end = int(rng.integers(0, 2)), left, right - side
        while c <= end:
            run = int(rng.integers(3, 7))
            if level:
                mask[bottom - level + 1 : bottom + 1, c : min(c + run, end + 1)] = True
            c += run
            level = 1 if level != 1 else int(rng.choice([0, 2]))
        cover = mask.sum() / area
        off = max(0.0, share[0] - cover, cover - share[1])
        if off < miss:
            best, miss = mask, off
        if off == 0:
            break
    return best


def chip(rng, h: int, w: int, corner: str) -> np.ndarray:
    """A broken corner, top right or bottom left: three rows from the corner's row inward, each shorter than the one
    before (CHIP_ROWS: 6 to 8, then 4 to 6, then 2 or 3 long), so the break steps back irregularly rather than drawing a
    45-degree bevel, and reads at game scale as a lost corner, not a speck."""
    first = int(rng.integers(CHIP_ROWS[0][0], CHIP_ROWS[0][1] + 1))
    second = int(rng.integers(CHIP_ROWS[1][0], min(CHIP_ROWS[1][1], first - 1) + 1))
    third = int(rng.integers(CHIP_ROWS[2][0], CHIP_ROWS[2][1] + 1))
    mask = np.zeros((h, w), dtype=bool)
    for d, length in enumerate((first, second, third)):
        if corner == "top right":
            mask[1 + d, w - length :] = True  # row 0 and column 0 are the joints
        else:
            mask[h - 1 - d, 1 : 1 + length] = True
    return mask


def chips_of(rng, blocks, eligible: list[int], n: int, count: int) -> dict[int, str]:
    """The two chipped blocks, one losing its top right corner and one its bottom left, in courses at least 3 apart and
    the breaks at least 12 texels apart across the wall and CHIP_APART in all, so they neither line up nor pair into one
    tell at each repeat. The first random pick that keeps all three, else the one that keeps them best."""

    def point(b: int, corner: str) -> tuple[int, int]:
        _, x0, w, y0, h = blocks[b]
        return (y0 + 1, x0 + w - 1) if corner == "top right" else (y0 + h - 1, x0 + 1)

    best, score = None, -math.inf
    for _ in range(2000):
        picked = [eligible[i] for i in rng.choice(len(eligible), 2, replace=False)]
        (ya, xa), (yb, xb) = (point(b, c) for b, c in zip(picked, CHIP_CORNERS))
        rows = abs(blocks[picked[0]][0] - blocks[picked[1]][0])
        rows = min(rows, count - rows)
        across = min(abs(xa - xb) % n, n - abs(xa - xb) % n)
        spread = wrapped(ya - yb, xa - xb, n)
        mark = min(rows, 3) / 3 + min(across, 12) / 12 + min(spread, CHIP_APART) / CHIP_APART
        if mark > score:
            best, score = dict(zip(picked, CHIP_CORNERS)), mark
        if mark >= 3:
            break
    return best


def stroke(rng, inner: np.ndarray, shade: np.ndarray, h: int, w: int) -> tuple[int, int, int] | None:
    """A tooling stroke for one block: (row, column, length) on a face row at random from TOOL_ROWS[0] below the
    course's top to TOOL_ROWS[1] above its bottom, TOOL_LENGTH long, its span and every texel around it clear of the
    inner shade and of the block's ends, so it reads as a chisel line on the flat face, not a bump on the shade, and
    strokes in neighbouring courses fall on different rows of the wall. None where no row has room."""
    length = int(rng.integers(TOOL_LENGTH[0], TOOL_LENGTH[1] + 1))
    for row in rng.permutation(np.arange(TOOL_ROWS[0], h - TOOL_ROWS[1] + 1)).tolist():
        spots = [
            c
            for c in range(3, w - 4 - length + 1)
            if inner[row, c : c + length].all() and not shade[row - 1 : row + 2, c - 1 : c + length + 1].any()
        ]
        if spots:
            return row, int(rng.choice(spots)), length
    return None


def paint(rng, n):
    """Shuffles the courses' heights, settles the bond, picks each block's tone and chip, then paints each block as a
    patch written across the wrap, with a height (joints 0, rims 0.7, faces 1) and a roughness to match, and gives a
    fifth of the faces a tooling stroke each, spaced apart."""
    heights = heights_of(rng)
    count = len(heights)
    blocks = blocks_of(bond(rng, n, count), heights, n)
    face = [FACES[1]] * len(blocks)
    off = round(FACE_SHARE[0] * len(blocks))
    dark, light = scatter(rng, blocks, n, count, [off, off], lambda b: blocks[b][2] >= TONED_WIDTH)
    for b in dark:
        face[b] = FACES[0]
    for b in light:
        face[b] = FACES[2]
    toned = set(dark) | set(light)
    corners = chips_of(rng, blocks, [b for b in range(len(blocks)) if b not in toned and blocks[b][2] >= 16], n, count)
    tools = round(TOOLED * len(blocks))
    strokes: list[tuple[float, float]] = []  # each stroke's middle, (y, x) in the tile

    level = np.full((n, n), float(JOINT))
    height = np.zeros((n, n))
    rough = np.full((n, n), 250, dtype=np.uint8)
    # Blocks in a random order, so the strokes, placed first come first, scatter over the tile.
    for index in rng.permutation(len(blocks)).tolist():
        k, x0, w, y0, h = blocks[index]
        tone = face[index]
        ys, xs = (np.arange(h) + y0) % n, (np.arange(w) + x0) % n
        stone = np.ones((h, w), dtype=bool)
        stone[0, :] = False
        stone[:, 0] = False
        broken = chip(rng, h, w, corners[index]) if index in corners else np.zeros((h, w), dtype=bool)
        stone &= ~broken
        lit, shaded = chamfers(stone)
        inner = stone & ~lit & ~shaded
        patch = np.full((h, w), float(JOINT))
        patch[inner] = tone
        # A lit rim a step up, but never past step 4, so a light block's top and left merge with its face and only its
        # joints, its shaded rim and its deeper inner shade frame it.
        patch[lit] = min(tone + 1, FACES[2])
        patch[shaded] = tone - 1
        bump = np.where(stone, 1.0, 0.0)
        bump[lit | shaded] = 0.7
        grit = np.where(stone, 200, 250).astype(np.uint8)
        grit[lit | shaded] = 190
        shade = np.zeros((h, w), dtype=bool)
        if tone > FACES[0]:
            # A dark block keeps one flat tone: its inner shade would be step 1, which reads as a hole.
            shade = pillow(rng, h, w, PILLOW[tone]) & inner
            patch[shade] = tone - 1
            bump[shade] = 0.88
            grit[shade] = 208
        if len(strokes) < tools and tone > FACES[0] and index not in corners:
            spot = stroke(rng, inner, shade, h, w)
            if spot is not None:
                row, c, length = spot
                middle = (y0 + row, x0 + c + length / 2)
                if all(wrapped(middle[0] - y, middle[1] - x, n) >= TOOL_APART for y, x in strokes):
                    strokes.append(middle)
                    patch[row, c : c + length] = tone - 1
                    bump[row, c : c + length] = 0.9
                    grit[row, c : c + length] = 214
        if broken.any():
            # The break bares the joint's dark behind the corner. The stone it leaves facing up or left (its treads)
            # catches the light at step 4; the stone over it or to its left (its risers) holds a 1-texel shadow at
            # step 1.
            pad = np.pad(broken, 1, constant_values=False)
            treads = stone & (pad[:-2, 1:-1] | pad[1:-1, :-2])
            risers = stone & (pad[2:, 1:-1] | pad[1:-1, 2:]) & ~treads
            patch[treads] = FACES[2]
            patch[risers] = 1
            bump[broken] = 0.3
            bump[risers] = 0.6
            grit[broken] = 245
        level[np.ix_(ys, xs)] = patch
        height[np.ix_(ys, xs)] = bump
        rough[np.ix_(ys, xs)] = grit
    return ramp(RAMPS["limestone"], level), height, rough
