"""Flagstone: the ground of the town squares and yards. Irregular limestone flags, as the concepts' plazas are laid:
rounded polygons of a jittered Voronoi, each flat in one tone, lit along its far (top) rim and its upper-left corner, a
pale flag shaded along its near (bottom) rim (a dark flag's face meets its joint directly), in thin dark joints that
open into a small pocket where three flags meet, with a little grass in a few of the pockets. The detail sits at the
edges and joints; each face stays flat and calm: no pits, cracks, worn middles, warm or cool flags, and no lit rim down
a flag's side, which read at game scale as dashes, dots, shine, odd stones and a bright tick beside each dark cut.

Sizes in texels, as the camera sees the ground (image Y is world depth). The flags are 14 to 28 texels across and
ASPECT (1.8) times that deep along image Y, as a ground motif is: a median flag about 21 by 40 texels
shows about 71 by 37 pixels on screen. (starter_town's plaza draws its stones nearer 13 by 11 texels, 45 by 10
pixels; ASPECT 1.0 with SPACING 11 lays them 15 by 15 texels, 51 by 14 pixels.) Every distance below is measured in the
flags' own space, where image Y is divided by ASPECT, so a flag is round there and a rim or a joint of 1 unit is 1 texel
across and 1.8 rows deep: a cut (an upright joint) is 1 texel (3.4 pixels on screen; a cut that falls 2 texels across
keeps the one nearer its middle), a joint along X 2 rows (1.9 pixels). A cut is also shallower than a joint along X in
the height (CUT_HEIGHT), so the normal map lights and shades its two sides softly and does not widen it on screen.

The layout: Poisson-disk sites on the tile's torus (no grid, so no hexagons and no slanted courses), a power diagram
of them with a spread of weights (some flags larger, some smaller), the edges bowed a little by a tiling warp, and the
corners rounded by a smooth minimum of the distances to the nearest edges (so the joint widens into a pocket where
three flags meet, as a hand-laid floor's mortar does).
"""
from __future__ import annotations

import numpy as np

from .common import RAMPS, blobs, waves, wrap_stamp

TEXELS = 256
SEED = 135
BASE = "Pavement"
TOP = True
ABOUT = "Irregular limestone flags in thin dark joints with a little grass, for the town squares and yards."

ASPECT = 1.8  # a flag's depth along image Y over its width, as a ground motif is
SPACING = 15.5  # nearest two flags' sites may lie (texels across; the Poisson disk's radius in the flags' space)
WEIGHT = 0.3  # spread of the power diagram's weights, of SPACING squared: a few flags larger, a few smaller
WARP = 0.9  # how far the edges bow (texels in the flags' space)
ROUND = 0.75  # how round a flag's corners are (the smooth minimum's softness, texels in the flags' space)
JOINT = (0.50, 0.55)  # a joint's half-width (flags' space): 1 to 2 texels across a cut, 2 rows along X
LIT_RIM = 1.05  # the lit rim's width (flags' space): 2 rows along the top, 1 texel round an upper-left corner
SHADE_RIM = (1.0, 1.55)  # the shaded rim's width across a side and along the bottom (flags' space): 1 texel, 3 rows
LIGHT = (0.75, 1.0)  # the direction the light travels across the flags (x, y down): from the upper left, a little
# more from the top, so a top rim catches it more than a left one
LIT_FACING, SHADE_FACING = 0.45, -0.45  # how squarely a rim must face toward the light (or away) to be lit (or shaded)
DARK = 0.08  # share of the flags a step darker than the pale mid-tone
CUT_HEIGHT = 0.45  # a cut's height (a joint along X lies at 0, the flags at 0.6): a shallow step either side of it
CLUMPS = 0.18  # share of the spaced pockets with grass (about 19 clumps a tile)
STRANDS, DOMES = 1 / 3, 1 / 5  # shares of the grass that is a strand down a joint, and a full dome

# The colours, by index: limestone 0 to 4, grass 2 to 4.
COLOURS = [RAMPS["limestone"][i] for i in range(5)] + [RAMPS["grass"][i] for i in (2, 3, 4)]
POCKET, JOINT_TONE = 0, 1
G_FOOT, G_BODY, G_TIP = 5, 6, 7
# Each kind of flag (pale, dark): its face, lit rim and shaded rim. A dark flag's shaded rim is its face: a step darker
# it would be the joint's own tone and merge with it into a band twice as deep as a pale flag's.
FACE = np.array([3, 2])
LIT = np.array([4, 3])
SHADE = np.array([2, 2])


