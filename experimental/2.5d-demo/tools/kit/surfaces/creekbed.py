"""Creekbed: the brook's bed, seen through Kit_water. One calm silt tone over most of the bed; pebbles gathered in some
reaches and sparse in others, a quarter of the stones half sunk in the silt and a few lying in touching pairs and
threes; four or five anchor stones, two of them dark, each with gravel nested on its upstream (upper-left) side and a
short tail of sand in its lee, the only sand on the bed; a few patches of algae in the stones' shelter.

Sizes in studs first: an anchor stone is 0.9 to 1.2 studs across (9 to 12 texels), a pebble 0.3 to 0.8 (3 to 8 texels,
half of them 3 or 4). Each is drawn 0.7 to 1.1 times 1.8 as long along image Y, so the low camera's quarter-length depth
shows it round or a little flat, as a stone lies. The water over the bed blues and darkens it, so the bed is mid-dark
and calm: the silt is the mid-tone that fills most of the tile; a pale pebble is a body one step lighter and only one in
three carries a small cap of light; earth and slate pebbles sit below the silt's value. Each stone has one dark crescent
on its lower right, its rim and its shadow in one tone: the dark step of whatever the shadow falls on (dark limestone on
the silt, dark earth on sand). Where two stones touch or lie a texel apart, the joint is that tone.
"""
from __future__ import annotations

import numpy as np

from .common import RAMPS, blobs, waves

TEXELS = 128
SEED = 163
BASE = "Pebble"
TOP = True
ABOUT = "The brook's bed: calm silt with pebbles, a few anchor stones with sand in their lee, and algae, under water."

# A ground motif is drawn this much longer along image Y than along X; each stone draws its own share of it, so
# some lie flatter.
DEPTH = 1.8
FLAT = (0.7, 1.1)

L, E, G, W = RAMPS["limestone"], RAMPS["earth"], RAMPS["grass"], RAMPS["water"]
# The tile's colours, by index: the dark step (rims, shadows on silt, joints, a dark anchor's body); the silt, also the
# shaded crescent inside a pale anchor's rim; a pale stone's body, also the light of a slate pebble and a dark anchor; a
# pale stone's cap of light; the shadow on sand, also an earth pebble's body; the sand, also an earth pebble's light;
# algae and its lit edge; a slate pebble's body (water-worn stone with the water's own cast, lit warm as every light
# turns warm).
TONES = [L[0], L[1], L[2], L[3], E[1], E[2], G[1], G[2], W[1]]
DARK_STEP, SILT, BODY, CAP, SAND_SHADE, SAND, ALGAE, ALGAE_LIT, SLATE = range(len(TONES))

# Each kind of stone: its body, and its light, a cap inset from its rim (tones()). Earth and slate pebbles are the
# darker pebbles: their bodies sit below the silt's value. A dark anchor's body is the dark step, its light a face over
# its upper left.
PALE, EARTH, SLATE_KIND, DARK = range(4)
KINDS = {
    PALE: (BODY, CAP),
    EARTH: (SAND_SHADE, SAND),
    SLATE_KIND: (SLATE, BODY),
    DARK: (DARK_STEP, BODY),
}
# Pebbles by kind (pale, earth, slate); earth and slate only up to 6 wide.
KIND_SHARES = (0.74, 0.2, 0.06)
# A pebble's width by count: half 3 or 4 texels, a third 5 or 6, the rest 7 or 8; the anchors 9 to 12, two of them dark.
WIDTHS = ((3, 4), (5, 6), (7, 8))
WIDTH_SHARES = (0.5, 0.35, 0.15)
ANCHORS = (4, 5)
DARK_ANCHORS = 2
ANCHOR_APART = 34
# The share of the bed under stones; how strongly the stones gather in some reaches (the power on the gathering field:
# 1 even, higher more gathered) and how often one still lies in the sparsest, so no reach is bare; the shares of
# pebbles that lie a single texel from their neighbours and two texels (the rest keep three); the share of pebbles that
# carry a cap of light, of stones sunk in the silt, and of pebbles that bring a touching partner or two.
COVER = 0.24
GATHER = 2
SPARSE = 0.12
GAPS = (0.35, 0.3)
CAPPED = 1 / 3
SUNK = 0.25
PAIRED = 0.07
# Algae: patches by count (about 2 percent of the bed), and each patch's width and length in texels.
ALGAE_PATCHES = 7
ALGAE_SIZE = ((5, 6), (9, 10))


