"""Rockface: the rock-strata walls of Old Mill Brook in Green Hills, darker and more dramatic than drystone.

Natural strata, not a laid wall: hard limestone beds stand proud as ledges over soft, warm earth-grey beds that
weather back into the cliff. Seven pairs to a tile, uneven as real beds are: limestone beds of 8 to 14 texels (one
massive bed of 14, a platy pair split by a one-row parting) over earth beds of 6 to 10, one of them a lens that pinches
out to a parting. Limestone takes about 61 percent of the height, so a 24-row window (a tier face of 2.4 studs)
nearly always holds two lit ledges, and the bands sit inside wall()'s courses rather than doubling their ledges. Every
bed swells and pinches by a texel or two along its length.

The light comes from the upper left and the camera looks down 15.9 degrees, so the two contacts differ, and the drama
lives in thin lines rather than broad shadow. Where limestone overhangs earth: one row of iron's violet-black core,
then a cast shadow one or two rows deep under a flush stretch of the ledge and two or three under its proudest, its
lower edge stepping a row in runs of 4 to 8; its first row is limestone's darkest and any deeper row warms into the
bed's umber. Where earth sits on limestone: a one-row crease, warm in some stretches and a cool contact line in others,
then the ledge's top surface as a lit strip, palest along the stretches that project most, broken at joints and chips.
Each limestone face leans back from that strip and a lit shoulder (on one block in three only its left part, toward the
light) to a darker foot, about a third of the bed, cut by teeth of the body tone; one block in three is weathered a step
darker, thicker beds carry a bedding line or two running in from a joint, and one block in three turns a facet away
from the light. Some joints start below the lit strip, and half close to a hairline before the foot. The earth beds'
lit faces are limestone's second step laminated with warm lenses over about a third of the face, umber high in the bed
and tan low, so the bands read warm and grey at once.

Fractures follow the rock without lining up into a tile line: a joint set of eight columns, which each limestone bed
moves two to four texels its own way; four master joints, each through two limestone beds and the earth bed between,
stepping three to six texels sideways at the earth; and no column carries a joint through more than two beds in a row.
Blocks are 10 to 34 texels (24 at most in the platy beds). Earth beds crumble: two or three short cracks hang from the
undercut and die out. Moss sits in six small cushions on different ledges, in shade greens, and tufts in the undercuts
(about 1.5 percent in all). 10 colours: limestone 0 to 4, iron 0, earth 1 and 2, grass 1 and 2.
"""
from __future__ import annotations

import numpy as np

from .common import RAMPS

TEXELS = 128
SEED = 156
BASE = "Rock"
TOP = False
ABOUT = "Rock strata (proud limestone ledges over recessed earth-grey beds, jointed) for Old Mill Brook's walls"

L = RAMPS["limestone"]
E = RAMPS["earth"]
G = RAMPS["grass"]
DEEP = RAMPS["iron"][0]  # the undercut's core: the coolest, darkest shadow (shadows turn toward violet)
CREASE = E[1]  # where an earth bed sits on the ledge below: a warm contact line, not a shadow
PENUMBRA = E[1]  # the overhang's shadow where it falls deeper on the warm bed
LENSES = (E[1], E[2])  # an earth bed's laminations: umber in its upper half, tan in its lower
MOSS = (G[1], G[2])  # shade, lit: moss sits in the rock's shade

