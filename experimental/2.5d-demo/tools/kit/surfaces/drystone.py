"""Dry-stone wall: Green Hills' Farmstead terrace walls and the towns' retaining walls, the demo's most-seen wall
(it replaces the flat sod bands).

Flat limestone blocks 8 to 20 texels wide and 6 to 11 tall, most 7 to 9 (0.8 to 2 studs by about 0.8: four courses to
a character, as the concepts' terrace walls stand), laid dry in rough courses: each block rests on the highest stone
under it, as a waller lays one, so the courses wander, and its foot settles onto the stones beside that one, so a bed
joint stays a single texel of shadow, two only where a block overhangs. The blocks are pillowed, not sawn: most corners
fall away a texel, the big blocks' now and then two, so where joints cross they open into small dark pockets, as the
concepts' walls do, instead of drawing a mortar grid. Joints are earth's darkest umber, the pockets' and overhangs'
deepest texels timber's darkest, and about two in five head joints close to a hairline of limestone's darkest where
two stones touch. 16 to 22 chinking stones a tile sit in the pockets and in the few wedge-shaped ends: small, dark and
recessed, a shadow over them and a contact line under. Each block is a calm face of the mid-tone: a pale top edge,
a lit cap across its left part, a lit left edge, a darker foot and lower right side, one step of tone jitter, and on
about half the big blocks a chip or two (a darker scar under a lit lip) or a short crack in from the right. Moss
gathers in three or four damp patches, cushions on the stones' tops that overhang the joint and drip at one end. The
wrap's bed joint steps by a row or two, so the tile's edge is no ruler line repeating every 12.8 studs.
"""
from __future__ import annotations

import numpy as np

from .common import RAMPS, blobs, wrap_stamp

TEXELS = 128
SEED = 100
BASE = "Cobblestone"
TOP = False
ABOUT = "Dry-stone wall of pillowed limestone blocks in rough courses, chinked and mossed: terrace and retaining walls."
# The colour map already draws each stone's bevel; the normal map's is kept low so the two do not pillow every face.
STRENGTH = 1.8

LIME = RAMPS["limestone"]
JOINT = RAMPS["earth"][0]
DEEP = RAMPS["timber"][0]  # the deepest shadow, about 3 times darker than a face, where the earth line reads too light
CONTACT = LIME[0]  # two stones touching: a hairline of the stone's own darkest, not the umber of a shadowed gap
MOSS = RAMPS["grass"][1:4]  # underside, body, lit top: the lit step under the face's luma, so moss reads as a cushion

# Course pitches (a course's stone rows plus the bed joint over them), block heights, block widths (plus the head
# joint).
PITCH = (8, 11)
HEIGHT = (6, 11)
JITTER = (-2, -1, -1, 0, 0, 1, 1, 2)  # rows a block's top falls from its course's line, so the courses wander
BLOCK = (9, 21)
DEEP_HEAD = 0.04  # how often a head joint is two texels, in deep shadow
CONTACT_SHARE = 0.4  # how often a head joint closes to a contact line
DEEP_BED = 0.08  # how often a step in the bed under a block stays open a texel, the block overhanging it
STEP = 0.25  # how often a block's top steps down a row along part of its length
LEAN = 0.06  # how often a block leans, one side cut back a texel over half its height
# How often each corner (top left, top right, bottom left, bottom right) falls away a texel: a block 7 rows by 10
# columns or more is pillowed, a smaller one only now and then chamfered; a block 9 by 15 or more rounds a fallen
# corner over two texels (two along the edge, then one) this often.
ROUND = (0.75, 0.7, 0.6, 0.65)
CHAMFER = (0.4, 0.25, 0.1, 0.15)
ROUND_TWO = 0.3
TAPER = 0.1  # how often a top corner of a block 15 or more wide falls away into a wedge, which takes a chinking stone
CHINKS = (16, 23)  # chinking stones a tile, most in the pockets where joints cross
GAPS = 4  # of them, at most this many in the wide gaps left under high-resting blocks
# A block's face is limestone step 2, the mid-tone (lit walls sit at L* 30 to 55); a share of the blocks a step darker
# or lighter, picked by their own jitter and broad patches across the wall, no two touching.
FACE_JITTER = 0.42
FACE_PATCHES = 0.3
DARK_SHARE = 0.1
LIGHT_SHARE = 0.09
DARK_MAX = 90  # texels: no larger stone takes the dark step, so no dark slab beats with the tile
BIG = 120  # texels: no larger stone takes the light step, so no pale slab draws the eye
CHIPS = 0.5  # how often a block 10 or more wide takes a chip or two
CRACKS = 0.15  # how often a block takes a short crack in from its right edge
DAMP = (3, 4)  # damp patches a tile, where the moss gathers
CUSHIONS = (14, 18)
TUFTS = 5
NEAR = 12  # texels: every cushion lies this close to a damp patch's middle


