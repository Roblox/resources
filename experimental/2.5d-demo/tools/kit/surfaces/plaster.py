"""Lime plaster for the town houses' walls between their timber frames (the timbers are separate parts).

A neutral paint that each house tints (cream, ochre, rose, grey, grey-blue): a tint only
darkens, so the paint sits mid-bright and grey, on world_v2's lime ramp (luma 150 to 221 in steps of 14, saturation
0.03 to 0.05), and the tint makes the colour. The wall is lime's c3c0ba (luma 192). The reference's plaster is calm, a
mid-tone over large areas, and yet never flat: a low-contrast mottle at texel scale runs through all of it, its light
and dark texels meeting corner to corner in a loose checker. So here:

- Broad areas. One wrapped low-frequency field (noise(), 3 swells a tile) lays the tones: where it is lowest the wall
  is one lime step darker (b7b1ae, 178), where it is highest one step lighter (d2cec9, 207), each about a fifth of the
  tile, and the rest is the wall. A fine field frays them so heavily that an area's edge is a band some ten texels wide
  where the two tones interleave in small clumps: an area is a soft gathering of its tone, with no outline, rim or
  shape (a lightly frayed edge drew camouflage). The dark and the light never touch: between them there is always
  wall, so no plaster texel steps more than one lime step (15 luma) from its neighbour, diagonals included.
- Grain everywhere. Small clumps of a neighbouring lime step, upright pairs and threes most, a few flat pairs, squares
  and corners, never one texel: on the wall darker or lighter, on an area toward the wall. Each keeps within one step of
  every texel round it, and clumps meet only at their corners, so none joins into a line or a blob.
- A few hairline cracks down the wall (969599, tapered at both ends in a9a2a4) and two small spalls where the plaster
  has broken away from the stones behind it along their joints, so the hole steps with the stones' courses (spall()),
  in limestone's warm greys, with the plaster's shadow above and its lit lip below. Nothing else: no specks or stains.

The relief is one broad swell under all of it, so no area's edge shows in the normal map; the cracks dip and the
spalls' stones lie below the plaster.

Every part restarts the tile at its corner, so the
layout answers the parts that show it: the cracks and spalls keep 16 texels from the tile's edges; one spall lies in
the rows a 4.2-stud wall shows from its top corner and the other in those it shows from its bottom corner, so a wall
shows one; both stand far enough right that a front up to 20 studs shows each once (SPALLS); the corner blocks that
every step of the gable infill shows hold no broad area, only the wall and its grain (a block without grain would
show as a flat rectangle at every wall's corner, and an area's edge there would repeat up the gable); no row of the
tile holds much more of an area than another, as a wall repeats the tile along its length and would draw that row as a
stripe (BANDING); and the grain covers every row and column, so no wall shows an empty stripe. A front face shows the
image as painted, so the light comes from the image's upper left.
"""
from __future__ import annotations

import numpy as np

from .common import RAMPS

TEXELS = 128
SEED = 107
BASE = "Plaster"
TOP = False
ABOUT = "Lime plaster, neutral for per-house tints: soft broad areas a lime step either way, texel mottle, a few cracks, two small spalls."

LIME = RAMPS["lime"]  # 969599, a9a2a4, b7b1ae, c3c0ba, d2cec9, e0ddd8: luma 150, 164, 178, 192, 207, 221
STONE = RAMPS["limestone"]  # 493c38, 695a52, 8a796e, ab9a8c, cbbdad, ece1d1
# The plaster's tones are lime's steps by index: the wall, its darker and its lighter broad areas.
WALL, DARKER, LIGHTER = 3, 2, 4
# A crack's line and its tapered ends.
CRACK = LIME[0]
TAPER = LIME[1]
# A spall's stones, in limestone's warm greys: the shadow the plaster casts into the hole, a stone's body, its lit
# corner, its shade and the joints (a soft mortar, not a dark grid: dark joints drew letters).
SHADOW = STONE[0]
STONE_BODY = STONE[3]
STONE_LIT = STONE[4]
STONE_SHADE = STONE[2]
JOINT = STONE[2]