# The stack from the tile's top down: each unit's kind, nominal thickness and allowed range (texels). An earth unit
# holds the undercut beneath the limestone over it. The lens pinches out to a one-row parting, where the limestone beds
# on either side meet. Limestone 79 rows, earth 49.
STACK = [
    ("massive", 14, (12, 14)),
    ("earth", 8, (7, 10)),
    ("lime", 10, (8, 11)),
    ("earth", 7, (6, 9)),
    ("platy", 5, (4, 6)),
    ("parting", 1, (1, 1)),
    ("platy", 5, (4, 6)),
    ("earth", 7, (6, 9)),
    ("lime", 12, (10, 13)),
    ("lens", 5, (1, 7)),
    ("lime", 8, (7, 10)),
    ("earth", 7, (6, 9)),
    ("lime", 11, (9, 13)),
    ("earth", 7, (6, 8)),
    ("lime", 13, (11, 14)),
    ("earth", 8, (7, 10)),
]
LIME = ("massive", "lime", "platy")
SOFT = ("earth", "lens")
# Joints in a limestone bed: how likely each joint-set column cuts it, and the widest block it leaves (texels). A
# massive bed cracks seldom, a platy one often, as beds do by thickness.
CUT = {"massive": (0.3, 34), "lime": (0.4, 30), "platy": (0.5, 24)}
NARROWEST = 10  # the narrowest block
SET = (8, 13, 21)  # the joint set: its columns and their spacing
JITTER = (2, 4)  # how far a bed moves a set column, either way
MASTERS = 4
STEP = (3, 6)  # a master's sideways step at the earth bed it crosses
SHADE = (1, 2, 2)  # rows of cast shadow under the core by the ledge's prominence; its ragged edge adds 0 or 1
LENS_SHARE = (0.28, 0.36)  # of an earth bed's lit face
CUSHIONS = (6, 6)  # moss cushions on the ledges, each on its own ledge and 20 texels or more from the others


def partition(rng, total: int, lo: int, hi: int, count: int) -> list[int]:
    """`count` whole lengths between lo and hi that add up to total: drawn at random, then nudged one at a time."""
    sizes = [int(rng.integers(lo, hi + 1)) for _ in range(count)]
    while sum(sizes) != total:
        i = int(rng.integers(0, count))
        step = 1 if sum(sizes) < total else -1
        if lo <= sizes[i] + step <= hi:
            sizes[i] += step
    return sizes


def wave_1d(rng, n: int, amplitude: float, top: int = 3) -> np.ndarray:
    """A wrapped wobble along X (texels): two sines of whole frequencies."""
    x = np.arange(n) / n
    out = np.zeros(n)
    for _ in range(2):
        f = int(rng.integers(1, top + 1))
        out += np.sin(2 * np.pi * f * x + rng.uniform(0, 2 * np.pi))
    return amplitude * out / 2


def runs(rng, n: int, values, lo: int, hi: int) -> np.ndarray:
    """Values in runs of lo to hi texels across the tile's width; a last run too short takes the first run's value, so
    the pattern wraps without a sliver."""
    out = []
    while len(out) < n:
        out += [values[int(rng.integers(0, len(values)))]] * int(rng.integers(lo, hi + 1))
    out = np.array(out[:n])
    other = np.flatnonzero(out != out[-1])
    if len(other) and n - 1 - other[-1] < lo:
        out[other[-1] + 1 :] = out[0]
    return out


def jag(rng, n: int) -> np.ndarray:
    """Small steps along a bed's edge (-1, 0 or 1 row in runs of 3 to 10 texels), so a ledge's edge reads broken
    rather than ruled."""
    return runs(rng, n, [-1, 0, 0, 1], 3, 10)


def stack(rng, n: int) -> list[np.ndarray]:
    """Each unit's top row in every column, plus the first unit's again one tile lower. The stack sways together,
    each free boundary pinches and swells on its own, the parting keeps one row and the lens follows its own profile:
    thick in one stretch, a bare parting in another."""
    starts = np.cumsum([0] + [s[1] for s in STACK[:-1]]) + int(rng.integers(0, n))
    sway = wave_1d(rng, n, 1.0, 2)
    x = np.arange(n)
    lens_at = int(rng.integers(0, n))
    lens = np.clip(np.round(2.5 + 5 * np.cos(2 * np.pi * (x - lens_at) / n)), 1, 7).astype(int)
    tops = [np.round(starts[0] + sway).astype(int)]
    for k in range(1, len(STACK)):
        lo, hi = STACK[k - 1][2]
        if STACK[k - 1][0] == "parting":
            top = tops[k - 1] + 1
        elif STACK[k - 1][0] == "lens":
            top = tops[k - 1] + lens
        else:
            own = wave_1d(rng, n, 1.3, 3) + jag(rng, n)
            if STACK[k][0] == "lens":  # the lens's middle line wobbles; it opens up and down from there
                top = np.round(starts[k] + STACK[k][1] / 2 + sway + own - lens / 2).astype(int)
            else:
                top = np.round(starts[k] + sway + own).astype(int)
        tops.append(np.clip(top, tops[k - 1] + lo, tops[k - 1] + hi))
    tops.append(tops[0] + n)
    lo, hi = STACK[-1][2]
    tops[-2] = np.clip(tops[-2], tops[-1] - hi, tops[-1] - lo)
    return tops