def grow(mask: np.ndarray, square: bool = False) -> np.ndarray:
    """The mask grown by a texel in each of the four directions (all eight with `square`). It lies inside a box with a
    margin, so nothing wraps."""
    out = mask.copy()
    out[1:] |= mask[:-1]
    out[:-1] |= mask[1:]
    out[:, 1:] |= mask[:, :-1]
    out[:, :-1] |= mask[:, 1:]
    if square:
        out[1:, 1:] |= mask[:-1, :-1]
        out[1:, :-1] |= mask[:-1, 1:]
        out[:-1, 1:] |= mask[1:, :-1]
        out[:-1, :-1] |= mask[1:, 1:]
    return out


def shrink(mask: np.ndarray) -> np.ndarray:
    """The mask shrunk by a texel from each of the four directions."""
    return ~grow(~mask)


def shift(mask: np.ndarray, dy: int, dx: int) -> np.ndarray:
    """The tile's mask moved dy texels down and dx right, wrapping."""
    return np.roll(np.roll(mask, dy, 0), dx, 1)


def moved(mask: np.ndarray, dy: int, dx: int) -> np.ndarray:
    """A box's mask moved dy texels down and dx right, without wrapping (what moves out is lost)."""
    out = np.zeros_like(mask)
    h, w = mask.shape
    source = mask[max(-dy, 0) : h - max(dy, 0), max(-dx, 0) : w - max(dx, 0)]
    out[max(dy, 0) : h + min(dy, 0), max(dx, 0) : w + min(dx, 0)] = source
    return out


def stepped(mask: np.ndarray) -> np.ndarray:
    """Clean pixel-art stepping: each row one run, and from the widest row outward each side only moves in, by at most
    two texels a row, so the outline has no notch, bump or reversal."""
    rows = np.nonzero(mask.any(axis=1))[0]
    left = np.array([np.nonzero(mask[r])[0].min() for r in rows])
    right = np.array([np.nonzero(mask[r])[0].max() for r in rows])
    widest = int(np.argmax(right - left))
    for order in (range(widest - 1, -1, -1), range(widest + 1, len(rows))):
        prev = widest
        for i in order:
            left[i] = np.clip(left[i], left[prev], left[prev] + 2)
            right[i] = np.clip(right[i], right[prev] - 2, right[prev])
            prev = i
    out = np.zeros_like(mask)
    for r, a, b in zip(rows, left, right):
        out[r, a : b + 1] = a <= b
    return out


def outline(w: int, h: int, turn: float, power: float = 2.0, margin: int = 3):
    """One stone's mask in a box with a margin: a rounded oval `w` texels wide and `h` long (an ellipse at power 2, a
    fuller water-worn shape above it), turned by `turn` as the camera sees it (image Y squashed by DEPTH), cleaned by an
    opening and a closing and stepped. Returns the mask, each texel's distance from the middle (0) to the rim (1), and
    which way it lies from the middle (+1 lower right)."""
    bh, bw = h + 2 * margin, w + 2 * margin
    iy, ix = np.mgrid[0:bh, 0:bw]
    dx, dy = ix + 0.5 - bw / 2, iy + 0.5 - bh / 2
    a, b, sy = w / 2, h / 2 / DEPTH, dy / DEPTH
    u = (dx * np.cos(turn) + sy * np.sin(turn)) / a
    v = (-dx * np.sin(turn) + sy * np.cos(turn)) / b
    r = (np.abs(u) ** power + np.abs(v) ** power) ** (1 / power)
    mask = r <= 1
    mask = grow(shrink(mask))
    mask = shrink(grow(mask))
    mask = stepped(mask)
    side = (dx / a + dy / (h / 2)) / 2
    return mask, np.clip(r, 0, 1), side


def sink(mask: np.ndarray, share: float) -> np.ndarray:
    """The stone with the lower `share` of its rows under the silt: only its cap shows. The silt laps a texel in at each
    end of the waterline, so the cap meets it in a shallow curve, not a cut."""
    rows = np.nonzero(mask.any(axis=1))[0]
    keep = rows[: max(2, len(rows) - int(round(share * len(rows))))]
    out = np.zeros_like(mask)
    out[keep] = mask[keep]
    last = np.nonzero(out[keep[-1]])[0]
    if len(last) >= 4:
        out[keep[-1], [last[0], last[-1]]] = False
    return out