def wrapped(d: np.ndarray, period: float) -> np.ndarray:
    """A difference brought into [-period / 2, period / 2), across the tile's wrap."""
    return (d + period / 2) % period - period / 2


def sites(rng, width: float, height: float) -> np.ndarray:
    """Poisson-disk sites (x, y) on a torus width x height: dart throwing until 4,000 darts in a row miss, each site at
    least SPACING from every other across the wrap."""
    out = []
    misses = 0
    while misses < 4000:
        p = rng.uniform((0, 0), (width, height))
        if out:
            d = np.array(out) - p
            d[:, 0] = wrapped(d[:, 0], width)
            d[:, 1] = wrapped(d[:, 1], height)
            if (np.hypot(d[:, 0], d[:, 1]) < SPACING).any():
                misses += 1
                continue
        out.append(p)
        misses = 0
    return np.array(out)


def layout(rng, n: int) -> dict:
    """Each texel's flag (`ids`) and, in the flags' space, its distance into the flag from the joint's middle (`edge`,
    the corners rounded), the inward normal of the nearest edge (`nx`, `ny`), whether it lies where three flags meet
    (`pocket`)."""
    height = n / ASPECT
    pts = sites(rng, n, height)
    weights = rng.uniform(-WEIGHT, WEIGHT, len(pts)) * SPACING**2
    yy, xx = np.mgrid[0:n, 0:n] + 0.5
    px = xx + WARP * waves(rng, n, 4, 3)
    py = yy / ASPECT + WARP * waves(rng, n, 4, 3)
    dx = wrapped(px[None] - pts[:, 0, None, None], n)
    dy = wrapped(py[None] - pts[:, 1, None, None], height)
    power = dx**2 + dy**2 - weights[:, None, None]
    order = np.argsort(power, axis=0)[:4]

    def pick(field: np.ndarray, k: int) -> np.ndarray:
        """At each texel, field's value for its k-th nearest site (0 its own)."""
        return np.take_along_axis(field, order[k : k + 1], 0)[0]

    da = np.stack([pick(dx, 0), pick(dy, 0)])
    pa = pick(power, 0)
    dists, normals = [], []
    for k in (1, 2, 3):
        db = np.stack([pick(dx, k), pick(dy, k)])
        between = db - da  # a's site minus b's: from b toward a, into a's flag
        length = np.maximum(np.hypot(*between), 1e-6)
        dists.append((pick(power, k) - pa) / (2 * length))
        normals.append(between / length)
    dists = np.array(dists)
    soft = np.exp(-(dists - dists[0]) / ROUND)
    edge = dists[0] - ROUND * np.log(soft.sum(0))
    share = soft / soft.sum(0)
    normal = (share[:, None] * np.array(normals)).sum(0)
    normal /= np.maximum(np.hypot(*normal), 1e-6)
    ids = np.unique(order[0], return_inverse=True)[1].reshape(n, n)
    # Where three flags meet, the third edge lies close as well: the corners round there.
    pocket = dists[1] < 2.2 * ROUND
    return {"ids": ids, "edge": edge, "nx": normal[0], "ny": normal[1], "pocket": pocket}


def neighbours(ids: np.ndarray) -> list[set]:
    """Each flag's neighbours across a joint (within 2 texels, so a joint between them does not hide them)."""
    out = [set() for _ in range(ids.max() + 1)]
    for dy, dx in ((0, 1), (0, 2), (1, 0), (2, 0), (3, 0)):
        other = np.roll(np.roll(ids, -dy, 0), -dx, 1)
        for a, b in zip(ids[ids != other], other[ids != other]):
            out[a].add(b)
            out[b].add(a)
    return out


def kinds(rng, ids: np.ndarray) -> np.ndarray:
    """Each flag's kind (0 pale, 1 dark): DARK of the flags, each chosen on its own, except that no two dark flags
    touch, so no group of them draws the eye at the tile's repeat."""
    near = neighbours(ids)
    kind = np.zeros(len(near), dtype=int)
    quota = round(DARK * len(near))
    for flag in rng.permutation(len(near)):
        if quota == 0:
            break
        if kind[flag] or any(kind[other] for other in near[flag]):
            continue
        kind[flag] = 1
        quota -= 1
    return kind