def prominence(rng, n: int) -> tuple[np.ndarray, np.ndarray]:
    """How far a limestone ledge projects along its length: 0 flush, 1 the proudest 60 percent (its palest top strip),
    2 its proudest 40 percent (two pale rows, the deepest shadow beneath)."""
    wave = wave_1d(rng, n, 1.0, 3) + 0.35 * wave_1d(rng, n, 1.0, 6)
    level = (wave >= np.quantile(wave, 0.4)).astype(int) + (wave >= np.quantile(wave, 0.6))
    # No stretch shorter than four texels, so the pale strip and the shadow change in clear steps.
    for _ in range(2):
        starts = np.flatnonzero(level != np.roll(level, 1))
        for a, b in zip(starts, np.roll(starts, -1)):
            if 0 < (b - a) % n < 4:
                level[np.arange(a, a + (b - a) % n) % n] = level[(a - 1) % n]
    return level, wave


def joint_line(rng, n: int, column: int, rows: int, lean: bool) -> np.ndarray:
    """A fracture's column at each row of a bed: vertical, or leaning one texel every 3 to 5 rows (a stepped line,
    never a diagonal of lone texels), centred so it stays within a texel or two of its column."""
    if not lean:
        return np.full(rows, column)
    run = int(rng.integers(3, 6))
    shift = (np.arange(rows) + int(rng.integers(0, run))) // run
    return column + int(rng.choice([-1, 1])) * (shift - shift[rows // 2])


def apart(a: int, b: int, n: int) -> int:
    """Distance between two columns across the wrap."""
    return min((a - b) % n, (b - a) % n)


def widest_block(cols, n: int) -> tuple[int, int]:
    """The widest block between a bed's joints: its width and the joint on its left."""
    if not cols:
        return n, 0
    s = sorted(c % n for c in cols)
    return max((((s[(i + 1) % len(s)] - c) % n) or n, c) for i, c in enumerate(s))


def fractures(rng, n: int, tops: list) -> list[dict]:
    """Every unit's fractures. Limestone beds: master joints, each through two beds and the earth bed between,
    stepping sideways there; then each bed's own joints from the joint set, moved its own way, so beds echo one
    another without lining up; blocks kept between NARROWEST and the bed's widest; short joints that die out mid-bed.
    Earth beds: short cracks under the undercut. Last, no column (give or take a texel) holds a fracture in three
    units in a row."""
    count, lo, hi = SET
    columns = (np.cumsum([0] + partition(rng, n, lo, hi, count)[:-1]) + int(rng.integers(0, n))) % n
    marks = {k: [] for k in range(len(STACK))}  # each {"col", "fixed"}: lime joints, earth cracks

    def moved(c):
        return int(c + rng.choice([-1, 1]) * rng.integers(JITTER[0], JITTER[1] + 1)) % n

    def fits(col, k, skip=None):
        return all(apart(col, m["col"], n) >= NARROWEST for m in marks[k] if m is not skip)

    # Master joints: the limestone over an earth bed, a crack under its undercut, the limestone below a step aside.
    earths = [
        k for k, s in enumerate(STACK)
        if s[0] == "earth" and STACK[k - 1][0] in LIME and STACK[(k + 1) % len(STACK)][0] in LIME
    ]
    for e in rng.permutation(earths)[:MASTERS]:
        above, below = e - 1, (e + 1) % len(STACK)
        for _ in range(30):
            c = moved(rng.choice(columns))
            d = int(c + rng.choice([-1, 1]) * rng.integers(STEP[0], STEP[1] + 1)) % n
            if fits(c, above) and fits(d, below):
                marks[above].append({"col": c, "fixed": True})
                marks[below].append({"col": d, "fixed": True})
                marks[e].append({"col": c, "fixed": True})
                break

    for k, (kind, _, _) in enumerate(STACK):
        if kind not in LIME:
            continue
        p, widest = CUT[kind]
        if kind == "platy" and STACK[k - 2][0] == "platy":
            # The second platy bed carries half the first's joints on through the parting.
            for m in list(marks[k - 2]):
                if rng.random() < 0.5 and fits(m["col"], k):
                    marks[k].append({"col": m["col"], "fixed": False})
        for c in rng.permutation(columns):
            col = moved(c)
            if rng.random() < p and fits(col, k):
                marks[k].append({"col": col, "fixed": False})
        fill(rng, n, marks[k], columns, widest, moved)

    for k, (kind, _, _) in enumerate(STACK):
        if kind in SOFT:
            want = int(rng.integers(2, 4)) if kind == "earth" else int(rng.integers(0, 2))
            for _ in range(40):
                if len(marks[k]) >= want:
                    break
                c = int(rng.integers(0, n))
                if all(apart(c, m["col"], n) >= 14 for m in marks[k]):
                    marks[k].append({"col": c, "fixed": False})

    unchain(rng, n, marks)

    rows = [int((tops[k + 1] - tops[k]).max()) for k in range(len(STACK))]
    beds = [{"full": [], "partial": [], "cracks": []} for _ in STACK]
    for k, (kind, _, _) in enumerate(STACK):
        if kind in LIME:
            for m in marks[k]:
                beds[k]["full"].append(joint_line(rng, n, m["col"], rows[k], rng.random() < 0.35))
            # One or two short joints that die out mid-bed, down from the ledge or up from the foot, clear of the
            # full joints.
            for _ in range(int(rng.integers(1, 3))):
                for _ in range(20):
                    at = int(rng.integers(0, n))
                    if all(apart(at, m["col"], n) >= 5 for m in marks[k]):
                        length = int(min(rng.integers(3, 7), max(2, rows[k] - 4)))
                        beds[k]["partial"].append((at, length, rng.random() < 0.6))
                        break
        elif kind in SOFT:
            beds[k]["cracks"] = [(m["col"], int(rng.integers(2, 4))) for m in marks[k]]
    return beds


def fill(rng, n, cuts, columns, widest, moved) -> None:
    """Adds joints inside any block wider than `widest`: a set column moved this bed's way, nearest the block's
    middle, or else the middle itself."""
    for _ in range(12):
        width, at = widest_block([m["col"] for m in cuts], n)
        if width <= widest:
            return
        inside = [c for c in (moved(c) for c in columns) if NARROWEST <= (c - at) % n <= width - NARROWEST]
        middle = at + width / 2
        pick = min(inside, key=lambda c: apart(c, int(middle), n)) if inside else int(middle + rng.integers(-2, 3))
        cuts.append({"col": int(pick) % n, "fixed": False})


def unchain(rng, n, marks) -> None:
    """Moves fractures until no column (give or take a texel) holds one in three units in a row, so no tile line
    runs down the wall: the lowest movable mark of a chain shifts 3 to 5 texels, keeping its bed's block widths."""
    order = [k for k, s in enumerate(STACK) if s[0] != "parting"]

    def chain():
        for i in range(len(order)):
            three = [order[(i + j) % len(order)] for j in range(3)]
            for c in marks[three[2]]:
                for b in marks[three[1]]:
                    for a in marks[three[0]]:
                        cols = (a["col"], b["col"], c["col"])
                        if max(apart(i, j, n) for i in cols for j in cols) <= 2:
                            return [(three[2], c), (three[0], a), (three[1], b)]
        return None

    for _ in range(100):
        found = chain()
        if not found:
            return
        for k, m in found:
            if m["fixed"]:
                continue
            kind = STACK[k][0]
            widest = CUT[kind][1] if kind in LIME else n
            for shift in rng.permutation([-5, -4, -3, 3, 4, 5]):
                col = int(m["col"] + shift) % n
                others = [o["col"] for o in marks[k] if o is not m]
                if all(apart(col, o, n) >= (NARROWEST if kind in LIME else 8) for o in others) and (
                    widest_block(others + [col], n)[0] <= widest
                ):
                    m["col"] = col
                    break
            else:
                continue
            break
        else:
            # Nothing in the chain could move: drop a crack or a spare joint instead.
            for k, m in found:
                kind = STACK[k][0]
                others = [o["col"] for o in marks[k] if o is not m]
                if not m["fixed"] and (kind in SOFT or widest_block(others, n)[0] <= CUT[kind][1]):
                    marks[k].remove(m)
                    break
            else:
                return


def blocks(full: list, n: int, r: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """At row r of a bed: each column's distance from the joint on its left, to the joint on its right, and the
    index of its block (the joint on its left)."""
    x = np.arange(n)
    if not full:
        return x + n, n - x, np.zeros(n, dtype=int)
    cols = np.array([line[min(r, len(line) - 1)] for line in full])
    left = (x[None, :] - cols[:, None]) % n
    right = (cols[:, None] - x[None, :]) % n
    return left.min(0), right.min(0), left.argmin(0)


def ledge(rng, n, kind, full, thinnest) -> dict:
    """A limestone bed's details along its length: how far it projects, the gaps and chips in its lit strip, each
    block's own shading, the teeth that break its foot and its bedding lines."""
    level, wave = prominence(rng, n)
    # Gaps in the pale strip: two to four texels left of a joint (the block's dull right corner), one or two right of
    # it, and a few chips along the ledge, some with a notch of shadow.
    gap = np.zeros(n, dtype=bool)
    notch = np.zeros(n, dtype=bool)
    for line in full:
        c = int(line[0])
        gap[np.arange(c - int(rng.integers(2, 5)), c + int(rng.integers(1, 3))) % n] = True
    for _ in range(int(rng.integers(1, 3))):
        at, w = int(rng.integers(0, n)), int(rng.integers(3, 7))
        gap[np.arange(at, at + w) % n] = True
        if rng.random() < 0.6:
            notch[np.arange(at + 1, at + 3) % n] = True
    # Each block (by the joint on its left): whether that joint shows a lit edge (the block stands a little proud of
    # its neighbour), the row it opens at (the lit strip running on over a joint that starts below it) and the share of
    # the bed below which it closes to a hairline, whether its face is weathered a step darker, whether its shoulder
    # catches the light only on its left part (one block in three), and, on one in three, a facet turned away from the
    # light (a near-vertical ridge, a lit band left of it, the plane right of it darker).
    parts = [
        {
            "edge": rng.random() < 0.3,
            "dim": rng.random() < 0.33,
            "open": int(rng.choice([0, 0, 0, 1, 2])),
            "close": rng.uniform(0.5, 0.8) if rng.random() < 0.5 else 2.0,
            "short": rng.random() < 0.34,
            "reach": rng.uniform(0.4, 0.6),
            "facet": rng.random() < 0.34 and kind != "platy",
            "ridge": rng.uniform(0.55, 0.75),
            "run": int(rng.integers(3, 6)),
            "lean": int(rng.choice([-1, 0, 0, 1])),
        }
        for _ in range(max(1, len(full)))
    ]
    # Teeth of the body tone 3 to 6 wide, every 8 to 15 texels, bite into the darker foot.
    teeth = np.zeros(n, dtype=bool)
    at = 0
    while at <= n - 8:
        teeth[at : at + int(rng.integers(3, 7))] = True
        at += int(rng.integers(8, 16))
    teeth = np.roll(teeth, int(rng.integers(0, n)))
    # Bedding lines in beds of 10 rows or more: a row of the darker step 6 to 14 long running into the block from a
    # joint, where the parting opens in a two-texel notch of the darkest.
    bedding = {}
    if kind != "platy" and thinnest >= 10 and full:
        for i in rng.permutation(len(full))[: int(rng.integers(1, 3))]:
            row = int(rng.integers(4, thinnest - 3))
            joint = int(full[i][row])
            length, way = int(rng.integers(6, 15)), int(rng.choice([-1, 1]))
            for j in range(1, length + 1):
                bedding[(joint + way * j) % n] = (row, j <= 2)
    return {"level": level, "reach": (wave - wave.min()) / (wave.max() - wave.min()), "gap": gap, "notch": notch,
            "parts": parts, "teeth": teeth, "bedding": bedding}


def paint(rng, n):
    tops = stack(rng, n)
    beds = fractures(rng, n, tops)
    colour = np.zeros((n, n, 3))
    height = np.zeros((n, n))
    rough = np.full((n, n), 225, dtype=np.uint8)
    proud = {}
    for k, (kind, _, _) in enumerate(STACK):
        if kind in LIME:
            proud[k] = ledge(rng, n, kind, beds[k]["full"], int((tops[k + 1] - tops[k]).min()))

    # The overhang's cast shadow on each earth bed, below its core: rows by the ledge's prominence above, its lower
    # edge a row deeper in runs of 4 to 8.
    # The crease along its foot is warm in some stretches and a cool contact line in others, so no ledge carries one
    # ruled brown line.
    shade, crease = {}, {}
    for k, (kind, _, _) in enumerate(STACK):
        if kind in SOFT:
            over = proud.get((k - 1) % len(STACK))
            level = over["level"] if over else np.zeros(n, dtype=int)
            shade[k] = np.array(SHADE)[level] + runs(rng, n, [0, 1], 4, 8)
            crease[k] = runs(rng, n, [0, 0, 1], 5, 12)

    for k, (kind, _, _) in enumerate(STACK):
        above = (k - 1) % len(STACK)
        full = beds[k]["full"]
        cracks = {int(c) % n: length for c, length in beds[k]["cracks"]}
        for x in range(n):
            top, h = int(tops[k][x]), int(tops[k + 1][x] - tops[k][x])
            for r in range(h):
                y = (top + r) % n
                if kind in LIME:
                    rgb, hgt, rf = lime_texel(x, r, h, n, kind, proud[k], full, beds[k]["partial"])
                elif kind == "parting":
                    rgb, hgt, rf = L[0], 0.45, 250
                else:
                    over = proud.get(above)
                    rgb, hgt, rf = earth_texel(x, r, h, int(shade[k][x]), bool(crease[k][x]), cracks)
                colour[y, x] = rgb
                height[y, x] = hgt
                rough[y, x] = rf

    laminate(rng, n, tops, shade, colour, height)
    moss(rng, n, tops, shade, colour, height, rough)
    return colour, height, rough


def lime_texel(x, r, h, n, kind, bed, full, partial):
    """A limestone texel: the ledge's lit top strip, a face leaning back from a pale shoulder to a darker foot (lower on
    a weathered block, bitten by teeth of the body tone), joints with a lit edge on their right where the next block
    stands proud, bedding lines, and the odd facet."""
    level = int(bed["level"][x])
    left, right, block = blocks(full, n, r)
    dl, dr = int(left[x]), int(right[x])
    width = dl + dr
    part = bed["parts"][int(block[x]) % len(bed["parts"])]
    hgt = 0.85 - 0.2 * r / max(h - 1, 1) + 0.04 * level
    for at, length, down in partial:
        span = range(0, length) if down else range(h - length, h)
        if x == at % n and r in span:
            return L[0], 0.3, 255
    if dl == 0 and r >= part["open"]:
        # A joint: open and dark from the row it starts at, a hairline of the darker step once it closes.
        return (L[1], 0.6, 240) if r >= part["close"] * h else (L[0], 0.25, 255)
    proudest = level == 2 or level and kind == "massive"
    # The ledge's top surface and its lit shoulder: deeper where it projects, a single row on a flush platy bed.
    strip = 4 if proudest else 2 if kind == "platy" and not level else 3
    if r == 0:
        if bed["notch"][x]:
            return L[0], 0.4, 255
        if bed["gap"][x] or dl <= 1 and part["open"] == 0:
            return L[2], hgt, 210
        return (L[4] if level else L[3]), hgt + 0.03, 200
    lit_part = not part["short"] or dl < part["reach"] * width  # a short shoulder lights only the block's left
    if r == 1 and proudest and not bed["gap"][x] and lit_part:
        return L[4], hgt + 0.02, 200  # the proudest stretches, and the massive bed's whole projecting half
    if r < strip:
        return (L[3] if lit_part else L[2]), hgt, 205
    if x in bed["bedding"] and r == bed["bedding"][x][0] and r < h - 3:
        return (L[0], hgt - 0.1, 250) if bed["bedding"][x][1] else (L[1], hgt - 0.05, 230)
    foot = r >= h - max(2, round(0.35 * h))
    if foot and bed["teeth"][x] and r < h - 1:
        foot = False  # a tooth of the body tone bites into the foot
    step = 1 if foot or part["dim"] else 2  # body limestone 2, the foot and a weathered block's body limestone 1
    if part["edge"] and dl == 1 and part["open"] <= r < 0.5 * h and not foot:
        # The block's left edge catches the light beside the joint, palest at its corner on a proud stretch.
        return (L[4] if level and r < strip + 2 else L[3]), hgt, 210
    if part["facet"] and width >= 14 and not foot:
        ridge = round(part["ridge"] * width) + part["lean"] * ((r + 1) // part["run"] - (h // 2) // part["run"])
        if dl == ridge - 1 and r < 0.5 * h:
            return L[3], hgt + 0.02, 210
        if dl >= ridge:
            return L[1], hgt - 0.08 * (dl - ridge) / max(width - ridge, 1), 220
    return L[step], hgt, 215


def earth_texel(x, r, h, shadow, cool, cracks):
    """An earth texel. Under the limestone: one row of violet-black core, then the overhang's cast shadow (limestone's
    darkest, `shadow` rows). Then the recessed face, and a one-row crease where it meets the ledge below, warm or (where
    `cool`) limestone's darkest. A crack hangs from the core: violet-black through the shadow, the darkest limestone a
    few rows into the face."""
    if h <= 1:
        return L[0], 0.45, 250  # the lens pinched out: a parting
    if r == 0:
        return DEEP, 0.05, 255
    if r == h - 1 and h >= 3:
        return (L[0] if cool else CREASE), 0.4, 245
    # A slightly concave face: 0.4 under the overhang, 0.55 in its middle.
    hgt = 0.4 + 0.15 * np.sin(np.pi * min(r / max(h - 1, 1), 1.0))
    if x in cracks:
        if r <= shadow:
            return DEEP, 0.1, 255
        if r <= shadow + cracks[x] and r < h - 1:
            return L[0], hgt - 0.12, 255
    if r <= shadow:
        # The shadow's first row is limestone's darkest; deeper rows warm into the bed's own umber.
        return (L[0] if r == 1 else PENUMBRA), 0.15 + 0.05 * r, 250
    return L[1], hgt, 235


def laminate(rng, n, tops, shade, colour, height):
    """Warm lenses in each earth bed's lit face: runs two rows tall and 6 to 16 long, a row shorter at the ends of one
    of them so they read as lenses; umber in the face's upper half, tan in its lower, until they cover LENS_SHARE of the
    face. Lone texels the clipping leaves go back to the face."""
    face_rgb = np.array(L[1], dtype=float)
    for k, (kind, _, _) in enumerate(STACK):
        if kind not in SOFT:
            continue
        face = np.zeros((n, n), dtype=bool)
        row_of = {}
        for x in range(n):
            h = int(tops[k + 1][x] - tops[k][x])
            for r in range(int(shade[k][x]) + 1, h - 1):
                y = (int(tops[k][x]) + r) % n
                if np.array_equal(colour[y, x], face_rgb):
                    face[y, x] = True
                    row_of[(y, x)] = (r, h, int(shade[k][x]))
        total = face.sum()
        if total < 8:
            continue
        want = rng.uniform(*LENS_SHARE) * total
        taken = np.zeros((n, n), dtype=bool)
        tone = {}
        for _ in range(60):
            if taken.sum() >= want:
                break
            x0, length = int(rng.integers(0, n)), int(rng.integers(6, 17))
            upper = rng.random() < 0.5
            inset = (int(rng.integers(1, 3)), int(rng.integers(1, 3)))
            short_row = int(rng.integers(0, 2))
            cells = []
            for j in range(length):
                x = (x0 + j) % n
                h = int(tops[k + 1][x] - tops[k][x])
                first = int(shade[k][x]) + 1
                rows = (first, first + 1) if upper else (h - 3, h - 2)
                for i, r in enumerate(rows):
                    if i == short_row and not inset[0] <= j < length - inset[1]:
                        continue
                    cells.append(((int(tops[k][x]) + r) % n, x))
            colour_of = LENSES[0] if upper else LENSES[1]
            near = [((y + dy) % n, (x + dx) % n) for y, x in cells for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0))]
            if any(taken[c] and tone[c] == colour_of for c in near):
                continue  # lenses of one tone stay apart
            for c in cells:
                if face[c] and not taken[c]:
                    taken[c] = True
                    tone[c] = colour_of
        for (y, x), rgb in tone.items():
            same = sum(tone.get(((y + dy) % n, (x + dx) % n)) == rgb for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)))
            if same:
                colour[y, x] = rgb
                height[y, x] += 0.02 if rgb == LENSES[1] else -0.02