def split(rng, total: int, lo: int, hi: int) -> list[int]:
    """Whole sizes from lo to hi, drawn at random and nudged until they sum to total: a course's blocks."""
    while True:
        sizes = []
        while sum(sizes) < total:
            sizes.append(int(rng.integers(lo, hi + 1)))
        if not len(sizes) * lo <= total <= len(sizes) * hi:
            continue
        while sum(sizes) != total:
            i = int(rng.integers(len(sizes)))
            if sum(sizes) > total and sizes[i] > lo:
                sizes[i] -= 1
            elif sum(sizes) < total and sizes[i] < hi:
                sizes[i] += 1
        return sizes


def runs(flags) -> list[tuple[int, int]]:
    """The runs of True in a row of flags, as (start, end) pairs; the row does not wrap."""
    out, start = [], None
    for i, flag in enumerate(list(flags) + [False]):
        if flag and start is None:
            start = i
        elif not flag and start is not None:
            out.append((start, i))
            start = None
    return out


def boundary(rng, n: int) -> np.ndarray:
    """The wrap's bed joint, a row for each column: runs of 8 to 20 columns, each on another of row 0 and the one or
    two rows above it (rows 127 and 126, written n - 1 and n - 2), so the top course reaches through the wrap and the
    tile's edge is no straight line repeating every 12.8 studs (row 0 holds at most 45 percent of it)."""
    while True:
        rows = np.empty(n, dtype=int)
        start, x, last = int(rng.integers(n)), 0, None
        while x < n:
            run = int(rng.integers(8, 21))
            last = int(rng.choice([r for r in (n, n - 1, n - 2) if r != last]))
            rows[(start + np.arange(x, min(x + run, n))) % n] = last
            x += run
        if 0.25 <= (rows == n).mean() <= 0.45:
            return rows


def outline(rng, h: int, w: int):
    """A block's silhouette in its box: pillowed corners (a texel off most corners of a big block, two then one now and
    then), now and then a stepped top or a leaning side, so the blocks read rough and dry-laid rather than sawn; and on
    a wide block, rarely, a tapered end, a top corner falling away into a wedge, returned as the chinking stone that
    fills it (a mask in the box)."""
    mask = np.ones((h, w), dtype=bool)
    wedges = []
    if h < 4 or w < 4:
        if h >= 2 and w >= 3 and rng.random() < 0.5:
            mask[0, 0 if rng.random() < 0.5 else w - 1] = False
        return mask, wedges
    odds = ROUND if h >= 7 and w >= 10 else CHAMFER
    for (cy, cx), p in zip(((0, 0), (0, w - 1), (h - 1, 0), (h - 1, w - 1)), odds):
        if rng.random() < p:
            mask[cy, cx] = False
            if h >= 9 and w >= 15 and rng.random() < ROUND_TWO:
                mask[cy, cx + (1 if cx == 0 else -1)] = False
                mask[cy + (1 if cy == 0 else -1), cx] = False
    for left in (True, False):
        # A tapered end: the top corner falls away over three or four rows, a texel a row, and a wedge-shaped
        # chinking stone fills it to the block's top, a texel of joint along the slope and under it.
        if h >= 7 and w >= 15 and rng.random() < TAPER and not (wedges and w < 18):
            chink = np.zeros((h, w), dtype=bool)
            size = int(rng.integers(3, 5))
            for r in range(size):
                cut = size + 2 - r
                mask[r, slice(0, cut) if left else slice(w - cut, w)] = False
                if r < size - 1:
                    chink[r, slice(0, cut - 1) if left else slice(w - cut + 1, w)] = True
            wedges.append(chink)
    if h >= 7 and w >= 12 and not wedges and rng.random() < STEP:
        run = int(rng.integers(3, w - 5))
        if rng.random() < 0.5:
            mask[0, :run] = False
        else:
            mask[0, w - run :] = False
    if h >= 7 and rng.random() < LEAN:
        half = h // 2
        if rng.random() < 0.5:
            mask[:half, 0] = False
        else:
            mask[half:, w - 1] = False
    return mask, wedges


def settle_foot(rng, mask: np.ndarray, depth: np.ndarray) -> np.ndarray:
    """Lowers a block's foot onto the stones under it. `depth` holds, for each column of the block and one beyond each
    end, how many rows of joint more than one lie under the block's bearing row. The foot drops by the least depth of
    each column and its two neighbours, so a joint column under it (a head joint of the course below, a rounded
    corner) keeps a texel of joint on each side and no stone touches another; a step narrower than three columns stays
    a small dark pocket, now and then a step stays open as the shadow of an overhang, and a gap three rows deep and
    five columns wide is left whole for a chinking stone."""
    h, w = mask.shape
    drop = np.minimum(np.minimum(depth[:-2], depth[1:-1]), depth[2:])
    for start, end in runs(drop > 0):
        if end - start < 3 or (drop[start:end].max() >= 3 and end - start >= 5):
            drop[start:end] = 0
        elif rng.random() < DEEP_BED:
            drop[start:end] -= 1
    drop[~mask[h - 1]] = 0  # a rounded foot corner stays rounded
    drop = np.maximum(drop, 0)
    grown = np.zeros((h + int(drop.max()), w), dtype=bool)
    grown[:h] = mask
    for c in np.flatnonzero(drop):
        grown[h : h + drop[c], c] = True
    return grown


