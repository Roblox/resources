"""Trees, bushes and rocks drawn as clean colour clusters.

Light comes from the top left. Shading is banded with no dithering: each leaf clump is a
sphere cut into ramp bands, and a clump that sits behind another gets a dark crease where
they meet. Outlines are the darkest ramp colour, never black.
"""
from __future__ import annotations

import math

import numpy as np

from canvas import Canvas, rng
from palette import rgb
from sprite import Obj

LIGHT = (-0.62, -0.78)
GR = ["gr0", "gr1", "gr2", "gr3", "gr4", "gr5", "gr6"]
LEAF = ["lf0", "lf1", "lf2", "lf3", "lf4", "lf5", "lf6"]
DARK = ["ld0", "ld1", "ld2", "ld3", "ld4", "ld5"]
ROCK = ["rk0", "rk1", "rk2", "rk3", "rk4", "rk5"]


def _light():
    n = math.hypot(*LIGHT)
    return LIGHT[0] / n, LIGHT[1] / n


def ground_shadow(c, cx, cy, rx, ry, alpha=64):
    c.ellipse(cx, cy, rx, ry, "ink0", alpha)


def clusters(c, clumps, ramp, seed=0, flecks=0.05, lobes=0.09, crease=True):
    """Paint leaf or stone clumps (cx, cy, r) onto c.

    ramp[0] is the outline, ramp[1] the crease under a clump; ramp[2:] are lit bands.
    Clumps lower on screen are nearer the viewer and draw in front.
    """
    h, w = c.h, c.w
    owner = np.full((h, w), -1, int)
    band = np.zeros((h, w), int)
    r = rng("clusters", seed)
    lx, ly = _light()
    bands = len(ramp) - 2
    order = sorted(range(len(clumps)), key=lambda i: (clumps[i][1] + clumps[i][2] * 0.3, clumps[i][0]))
    rank = {i: k for k, i in enumerate(order)}
    for i in order:
        cx, cy, rad = clumps[i]
        n_lobes, phase = r.choice((5, 6, 7)), r.uniform(0, 2 * math.pi)
        reach = rad * (1 + lobes) + 1
        for y in range(max(0, int(cy - reach)), min(h, int(cy + reach) + 1)):
            for x in range(max(0, int(cx - reach)), min(w, int(cx + reach) + 1)):
                dx, dy = x + 0.5 - cx, y + 0.5 - cy
                rr = rad * (1 + lobes * math.sin(n_lobes * math.atan2(dy, dx) + phase))
                if math.hypot(dx, dy) > rr:
                    continue
                nx, ny = dx / rr, dy / rr
                nz = math.sqrt(max(0.0, 1 - nx * nx - ny * ny))
                lit = -(nx * lx + ny * ly) * 0.72 + nz * 0.42
                t = (lit + 0.62) / 1.5
                owner[y, x] = i
                band[y, x] = int(max(0, min(bands - 1, t * bands)))
    if crease:
        base = band.copy()
        for y in range(h):
            for x in range(w):
                j = owner[y, x]
                if j < 0:
                    continue
                for dx, dy in ((0, 1), (1, 0), (-1, 0), (1, 1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and owner[ny, nx] >= 0 and rank[owner[ny, nx]] > rank[j]:
                        band[y, x] = -1
                        if y > 0 and owner[y - 1, x] == j and base[y - 1, x] > 0:
                            band[y - 1, x] = min(band[y - 1, x], max(0, base[y - 1, x] - 2))
                        break
    layer = Canvas(w, h)
    for y in range(h):
        for x in range(w):
            if owner[y, x] >= 0:
                layer.put(x, y, ramp[band[y, x] + 2])
    fr = rng("flecks", seed)
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            k = band[y, x]
            if owner[y, x] >= 0 and 0 < k < bands - 1 and fr.random() < flecks:
                layer.put(x, y, ramp[min(len(ramp) - 1, k + 4)])
                if owner[y + 1, x] == owner[y, x]:
                    layer.put(x, y + 1, ramp[max(1, k + 1)])
    for y in range(h):
        for x in range(w):
            if owner[y, x] >= 0:
                continue
            for dx, dy, col in ((0, -1, ramp[0]), (-1, 0, ramp[0]), (0, 1, ramp[1]), (1, 0, ramp[1])):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and owner[ny, nx] >= 0:
                    layer.put(x, y, col)
                    break
    c.blit(layer, 0, 0)
    return owner


def tuft(c, x, y, size=4, ramp=GR):
    """A clump of grass blades rooted at (x, y), leaning outward."""
    for dx, extra in ((-2, -1), (-1, 0), (0, 1), (1, 0), (2, -1)):
        bh = max(2, size + extra)
        for k in range(bh):
            px = x + dx + int(round(dx * 0.4 * k / bh * 2))
            col = ramp[6] if k == bh - 1 else ramp[5] if k >= bh - 2 else ramp[4] if k >= 1 else ramp[2]
            c.put(px, y - k, col)


def trunk(c, cx, top, base, w, flare=2):
    for y in range(top, base):
        t = (y - top) / max(1, base - top - 1)
        f = 0 if t < 0.55 else int(round((t - 0.55) / 0.45 * flare))
        x0, x1 = int(round(cx - w / 2)) - f, int(round(cx + w / 2)) + f
        for x in range(x0, x1):
            u = (x - x0) / max(1, x1 - x0 - 1)
            col = "w5" if u < 0.2 else "w4" if u < 0.45 else "w3" if u < 0.75 else "w2"
            if 0.15 < u < 0.85 and (x * 5 + y // 4) % 9 == 0:
                col = "w2"
            c.put(x, y, col)
        c.put(x0 - 1, y, "ink2")
        c.put(x1, y, "ink1")
    root_y = base - 1
    for dx in (-(w // 2) - flare - 1, w // 2 + flare):
        c.put(cx + dx, root_y, "w2")
        c.put(cx + dx + (1 if dx > 0 else -1), root_y, "ink1")
    c.hline(int(cx - w / 2) - flare - 1, int(cx + w / 2) + flare, base, "ink1")


def ring(cx, cy, rx, ry, n, rad, jitter, r, start=0.0):
    out = []
    for k in range(n):
        a = start + 2 * math.pi * k / n + r.uniform(-0.25, 0.25)
        out.append((cx + math.cos(a) * rx + r.uniform(-jitter, jitter),
                    cy + math.sin(a) * ry + r.uniform(-jitter, jitter),
                    rad * r.uniform(0.85, 1.1)))
    return out


def crown(w, cx, cy, R, r, stretch=1.0):
    """Clumps for a round broadleaf crown of radius R, taller by `stretch`."""
    clumps = [(cx, cy, R * 0.62)]
    clumps += ring(cx, cy - R * 0.05 * stretch, R * 0.58, R * 0.5 * stretch, 7, R * 0.42, R * 0.06, r)
    clumps += ring(cx, cy - R * 0.3 * stretch, R * 0.28, R * 0.24 * stretch, 3, R * 0.36, R * 0.05, r,
                   start=-math.pi / 2)
    return [(min(w - rad - 1.5, max(rad + 1.5, x)), max(rad * 0.9 + 1, y), rad) for x, y, rad in clumps]


def broadleaf(seed, w, h, ramp=LEAF, fruit=None, R=None, trunk_w=None):
    """A round tree whose crown fills the sprite; about a fifth of the height shows trunk."""
    c = Canvas(w, h)
    r = rng("broadleaf", seed, w, h)
    R = R or (w - 3) / 2.1
    shown = max(6, int(h * 0.17))
    stretch = max(1.0, min(1.4, (h - 3 - shown - 2) / (1.78 * R)))
    cy = h - 3 - shown - 0.9 * R * stretch
    cx = w / 2
    tw = trunk_w or max(4, int(w / 7))
    ground_shadow(c, cx + 1, h - 4, w * 0.36, 3.2)
    trunk(c, cx, int(cy + R * 0.3), h - 3, tw)
    owner = clusters(c, crown(w, cx, cy, R, r, stretch), ramp, seed=seed)
    if fruit:
        placed = 0
        for _ in range(400):
            x, y = r.randrange(3, w - 3), r.randrange(4, int(cy + R * 0.7))
            if owner[y, x] >= 0 and owner[y + 1, x] >= 0 and owner[y, x + 1] >= 0 and placed < fruit[2]:
                if all(abs(x - px) + abs(y - py) > 5 for px, py in getattr(c, "_fruit", [])):
                    c.rect(x, y, 2, 2, fruit[0])
                    c.put(x, y, fruit[1])
                    c.put(x + 1, y + 2, "lf1")
                    c._fruit = getattr(c, "_fruit", []) + [(x, y)]
                    placed += 1
    for tx, size in ((cx - tw / 2 - 3, 4), (cx + tw / 2 + 3, 4), (cx - tw / 2 - 7, 3), (cx + tw / 2 + 7, 3)):
        tuft(c, int(tx), h - 3, size)
    hit = [[int(cx - tw / 2) - 1, h - 9, tw + 2, 6]]
    return Obj(c, hit, tags=["tree"])


def pine(seed, w=32, h=64):
    c = Canvas(w, h)
    r = rng("pine", seed)
    cx = w / 2
    ground_shadow(c, cx + 1, h - 4, w * 0.38, 3.2)
    trunk(c, cx, h - 16, h - 3, 4, flare=1)
    tiers, top, bottom = 5, 2, h - 12
    span = (bottom - top) / (tiers + 0.6)
    clumps = []
    for t in range(tiers):
        y = top + span * (t + 0.9)
        half = 4 + (w * 0.42 - 4) * (t + 1) / tiers
        for k in range(-2, 3):
            clumps.append((cx + k * half * 0.42 + r.uniform(-0.6, 0.6), y + abs(k) * 0.8 + 2,
                           max(3.0, half * 0.46 - abs(k) * 0.3)))
        clumps.append((cx, y - 2, half * 0.5))
    clumps = [(min(w - rad - 1.5, max(rad + 1.5, x)), yy, rad) for x, yy, rad in clumps]
    clusters(c, clumps, DARK, seed=seed + 11, flecks=0.03, lobes=0.16)
    c.put(int(cx), 1, "ld2")
    for tx in (cx - 5, cx + 5):
        tuft(c, int(tx), h - 3, 3)
    return Obj(c, [[int(cx) - 3, h - 8, 6, 5]], tags=["tree"])


def birch(seed, w=32, h=64):
    c = Canvas(w, h)
    r = rng("birch", seed)
    cx = w / 2
    ground_shadow(c, cx + 1, h - 4, w * 0.32, 2.8)
    x0, top = int(cx) - 2, int(h * 0.42)
    for y in range(top, h - 3):
        for x in range(x0, x0 + 4):
            col = "wh3" if x == x0 else "wh2" if x == x0 + 1 else "wh1" if x == x0 + 2 else "bn2"
            if (y * 7 + x * 3) % 11 == 0 or (y % 7 == 0 and x in (x0 + 1, x0 + 2)):
                col = "ink1"
            c.put(x, y, col)
        c.put(x0 - 1, y, "ink2")
        c.put(x0 + 4, y, "ink1")
    R = w * 0.4
    clumps = crown(w, cx, R + 2, R, r)
    clusters(c, clumps, ["lf1", "lf2", "lf3", "lf4", "lf5", "lf6", "au4"], seed=seed + 5, flecks=0.06)
    for tx in (cx - 5, cx + 5):
        tuft(c, int(tx), h - 3, 3)
    return Obj(c, [[x0 - 1, h - 8, 6, 5]], tags=["tree"])


def bush(seed, w=32, h=32, berries=None, ramp=LEAF):
    c = Canvas(w, h)
    r = rng("bush", seed, w)
    ground_shadow(c, w / 2 + 1, h - 3, w * 0.42, 2.6)
    R = w * 0.4
    cx, cy = w / 2, h - R * 0.75 - 3
    clumps = [(cx, cy, R * 0.62)]
    clumps += ring(cx, cy, R * 0.5, R * 0.32, 5, R * 0.46, R * 0.05, r)
    clumps = [(min(w - rad - 1.5, max(rad + 1.5, x)), min(h - rad * 0.5 - 2, y), rad) for x, y, rad in clumps]
    owner = clusters(c, clumps, ramp, seed=seed + 2, flecks=0.06)
    if berries:
        spots = []
        for _ in range(300):
            x, y = r.randrange(2, w - 3), r.randrange(2, h - 5)
            if owner[y, x] >= 0 and owner[y + 1, x] >= 0 and all(abs(x - a) + abs(y - b) > 4 for a, b in spots):
                c.put(x, y, berries[1])
                c.put(x + 1, y, berries[0])
                c.put(x, y + 1, berries[0])
                c.put(x + 1, y + 1, berries[2])
                spots.append((x, y))
                if len(spots) >= max(4, w // 4):
                    break
    for tx in (3, w - 4):
        tuft(c, tx, h - 3, 3)
    hit = [[3, h - int(R * 1.1) - 3, w - 6, int(R * 1.1)]]
    return Obj(c, hit)


def stones(w, h, blocks, ramp=ROCK, seed=0):
    """Faceted stone blocks (cx, base, half_w, height, top_depth), back to front.

    Each block is a rounded box seen from above: a lit top face, a front face lit from the
    left, a dark foot and a crack or two. Returns the layer and an owner map.
    """
    layer = Canvas(w, h)
    owner = np.full((h, w), -1, int)
    face = np.zeros((h, w), int)
    for i, (cx, base, hw, ht, depth) in sorted(enumerate(blocks), key=lambda kv: kv[1][1]):
        top = base - ht
        for y in range(max(0, int(top - 1)), min(h, int(base) + 1)):
            for x in range(max(0, int(cx - hw - 1)), min(w, int(cx + hw) + 2)):
                u = (x + 0.5 - cx) / hw
                v = (y + 0.5 - top) / ht
                if abs(u) > 1 or v < 0 or v > 1:
                    continue
                round_top = 1 - (1 - min(1.0, v / (depth / ht + 0.15))) ** 2
                if abs(u) ** 3 > round_top * (1 - max(0.0, v - 0.82) * 2.5):
                    continue
                owner[y, x] = i
                if v < depth / ht:
                    face[y, x] = 5 if u < -0.15 and v < depth / ht * 0.7 else 4
                else:
                    f = (v - depth / ht) / max(0.01, 1 - depth / ht)
                    face[y, x] = (3 if u < -0.35 else 2 if u < 0.4 else 1) if f < 0.75 else 1
    for y in range(h):
        for x in range(w):
            if owner[y, x] < 0:
                continue
            k = face[y, x]
            if y > 0 and owner[y - 1, x] >= 0 and face[y - 1, x] >= 4 and k <= 3:
                k = max(k, 3)
            if y + 1 < h and owner[y + 1, x] >= 0 and owner[y + 1, x] != owner[y, x] and \
                    blocks[owner[y + 1, x]][1] > blocks[owner[y, x]][1]:
                k = 1
            layer.put(x, y, ramp[k])
    cr = rng("cracks", seed)
    for i, (cx, base, hw, ht, depth) in enumerate(blocks):
        for _ in range(1 + int(hw // 9)):
            x = cx + cr.uniform(-hw * 0.5, hw * 0.5)
            y = base - ht + depth * cr.uniform(0.2, 0.7)
            for _step in range(int(ht * 0.6)):
                ix, iy = int(x), int(y)
                if 0 <= ix < w - 1 and 0 <= iy < h and owner[iy, ix] == i:
                    layer.put(ix, iy, ramp[1])
                    if owner[iy, ix + 1] == i and face[iy, ix + 1] >= 2:
                        layer.put(ix + 1, iy, ramp[min(5, face[iy, ix + 1] + 1)])
                x += cr.choice((-1, 0, 0, 1))
                y += 1
    out = layer.copy()
    for y in range(h):
        for x in range(w):
            if owner[y, x] >= 0:
                continue
            for dx, dy in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and owner[ny, nx] >= 0:
                    out.put(x, y, ramp[0])
                    break
    return out, owner


def rock(seed, w, h, ramp=ROCK, tufts=True, moss=False):
    """A pale boulder: lit flat top, darker front face, cracks, grass at the foot."""
    c = Canvas(w, h)
    r = rng("rock", seed, w, h)
    ground_shadow(c, w / 2 + 1, h - 3, w * 0.46, 2.6, 72)
    base = h - 3
    if w <= 16:
        blocks = [(w / 2, base, w * 0.38, h * 0.62, h * 0.26)]
    elif w <= 32:
        blocks = [(w * 0.42 + r.uniform(-1, 1), base - 2, w * 0.3, h * 0.66, h * 0.24),
                  (w * 0.64, base, w * 0.26, h * 0.46, h * 0.18)]
    else:
        blocks = [(w * 0.5 + r.uniform(-1, 1), base - 4, w * 0.36, h * 0.78, h * 0.26),
                  (w * 0.26, base, w * 0.2, h * 0.5, h * 0.16),
                  (w * 0.72, base - 1, w * 0.22, h * 0.56, h * 0.18)]
    layer, owner = stones(w, h, blocks, ramp, seed)
    if moss:
        mr = rng("moss", seed)
        for _ in range(w * 2):
            x, y = mr.randrange(w), mr.randrange(h)
            if owner[y, x] >= 0 and layer.get(x, y)[:3] in (rgb(ramp[4]), rgb(ramp[5])):
                layer.put(x, y, "mo4" if mr.random() < 0.6 else "mo5")
    c.blit(layer, 0, 0)
    if tufts:
        tuft(c, 3, base, 3)
        tuft(c, w - 4, base, 3)
        if w >= 32:
            tuft(c, w // 2 + 3, base + 1, 2)
    ys = np.nonzero(owner >= 0)[0]
    top = int(ys.min()) if len(ys) else 0
    y0 = top + int((base - top) * 0.4)
    return Obj(c, [[1, y0, w - 2, base - y0]])