def moss(rng, n, tops, shade, colour, height, rough):
    """Six small moss cushions, each on its own ledge, 20 texels or more apart along the tile: 7 to 10 wide and up to
    3 rows tall over the crease and the lit strip (a dome, one row at its ends), their upper left in the lit green and
    the rest in shade green, most with one tongue of 2 to 4 rows down the ledge's face. Then seven to twelve tufts
    tucked into the undercuts, clear of the cushions."""
    ledges = [k for k, s in enumerate(STACK) if s[0] in LIME]
    count = int(rng.integers(CUSHIONS[0], CUSHIONS[1] + 1))
    # Centres spread along the tile, 20 to 24 texels apart (and across the wrap), each on its own ledge.
    gaps = partition(rng, n, 20, n - 20 * (count - 1), count)
    centres = list((np.cumsum([0] + gaps[:-1]) + int(rng.integers(0, n))) % n)
    for k, centre in zip(rng.permutation(ledges), centres):
        w = int(rng.integers(7, 11))
        x0 = int(centre) - w // 2
        tall = 3
        cells = {}
        for dx in range(w):
            # A dome: the end columns one row, the rest up to the cushion's height.
            rows = 1 if dx in (0, w - 1) else 2 if dx in (1, w - 2) or tall == 2 else 3
            for i in range(rows):
                r = -i  # 0 the lit strip, -1 the crease, -2 the face above it
                lit = dx < 0.55 * w and i >= rows - 2
                cells[(r, dx)] = MOSS[1] if lit else MOSS[0]
        if rng.random() < 0.9:
            at = int(rng.integers(1, max(2, w - 2)))
            for row in range(1, int(rng.integers(2, 5)) + 1):
                for c in range(2):
                    cells[(row, at + c)] = MOSS[1] if c == 0 and row <= 1 else MOSS[0]
        for (r, dx), rgb in cells.items():
            x = (x0 + dx) % n
            y = (int(tops[k][x]) + r) % n
            colour[y, x] = rgb
            height[y, x] = 0.95 if r <= 0 else 0.8
            rough[y, x] = 245

    # Tufts tucked into the undercuts, in the cast shadow: shadow green below, lit green over it.
    shapes = [
        [[0, 2, 2, 0, 0], [1, 1, 1, 1, 0], [0, 1, 1, 1, 1]],
        [[2, 2, 2, 0], [1, 1, 1, 1], [0, 1, 1, 0]],
        [[0, 2, 2, 2, 0], [1, 1, 1, 1, 1]],
        [[2, 2, 0, 0], [1, 1, 1, 1], [0, 1, 1, 0]],
    ]
    earths = [i for i, s in enumerate(STACK) if s[0] == "earth" and STACK[i - 1][0] in LIME]
    for e in list(rng.permutation(earths)) + list(rng.permutation(earths))[: int(rng.integers(4, 7))]:
        shape = np.array(shapes[int(rng.integers(0, len(shapes)))])
        for _ in range(30):
            x = int(rng.integers(0, n))
            if all(apart(x, c, n) >= 12 for c in centres):
                break
        centres.append(x + shape.shape[1] // 2)
        for sr in range(shape.shape[0]):
            for sc in range(shape.shape[1]):
                if shape[sr, sc]:
                    xx = (x + sc) % n
                    base = max(int(shade[e][xx]), shape.shape[0])  # the cast shadow's last row, below the core
                    yy = (int(tops[e][xx]) + base - (shape.shape[0] - 1) + sr) % n
                    colour[yy, xx] = MOSS[1] if shape[sr, sc] == 2 else MOSS[0]
                    height[yy, xx] = 0.35
                    rough[yy, xx] = 245