def layout(rng, n: int):
    """The wall's stones: per texel the stone's id (-1 in a joint) and its place in the stone's box (U, V: -1 to 1,
    left to right and top to bottom), per stone whether it is a chinking stone, and the joint texels that are contact
    lines.

    The courses are laid from the bottom up. Each block rests on the highest stone under its span, one joint above
    it, settles its foot onto the stones beside that one, and reaches for its course's line; the gaps left under
    high-resting blocks, the tapered ends and the pockets where joints cross are chinked. The first course rests on the
    wrap's stepped joint and the last course tops out under it, reaching through the wrap where it dips."""
    ids = np.full((n, n), -1, dtype=int)
    u = np.zeros((n, n))
    v = np.zeros((n, n))
    small = []
    heads = []  # each one-texel head joint: its column and the rows of the block to its right
    edge = boundary(rng, n)
    top = edge + 1  # each column's highest stone row so far, unwrapped; the first course rests on the wrap's joint

    def place(y: int, x: int, mask: np.ndarray, chink: bool) -> None:
        h, w = mask.shape
        sid = len(small)
        small.append(chink)
        box = np.ix_((np.arange(h) + y) % n, (np.arange(w) + x) % n)
        local_v, local_u = np.mgrid[0:h, 0:w]
        for field, value in ((ids, sid), (u, (local_u + 0.5) / w * 2 - 1), (v, (local_v + 0.5) / h * 2 - 1)):
            patch = field[box]
            patch[mask] = value if np.isscalar(value) else value[mask]
            field[box] = patch
        xs = (np.arange(w) + x) % n
        rows = np.where(mask.any(axis=0), mask.argmax(axis=0), h)
        top[xs] = np.minimum(top[xs], y + rows)

    def lay(y: int, left: int, mask: np.ndarray, wedges, bearing: int, thin: bool) -> None:
        """Settles a block's foot (its box's last row on `bearing`), places it and the chinking stones in its
        tapered ends; a thin block (under 5 rows, topping out the last course) counts as a chinking stone."""
        w = mask.shape[1]
        depth = top[(np.arange(-1, w + 1) + left) % n] - 2 - bearing
        place(y, left, settle_foot(rng, mask, depth), thin)
        for wedge in wedges:
            if wedge.sum() >= 4:
                place(y, left, wedge, True)

    while True:
        # The next course's line follows the wall as it stands (the median of its top), so a course never falls behind
        # its line and clips every block to one height, which would draw a straight bed joint across the tile.
        level = int(np.median(top))
        room = level - 2
        last = room <= HEIGHT[1] + 2
        pitch = min(int(rng.integers(PITCH[0], PITCH[1] + 1)), room - HEIGHT[0])
        x = int(rng.integers(0, n))
        for width in split(rng, n, *BLOCK):
            joint = 2 if rng.random() < DEEP_HEAD else 1
            left, w = x + joint, width - joint
            x += width
            xs = (np.arange(w) + left) % n
            bottom = int(top[xs].min()) - 2
            if last:
                # The last course fills to the wrap's joint, reaching through it where it dips; a deep gap takes two
                # stones, one stacked on the other.
                ceiling = edge[xs] + 1 - n
                y = int(ceiling.min())
                h = bottom - y + 1
                if h >= 12:
                    lower = int(rng.integers(max(6, h - 11), min(10, h - 5) + 1))
                    mask, wedges = outline(rng, lower, w)
                    lay(bottom - lower + 1, left, mask, wedges, bottom, False)
                    if joint == 1:
                        heads.append(((left - 1) % n, bottom - lower + 1, bottom))
                    h -= lower + 1
                    bottom -= lower + 1
                if h >= 2:
                    mask, wedges = outline(rng, h, w)
                    below = (np.arange(h)[:, None] + y) >= ceiling[None, :]
                    lay(y, left, mask & below, [wedge & below for wedge in wedges], bottom, h < 5)
                    if joint == 1:
                        heads.append(((left - 1) % n, y, bottom))
                continue
            reach = level - pitch + int(rng.choice(JITTER))
            h = int(np.clip(bottom - reach + 1, *HEIGHT))
            h = min(h, bottom - 3)
            if h >= 2:
                mask, wedges = outline(rng, h, w)
                lay(bottom - h + 1, left, mask, wedges, bottom, False)
                if joint == 1:
                    heads.append(((left - 1) % n, bottom - h + 1, bottom))
        if last:
            break
    chink(rng, ids, place)
    pockets(rng, ids, np.array(small), place, int(rng.integers(*CHINKS)) - sum(small))

    # Contact lines: a share of the one-texel head joints, where a stone stands on each side for three rows or more,
    # and the seat of every chinking stone up to 6 texels wide, the joint under it where it rests on a block (the
    # joints over it and beside it stay shadow, so it reads recessed).
    small = np.array(small)
    wedged = small & (np.array([(ids == s).any(axis=0).sum() for s in range(len(small))]) <= 6)
    gap, up, down = ids < 0, np.roll(ids, 1, 0), np.roll(ids, -1, 0)
    contact = gap & (up >= 0) & (down >= 0) & wedged[up] & ~small[down]
    for col, y0, y1 in heads:
        if rng.random() >= CONTACT_SHARE:
            continue
        rows = np.arange(y0, y1 + 1) % n
        touching = (ids[rows, col] < 0) & (ids[rows, (col - 1) % n] >= 0) & (ids[rows, (col + 1) % n] >= 0)
        for start, end in runs(touching):
            if end - start >= 3:
                contact[rows[start:end], col] = True
    return ids, u, v, small, contact


