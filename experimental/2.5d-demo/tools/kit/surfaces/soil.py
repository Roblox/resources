"""Tilled soil for the farm's crop plots, under the wheat and cabbage rows.

Sized for the field camera, which shows a texel 3.4 pixels across and 0.93 deep: every motif is drawn about twice as
tall in texels as it is wide, so it reads round on screen and not as a dash. Twelve furrows run across the screen
(along image X), 10 or 11 texels each along image Y. A furrow is drawn in whole rows from its trough line: the trough
in earth's darkest, 1 to 3 rows deep; the crest, which faces the far side and the light, 3 to 5 rows deep; then the
slope that faces the camera, in shade, in earth's mid tone. Along X each crest breaks into mounds 5 to 9 texels long
(17 to 30 pixels on screen) parted by notches, each with a highlight 2 or 3 texels wide and 3 rows deep at its left
third and a lump that domes down at its middle; about half the mounds also rise 1 or 2 rows into the trough behind
them, and crumbs of the slope's tone fall across the trough every 10 to 20 texels, so no row holds a dark run longer
than 18 texels (61 pixels). Upright crumbs and pits, 1 or 2 texels wide and 2 or 3 deep, make the slope granular,
denser under the crest. Clods 2 to 4 texels wide and 4 to 7 deep, earth pebbles and two half-buried grey stones sit on
the slopes, each lit at its upper left with a cast shadow two rows deep at its lower right. Six colours. Painted as the
field camera sees the ground (image top far, light from the upper left); paint_surfaces turns it 180 degrees.
"""
from __future__ import annotations

import numpy as np

from .common import RAMPS

TEXELS = 128
SEED = 149
BASE = "Mud"
TOP = True
ABOUT = "Tilled soil: furrows of crumbly lumps across the screen, clods, pebbles and two stones; the farm's crop plots."
# The normal map's tilt per unit of height step. With the height's 0.6 amplitude it shades the crests and mounds about
# as strongly as the colour already does, so the game does not double the stripes.
STRENGTH = 1.5
AMPLITUDE = 0.6

EARTH = RAMPS["earth"]  # 4b2d22, 64402d, 7d5439, 926b47, a6835b, b79d74
STONE = RAMPS["limestone"]  # 493c38, 695a52, 8a796e, ab9a8c, cbbdad, ece1d1
# The colours by index: earth's five darker steps (trough, pits and cast shadows; the shaded slope that carries the
# tile; the crest, crumbs and clod bodies; the highlights and pebbles; a figure's lit corner), then a stone's body. A
# stone's light is earth's lit corner, so the two grey stones spend one colour, not two. Six.
COLOURS = np.array([EARTH[0], EARTH[1], EARTH[2], EARTH[3], EARTH[4], STONE[1]], dtype=float)
TROUGH, SLOPE, CREST, BRIGHT, HIGH, STONE_BODY = range(len(COLOURS))

# Furrow widths along image Y: 8 x 11 + 4 x 10 = 128, in a shuffled order.
WIDTHS = (11,) * 8 + (10,) * 4
# A mound along X: 5 to 9 texels, then a notch of 1 or 2 (open to the slope at OPEN_NOTCH odds). Its crest's first
# row is the trough's depth there (1 to 3, mostly 2); about half the mounds rise into the trough by 1 or 2 rows over
# their middle (LIFTS, with their odds). The crest is 3 rows deep at the mound's ends and 3 to 5 at its middle (DEEPER:
# the extra rows at the middle).
MOUND = (5, 9)
OPEN_NOTCH = 0.5
DEPTHS, DEPTH_ODDS = (1, 2, 3), (0.2, 0.65, 0.15)
LIFTS, LIFT_ODDS = (0, 1, 2), (0.5, 0.25, 0.25)
CREST_ROWS = 3
DEEPER = (0.3, 1.0)
# The longest run of trough a row may hold, in texels (61 pixels on screen), and the step between the crumbs that
# fall across each trough.
MAX_RUN = 18
TROUGH_CRUMBS = (10, 21)
# The slope's texture: upright crumbs in the crest's tone, each with a shade at its lower right, on about 6 percent of
# the slope, and pits in the trough's tone on about 3 percent, denser near the crest.
CRUMB_SHARE = 0.06
PIT_SHARE = 0.03
# The height: the crest's ridge and each mound's lump on top of it, highest left of its middle (at PEAK of its length)
# so the normal map lights the lump's left end and shades its long right side; the slope falls from SLOPE_TOP.
RIDGE = 0.25
SLOPE_TOP = 0.2
LUMP = 0.6
PEAK = 0.38