def shifted(mask: np.ndarray, dy: int, dx: int) -> np.ndarray:
    """mask moved by (dy, dx), wrapping: at each texel, the value of the texel (y - dy, x - dx)."""
    return np.roll(np.roll(mask, dy, 0), dx, 1)


def tuft(rng) -> np.ndarray:
    """A low tuft of grass as the camera sees it (colour indices, -1 clear): 3 to 5 texels wide and 4 to 6 deep, its
    two or three blades a texel wide and 2 or 3 tall standing out of the body, lit tips over a body over a shaded
    foot; about 14 by 5 pixels on screen."""
    w, h = int(rng.integers(3, 6)), int(rng.integers(4, 7))
    tall = min(int(rng.integers(2, 4)), h - 2)
    patch = np.full((h, w), -1)
    patch[tall : h - 1] = G_BODY
    patch[h - 1] = G_FOOT
    count = int(rng.integers(2, 4)) if w == 5 else 2
    while True:
        tips = np.sort(rng.choice(w, count, replace=False))
        if np.all(np.diff(tips) > 1):
            break
    for c in tips:
        patch[tall - int(rng.integers(2, tall + 1)) : tall, c] = G_TIP
    return patch[:, ::-1] if rng.random() < 0.5 else patch


def dome(rng) -> np.ndarray:
    """A full clump of grass as the camera sees it (colour indices, -1 clear): 5 to 7 texels wide and 6 to 8 deep, about
    20 by 7 pixels on screen; domed, its tips ragged, lit on its top and left texels, shaded along its foot and
    right."""
    w, h = int(rng.integers(5, 8)), int(rng.integers(6, 9))
    u = (np.arange(w) + 0.5) / w * 2 - 1
    tall = np.clip(np.round(h * (0.5 + 0.5 * np.sqrt(1 - u**2)) + rng.integers(-1, 2, w)).astype(int), 3, h)
    rows = np.arange(h)[:, None]
    mask = rows >= h - tall[None, :]
    patch = np.where(mask, G_BODY, -1)
    above = np.vstack([np.zeros((1, w), dtype=bool), mask[:-1]])
    left = np.hstack([np.zeros((h, 1), dtype=bool), mask[:, :-1]])
    right = np.hstack([mask[:, 1:], np.zeros((h, 1), dtype=bool)])
    upper = rows < h * 0.6
    patch[mask & (~above | (~left & upper))] = G_TIP
    patch[mask & ((rows >= h - 2) | (~right & ~upper))] = G_FOOT
    patch[mask & ~above] = G_TIP
    return patch


def strand(rng, joint: np.ndarray, y: int, x: int) -> list:
    """A strand of grass lying down the joint below the pocket at (y, x): 5 to 8 texels of it, as [(y, x, colour)]: lit
    tips at its top, a shaded foot at its bottom; about 3 by 5 to 7 pixels on screen. Empty when no joint runs down."""
    n = joint.shape[0]
    path, c = [], x
    for r in range(y + 1, y + 1 + int(rng.integers(5, 9))):
        near = [d for d in (c, c - 1, c + 1) if joint[r % n, d % n]]
        if not near:
            break
        c = near[0]
        path.append((r % n, c % n))
    if len(path) < 5:
        return []
    return [(r, c, G_TIP if k < 2 else G_FOOT if k >= len(path) - 2 else G_BODY) for k, (r, c) in enumerate(path)]