# The broad areas: the share of the field each is cut at (the darker, the lighter; the darker gives some back where it
# would touch the lighter), the broad field's swells a tile and how much wider than tall they run (noise()), and the
# fine field that frays them (its swells a tile, how much wider than tall, a little taller here, and its weight against
# the broad field). Each area's core (the broad field alone, cut at the same share) counts in AREA_COUNT parts of 60
# texels or more, none longer than AREA_LONGEST texels, and each tone's share of the tile after the fray lies in
# AREA_SHARE.
AREAS = {"share": (0.25, 0.19), "cycles": 3.0, "stretch": 1.0}
FRAY = {"cycles": 45.0, "stretch": 0.6, "weight": 1.2}
AREA_COUNT = (3, 9)
AREA_LONGEST = 90
AREA_SHARE = (0.16, 0.24)
# A wall repeats the tile along its length, so rows of the tile that hold more of an area than the rest draw a stripe
# along the house: the broad field has each row's and each column's mean taken out, and each area's share over any
# BAND_ROWS rows in a row lies within BANDING of its share of the tile (as a fraction of it).
BAND_ROWS = 12
BANDING = (0.5, 1.5)
# The grain: the chance a clump starts at a plaster texel; its shapes and their weights (upright pairs and threes most,
# then a flat pair, a square and two corners; never one texel); and on the wall the share of clumps that are darker.
GRAIN = 0.10
CLUMPS = (
    ([[1], [1]], 5),
    ([[1], [1], [1]], 3),
    ([[1, 1]], 2),
    ([[1, 1], [1, 1]], 1),
    ([[1, 0], [1, 1]], 1),
    ([[1, 1], [0, 1]], 1),
)
GRAIN_DARKER = 0.55
# Features keep this far from every tile edge: a part restarts the tile at its corner.
MARGIN = 16
# The gable's corner blocks (corners()): rows and columns, and how far round them the broad field calms to the wall.
EDGE = 9
CORNER = 32
CALM = 8
# The spalls, (rows its middle may take, columns its middle may take, (fewest, most) courses of stones, its width
# range): a small one in the rows a 4.2-stud wall shows from the top (0 to 41), a larger one in those it shows from the
# bottom (86 to 127). A wall W studs wide shows columns 0 to 10 W - 129 twice, so the spalls stand far to the right:
# each shows once on every town house front up to 20 studs (columns 0 to 71 twice), the small
# one on its 22-stud houses too (0 to 91), and neither under the inner posts of a 16-stud front (54 to 57, 102 to 105).
SPALLS = (((24, 32), (97, 97), (3, 3), (9, 10)), ((92, 96), (80, 88), (3, 4), (11, 13)))
# A spall's stones: their height (texels; a course is this and its bed joint), their widths, and the least texels a
# stone shows.
STONE_TALL = 2
STONE_WIDE = (3, 5)
STONE_LEAST = 3
# How far the broad areas keep from a spall, so the plaster round it is the wall and its lit lip a step above it; and
# the lip's value in a spall's parts (spall()).
SPALL_CLEAR = 3
LIP = 5
# Hairline cracks: the rows and columns a crack may take (none in columns 0 to 31, which a 16-stud wall shows twice),
# its length, and how deep it cuts into the height.
CRACK_ROWS = (MARGIN, TEXELS - 1 - MARGIN)
CRACK_COLS = (32, TEXELS - 1 - MARGIN)
CRACK_LENGTH = (5, 10)
CRACK_DIP = 0.04
# The wall's relief: one broad swell (its height either way, in about its spread, and its swells a tile), so the light
# rakes it softly; a texel steps at most 0.01 from its neighbour, so no area's edge shows in the normal map.
SWELL = 0.08
SWELL_CYCLES = 2.5

# roll() offsets: roll(m, *UP) reads each texel's neighbour above, roll(m, *LEFT) the one to its left.
UP, LEFT, DOWN, RIGHT = (1, 0), (0, 1), (-1, 0), (0, -1)
FOUR = (UP, DOWN, LEFT, RIGHT)
EIGHT = tuple((dy, dx) for dy in (-1, 0, 1) for dx in (-1, 0, 1) if dy or dx)