def furrow_lines(rng, n: int) -> np.ndarray:
    """Each furrow's first row (its trough) by column, (furrows, n), increasing with the furrow: the shuffled widths
    from a random start, each line stepping a row up or down where its own slow wave crosses a threshold."""
    widths = rng.permutation(np.array(WIDTHS))
    count = len(widths)
    starts = np.concatenate([[0], np.cumsum(widths)[:-1]]) + int(rng.integers(0, n))
    x = np.arange(n) / n
    lines = np.zeros((count, n), dtype=int)
    for k in range(count):
        wave = 0.6 * np.sin(2 * np.pi * rng.integers(1, 4) * x + rng.uniform(0, 2 * np.pi))
        wave += 0.4 * np.sin(2 * np.pi * rng.integers(4, 8) * x + rng.uniform(0, 2 * np.pi))
        lines[k] = starts[k] + np.round(0.7 * wave).astype(int)
    return lines


def across(lines: np.ndarray, n: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """For each texel, its furrow, its row counted from that furrow's trough line, and the furrow's width there."""
    count = lines.shape[0]
    furrow = np.zeros((n, n), dtype=int)
    row = np.zeros((n, n), dtype=int)
    width = np.zeros((n, n), dtype=int)
    for x in range(n):
        for k in range(count):
            top = lines[k, x]
            bottom = lines[k + 1, x] if k < count - 1 else lines[0, x] + n
            rows = np.arange(top, bottom)
            furrow[rows % n, x] = k
            row[rows % n, x] = rows - top
            width[rows % n, x] = bottom - top
    return furrow, row, width


def mounds(rng, n: int) -> dict:
    """One furrow's crest along X, by column: its first row (`top`, the trough's depth there), its last row (`last`),
    how many of its top rows the highlight covers (`lit`, 0 to 3) and the mound's lump (`bump`, 0 to 1, 0 in a
    notch). Mounds of 5 to 9 texels with notches of 1 or 2 that sum to the tile, from a random start."""
    count = int(round(n / 8.5))
    lengths = rng.integers(MOUND[0], MOUND[1] + 1, count)
    gaps = np.where(rng.random(count) < 0.6, 1, 2)
    while lengths.sum() + gaps.sum() != n:
        i = int(rng.integers(count))
        step = 1 if lengths.sum() + gaps.sum() < n else -1
        if MOUND[0] <= lengths[i] + step <= MOUND[1]:
            lengths[i] += step
    top, last, lit, bump = [], [], [], []
    for length, gap in zip(lengths, gaps):
        u = np.arange(length)
        s = (u + 0.5) / length
        dome = np.sin(np.pi * s)
        depth = int(rng.choice(DEPTHS, p=DEPTH_ODDS))
        lift = int(rng.choice(LIFTS, p=LIFT_ODDS))
        first = np.maximum(0, depth - np.round(lift * dome**0.6)).astype(int)
        # A mound that rises into the trough lifts its foot by half as much, so it stands as a taller lump without
        # widening the crest's band.
        end = depth + CREST_ROWS - 1 + np.round(rng.uniform(*DEEPER) * dome - 0.5 * lift * dome).astype(int)
        # The highlight: 2 or 3 texels at the mound's left third, 3 rows deep (2 on its last column, so its lower
        # right rounds), always a row short of the crest's foot so some crest shows under it.
        wide = 3 if length >= 8 or (length >= 6 and rng.random() < 0.4) else 2
        start = int(rng.integers(0, max(1, length // 3 - wide + 2)))
        rows = np.zeros(length, dtype=int)
        rows[start : start + wide] = 3
        rows[min(start + wide, length) - 1] = 2
        rows = np.minimum(rows, end - first)
        # Half the notches open to the slope (a dark nick between two lumps), half keep a crest two rows deep under
        # a deeper trough, so neighbouring mounds sometimes join and the rows never read as laid bricks.
        top += list(first) + [3] * gap
        last += list(end) + [2 if rng.random() < OPEN_NOTCH else 4] * gap
        lit += list(rows) + [0] * gap
        bump += list(np.sin(np.pi * s ** (np.log(0.5) / np.log(PEAK)))) + [0.0] * gap
    shift = int(rng.integers(0, n))
    return {key: np.roll(np.array(v), shift) for key, v in (("top", top), ("last", last), ("lit", lit), ("bump", bump))}


# Figures, drawn by hand (w x h, about twice as deep as wide, so each shows round on screen): H earth's lit corner,
# L the lit top left, C the body in the crest's tone, S the shaded lower right in the slope's tone (it melts into the
# slope, and the cast shadow draws the edge), "." bare soil.
CLODS = (
    ("LC", "LC", "CS", "CS"),
    (".HC", "LLC", "CCC", "CCS", ".CS"),
    (".HC", "LLC", "LCC", "CCC", "CCS", ".CS"),
)
BIG_CLOD = (".HL.", "LLCC", "LCCC", "CCCC", "CCCS", "CCCS", ".CS.")
# Earth pebbles: B a pebble's body in the highlight's tone, its lit corner H, its shade C.
PEBBLES = (
    (".HB", "HHB", "BBB", "BBC", ".BC"),
    (".HB.", "HHBB", "BBBB", "BBBC", "BBCC", ".CC."),
)
# Stones, half-buried (3 x 5 and 4 x 6, their top 4 and 5 rows showing): R the limestone body, H earth's lit corner,
# D the trough's tone for the stone's shaded lower right where it meets the soil.
STONES = (
    (".HR", "HRR", "RRR", "RRD"),
    (".HR.", "HHRR", "HRRR", "RRRD", "RRDD"),
)
CODES = {"H": HIGH, "L": BRIGHT, "B": BRIGHT, "C": CREST, "S": SLOPE, "R": STONE_BODY, "D": TROUGH, ".": -1}


def figure(rows) -> np.ndarray:
    """A drawn figure as tone indices (-1 where bare)."""
    return np.array([[CODES[c] for c in line] for line in rows])


def shadow_of(mask: np.ndarray) -> np.ndarray:
    """A figure's cast shadow in a box two rows deeper: two rows deep and w - 1 wide, shifted a texel right (the light
    comes from the upper left), each column starting under the lower of its own and its left neighbour's last texel, so
    it touches the figure."""
    h, w = mask.shape
    cast = np.zeros((h + 2, w), dtype=bool)
    lowest = np.array([np.flatnonzero(mask[:, c]).max() if mask[:, c].any() else -1 for c in range(w)])
    for c in range(1, w):
        below = max(lowest[c], lowest[c - 1]) + 1
        cast[below : below + 2, c] = True
    body = np.zeros_like(cast)
    body[:h] = mask
    return cast & ~body


def fits(taken: np.ndarray, y: int, x: int, h: int, w: int, margin: int = 1) -> bool:
    """Whether a box (with a margin) touches no figure already placed."""
    n = taken.shape[0]
    ys = np.arange(y - margin, y + h + margin) % n
    xs = np.arange(x - margin, x + w + margin) % n
    return not taken[np.ix_(ys, xs)].any()


def place(index, height, rough, taken, y: int, x: int, shape: np.ndarray, rise: float, matte: int) -> None:
    """Draws a figure (tone indices, -1 bare) into the tile with its top left at (y, x), wrapping: its cast shadow in
    the trough's tone, its texels, and a dome on the height that stands `rise` above the soil under it, highest at its
    lit top."""
    n = index.shape[0]
    h, w = shape.shape
    mask = shape >= 0
    box = np.ix_((np.arange(h + 2) + y) % n, (np.arange(w) + x) % n)
    body = np.zeros((h + 2, w), dtype=bool)
    body[:h] = mask
    cast = shadow_of(mask)
    region = index[box]
    region[cast] = TROUGH
    region[:h][mask] = shape[mask]
    index[box] = region
    under = height[box]
    yy = np.mgrid[0 : h + 2, 0:w][0]
    dome = under.max() + rise * (1 - 0.35 * yy / h)
    height[box] = np.where(body, np.maximum(under, dome), np.where(cast, under - 0.03, under))
    patch = rough[box]
    patch[body] = matte
    rough[box] = patch
    taken[box] |= body | cast


def free(index, taken, ys, xs, tone) -> bool:
    """Whether every texel at (ys, xs) is still the base `tone` and no figure's."""
    return bool(((index[ys, xs] == tone) & ~taken[ys, xs]).all())


def texture_slope(rng, index, height, taken, slope_at: np.ndarray) -> None:
    """Upright crumbs (1 or 2 wide, 2 or 3 deep, the crest's tone, a 1 x 2 shade at the lower right) and pits (1 or 2
    wide, 2 deep, the trough's tone) on the slope, denser near the crest: `slope_at` is each texel's place down its
    slope, 0 under the crest to 1 at the next trough."""
    n = index.shape[0]
    slope = (index == SLOPE) & ~taken
    want = {"crumb": CRUMB_SHARE * slope.sum(), "pit": PIT_SHARE * slope.sum()}
    made = {"crumb": 0, "pit": 0}
    grain = np.zeros((n, n), dtype=bool)
    for _ in range(40000):
        if made["crumb"] >= want["crumb"] and made["pit"] >= want["pit"]:
            break
        kind = "crumb" if made["crumb"] / want["crumb"] <= made["pit"] / want["pit"] else "pit"
        y, x = int(rng.integers(n)), int(rng.integers(n))
        if not slope[y, x] or rng.random() > 1 - 0.75 * slope_at[y, x]:
            continue
        w = 1 if rng.random() < 0.6 else 2
        h = int(rng.integers(2, 4)) if kind == "crumb" else 2
        ys, xs = (np.arange(y, y + h) % n)[:, None], (np.arange(x, x + w) % n)[None, :]
        shade = (np.array([y + h - 1, y + h]) % n)[:, None], np.array([(x + w) % n])[None, :]
        near = (np.arange(y - 1, y + h + 2) % n)[:, None], (np.arange(x - 1, x + w + 2) % n)[None, :]
        if grain[near].any() or not free(index, taken, ys, xs, SLOPE):
            continue
        if kind == "crumb":
            if not free(index, taken, *shade, SLOPE):
                continue
            index[ys, xs] = CREST
            index[shade] = TROUGH
            height[ys, xs] += 0.06
            height[shade] -= 0.04
            grain[shade] = True
        else:
            index[ys, xs] = TROUGH
            height[ys, xs] -= 0.06
        grain[ys, xs] = True
        made[kind] += w * h


def runs(row: np.ndarray, tone: int) -> list[tuple[int, int]]:
    """A row's runs of one tone as (start, length), wrapping across the tile's edge."""
    n = len(row)
    hit = row == tone
    if hit.all():
        return [(0, n)]
    begin = int(np.flatnonzero(~hit)[0]) + 1
    out, start = [], None
    for i in range(begin, begin + n):
        if hit[i % n] and start is None:
            start = i
        elif not hit[i % n] and start is not None:
            out.append((start % n, i - start))
            start = None
    return out


def break_trough(rng, index, height, taken, at: int, y: int) -> bool:
    """Drops a crumb in the slope's tone (1 or 2 wide, 2 rows) across the trough at (y, at): the trough's row y and
    the trough row under it, or over it where y is the trough's last row."""
    n = index.shape[0]
    w = 1 if rng.random() < 0.5 else 2
    xs = np.arange(at, at + w) % n
    for pair in ((y, y + 1), (y - 1, y)):
        ys = np.array(pair) % n
        if free(index, taken, ys[:, None], xs[None, :], TROUGH):
            index[np.ix_(ys, xs)] = SLOPE
            height[np.ix_(ys, xs)] += 0.1
            return True
    ys = np.array([y])
    if free(index, taken, ys[:, None], xs[None, :], TROUGH):
        index[np.ix_(ys, xs)] = SLOPE
        height[np.ix_(ys, xs)] += 0.1
        return True
    return False


def paint(rng, n):
    lines = furrow_lines(rng, n)
    furrow, row, width = across(lines, n)
    count = lines.shape[0]
    crests = [mounds(rng, n) for _ in range(count)]
    columns = np.arange(n)[None, :]
    top, last, lit, bump = (
        np.array([c[key] for c in crests])[furrow, columns] for key in ("top", "last", "lit", "bump")
    )

    # The furrows' tones, in whole rows from each trough: the trough down to the crest's first row, the crest down to
    # its mound's lump, the highlight on the crest's top rows at the mound's left third, the shaded slope after.
    index = np.full((n, n), SLOPE)
    index[row < top] = TROUGH
    index[(row >= top) & (row <= last)] = CREST
    index[(row >= top) & (row < top + lit)] = BRIGHT

    # The height: the trough at 0, the crest's ridge with each mound's lump over it (half height on its first and last
    # rows), then the slope falling to the next trough, so the normal map lights the crests' far edges and the lumps'
    # left ends and shades the slopes, as the colour does.
    edge = (row == top) | (row == last)
    crest = np.where(edge, 0.6, 1.0) * (RIDGE + LUMP * bump)
    slope_at = np.clip((row - last) / np.maximum(width - last, 1), 0, 1)
    fall = SLOPE_TOP * (1 - slope_at)
    height = AMPLITUDE * np.where(row < top, 0.0, np.where(row <= last, crest, fall))
    rough = np.where(index == TROUGH, 255, 240).astype(np.uint8)
    taken = np.zeros((n, n), dtype=bool)

    # Two half-buried grey stones and five earth pebbles on the slopes, each in its own seventh of the tile's width, in
    # a shuffled order, so the grey is not the only landmark and none of them marks the tile's period alone.
    figures = [figure(STONES[0]), figure(STONES[1])] + [figure(PEBBLES[i % 2]) for i in range(5)]
    order = rng.permutation(len(figures))
    for slot, i in enumerate(order):
        shape = figures[i]
        h, w = shape.shape
        for _ in range(200):
            col = int((slot + rng.uniform(0.1, 0.9)) * n / len(figures))
            k = int(rng.integers(count))
            y = lines[k, col] + crests[k]["last"][col] + int(rng.integers(0, 2))
            if fits(taken, y, col, h + 2, w, margin=2):
                place(index, height, rough, taken, y, col, shape, 0.2, 200 if i < 2 else 225)
                break

    # Clods in loose clusters on a jittered 5 x 5 grid, so no column or row of the tile gathers them and repeats: one
    # to three a cluster, each in a furrow near the cluster's centre with its lit top on the crest's foot, so its body
    # stands out against the shaded slope and its foot hangs over the trough in front.
    cells = 5
    per = np.ones(cells * cells, dtype=int)
    total = int(rng.integers(38, 44))
    while per.sum() < total:
        i = int(rng.integers(cells * cells))
        per[i] = min(per[i] + 1, 3)
    cell = n / cells
    for c, many in enumerate(per):
        gy, gx = divmod(c, cells)
        cy, cx = int((gy + rng.uniform(0.15, 0.85)) * cell), int((gx + rng.uniform(0.15, 0.85)) * cell)
        k0 = int(np.argmin(np.abs((lines[:, cx] - cy + n // 2) % n - n // 2)))
        placed = tries = 0
        while placed < many and tries < 40:
            tries += 1
            col = (cx + int(rng.integers(-7, 8))) % n
            k = (k0 + int(rng.integers(-1, 2))) % count
            shape = figure(BIG_CLOD) if rng.random() < 0.1 else figure(CLODS[int(rng.choice(3, p=(0.3, 0.4, 0.3)))])
            h, w = shape.shape
            left = col - w // 2
            y = lines[k, col] + crests[k]["last"][col] + int(rng.integers(0, 2))
            if not fits(taken, y, left, h + 2, w):
                continue
            place(index, height, rough, taken, y, left, shape, 0.25, 235)
            placed += 1

    texture_slope(rng, index, height, taken, slope_at)

    # Crumbs fall across each trough every 10 to 20 texels, then any row's trough run still longer than MAX_RUN gets
    # one more near its middle.
    for k in range(count):
        x = int(rng.integers(0, TROUGH_CRUMBS[1]))
        while x < n:
            y = (lines[k, x] + int(rng.integers(0, max(1, crests[k]["top"][x])))) % n
            if index[y, x] == TROUGH and not taken[y, x]:
                break_trough(rng, index, height, taken, x, y)
            x += int(rng.integers(*TROUGH_CRUMBS))
    for _ in range(4):
        long = False
        for y in range(n):
            for start, length in runs(index[y], TROUGH):
                if length <= MAX_RUN:
                    continue
                long = True
                for _ in range(20):
                    at = (start + int(rng.integers(length // 2 - 4, length // 2 + 5))) % n
                    if break_trough(rng, index, height, taken, at, y):
                        break
        if not long:
            break

    return COLOURS[index], height, rough