def chink(rng, ids: np.ndarray, place) -> None:
    """Wedges a small stone into each of up to GAPS of the gaps still open, the widest first: a gap whose inside (the
    joint one texel in from every stone) runs three texels or more along a row takes one stone 2 to 4 texels wide and
    1 or 2 tall, placed along its longest run; the rest of the gap, and every narrower one, stays a dark pocket."""
    n = ids.shape[0]
    gap = ids < 0
    open_ = gap.copy()
    for near in neighbours(gap):
        open_ &= near
    # The open insides, each a 4-connected region, wrapping, and per region its longest run along a row:
    # (length, row, first column).
    region = np.full((n, n), -1, dtype=int)
    found = []
    for y0, x0 in zip(*np.nonzero(open_)):
        if region[y0, x0] >= 0:
            continue
        label, stack, cells = len(found), [(y0, x0)], []
        region[y0, x0] = label
        while stack:
            y, x = stack.pop()
            cells.append((y, x))
            for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
                ny, nx = ny % n, nx % n
                if open_[ny, nx] and region[ny, nx] < 0:
                    region[ny, nx] = label
                    stack.append((ny, nx))
        spans = []
        for y in sorted({c[0] for c in cells}):
            cols = sorted(x for cy, x in cells if cy == y)
            cols = list(unwrap(np.array(cols), n))
            start = cols[0]
            for a, b in zip(cols, cols[1:] + [None]):
                if b != a + 1:
                    spans.append((a - start + 1, y, start % n))
                    start = b
        found.append(max(spans))
    found = [span for span in found if span[0] >= 3]
    found.sort(key=lambda span: span[0] + rng.uniform(0, 2), reverse=True)
    for run, y, x in found[:GAPS]:
        w = int(rng.integers(2, min(4, run) + 1))
        cx = x + int(rng.integers(0, run - w + 1))
        h = 2 if all(open_[(y + 1) % n, (cx + j) % n] for j in range(w)) and rng.random() < 0.5 else 1
        place(y, cx, np.ones((h, w), dtype=bool), True)