def roll(mask: np.ndarray, dy: int, dx: int) -> np.ndarray:
    """Each texel's neighbour at (-dy, -dx), across the tile's wrap."""
    return np.roll(mask, (dy, dx), (0, 1))


def dilate(mask: np.ndarray, r: int) -> np.ndarray:
    """A wrapped square dilation by r texels."""
    out = mask.copy()
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            out |= roll(mask, dy, dx)
    return out


def components(mask: np.ndarray, wrap: bool) -> list:
    """Each four-connected part of `mask`, set or clear, as (value, texels); a tile's parts wrap across its edges."""
    h, w = mask.shape
    seen = np.zeros(mask.shape, dtype=bool)
    found = []
    for y0 in range(h):
        for x0 in range(w):
            if seen[y0, x0]:
                continue
            value = mask[y0, x0]
            seen[y0, x0] = True
            stack, texels = [(y0, x0)], []
            while stack:
                y, x = stack.pop()
                texels.append((y, x))
                for yy, xx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                    if wrap:
                        yy, xx = yy % h, xx % w
                    elif not (0 <= yy < h and 0 <= xx < w):
                        continue
                    if not seen[yy, xx] and mask[yy, xx] == value:
                        seen[yy, xx] = True
                        stack.append((yy, xx))
            found.append((value, texels))
    return found


def extent(texels: list, n: int) -> tuple[int, int]:
    """A wrapped part's height and width in texels."""
    out = []
    for axis in (0, 1):
        u = np.unique([t[axis] for t in texels])
        gaps = np.diff(np.concatenate([u, [u[0] + n]]))
        out.append(n if len(u) == n else int(n - gaps.max() + 1))
    return out[0], out[1]