def paint(rng, n):
    field = layout(rng, n)
    ids, edge, nx, ny = field["ids"], field["edge"], field["nx"], field["ny"]
    kind = kinds(rng, ids)[ids]

    # Joints: within a half-width of the joint's middle, the half-width wandering slowly between JOINT's ends, so a
    # joint runs 2 rows along X and opens into a pocket at a corner.
    half = JOINT[0] + (JOINT[1] - JOINT[0]) * (blobs(rng, n, 6) * 0.5 + 0.5)
    joint = edge < half
    # A cut that falls two texels across (a run of two in a row, not at a pocket) keeps the texel nearer the joint's
    # middle, and the other joins its flag: 2 texels show 6.8 pixels on screen, the heaviest mark on the tile. Only
    # where the joint stands steeper than about 52 degrees on the image, so the cut stays joined from row to row.
    pair = joint & shifted(joint, 0, -1) & ~shifted(joint, 0, 1) & ~shifted(joint, 0, -2)
    pair &= ~field["pocket"] & ~shifted(field["pocket"], 0, -1) & (np.abs(nx) * ASPECT > 1.3 * np.abs(ny))
    keep_left = edge <= shifted(edge, 0, -1)
    joint &= ~(pair & ~keep_left) & ~shifted(pair & keep_left, 0, 1)
    stone = ~joint
    depth = edge - half  # how far into its flag a texel lies (flags' space)

    # Rims: lit where the edge faces the light (the top and the upper-left corners), shaded where it faces away along
    # the bottom. A side takes neither: a lit texel beside a cut's dark one pairs a 3.4-pixel tick with a 3.4-pixel
    # cut on most flags, and a shaded one doubles the cut's width; the normal map shades a cut's sides softly
    # (CUT_HEIGHT). The width is in the flags' space: a lit rim is 2 rows along the top, the shaded rim 3 rows along
    # the bottom (a pale flag's; a dark flag's is its face, SHADE).
    lx, ly = np.array(LIGHT) / np.hypot(*LIGHT)
    facing = nx * lx + ny * ly
    upright = np.abs(nx) > np.abs(ny) * 1.5  # a side, not the top or bottom
    lit = stone & (facing > LIT_FACING) & (depth < LIT_RIM) & ~upright
    shade_width = SHADE_RIM[0] + (SHADE_RIM[1] - SHADE_RIM[0]) * np.abs(ny)
    shade = stone & ~lit & (facing < SHADE_FACING) & (depth < shade_width) & ~upright
    colour = np.where(lit, LIT[kind], np.where(shade, SHADE[kind], FACE[kind]))

    # The joints in limestone's two darkest steps: the darker where the joint lies in the shadow of the flag beyond it
    # (its top row, under a far flag's foot) and in the pockets; the rest a step lighter, as a cut shows 3.4 pixels
    # wide.
    under_far = joint & shifted(stone, 1, 0)
    dark = (under_far & ~(np.abs(nx) > np.abs(ny))) | (joint & field["pocket"] & (edge < half - 0.6))
    colour = np.where(joint, np.where(dark, POCKET, JOINT_TONE), colour)

    # Grass in CLUMPS of the spaced pockets, in three forms, so no two read alike: a low tuft of blades, a strand down
    # the joint below (a third), and now and then a full dome (a fifth); each spills a texel or two over the flags'
    # rims. Few, as each repeats every 238 pixels down the screen (the tile's depth at the field camera).
    grass = np.full((n, n), -1)
    opening = joint & field["pocket"] & (edge < half - 0.4)
    taken = []
    for y, x in rng.permutation(np.argwhere(opening)):
        apart = (min(abs(y - ty), n - abs(y - ty)) >= 14 or min(abs(x - tx), n - abs(x - tx)) >= 12 for ty, tx in taken)
        if all(apart):
            taken.append((int(y), int(x)))
    chosen = [taken[i] for i in rng.choice(len(taken), int(round(len(taken) * CLUMPS)), replace=False)]
    forms = np.zeros(len(chosen), dtype=int)
    forms[: round(len(chosen) * STRANDS)] = 1
    forms[len(chosen) - round(len(chosen) * DOMES) :] = 2
    for (y, x), form in zip(chosen, rng.permutation(forms)):
        texels = strand(rng, joint, y, x) if form == 1 else []
        for gy, gx, g in texels:
            grass[gy, gx] = max(grass[gy, gx], g)
        if texels:
            continue
        patch_g = dome(rng) if form == 2 else tuft(rng)
        h, w = patch_g.shape
        wrap_stamp(grass, y + 2 - h, x - w // 2 + int(rng.integers(-1, 2)), patch_g)
    tufted = grass >= 0
    colour = np.where(tufted, grass, colour)

    # Height: the flags at one level and the joints along X at another, a cut (a joint steeper than 45 degrees on the
    # image, away from a pocket) a shallow step below the flags, grass standing to the flags' level; so the normal map
    # holds a few facets at the edges and is flat on every flag's face.
    cut = joint & (np.abs(nx) * ASPECT > np.abs(ny)) & ~field["pocket"]
    height = np.where(joint, np.where(cut, CUT_HEIGHT, 0.0), 0.6)
    height = np.where(tufted, 0.6, height)
    rough = np.where(joint, 250, 200)
    rough = np.where(tufted, 235, rough).astype(np.uint8)
    return np.array(COLOURS, dtype=float)[colour], height, rough