def oval(bw: int, bh: int) -> np.ndarray:
    """A small filled oval bw x bh, for a stone's light: 2, 4, 4, 4, 4, 2 at 4 x 6."""
    iy, ix = np.mgrid[0:bh, 0:bw] + 0.5
    return ((ix - bw / 2) / (bw / 2)) ** 2 + ((iy - bh / 2) / (bh / 2)) ** 2 <= 1


def spot(inner: np.ndarray, shape: np.ndarray):
    """`shape` placed at the upper-left-most place where it lies wholly inside `inner`, or None."""
    hh, ww = inner.shape
    bh, bw = shape.shape
    best, where = np.inf, None
    for y in range(hh - bh + 1):
        for x in range(ww - bw + 1):
            if not (shape & ~inner[y : y + bh, x : x + bw]).any():
                score = (y + bh / 2) / hh * 0.8 + (x + bw / 2) / ww
                if score < best:
                    best, where = score, (y, x)
    if where is None:
        return None
    out = np.zeros_like(inner)
    y, x = where
    out[y : y + bh, x : x + bw] = shape
    return out


def tones(mask: np.ndarray, side: np.ndarray, w: int, kind: int, capped: bool, sunk: bool):
    """A stone's tone per texel (-1 outside) and which of its texels cast a shadow. The rim, one texel on the lower
    right, is the dark step; with the shadow outside it, one crescent two texels wide. A sunk stone keeps its rim on its
    right side only, and has no rim or shadow along its waterline, where the silt laps over it. A pale, earth or slate
    stone's light is a cap inset a texel from its upper-left rim: an oval on an anchor (with a shaded crescent inside a
    pale one's rim), 2 x 2 on one pebble in three 5 to 8 wide. A dark anchor is the dark step itself, so its rim and
    shadow are one mass, and its light a face over its upper left, where the stone turns to the sun."""
    body_t, light_t = KINDS[kind]
    out = np.where(mask, body_t, -1)
    below = moved(mask, -1, 0)
    below_right = moved(mask, -1, -1)
    rim = mask & ~below_right & (side > 0)
    casts = mask.copy()
    if sunk:
        rim = mask & ~moved(mask, 0, -1) & below & (side > 0)
        casts &= below
    if w >= 9 and kind == PALE:
        two_down = moved(mask, -2, -1)
        out[mask & ~two_down & ~rim & (side > 0.05)] = SILT
    inner = shrink(mask) & ~rim
    if kind == DARK:
        deep = round(w * 0.45)
        out[mask & moved(mask, -deep, -deep)] = light_t
        return out, casts
    light = None
    if w >= 9:
        light = spot(inner, oval(round(w * 0.42), round(w * 0.7)))
    elif w >= 5 and capped:
        light = spot(inner, np.ones((2, 2), dtype=bool))
    if light is not None:
        out[light] = light_t
    out[rim] = DARK_STEP
    return out, casts


def wrapped_free(owner: np.ndarray, y: int, x: int, keep: np.ndarray, allow: int = -1) -> bool:
    """Whether no stone (other than `allow`) lies under `keep` with its box's top left at (y, x), across the wrap."""
    n = owner.shape[0]
    ys, xs = np.nonzero(keep)
    under = owner[(ys + y) % n, (xs + x) % n]
    return not ((under >= 0) & (under != allow)).any()


def apart(points: list, y: int, x: int, n: int, distance: float) -> bool:
    """Whether (y, x) lies at least `distance` texels from every point, across the wrap."""
    for py, px in points:
        dy, dx = abs(y - py), abs(x - px)
        if min(dy, n - dy) ** 2 + min(dx, n - dx) ** 2 < distance**2:
            return False
    return True


def streamer(rng, w: int, h: int) -> np.ndarray:
    """An algae patch about `w` x `h`: a clump and its streamer trailing downstream (image down) and a little right
    with the current, two ovals cleaned to one soft outline."""
    box = np.zeros((h + 6, w + 6), dtype=bool)
    head, _, _ = outline(w, max(4, round(h * 0.6)), rng.uniform(-0.2, 0.2), 2.0, margin=0)
    box[1 : 1 + head.shape[0], 1 : 1 + head.shape[1]] |= head
    tail, _, _ = outline(max(3, w - 2), max(4, round(h * 0.55)), rng.uniform(-0.1, 0.4), 2.0, margin=0)
    oy, ox = 1 + h - tail.shape[0], int(rng.integers(2, 4))
    box[oy : oy + tail.shape[0], ox : ox + tail.shape[1]] |= tail
    return shrink(grow(grow(shrink(box))))