def band_shares(mask: np.ndarray, band: int = 8) -> np.ndarray:
    """The mask's share in each band of `band` rows and each band of `band` columns."""
    n = mask.shape[0]
    rows = mask.reshape(n // band, band, n).mean(axis=(1, 2))
    cols = mask.reshape(n, n // band, band).mean(axis=(0, 2))
    return np.concatenate([rows, cols])


def rect(shape: tuple, y: int, x: int, n: int) -> tuple:
    """The wrapped index of an h x w box with its top left at (y, x)."""
    return np.ix_((np.arange(shape[0]) + y) % n, (np.arange(shape[1]) + x) % n)


def corners(n: int) -> np.ndarray:
    """The tile's corner blocks that the gable's thin parts all show: a part 9 texels tall restarts the tile at its
    corner, and six of them step up the gable, so the first CORNER texels of the tile's top and bottom EDGE rows show
    in nearly every step, one above another."""
    out = np.zeros((n, n), dtype=bool)
    out[:EDGE, :CORNER] = True
    out[n - EDGE :, :CORNER] = True
    return out


def calm(n: int, keep: np.ndarray) -> np.ndarray:
    """How far the broad field calms toward the wall's middle: 1 on the corner blocks and on `keep` (the spalls) and a
    texel round them, falling to 0 over CALM texels beyond (a wrapped square distance)."""
    out = np.zeros((n, n))
    inside = dilate(corners(n) | keep, 1)
    for k in range(CALM + 1):
        out = np.maximum(out, (1 - k / CALM) * dilate(inside, k))
    return out


def noise(rng, n: int, cycles: float, stretch: float = 1.0) -> np.ndarray:
    """Soft noise (unit spread) that repeats exactly across the tile: random phases on whole frequencies under a
    Gaussian envelope of `cycles` a tile, so its swells are about n / cycles texels across, and `stretch` times wider
    than tall."""
    u = np.fft.fftfreq(n) * n
    cy, cx = cycles * np.sqrt(stretch), cycles / np.sqrt(stretch)
    amp = np.exp(-0.5 * ((u[:, None] / cy) ** 2 + (u[None, :] / cx) ** 2))
    amp[0, 0] = 0
    values = np.real(np.fft.ifft2(amp * (rng.normal(size=(n, n)) + 1j * rng.normal(size=(n, n)))))
    return values / values.std()


def steps_apart(level: np.ndarray, plaster: np.ndarray) -> int:
    """The most lime steps between two plaster texels that touch, diagonals included."""
    most = 0
    for dy, dx in EIGHT:
        both = plaster & roll(plaster, dy, dx)
        most = max(most, int(np.abs(level - roll(level, dy, dx))[both].max(initial=0)))
    return most


def lone(level: np.ndarray, plaster: np.ndarray) -> np.ndarray:
    """Each plaster texel with no four-neighbour of its own tone takes the tone most of its four-neighbours hold, where
    that keeps it within a step of every plaster texel round it, so no lone texel or one-texel notch shows."""
    out = level.copy()
    n = out.shape[0]
    for _ in range(4):
        same = sum((roll(out, dy, dx) == out).astype(int) for dy, dx in FOUR)
        changed = False
        for y, x in zip(*np.nonzero((same == 0) & plaster)):
            near = [out[(y - dy) % n, (x - dx) % n] for dy, dx in FOUR if plaster[(y - dy) % n, (x - dx) % n]]
            ring = [out[(y - dy) % n, (x - dx) % n] for dy, dx in EIGHT if plaster[(y - dy) % n, (x - dx) % n]]
            for tone in sorted(set(near), key=lambda t: -near.count(t)):
                if all(abs(tone - r) <= 1 for r in ring):
                    out[y, x] = tone
                    changed = True
                    break
        if not changed:
            break
    return out


def band_profile(mask: np.ndarray) -> np.ndarray:
    """The mask's share over each run of BAND_ROWS rows (wrapped), from each row, over its share of the tile."""
    rows = mask.mean(axis=1)
    runs = sum(np.roll(rows, -k) for k in range(BAND_ROWS)) / BAND_ROWS
    return runs / mask.mean()


def areas(rng, n: int, keep: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The broad areas: the darker where the broad field (with each row's and column's mean taken out, calmed round the
    corner blocks and `keep`, frayed by the fine field) is lowest, the lighter where it is highest, never touching each
    other, drawn again until their cores, shares and bands meet AREAS' rules. Returns the broad field and the two
    masks."""
    still = calm(n, keep)
    for _ in range(400):
        field = noise(rng, n, AREAS["cycles"], AREAS["stretch"])
        field -= field.mean(axis=1, keepdims=True)
        field -= field.mean(axis=0, keepdims=True)
        field /= field.std()
        broad = field * (1 - still)
        edged = (field + FRAY["weight"] * noise(rng, n, FRAY["cycles"], FRAY["stretch"])) * (1 - still)
        masks, ok = [], True
        for sign, share in zip((1, -1), AREAS["share"]):
            core = sign * broad < np.quantile(sign * broad, share)
            parts = [t for v, t in components(core, wrap=True) if v and len(t) >= 60]
            longest = max((max(extent(t, n)) for t in parts), default=0)
            ok &= AREA_COUNT[0] <= len(parts) <= AREA_COUNT[1] and longest <= AREA_LONGEST
            masks.append((sign * edged < np.quantile(sign * edged, share)) & ~corners(n) & ~keep)
        darker, lighter = masks
        darker &= ~dilate(lighter, 1)
        ok &= all(AREA_SHARE[0] <= m.mean() <= AREA_SHARE[1] for m in (darker, lighter))
        for mask in (darker, lighter):
            profile = band_profile(mask)
            ok &= BANDING[0] <= profile.min() and profile.max() <= BANDING[1]
        if ok:
            return field, darker, lighter
    raise RuntimeError("no layout of the broad areas met the brief")


def grain(rng, level: np.ndarray, plaster: np.ndarray) -> np.ndarray:
    """The grain: small clumps (CLUMPS) of a neighbouring lime step over every plaster texel. On the wall a clump is
    darker (GRAIN_DARKER of them) or lighter; on an area it steps toward the wall. A clump lies on one tone, keeps
    within one step of every texel round it and off anything that is not plaster, and no later clump touches it edge
    to edge, so clumps meet only at their corners, in the loose checker of the reference's plaster, and never join into a
    line or a blob. Returns the new levels."""
    n = level.shape[0]
    out = level.copy()
    blocked = ~plaster.copy()
    shapes = [np.array(shape, dtype=bool) for shape, _ in CLUMPS]
    weights = np.array([weight for _, weight in CLUMPS], dtype=float)
    starts = np.argwhere((rng.random((n, n)) < GRAIN) & plaster)
    rng.shuffle(starts)
    for y, x in starts:
        shape = shapes[int(rng.choice(len(shapes), p=weights / weights.sum()))]
        h, w = shape.shape
        box = rect((h, w), int(y), int(x), n)
        under = out[box][shape]
        if blocked[box][shape].any() or (under != under[0]).any():
            continue
        base = int(under[0])
        if base == WALL:
            tone = WALL - 1 if rng.random() < GRAIN_DARKER else WALL + 1
        else:
            tone = base + (1 if base < WALL else -1)
        around = rect((h + 2, w + 2), int(y) - 1, int(x) - 1, n)
        if not plaster[around].all():
            continue
        mine = np.pad(shape, 1)
        ring = out[around].copy()
        ring[mine] = tone
        if np.abs(ring - tone).max() > 1:
            continue
        local = out[around]
        local[mine] = tone
        out[around] = local
        local = blocked[around]
        local |= mine | np.roll(mine, 1, 0) | np.roll(mine, -1, 0) | np.roll(mine, 1, 1) | np.roll(mine, -1, 1)
        blocked[around] = local
    return out


def spall(rng, courses: tuple, wide: tuple, pad: int = 3) -> np.ndarray:
    """One spall holding `courses` (fewest, most) courses of stones, `wide` (narrowest, widest) texels across, in a box
    padded by `pad`: each texel's part, -1 the wall, 0 the cast shadow, 1 a stone's body, 2 its lit corner, 3 its shade,
    4 a joint, 5 the plaster's lit lip.

    Plaster breaks along the joints of the stones behind it, so the hole's edge steps with the stones, as the brick
    under the reference's broken render does: each course (STONE_TALL texels and a bed joint) shows a run
    of stones, the middle courses widest and the end ones shorter and shifted along a lean, so the hole climbs like
    a stair one way or the other; each run overlaps the next by three texels or more, its stones STONE_WIDE wide
    with their joints kept two texels or more off the course above's, cut by the plaster at its ends but never to a
    sliver. (A squarish oval of rubble read as a loaf or a shoe.) The plaster casts a one-texel shadow above each
    column's top stone, and the plaster under each column's lowest one catches the light (a lip one lime step above
    the wall); every joint stops a texel short of the shadow and of the plaster, so the dark never closes into a
    frame or a letter."""
    WALL_, SHADOW_, JOINT_ = -1, 0, 4
    pitch = STONE_TALL + 1
    for _ in range(4000):
        k = int(rng.integers(courses[0], courses[1] + 1))
        w = int(rng.integers(wide[0], wide[1] + 1))
        lean = int(rng.choice([-1, 1]))
        runs = []
        for c in range(k):
            t = c / max(k - 1, 1) - 0.5
            width = max(4, int(round(w * (rng.uniform(0.85, 1.0) if abs(t) < 0.3 else rng.uniform(0.45, 0.75)))))
            middle = w / 2 + lean * t * w * rng.uniform(0.3, 0.6) + rng.uniform(-1, 1)
            a = min(max(int(round(middle - width / 2)), 0), w - width)
            runs.append((a, a + width))
        if any(min(r[1], q[1]) - max(r[0], q[0]) < 3 for r, q in zip(runs, runs[1:])):
            continue
        h = k * pitch
        ids = np.full((h, w), WALL_)
        sid, above = 99, []
        for c, (a, b) in enumerate(runs):
            y = 1 + c * pitch
            x, mine = a - int(rng.integers(0, 4)), []
            while x < b:
                widths = [s for s in range(STONE_WIDE[0], STONE_WIDE[1] + 1) if all(abs(x + s - j) >= 2 for j in above)]
                s = int(rng.choice(widths or list(range(STONE_WIDE[0], STONE_WIDE[1] + 1))))
                lo, hi = max(x, a), min(x + s, b)
                if hi > lo:
                    sid += 1
                    ids[y : y + STONE_TALL, lo:hi] = sid
                if a <= x + s < b:
                    ids[y : y + STONE_TALL, x + s] = JOINT_
                mine.append(x + s)
                x += s + 1
            above = mine
            if c + 1 < k:
                lo, hi = max(a, runs[c + 1][0]), min(b, runs[c + 1][1])
                ids[y + STONE_TALL, lo:hi] = JOINT_
        # The cast shadow: the texel above each column's top.
        for x in range(w):
            rows = np.nonzero(ids[:, x] != WALL_)[0]
            if len(rows) and rows[0] > 0:
                ids[rows[0] - 1, x] = SHADOW_
        # Joints stop a texel short of the shadow and of the plaster: such a joint texel joins the stone beside it.
        for _ in range(2):
            for y, x in zip(*np.nonzero(ids == JOINT_)):
                around = ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1))
                near = [ids[yy, xx] if 0 <= yy < h and 0 <= xx < w else WALL_ for yy, xx in around]
                if WALL_ in near or SHADOW_ in near:
                    owners = [v for v in near if v >= 100]
                    ids[y, x] = owners[0] if owners else WALL_
        stones = [ids == s for s in np.unique(ids[ids >= 100])]
        if not stones or min(m.sum() for m in stones) < STONE_LEAST:
            continue
        if min(np.ptp(np.nonzero(m)[1]) + 1 for m in stones) < 2 or (ids == JOINT_).sum() < 3:
            continue
        break
    else:
        raise RuntimeError("no spall layout met the brief")
    part = np.full((h + 2 * pad, w + 2 * pad), WALL_)
    local = part[pad : pad + h, pad : pad + w]
    local[ids == SHADOW_] = SHADOW_
    local[ids == JOINT_] = JOINT_
    for mine in stones:
        local[mine] = 1
        ys, xs = np.nonzero(mine)
        # The lit corner: the stone's top-left texel and the one beside it.
        y0 = ys.min()
        x0 = xs[ys == y0].min()
        for y, x in ((y0, x0), (y0, x0 + 1)):
            if x < w and mine[y, x]:
                local[y, x] = 2
        # The shade: its bottom-right texel, where a joint lies beside or under it.
        y1 = ys.max()
        x1 = xs[ys == y1].max()
        if (x1 + 1 < w and ids[y1, x1 + 1] == JOINT_) or (y1 + 1 < h and ids[y1 + 1, x1] == JOINT_):
            local[y1, x1] = 3
    # The lip: the plaster under each column's lowest texel of the hole.
    hole = part >= 0
    part[np.roll(hole, 1, 0) & ~hole] = LIP
    return part


def crack(rng, start: tuple, length: int) -> list:
    """A hairline crack down the wall, one texel wide and `length` long: runs of two or three texels joined by
    diagonal jogs, so its slope wanders and no texel stands alone. It never forks: at four to ten texels a fork reads as
    a letter or a tent, not a split. Returns its texels in order from the top."""
    y, x = start
    drift = int(rng.choice([-1, 1]))
    texels = []
    while len(texels) < length:
        k = min(int(rng.integers(2, 4)), length - len(texels))
        # No last run of one: a lone texel after a jog would stand apart from the line.
        if length - len(texels) - k == 1:
            k += 1
        for _ in range(k):
            texels.append((y, x))
            y += 1
        if len(texels) >= length:
            break
        if rng.random() < 0.3:
            drift = -drift
        x += drift
    return texels


def layout(rng, n: int) -> dict:
    """Everything paint() draws, as masks and levels: `level` (each plaster texel's lime step), `plaster`, `darker` and
    `lighter` (the broad areas), `field`, `cracks` and `tapers`, and `spalls` ((region, part) for each)."""
    plaster = np.ones((n, n), dtype=bool)

    # Two spalls first, one in the rows a short wall shows from its top corner and one in those it shows from its
    # bottom corner.
    spalls = []
    holes = np.zeros((n, n), dtype=bool)
    lips = np.zeros((n, n), dtype=bool)
    for rows, cols, courses, wide in SPALLS:
        part = spall(rng, courses, wide)
        H, W = part.shape
        cy, cx = int(rng.integers(rows[0], rows[1] + 1)), int(rng.integers(cols[0], cols[1] + 1))
        region = np.ix_((np.arange(H) + cy - H // 2) % n, (np.arange(W) + cx - W // 2) % n)
        local = holes[region]
        local[(part >= 0) & (part != LIP)] = True
        holes[region] = local
        local = lips[region]
        local[part == LIP] = True
        lips[region] = local
        spalls.append((region, part))
    plaster &= ~holes

    # Hairline cracks, three or four: one starting in the upper rows, one in the middle, one in the lower and perhaps
    # one anywhere, each clear of the spalls and the other cracks.
    cracks = np.zeros((n, n), dtype=bool)
    tapers = np.zeros((n, n), dtype=bool)
    last = CRACK_ROWS[1] - CRACK_LENGTH[1]
    count = int(rng.integers(3, 5))
    # One longer crack among them, in a shuffled band, so they are not all alike.
    long_one = int(rng.integers(0, count))
    for index, (lo, hi) in enumerate([(MARGIN, 36), (40, 70), (74, last), (MARGIN, last)][:count]):
        shortest, longest = (8, CRACK_LENGTH[1]) if index == long_one else (CRACK_LENGTH[0], 7)
        for _ in range(4000):
            start = (int(rng.integers(lo, hi + 1)), int(rng.integers(CRACK_COLS[0], CRACK_COLS[1] + 1)))
            texels = crack(rng, start, int(rng.integers(shortest, longest + 1)))
            ys, xs = np.array(texels).T
            if xs.min() < CRACK_COLS[0] or xs.max() > CRACK_COLS[1] or ys.max() > CRACK_ROWS[1]:
                continue
            line = np.zeros((n, n), dtype=bool)
            line[ys, xs] = True
            if (line & (dilate(~plaster, 6) | dilate(cracks, 12))).any():
                continue
            cracks |= line
            # It tapers, as it starts and ends in nothing: its first texel and its last one or two in the lighter tone.
            for y, x in texels[:1] + texels[-int(rng.integers(1, 3)) :]:
                tapers[y, x] = True
            break
    plaster &= ~cracks

    # The broad areas, then the grain over every plaster texel, then no lone texel.
    field, darker, lighter = areas(rng, n, dilate(holes | lips, SPALL_CLEAR))
    level = np.full((n, n), WALL)
    level[darker] = DARKER
    level[lighter] = LIGHTER
    level[lips] = WALL + 1
    level = lone(level, plaster)
    level = grain(rng, level, plaster)
    level = lone(level, plaster)
    if steps_apart(level, plaster) > 1:
        raise RuntimeError("two plaster texels that touch lie more than one lime step apart")
    return {
        "level": level, "plaster": plaster, "darker": darker, "lighter": lighter, "field": field,
        "cracks": cracks, "tapers": tapers, "spalls": spalls,
    }


def paint(rng, n: int):
    made = layout(rng, n)
    cracks = made["cracks"]
    colour = np.array(LIME, dtype=float)[made["level"]]
    rough = np.full((n, n), 228)
    colour[cracks] = CRACK
    colour[made["tapers"]] = TAPER
    rough[cracks] = 255

    # The wall's relief: one continuous swell under every tone alike, so no area has a step.
    height = 0.6 + SWELL * noise(rng, n, SWELL_CYCLES) / 2
    height[cracks] -= CRACK_DIP
    for region, part in made["spalls"]:
        hole = (part >= 0) & (part != LIP)
        local = colour[region]
        for value, rgb in enumerate((SHADOW, STONE_BODY, STONE_LIT, STONE_SHADE, JOINT)):
            local[part == value] = rgb
        colour[region] = local
        local_h = height[region]
        stone = (part[hole] >= 1) & (part[hole] <= 3)
        local_h[hole] = np.where(stone, 0.34 + 0.03 * (part[hole] == 2), 0.16)
        height[region] = local_h
        local_r = rough[region]
        local_r[hole] = np.where(stone, 205, 255)
        rough[region] = local_r
    return colour, height, rough.astype(np.uint8)