def pockets(rng, ids: np.ndarray, small: np.ndarray, place, want: int) -> None:
    """Sets `want` chinking stones, 2 or 3 texels wide and 1 or 2 tall, into the pockets where joints cross: each sits
    on a bed joint over a block (its seat), with a texel of joint over it and on each side, and where the pocket is too
    tight the corners round it are rounded a little further (at most three texels, each within two of its stone's side
    and of its top or foot, so the cut reads as a rounder corner). The sites that cut least, fill most of the pocket
    and hold the larger stone go first, no two within 9 texels."""
    if want <= 0:
        return
    n = ids.shape[0]
    stone = ids >= 0
    block = stone & ~small[np.maximum(ids, 0)]

    def shifted(field, dy, dx):
        """field[y + dy, x + dx] at each (y, x), wrapping."""
        return np.roll(field, (-dy, -dx), (0, 1))

    def near(axis):
        out = np.zeros((n, n), dtype=bool)
        for d in (1, 2, -1, -2):
            other = shifted(ids, *((d, 0) if axis == 0 else (0, d)))
            out |= other != ids
        return out

    cuttable = block & near(0) & near(1)
    free = ~stone | cuttable
    sites = []
    for h, w in ((1, 2), (1, 3), (2, 2), (2, 3)):
        cells = [(dy, dx) for dy in range(h) for dx in range(w)]
        ring = [(-1, dx) for dx in range(w)] + [(dy, -1) for dy in range(h)] + [(dy, w) for dy in range(h)]
        ok = np.ones((n, n), dtype=bool)
        cuts = np.zeros((n, n), dtype=int)
        filled = np.zeros((n, n), dtype=int)
        for dy, dx in cells + ring:
            ok &= shifted(free, dy, dx)
            cuts += shifted(stone, dy, dx)
        for dy, dx in cells:
            filled += shifted(~stone, dy, dx)
        for dx in range(w):
            ok &= shifted(~stone, h, dx) & shifted(block, h + 1, dx)
        ok &= (cuts <= 3) & (filled >= (h * w + 1) // 2)
        score = 2 * cuts - filled - 0.75 * h * w + rng.uniform(0, 1.5, (n, n))
        for y, x in zip(*np.nonzero(ok)):
            sites.append((score[y, x], int(y), int(x), h, w))
    sites.sort()
    taken = []
    for _, y, x, h, w in sites:
        if len(taken) >= want:
            break
        if any(min(abs(y - ty), n - abs(y - ty)) < 9 and min(abs(x - tx), n - abs(x - tx)) < 9 for ty, tx in taken):
            continue
        ys, xs = (np.arange(-1, h + 2) + y) % n, (np.arange(-1, w + 1) + x) % n
        window = ids[np.ix_(ys, xs)]
        if (window[-1, 1:-1] < 0).any() or (window[-2, 1:-1] >= 0).any():
            continue  # a cut nearby took the seat
        # The cut: the window's stone texels, all but its two top corners, which stay with their stones.
        cut = np.ones((h + 1, w + 2), dtype=bool)
        cut[0, 0] = cut[0, -1] = False
        if ((window[:-2] >= 0) & cut & ~cuttable[np.ix_(ys[:-2], xs)]).any():
            continue
        sub = ids[np.ix_(ys[:-2], xs)]
        sub[cut] = -1
        ids[np.ix_(ys[:-2], xs)] = sub
        place(y, x, np.ones((h, w), dtype=bool), True)
        taken.append((y, x))


def unwrap(coords: np.ndarray, n: int) -> np.ndarray:
    """A stone's rows or columns made contiguous where it reaches across the wrap (those under n / 2 moved up by n)."""
    return np.where(coords < n // 2, coords + n, coords) if coords.max() - coords.min() > n // 2 else coords


def neighbours(field: np.ndarray):
    """The texel's neighbour above, below, left and right, wrapping."""
    return np.roll(field, 1, 0), np.roll(field, -1, 0), np.roll(field, 1, 1), np.roll(field, -1, 1)


def rings(ids: np.ndarray, deep: int = 4) -> np.ndarray:
    """How far each texel lies inside its stone, in 4-connected steps: 1 on the stone's edge, 0 in the joints."""
    ring = (ids >= 0).astype(int)
    for k in range(2, deep + 1):
        inner = ring == k - 1
        for near_id, near_ring in zip(neighbours(ids), neighbours(ring)):
            inner &= (near_id == ids) & (near_ring >= k - 1)
        ring[inner] = k
    return ring


def under_top(ids: np.ndarray, deep: int = 3) -> np.ndarray:
    """How many texels of the same stone lie straight above each texel, up to `deep`: 0 on a stone's top edge."""
    depth = np.zeros(ids.shape, dtype=int)
    same = ids >= 0
    for k in range(1, deep + 1):
        same = same & (np.roll(ids, k, 0) == ids)
        depth[same] = k
    return depth


def settle(level: np.ndarray, ids: np.ndarray, passes: int = 3) -> np.ndarray:
    """Folds a stone texel that matches none of its four neighbours into the tone most of its own stone's neighbours
    hold: pixel art is clusters, and a lone texel reads as noise at the game's scale."""
    for _ in range(passes):
        alone = ids >= 0
        for near in neighbours(level):
            alone &= near != level
        if not alone.any():
            break
        votes = np.zeros(level.shape + (8,))
        for near_level, near_id in zip(neighbours(level), neighbours(ids)):
            same = near_id == ids
            for t in range(8):
                votes[..., t] += same & (near_level == t)
        best = votes.argmax(axis=2)
        has = votes.max(axis=2) > 0
        level = np.where(alone & has, best, level)
    return level


def tones(rng, ids: np.ndarray, small: np.ndarray) -> np.ndarray:
    """Each stone's face step: 2, the mid-tone, for most blocks; DARK_SHARE of them a step darker and LIGHT_SHARE a
    step lighter, picked by their own jitter and a little by broad patches, never touching another of the same
    off-step, so the off-tones scatter evenly instead of gathering into blotches that would repeat with the tile; no
    dark step on a block over DARK_MAX texels nor light over BIG. A chinking stone is a step dark."""
    n = ids.shape[0]
    count = len(small)
    stone = ids >= 0
    sid = np.maximum(ids, 0)
    sizes = np.bincount(sid[stone], minlength=count)
    mean = np.bincount(sid[stone], blobs(rng, n, 8)[stone], minlength=count) / np.maximum(sizes, 1)
    score = FACE_PATCHES * mean + rng.normal(0, FACE_JITTER, count)
    touching = [set() for _ in range(count)]
    for shift in ((0, 1), (0, 2), (1, 0), (2, 0), (1, 1), (1, -1)):
        other = np.roll(ids, shift, (0, 1))
        pair = stone & (other >= 0) & (other != ids)
        for a, b in set(zip(ids[pair].tolist(), other[pair].tolist())):
            touching[a].add(b)
            touching[b].add(a)
    face = np.full(count, 2)
    blocks = int((~small).sum())
    picks = ((1, np.argsort(score), DARK_MAX, DARK_SHARE), (3, np.argsort(-score), BIG, LIGHT_SHARE))
    for step, order, largest, share in picks:
        picked = 0
        for s in order:
            if picked >= round(share * blocks):
                break
            if not small[s] and face[s] == 2 and sizes[s] <= largest and all(face[t] != step for t in touching[s]):
                face[s] = step
                picked += 1
    face[small] = 1
    return face


def marks(rng, ids: np.ndarray, u: np.ndarray, v: np.ndarray, ring: np.ndarray, small: np.ndarray):
    """A little stone character on the blocks' faces: on CHIPS of the blocks 10 or more wide a chip, now and then two
    (2 x 1, 3 x 1 or 2 x 2 texels a step dark, and over its left end, a texel further left, a lip of two texels a step
    light, as a flake's scar takes the light on its upper-left rim), in the face's lower right part, as near its edge
    as the bevel allows; and on CRACKS of the blocks a crack 3 to 5 texels long, a step dark, running in from the right
    edge. Returns the dark and the lit texels."""
    n = ids.shape[0]
    dark = np.zeros((n, n), dtype=bool)
    lit = np.zeros((n, n), dtype=bool)
    for s in np.flatnonzero(~small):
        ys, xs = np.nonzero(ids == s)
        width = len(np.unique(xs))
        if width >= 10 and rng.random() < CHIPS:
            for _ in range(2 if rng.random() < 0.2 else 1):
                h, w = [(1, 2), (1, 3), (2, 2)][int(rng.integers(3))]
                spots, edge = [], []
                for y, x in zip(ys, xs):
                    if v[y, x] <= -0.2 or u[y, x] <= -0.3:
                        continue
                    pit = np.ix_((np.arange(h) + y) % n, (np.arange(w) + x) % n)
                    lip = ((y - 1) % n, (np.arange(2) + x - 1) % n)
                    around = np.ix_((np.arange(-1, h + 1) + y) % n, (np.arange(-2, w + 1) + x) % n)
                    inside = (ids[pit] == s).all() and (ring[pit] >= 3).all() and (ids[lip] == s).all()
                    if inside and (ring[lip] >= 2).all() and not (dark[around] | lit[around]).any():
                        spots.append((y, x))
                        if (ring[pit] == 3).any():
                            edge.append((y, x))
                # Nearer the stone's edge where it can be, so the detail gathers at the edges and the face stays calm.
                spots = edge or spots
                if spots:
                    y, x = spots[int(rng.integers(len(spots)))]
                    dark[np.ix_((np.arange(h) + y) % n, (np.arange(w) + x) % n)] = True
                    lit[(y - 1) % n, (np.arange(2) + x - 1) % n] = True
        if rng.random() < CRACKS:
            rows = [y for y in np.unique(ys) if -0.3 < v[y, xs[ys == y][0]] < 0.3]
            if rows:
                y = rows[int(rng.integers(len(rows)))]
                right = int(unwrap(np.flatnonzero(ids[y] == s), n).max()) % n
                length = int(rng.integers(3, 6))
                cols = (right - np.arange(length)) % n
                if (ids[y, cols] == s).all() and not (dark[y, cols] | lit[y, cols]).any():
                    dark[y, cols] = True
    return dark, lit


def mosses(rng, ids: np.ndarray, small: np.ndarray, contact: np.ndarray) -> np.ndarray:
    """Moss gathered into DAMP patches: CUSHIONS cushions on the stones' tops, each within NEAR texels of a patch's
    middle, 4 to 8 wide and 2 or 3 rows down the stone: its lit top overhangs the joint over the stone by a row, its
    body lies on the stone's top rows (lit at its left end), a shaded underside closes it and a drip of a texel or two
    hangs at one end; and a few tufts in the joints near the patches. Returns per texel 0 (none), 1 (underside),
    2 (body) or 3 (lit top)."""
    n = ids.shape[0]
    stone = ids >= 0
    block = stone & ~small[np.maximum(ids, 0)]
    up, down, left, _ = neighbours(ids)
    # The patches' middles, 40 texels apart or more and spread down the tile (24 rows apart), so a wall a few studs
    # tall, which shows a band of the tile, still catches a patch or two.
    centres, count = [], int(rng.integers(DAMP[0], DAMP[1] + 1))
    while len(centres) < count:
        y, x = rng.integers(0, n, 2)
        apart = [(min(abs(y - cy), n - abs(y - cy)), min(abs(x - cx), n - abs(x - cx))) for cy, cx in centres]
        if all(dy >= 24 and np.hypot(dy, dx) >= 40 for dy, dx in apart):
            centres.append((y, x))
    yy, xx = np.mgrid[0:n, 0:n]
    reach = np.full((n, n), np.inf)
    for cy, cx in centres:
        dy, dx = np.abs(yy - cy), np.abs(xx - cx)
        reach = np.minimum(reach, np.hypot(np.minimum(dy, n - dy), np.minimum(dx, n - dx)))
    moss = np.zeros((n, n), dtype=int)
    used = np.zeros((n, n), dtype=bool)
    # A cushion's seat: a run of a block's top row with joint (not a contact line) over it and no chinking stone near.
    chinked = small[np.maximum(ids, 0)] & stone
    near_chink = chinked.copy()
    for near in neighbours(chinked):
        near_chink |= near
    seat = block & (up < 0) & ~np.roll(contact, 1, 0) & ~np.roll(near_chink, 1, 0) & (down == ids)
    want, laid = int(rng.integers(CUSHIONS[0], CUSHIONS[1] + 1)), 0
    for _ in range(3 * want):
        if laid >= want:
            break
        w = int(rng.choice([4, 5, 6, 6, 7, 7, 8, 8]))
        rows = 2 if w <= 5 or rng.random() < 0.25 else 3
        fits = seat & (reach <= NEAR) & (np.roll(ids, -(rows - 1), 0) == ids)
        for k in range(1, w):
            fits &= np.roll(seat, -k, 1) & (np.roll(ids, -k, 1) == ids)
        spots = [(y, x) for y, x in zip(*np.nonzero(fits))
                 if not used[np.ix_((np.arange(-2, rows + 3) + y) % n, (np.arange(-1, w + 1) + x) % n)].any()]
        if not spots:
            continue
        y, x = spots[int(rng.integers(len(spots)))]
        # Drawn with the drip at its right end, then mirrored for about a third: the lit top, lumpy on a wide cushion,
        # over a body lit at its left end, the underside thickening toward the drip end, and the drip hanging a texel
        # or two from that end, so the cushion drapes over the stone's edge rather than standing on a stalk.
        cushion = np.zeros((rows + 2, w), dtype=int)  # the overhang, the rows on the stone, the drip
        cushion[0, 1 : w - 1] = 3
        if w >= 7 and rng.random() < 0.6:
            cushion[0, int(rng.integers(3, w - 3))] = 0
        cushion[1, :] = 2
        cushion[1, : max(2, w // 3)] = 3
        if rows == 3:
            cushion[2, 1:] = 2
        cushion[rows, int(rng.integers(1, max(2, w // 2))) :] = 1
        cushion[rows + 1, w - 1] = 1
        if rng.random() < 0.5:
            cushion[rows + 1, w - 2] = 1
        if rng.random() < 0.35:
            cushion = cushion[:, ::-1]
        wrap_stamp(moss, y - 1, x, cushion)
        laid += 1
        used[np.ix_((np.arange(-1, rows + 2) + y) % n, (np.arange(w) + x) % n)] = True
    joints = np.argwhere(~stone & ~contact & (left >= 0) & (down < 0) & (reach <= NEAR + 4) & ~near_chink)
    tufts = 0
    for k in rng.permutation(len(joints)):
        y, x = joints[k]
        if tufts >= TUFTS:
            break
        if used[np.ix_((np.arange(-2, 3) + y) % n, (np.arange(-2, 3) + x) % n)].any():
            continue
        tufts += 1
        tuft = np.array([[3, 3], [2, 2], [1, 1]]) if rng.random() < 0.5 else np.array([[3, 3, 0], [2, 2, 2], [0, 1, 1]])
        wrap_stamp(moss, y - 1, x - 1, tuft)
        used[np.ix_((np.arange(-1, 3) + y) % n, (np.arange(-1, 3) + x) % n)] = True
    return moss


def paint(rng, n):
    ids, u, v, small, contact = layout(rng, n)
    stone = ids >= 0
    sid = np.maximum(ids, 0)
    count = len(small)
    up, down, left, right = neighbours(ids)
    top_edge = stone & (up != ids)
    left_edge = stone & (left != ids)
    bottom_edge = stone & (down != ids)
    right_edge = stone & (right != ids)
    ring = rings(ids)
    depth = under_top(ids)
    block = stone & ~small[sid]
    chinks = stone & small[sid]

    face = tones(rng, ids, small)
    base = face[sid]
    level = base.copy()
    heights = np.array([(ids == s).any(axis=1).sum() for s in range(count)])

    # A block's face is lit from the upper left: a cap a step lighter on the one or two rows under its top edge across
    # its left part (the second row shorter, and only on a block 9 rows or taller), none on a light block, which is
    # pale enough.
    cap_rows = np.where(heights >= 9, 2, 1)[sid]
    cap_u = rng.uniform(-0.2, 0.3, count)[sid]
    cap = block & (base < 3) & (depth >= 1) & (depth <= cap_rows) & (u < cap_u - 0.35 * (depth - 1)) & ~right_edge
    level = np.where(cap, base + 1, level)

    # The edges: the top edge palest across its left part (round a rounded corner too), a step lighter further on, the
    # face's own tone toward the far corner; the left edge a step lighter down its upper part; the foot and the lower
    # right side a step dark.
    reach_u = rng.uniform(-0.65, 0.25, count)[sid]
    reach_v = rng.uniform(-0.3, 0.6, count)[sid]
    lower = rng.uniform(-0.5, 0.1, count)[sid]
    crest = block & top_edge & (u < reach_u)
    rim = block & top_edge & ~crest & (u < reach_u + 0.4)
    flank = block & left_edge & ~top_edge & (v < reach_v)
    dark = block & (bottom_edge | (right_edge & ~top_edge & (v > lower)))
    level = np.where(rim | flank, np.minimum(base + 1, 3), level)
    level = np.where(crest, np.minimum(base + 2, 4), level)
    level = np.where(dark, base - 1, level)
    level = np.clip(level, 0, 4)
    # 7 marks a joint or a chinking stone, which votes for no block's tone.
    level = settle(np.where(block, level, 7), np.where(block, ids, -1))

    # The faces' chips and cracks, laid after the settling so a scar's lit lip stays a lip.
    scar, lip = marks(rng, ids, u, v, ring, small)
    level = np.where(scar, base - 1, level)
    level = np.where(lip, np.minimum(base + 1, 4), level)

    # A chinking stone: a step dark, recessed, with one texel of the mid-tone at its top left catching the light.
    level = np.where(chinks, 1, level)
    for s in np.flatnonzero(small):
        ys, xs = np.nonzero(ids == s)
        ys, xs = unwrap(ys, n), unwrap(xs, n)
        first = ys == ys.min()
        level[ys.min() % n, xs[first].min() % n] = 2
    level = np.clip(level, 0, 4)

    colour = np.array(LIME, dtype=float)[np.clip(level, 0, len(LIME) - 1)]
    colour[~stone] = JOINT
    colour[contact] = CONTACT

    # Height for the normal map: each face rises from its edge over two texels to a nearly flat front (the colour map
    # draws the bevel already); a scar dips; chinking stones stand back; a contact line is a shallow crack; open joints
    # are deepest.
    dome = 1 - 0.5 * (u**2 + v**2)
    height = np.where(
        small[sid], 0.3 + 0.2 * np.minimum(ring - 1, 1), 0.55 + 0.2 * np.minimum(ring - 1, 2) / 2 + 0.1 * dome
    )
    height = np.where(scar, height - 0.12, height)
    height[~stone] = 0.0
    height[contact] = 0.25

    moss = mosses(rng, ids, small, contact)
    for value in (1, 2, 3):
        colour[moss == value] = MOSS[value - 1]
    height = np.where(moss > 0, np.maximum(height, 0.5 + 0.1 * moss), height)

    # The deepest shadow: an open joint texel in a pocket or a two-deep joint (a 2 x 2 of joint) with joint over it and
    # to its left, the pocket's core, away from the chinking stones, whose shadow over and beside them stays the umber
    # line.
    gap = ~stone & ~contact & (moss == 0)
    square = gap & np.roll(gap, -1, 0) & np.roll(gap, -1, 1) & np.roll(gap, (-1, -1), (0, 1))
    pocket = square | np.roll(square, 1, 0) | np.roll(square, 1, 1) | np.roll(square, (1, 1), (0, 1))
    by_chink = chinks.copy()
    for near in neighbours(chinks):
        by_chink |= near
    deepest = pocket & np.roll(gap, 1, 0) & np.roll(gap, 1, 1) & ~by_chink
    colour[deepest] = DEEP

    rough = np.where(stone, 205, 255)
    rough = np.where(chinks, 215, rough)
    rough = np.where(contact, 225, rough)
    rough = np.where(moss > 0, 235, rough).astype(np.uint8)
    return colour, height, rough