def lee_tail(rng, w: int) -> np.ndarray:
    """The sand an anchor `w` wide drops in its lee: a blunt lens 6 to 9 texels long and over half the stone's width,
    fullest a third of the way down and leaning a little right with the current, stepped clean."""
    length = int(rng.integers(6, 10))
    wide = max(5, round(w * rng.uniform(0.55, 0.7)))
    box = np.zeros((length + 2, wide + 6), dtype=bool)
    for t in range(length):
        f = (t + 0.5) / length
        d = abs(f - 0.35) / (0.65 if f > 0.35 else 0.35)
        half = wide / 2 * np.clip(1 - d**3, 0, 1) ** (1 / 3)
        mid = wide / 2 + 1 + 3.5 * f
        lo, hi = int(round(mid - half)), int(round(mid + half))
        box[t, lo : max(hi, lo + 1)] = True
    return stepped(box)


def paint(rng, n: int):
    # Where the stones gather: a field of patches, 0 to 1 by rank.
    gather = blobs(rng, n, 5) + 0.35 * blobs(rng, n, 9)
    rank = gather.ravel().argsort().argsort().reshape(n, n) / (n * n)

    owner = np.full((n, n), -1)
    tone = np.full((n, n), -1)
    dome = np.zeros((n, n))
    caster = np.zeros((n, n), dtype=bool)
    anchor = np.zeros((n, n), dtype=bool)
    tail = np.zeros((n, n), dtype=bool)
    stones = []  # (centre y, centre x, width, kind) by owner id

    def lay(y, x, mask, r, w, kind, capped, sunk, side):
        """Writes one stone into the tile's maps with its box's top left at (y, x), wrapping; returns its id."""
        shade, casts = tones(mask, side, w, kind, capped, sunk)
        ys, xs = np.nonzero(mask)
        ty, tx = (ys + y) % n, (xs + x) % n
        ident = len(stones)
        owner[ty, tx] = ident
        tone[ty, tx] = shade[ys, xs]
        lift = 0.6 if sunk else 1.0
        dome[ty, tx] = 0.4 + lift * min(0.08 * w, 0.6) * np.sqrt(np.clip(1 - r[ys, xs] ** 2, 0, 1))
        cy, cx = np.nonzero(casts)
        caster[(cy + y) % n, (cx + x) % n] = True
        stones.append(((y + mask.shape[0] // 2) % n, (x + mask.shape[1] // 2) % n, w, kind))
        return ident

    def pebble(w):
        """A pebble's outline `w` wide, its length drawn from FLAT, a little turned; a quarter of all stones (a third of
        those 4 wide or more, as a 3-wide cap would read as a speck) sunk in the silt."""
        h = max(w, int(round(w * DEPTH * rng.uniform(*FLAT))))
        mask, r, side = outline(w, h, rng.uniform(-0.25, 0.25) if w >= 5 else 0.0, 2.0 if w <= 6 else 2.2)
        sunk = w >= 4 and rng.random() < SUNK / 0.75
        if sunk:
            mask = sink(mask, rng.uniform(0.3, 0.4))
        return mask, r, side, sunk

    def kind_of(w):
        kind = int(rng.choice(3, p=KIND_SHARES))
        return PALE if w > 6 else kind

    def beside(host, w, upstream=False):
        """Lays a small pebble touching stone `host` (on its upper-left side with `upstream`), clear of every other
        stone by a texel, so the two share one dark joint. Returns whether it found a place."""
        hy, hx, hw, _ = stones[host]
        mask, r, side, sunk = pebble(w)
        reach = hw // 2 + mask.shape[1] // 2 + 2
        offsets = [(dy, dx) for dy in range(-2 * reach, 2 * reach + 1) for dx in range(-reach, reach + 1)]
        for k in rng.permutation(len(offsets)):
            dy, dx = offsets[k]
            if upstream and not (dy < -hw * 0.4 and dx < hw * 0.3):
                continue
            # A partner lies above or below its host, not level beside it, so a group never lines up in a row.
            if abs(dy) < max(2, hw * 0.5):
                continue
            y, x = hy + dy - mask.shape[0] // 2, hx + dx - mask.shape[1] // 2
            if not wrapped_free(owner, y, x, mask) or not wrapped_free(owner, y, x, grow(mask, True), host):
                continue
            ys, xs = np.nonzero(grow(mask) & ~mask)
            if (owner[(ys + y) % n, (xs + x) % n] == host).sum() < 2:
                continue
            ys, xs = np.nonzero(mask)
            if tail[(ys + y) % n, (xs + x) % n].any():
                continue
            lay(y, x, mask, r, w, kind_of(w), rng.random() < CAPPED, sunk, side)
            return True
        return False

    # The anchor stones first, at least ANCHOR_APART texels from each other across the wrap; two of them dark. Each
    # drops a tail of sand in its lee, below and a little right of its foot.
    count = int(rng.integers(ANCHORS[0], ANCHORS[1] + 1))
    centres, anchors = [], []
    for _ in range(4000):
        if len(centres) == count:
            break
        cy, cx = rng.integers(0, n, 2)
        if not apart(centres, cy, cx, n, ANCHOR_APART):
            continue
        w = int(rng.integers(9, 13))
        h = int(np.clip(round(w * DEPTH * rng.uniform(0.8, 1.0)), 14, 20))
        mask, r, side = outline(w, h, rng.uniform(-0.25, 0.25), rng.uniform(2.1, 2.5))
        y, x = cy - mask.shape[0] // 2, cx - mask.shape[1] // 2
        if not wrapped_free(owner, y, x, grow(grow(mask, True), True)):
            continue
        kind = DARK if len(centres) < DARK_ANCHORS else PALE
        ident = lay(y, x, mask, r, w, kind, True, False, side)
        ys, xs = np.nonzero(mask)
        anchor[(ys + y) % n, (xs + x) % n] = True
        # The lens starts on the stone's last row, which hides its first, so it leaves from under the rim.
        sand = lee_tail(rng, w)
        foot = ys.max()
        right = xs[ys == ys.max()].mean() + w * 0.4
        ty, tx = np.nonzero(sand)
        tail[(ty + y + foot) % n, (tx + x + int(round(right - sand.shape[1] / 2))) % n] = True
        centres.append((cy, cx))
        anchors.append(ident)
    tail &= owner < 0

    # Gravel nested on each anchor's upstream side, two or three small pebbles touching it.
    for ident in anchors:
        for _ in range(int(rng.integers(2, 4))):
            beside(ident, int(rng.integers(3, 5)), upstream=True)

    # The pebbles: their widths drawn by count until their outlines cover the rest of the bed's share, then laid largest
    # first where the gathering field lets them, a texel, two or three clear of their neighbours; a few bring a touching
    # partner or two.
    queue, area = [], (owner >= 0).sum()
    while area < COVER * n * n:
        w = int(rng.choice(WIDTHS[rng.choice(3, p=WIDTH_SHARES)]))
        queue.append((w, pebble(w)))
        area += queue[-1][1][0].sum()
    queue.sort(key=lambda q: -q[1][0].sum())
    for w, (mask, r, side, sunk) in queue:
        gap = rng.choice(3, p=(GAPS[0], GAPS[1], 1 - sum(GAPS))) + 1
        clear = mask
        for _ in range(gap):
            clear = grow(clear, True)
        for _ in range(900):
            cy, cx = rng.integers(0, n, 2)
            if rng.random() > SPARSE + (1 - SPARSE) * rank[cy, cx] ** GATHER:
                continue
            y, x = cy - mask.shape[0] // 2, cx - mask.shape[1] // 2
            ys, xs = np.nonzero(mask)
            if tail[(ys + y) % n, (xs + x) % n].any() or not wrapped_free(owner, y, x, clear):
                continue
            ident = lay(y, x, mask, r, w, kind_of(w), rng.random() < CAPPED, sunk, side)
            if w <= 6 and rng.random() < PAIRED:
                for _ in range(int(rng.integers(1, 3))):
                    beside(ident, int(rng.integers(3, 6)))
            break

    # The ground: one silt tone; sand only in the anchors' lee (sand caught between pebbles came out as specks and
    # slivers at game scale, so the gaps keep the silt); each stone's shadow a texel down and right of its rim (two
    # under an anchor) in the dark step of what it falls on; a joint where two stones lie a texel apart or touch.
    stone = owner >= 0
    joint = ~stone & ((shift(stone, 1, 0) & shift(stone, -1, 0)) | (shift(stone, 0, 1) & shift(stone, 0, -1)))
    sand = tail
    index = np.full((n, n), SILT)
    index[sand] = SAND
    cast = (shift(caster, 1, 1) | shift(caster & anchor, 2, 1)) & ~stone
    index[cast] = np.where(sand[cast], SAND_SHADE, DARK_STEP)
    index[joint] = DARK_STEP
    index[stone] = tone[stone]
    # Two stones that touch: the texel of the upper or left one along the touch takes the joint, unless one side of the
    # touch is already dark.
    for dy, dx in ((1, 0), (0, 1)):
        other = shift(owner, -dy, -dx)
        other_dark = shift(index == DARK_STEP, -dy, -dx)
        touch = stone & (other >= 0) & (other != owner) & (index != DARK_STEP) & ~other_dark
        index[touch] = DARK_STEP

    # Algae: seven patches in the lee of an anchor (beside its sand tail) or of a pebble where the stones gather, over
    # the ground and the stone's rim, lit on their upper left.
    algae = np.zeros((n, n), dtype=bool)
    edge = np.zeros((n, n), dtype=bool)
    gathered = [k for k, (y, x, w, _) in enumerate(stones) if w >= 5 and k not in anchors and rank[y, x] > 0.55]
    hosts = list(rng.permutation(anchors))[:2] + list(rng.permutation(gathered))
    placed = 0
    for k in hosts:
        if placed == ALGAE_PATCHES:
            break
        ys, xs = np.nonzero(owner == k)
        # Unwrapped about the stone's centre, so a stone across the tile's edge finds its own foot.
        cy, cx = stones[k][0], stones[k][1]
        uy, ux = (ys - cy + n // 2) % n - n // 2, (xs - cx + n // 2) % n - n // 2
        low = np.argmax(uy + 0.6 * ux)
        w = int(rng.integers(ALGAE_SIZE[0][0], ALGAE_SIZE[0][1] + 1))
        h = int(rng.integers(ALGAE_SIZE[1][0], ALGAE_SIZE[1][1] + 1))
        patch = streamer(rng, w, h)
        lit = patch & ~moved(patch, 1, 1)
        py, px = np.nonzero(patch)
        # The patch's top left a little above and left of the stone's foot, nudged to where it lies most on the ground
        # (over a rim at most, never a stone's body), so its outline stays whole.
        base_y, base_x = cy + uy[low] - 3, cx + ux[low] - 2 + (4 if k in anchors else 0)
        best = None
        for dy in range(-2, 3):
            for dx in range(-2, 3):
                ty, tx = (py + base_y + dy) % n, (px + base_x + dx) % n
                free = ~stone[ty, tx] | (index[ty, tx] == DARK_STEP)
                score = free.mean() - 0.02 * (abs(dy) + abs(dx))
                if (free.mean() >= 0.9 and not algae[ty, tx].any() and not (anchor[ty, tx]).any()
                        and (best is None or score > best[0])):
                    best = (score, ty, tx, free)
        if best is None:
            continue
        _, ty, tx, free = best
        algae[ty[free], tx[free]] = True
        edge[ty[free & lit[py, px]], tx[free & lit[py, px]]] = True
        placed += 1
    index[algae] = ALGAE
    index[algae & edge] = ALGAE_LIT
    lit_edge = index == ALGAE_LIT
    beside_lit = shift(lit_edge, 1, 0) | shift(lit_edge, -1, 0) | shift(lit_edge, 0, 1) | shift(lit_edge, 0, -1)
    index[lit_edge & ~beside_lit] = ALGAE

    colour = np.array(TONES, dtype=float)[index]

    # The relief: the silt low and nearly flat, the sand a touch raised, shadows and joints dipping, the stones domed by
    # their size (a sunk stone less), the algae a soft lump.
    height = 0.32 + 0.03 * waves(rng, n, 3, 3)
    height[sand] = 0.34
    height[cast] = 0.27
    height[joint] = 0.14
    height = np.where(stone, dome, height)
    height = np.where(algae & ~stone, np.maximum(height, 0.4), height)

    rough = np.full((n, n), 235, dtype=np.uint8)
    rough[stone] = 150
    rough[algae] = 115
    return colour, height, rough
