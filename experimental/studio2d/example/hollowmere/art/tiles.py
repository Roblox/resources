"""rpg-terrain.png: 16 px ground tiles, marching-squares overlays and their kit facts.

Overlay config bits: 1 = top-left, 2 = top-right, 4 = bottom-right, 8 = bottom-left corner
inside the terrain. Overlay tiles are transparent outside their terrain, so each terrain
paints on its own ground layer over the base grass or floor.
"""
from __future__ import annotations

import math

from canvas import Canvas, dither, periodic_noise, rng
from palette import rgb

T = 16
COLS, ROWS = 32, 32
EDGE_NOISE = periodic_noise("edge", 16, 4)

LAYOUT = {
    "grass": (0, 0, 8),
    "forest": (0, 1, 6),
    "detail": (0, 2, 12),
    "dirt": 3,
    "sand": 4,
    "cobble": 5,
    "water": 6,          # rows 6, 7, 8 hold animation frames 0, 1, 2
    "cavefloor": (0, 9, 6),
    "cavedetail": (8, 9, 4),
    "rock": 10,
    "wood": (0, 11, 4),
    "deck": (8, 11, 6),
    "wallupper": (0, 12, 5),
    "walllower": (0, 13, 5),
    "wallparts": (8, 12, 9),
    "wallcap": (0, 14, 3),
}
FULL_COL = 16
FULL_VARIANTS = {"dirt": 3, "sand": 3, "cobble": 4, "water": 3, "rock": 3}
DETAIL_NAMES = ["white flowers", "white flowers 2", "yellow flowers", "yellow flowers 2", "pink flowers",
                "pink flowers 2", "tuft", "tuft 2", "pebbles", "pebbles 2", "clover", "leaves"]
WALLPART_NAMES = ["void", "side left", "side right", "corner left", "corner right", "bottom",
                  "bottom left", "bottom right", "threshold"]
DECK_NAMES = ["deck ew north", "deck ew", "deck ew south", "deck ns west", "deck ns", "deck ns east"]


def field(cfg, x, y, noise_amp=0.09):
    tl, tr, br, bl = (cfg >> 0) & 1, (cfg >> 1) & 1, (cfg >> 2) & 1, (cfg >> 3) & 1
    u, v = (x + 0.5) / T, (y + 0.5) / T
    f = tl * (1 - u) * (1 - v) + tr * u * (1 - v) + br * u * v + bl * (1 - u) * v
    fu = (tr - tl) * (1 - v) + (br - bl) * v
    fv = (bl - tl) * (1 - u) + (br - tr) * u
    if 0 < cfg < 15:
        f += noise_amp * (EDGE_NOISE(x, y) - 0.5) * 2 * math.sin(math.pi * u) * math.sin(math.pi * v)
    gx, gy = fu / T, fv / T
    g = math.hypot(gx, gy)
    d = (f - 0.5) / max(g, 1 / 64) if 0 < cfg < 15 else (99 if cfg == 15 else -99)
    return d, (gx / g if g else 0.0), (gy / g if g else 0.0)


def speckle(c, seed, base, marks, density):
    r = rng(seed)
    for y in range(T):
        for x in range(T):
            roll = r.random()
            acc = 0.0
            col = base
            for name, p in marks:
                acc += p * density
                if roll < acc:
                    col = name
                    break
            c.put(x, y, col)


def grass(variant, forest=False):
    """A flat base with a few marks; variety comes from the detail decals, not noise."""
    c = Canvas(T, T)
    base, dark, light = (("fg3", "fg2", "fg4") if forest else ("gr4", "gr3", "gr5"))
    c.rect(0, 0, T, T, base)
    r = rng("grass", forest, variant)
    for _ in range(2 + variant % 3):
        c.put(r.randrange(T), r.randrange(T), dark)
    for _ in range(1 + variant % 2):
        c.put(r.randrange(T), r.randrange(T), light)
    for _ in range(variant % 3):
        x, y = r.randrange(1, T - 1), r.randrange(1, T)
        c.put(x, y, dark)
        c.put(x - 1, y - 1, light)
        c.put(x + 1, y - 1, light)
    if forest:
        for _ in range(2):
            x, y = r.randrange(T), r.randrange(T)
            c.put(x, y, r.choice(["w4", "au2", "dt3"]))
    return c


def detail(index):
    c = Canvas(T, T)
    r = rng("detail", index)
    kind = DETAIL_NAMES[index]

    def flower(x, y, petal, shade, centre):
        c.put(x, y + 2, "gr2")
        c.put(x - 1, y + 3, "gr3")
        c.put(x + 1, y + 3, "gr3")
        c.put(x, y + 3, "gr2")
        for dx, dy, col in ((0, -1, petal), (-1, 0, petal), (1, 0, shade), (0, 1, shade)):
            c.put(x + dx, y + dy, col)
        c.put(x, y, centre)

    def sprig(x, y, n):
        for k in range(n):
            c.put(x - k, y - k, "gr5" if k < n - 1 else "gr6")
            c.put(x + k + 1, y - k, "gr5" if k < n - 1 else "gr6")
        c.put(x, y + 1, "gr3")
        c.put(x + 1, y + 1, "gr3")

    if "flowers" in kind:
        petal, shade, centre = {"white": ("wh3", "wh1", "au4"), "yellow": ("au4", "au3", "f2"),
                                "pink": ("pk3", "pk2", "au4")}[kind.split()[0]]
        spots = [(4, 4), (11, 5), (6, 10), (12, 11), (2, 8)]
        r.shuffle(spots)
        for x, y in spots[: 2 + index % 2]:
            flower(x + r.randrange(-1, 2), y + r.randrange(-1, 2), petal, shade, centre)
    elif kind.startswith("tuft"):
        for x0, y0 in [(5, 9), (11, 13)][: 1 + index % 2]:
            for dx, extra in ((-2, -1), (-1, 0), (0, 1), (1, 0), (2, -1)):
                bh = 4 + extra
                for k in range(bh):
                    px = x0 + dx + int(round(dx * 0.4 * k / bh * 2))
                    c.put(px, y0 - k, "gr6" if k == bh - 1 else "gr5" if k >= bh - 2 else "gr3")
    elif kind.startswith("pebbles"):
        for x0, y0 in [(4, 5), (10, 9), (6, 12)][: 2 + index % 2]:
            c.put(x0, y0, "cbl5")
            c.put(x0 + 1, y0, "cbl4")
            c.put(x0, y0 + 1, "cbl3")
            c.put(x0 + 1, y0 + 1, "cbl2")
            c.hline(x0, x0 + 1, y0 + 2, "gr2")
    elif kind == "clover":
        for x0, y0 in [(4, 6), (10, 11)]:
            sprig(x0, y0, 3)
    elif kind == "leaves":
        for _ in range(5):
            x, y = r.randrange(2, 13), r.randrange(2, 14)
            col, dark = r.choice([("au3", "au2"), ("w5", "w3"), ("rf4", "rf2"), ("au4", "au2")])
            c.put(x, y, col)
            c.put(x + 1, y, col)
            c.put(x + 1, y + 1, dark)
    return c


STRATA = [(x * 5 + (x * x) % 3) % 7 for x in range(T)]


def rock_face(x, y, d):
    """Torch-lit cliff face below a rock edge: pale lip, vertical strata, a dark foot."""
    if d < 1.2:
        return "st1"
    if d < 2.4:
        return "st2"
    if d > 7.0:
        return "st5"
    band = STRATA[x]
    if band == 0:
        return "st2"
    if (y + band) % 9 == 0:
        return "st2"
    return "st4" if band in (1, 4) else "st3"


def overlay(kind, cfg, frame=0, variant=0):
    """One marching-squares tile; transparent outside the terrain."""
    c = Canvas(T, T)
    r = rng(kind, cfg, variant)
    stone = cobble_cells(variant)
    lumps = rock_lumps(variant)
    for y in range(T):
        for x in range(T):
            d, nx, ny = field(cfg, x, y)
            top_edge = ny > 0.35      # terrain lies below this pixel's boundary
            bottom_edge = ny < -0.35  # terrain lies above
            if kind == "dirt":
                if d >= 0:
                    col = "dt2"
                    roll = r.random()
                    if roll < 0.03:
                        col = "dt1"
                    elif roll < 0.08:
                        col = "dt3"
                    if top_edge and d < 1.0 + BLADES[x]:
                        col = "gr3" if d < BLADES[x] else "gr2"
                    elif top_edge and d < 2.0 + BLADES[x]:
                        col = "dt1"
                    elif d < 1.0:
                        col = "dt1"
                    c.put(x, y, col)
                elif d >= -1.0:
                    c.put(x, y, "gr5" if bottom_edge else "gr2")
            elif kind == "sand":
                if d >= 0:
                    col = "s2"
                    roll = r.random()
                    if roll < 0.04:
                        col = "s1"
                    elif roll < 0.09:
                        col = "s3"
                    if d < 1.0:
                        col = "s1"
                    c.put(x, y, col)
                elif d >= -1.0:
                    c.put(x, y, "gr2")
            elif kind == "cobble":
                if d >= 0:
                    col = stone(x, y)
                    if d < 1.0:
                        col = "cbl1"
                    elif bottom_edge and d < 2.0 and col in ("cbl1", "cbl2"):
                        col = "cbl0"
                    c.put(x, y, col)
                elif d >= -1.0:
                    c.put(x, y, "cbl0" if bottom_edge else "gr2")
            elif kind == "water":
                if d >= 0:
                    depth = d
                    if top_edge:
                        if d < 1.0:
                            c.put(x, y, "dt3")
                            continue
                        if d < 3.2:
                            c.put(x, y, "dt1" if d < 2.4 else "dt0")
                            continue
                        depth = d - 3.2
                    foam = 1.1 + 0.5 * math.sin(2 * math.pi * frame / 3 + x * 0.4)
                    if depth < foam:
                        col = "wa7"
                    elif depth < foam + 1.6:
                        col = "wa5"
                    elif depth < 4.5:
                        col = "wa4" if dither(x, y, 0.5) else "wa3"
                    else:
                        col = "wa2" if r.random() < 0.035 else "wa3"
                    c.put(x, y, col)
                elif d >= -1.0 and bottom_edge:
                    c.put(x, y, "dt1")
            elif kind == "rock":
                if d >= 0:
                    if bottom_edge and d < 8.0:
                        col = rock_face(x, y, d)
                    elif d < 1.0:
                        col = "st0"
                    elif top_edge and d < 2.2:
                        col = "st4"
                    else:
                        col = lumps(x, y)
                    c.put(x, y, col)
                elif d >= -4.0 and bottom_edge:
                    if d >= -1.0:
                        c.put(x, y, "st0")
                    elif d >= -2.5 or dither(x, y, 0.5):
                        c.put(x, y, "cb0")
    if kind == "water":
        sparkle(c, cfg, variant, frame)
    return c


DEEP = {tuple(rgb(n)) for n in ("wa2", "wa3", "wa4")}


def sparkle(c, cfg, variant, frame):
    r = rng("sparkle", cfg, variant)
    dashes = [(r.randrange(T), r.randrange(2, 14), r.choice((2, 3))) for _ in range(2 + (cfg == 15))]
    for i, (x0, y0, n) in enumerate(dashes):
        if (i + frame) % 3 == 2:
            continue
        x0 = (x0 + frame) % T
        for k in range(n):
            x = (x0 + k) % T
            if c.a[y0, x, 3] and tuple(int(v) for v in c.a[y0, x, :3]) in DEEP:
                c.put(x, y0, "wa6" if k == n // 2 else "wa5")
                if k == n // 2 and y0 + 1 < T and tuple(int(v) for v in c.a[y0 + 1, x, :3]) in DEEP:
                    c.put(x, y0 + 1, "wa4")


BLADES = [((x * 7 + 3) % 5 < 2) * (1 + (x * 3) % 2) for x in range(T)]


def cobble_cells(variant):
    """Rounded pale stones on a jittered 3 x 3 grid that tiles every 16 px."""
    r = rng("cobble", variant)
    seeds = []
    for gy in range(3):
        for gx in range(3):
            seeds.append((((gx + 0.5) * T / 3 + (gy % 2) * 2.6 + r.uniform(-0.8, 0.8)) % T,
                          (gy + 0.5) * T / 3 + r.uniform(-0.8, 0.8)))

    def offset(px, py, sx, sy):
        return ((px - sx + T / 2) % T) - T / 2, ((py - sy + T / 2) % T) - T / 2

    def at(x, y):
        px, py = x + 0.5, y + 0.5
        ds = sorted((math.hypot(*offset(px, py, sx, sy)), i, sx, sy) for i, (sx, sy) in enumerate(seeds))
        (d1, i, sx, sy), (d2, *_rest) = ds[0], ds[1]
        gap = d2 - d1
        if gap < 0.9:
            return "cbl1"
        ox, oy = offset(px, py, sx, sy)
        s = ox + oy
        if gap < 1.9 and s > 0:
            return "cbl2"
        if s < -2.6:
            return "cbl5"
        if s < -0.6:
            return "cbl4"
        return "cbl3" if s < 2.4 else "cbl2"

    return at


def rock_lumps(variant):
    """Dark rock mass seen from above: four 8 px lumps per tile with cracks, tiling every 16 px."""
    r = rng("lumps", variant)
    seeds = [(((gx + 0.5) * T / 2 + (gy % 2) * 3 + r.uniform(-1.2, 1.2)) % T,
              (gy + 0.5) * T / 2 + r.uniform(-1.2, 1.2)) for gy in range(2) for gx in range(2)]

    def offset(px, py, sx, sy):
        return ((px - sx + T / 2) % T) - T / 2, ((py - sy + T / 2) % T) - T / 2

    dark = {i for i in range(4) if r.random() < 0.45}
    breaks = periodic_noise("lumpcrack", 16, 4)

    def at(x, y):
        px, py = x + 0.5, y + 0.5
        ds = sorted((math.hypot(*offset(px, py, sx, sy)), i, sx, sy) for i, (sx, sy) in enumerate(seeds))
        (d1, i, sx, sy), (d2, *_rest) = ds[0], ds[1]
        gap = d2 - d1
        if gap < 0.8 and breaks(x, y) > 0.35:
            return "st1"
        ox, oy = offset(px, py, sx, sy)
        s = ox + oy
        if gap < 1.4 and s > 1:
            return "st1"
        if s < -4.2 and i not in dark:
            return "st3"
        return "st1" if i in dark and gap < 2.2 and s > 0 else "st2"

    return at


def cave_floor(variant):
    c = Canvas(T, T)
    speckle(c, ("cave", variant), "cb1", [("cb2", 0.015), ("cb0", 0.01)], 1.0)
    r = rng("cavepeb", variant)
    for _ in range(variant % 2):
        x, y = r.randrange(1, 14), r.randrange(1, 14)
        c.put(x, y, "st3")
        c.put(x + 1, y, "st2")
        c.put(x, y + 1, "st1")
    return c


def cave_detail(index):
    c = Canvas(T, T)
    r = rng("cavedetail", index)
    if index == 0:
        for x0, y0 in [(3, 4), (9, 8), (5, 12)]:
            c.put(x0, y0, "st4")
            c.put(x0 + 1, y0, "st3")
            c.put(x0 + 1, y0 + 1, "st1")
    elif index == 1:
        c.ellipse(8, 9, 5, 2.5, "wa2")
        c.ellipse(7, 8.6, 3, 1.4, "wa3")
        c.put(6, 8, "wa5")
    elif index == 2:
        pts = [(3, 3), (5, 5), (6, 8), (9, 9), (12, 12)]
        for (ax, ay), (bx, by) in zip(pts, pts[1:]):
            c.line(ax, ay, bx, by, "st0")
    else:
        for x0, y0 in [(4, 6), (10, 10)]:
            c.rect(x0, y0, 3, 1, "bn3")
            c.put(x0 - 1, y0 - 1, "bn2")
            c.put(x0 + 3, y0 + 1, "bn2")
            c.put(x0 + 1, y0 + 1, "bn1")
    return c


PLANK_EDGES = (0, 5, 10, T)


def wood(variant):
    """Floor: three vertical boards per tile, a dark seam and a lit edge on each, staggered butt joints."""
    c = Canvas(T, T)
    r = rng("wood", variant)
    for i in range(3):
        x0, x1 = PLANK_EDGES[i], PLANK_EDGES[i + 1]
        joint = (variant * 7 + i * 6 + 4) % T
        for y in range(T):
            c.put(x0, y, "fl2")
            c.put(x0 + 1, y, "fl4")
            for x in range(x0 + 2, x1):
                roll = r.random()
                c.put(x, y, "fl4" if roll < 0.03 else "fl2" if roll < 0.05 else "fl3")
        c.hline(x0 + 1, x1 - 1, joint, "fl2")
        c.hline(x0 + 2, x1 - 1, (joint + 1) % T, "fl4")
    return c


def deck(index):
    c = Canvas(T, T)
    ew = index < 3
    for y in range(T):
        for x in range(T):
            a = x if ew else y
            k = a % 4
            col = "w4" if k in (1, 2) else ("w5" if k == 0 else "w2")
            c.put(x, y, col)
    for p in range(0, T, 4):
        if ew:
            c.put(p + 1, 2, "w1")
            c.put(p + 1, 13, "w1")
        else:
            c.put(2, p + 1, "w1")
            c.put(13, p + 1, "w1")
    edge = index % 3
    if edge == 0:
        if ew:
            c.rect(0, 0, T, 2, "w2")
            c.hline(0, T - 1, 0, "w1")
        else:
            c.rect(0, 0, 2, T, "w2")
            c.vline(0, 0, T - 1, "w1")
    elif edge == 2:
        if ew:
            c.rect(0, T - 3, T, 2, "w2")
            c.hline(0, T - 1, T - 1, "w0")
        else:
            c.rect(T - 2, 0, 2, T, "w2")
            c.vline(T - 1, 0, T - 1, "w0")
    return c


BASEBOARD = 28


def stone_face(x, y, variant):
    """Blue-grey block wall over both wall rows (y 0..31): shadow under the cap, 5 px courses,
    staggered joints, lit top-left block edges, a cream baseboard from BASEBOARD down."""
    if y == 0:
        return "wst0"
    if y >= BASEBOARD:
        return ("wst1", "cbl5", "cbl4", "cbl2")[y - BASEBOARD]
    course, line = divmod(y - 1, 5)
    if line == 0:
        return "wst1"
    offset = (course * 6 + 3) % T
    joints = (offset, (offset + 7) % T)
    if x in joints:
        return "wst1"
    block = sum(1 for j in joints if j < x)
    tone = (course * 31 + block * 17 + variant * 7) % 10
    body = "wst2" if tone < 2 else "wst4" if tone == 9 else "wst3"
    if line == 1 or (x - 1) % T in joints:
        return "wst4" if body != "wst4" else "wst5"
    if line == 4:
        return "wst2"
    return body


def wall_upper(variant):
    c = Canvas(T, T)
    for y in range(T):
        for x in range(T):
            c.put(x, y, stone_face(x, y, variant))
    if variant == 2:  # window: wooden frame, blue glass, a sill
        c.rect(3, 3, 10, 10, "w1")
        c.rect(4, 4, 8, 8, "bt3")
        c.rect(4, 4, 8, 2, "bt4")
        c.vline(7, 4, 11, "w2")
        c.vline(8, 4, 11, "w3")
        c.hline(4, 11, 8, "w2")
        c.put(5, 6, "bt5")
        c.put(6, 5, "bt5")
        c.put(10, 10, "bt2")
        c.put(11, 9, "bt2")
        c.hline(2, 13, 13, "cbl4")
        c.hline(2, 13, 14, "cbl2")
    elif variant == 3:  # shelf with jars
        c.hline(2, 13, 10, "w3")
        c.hline(2, 13, 11, "w1")
        for x0, col in ((3, "re3"), (7, "bt4"), (10, "au3")):
            c.rect(x0, 7, 2, 3, col)
            c.put(x0, 6, "cbl4")
            c.put(x0, 7, "cbl5")
    elif variant == 4:  # framed picture
        c.rect(4, 3, 8, 8, "au1")
        c.rect(5, 4, 6, 6, "bt4")
        c.rect(5, 7, 6, 3, "gr4")
        c.put(9, 5, "au4")
        c.hline(5, 10, 10, "gr2")
    return c


def wall_lower(variant):
    c = Canvas(T, T)
    for y in range(T):
        for x in range(T):
            c.put(x, y, stone_face(x, y + T, variant))
    return c


def wall_cap(variant):
    """Top of the back wall seen from above: outline, dotted lip, cream band, wooden beam."""
    c = Canvas(T, T)
    for x in range(T):
        c.put(x, 0, "ink1")
        c.put(x, 1, "cbl5" if x % 2 else "cbl3")
        c.put(x, 2, "cbl5")
        c.vline(x, 3, 10, "cbl4")
        c.put(x, 11, "cbl3")
        c.put(x, 12, "w3")
        c.vline(x, 13, 14, "w2")
        c.put(x, 15, "w1")
    if variant == 1:
        c.put(5, 6, "cbl3")
        c.put(6, 7, "cbl3")
    elif variant == 2:
        c.put(11, 13, "w1")
        c.put(3, 14, "w3")
    return c


def band(c, x0, y0, w, h, vertical, inner_first):
    """Cream wall top seen from above, outlined toward the void, shaded toward the floor."""
    span = w if vertical else h
    for k in range(span):
        i = k if inner_first else span - 1 - k
        for m in range(h if vertical else w):
            x, y = (x0 + k, y0 + m) if vertical else (x0 + m, y0 + k)
            col = "cbl2" if i == 0 else "ink1" if i == span - 1 else ("cbl5" if (x + y) % 2 else "cbl3") \
                if i == span - 2 else "cbl4"
            c.put(x, y, col)


def wall_part(index):
    c = Canvas(T, T)
    name = WALLPART_NAMES[index]
    c.rect(0, 0, T, T, "ink0")
    r = rng("void", index)
    for _ in range(5):
        c.put(r.randrange(T), r.randrange(T), "ink1")
    if name in ("side left", "corner left"):
        band(c, T - 6, 0, 6, T, vertical=True, inner_first=False)
    elif name in ("side right", "corner right"):
        band(c, 0, 0, 6, T, vertical=True, inner_first=True)
    elif name == "bottom":
        band(c, 0, 0, T, 6, vertical=False, inner_first=True)
    elif name == "bottom left":
        band(c, T - 6, 0, 6, 6, vertical=False, inner_first=True)
        c.vline(T - 6, 0, 5, "ink1")
    elif name == "bottom right":
        band(c, 0, 0, 6, 6, vertical=False, inner_first=True)
        c.vline(5, 0, 5, "ink1")
    elif name == "threshold":
        c = wood(1)
        for y, col in ((11, "fl2"), (12, "fl2"), (13, "fl1"), (14, "fl0"), (15, "ink1")):
            for x in range(T):
                if y >= 13 or (x + y) % 2:
                    c.put(x, y, col)
    if name in ("corner left", "corner right"):
        x0 = T - 6 if name == "corner left" else 0
        c.hline(x0, x0 + 5, 0, "ink1")
    return c


def quadrant_shapes(cfg):
    """Collision rectangles (tile pixels, top-left origin) for the corners inside the terrain."""
    tl, tr, br, bl = (cfg >> 0) & 1, (cfg >> 1) & 1, (cfg >> 2) & 1, (cfg >> 3) & 1
    rects = []
    used = set()
    if tl and tr:
        rects.append((0, 0, 16, 8)); used |= {"tl", "tr"}
    if bl and br:
        rects.append((0, 8, 16, 8)); used |= {"bl", "br"}
    if tl and bl and "tl" not in used and "bl" not in used:
        rects.append((0, 0, 8, 16)); used |= {"tl", "bl"}
    if tr and br and "tr" not in used and "br" not in used:
        rects.append((8, 0, 8, 16)); used |= {"tr", "br"}
    for name, on, rect in (("tl", tl, (0, 0, 8, 8)), ("tr", tr, (8, 0, 8, 8)),
                           ("br", br, (8, 8, 8, 8)), ("bl", bl, (0, 8, 8, 8))):
        if on and name not in used:
            rects.append(rect)
    return [{"x": x, "y": y, "w": w, "h": h} for x, y, w, h in rects]


def build():
    """Returns (page Canvas, sheet dict for kit.json, index for the map builder)."""
    page = Canvas(COLS * T, ROWS * T)
    facts, solid, clips, index = {}, [], [], {}

    def place(tile, col, row, name, **fact):
        page.blit(tile, col * T, row * T)
        facts[f"{col}:{row}"] = {"name": "rpg " + name, **fact}
        return [col, row]

    x0, row, n = LAYOUT["grass"]
    index["grass"] = [place(grass(i), x0 + i, row, f"grass {i + 1}") for i in range(n)]
    x0, row, n = LAYOUT["forest"]
    index["forest"] = [place(grass(i, True), x0 + i, row, f"forest floor {i + 1}") for i in range(n)]
    x0, row, n = LAYOUT["detail"]
    index["detail"] = {DETAIL_NAMES[i]: place(detail(i), x0 + i, row, DETAIL_NAMES[i]) for i in range(n)}

    for kind in ("dirt", "sand", "cobble", "rock"):
        row = LAYOUT[kind]
        entry = {"configs": {}, "full": []}
        for cfg in range(1, 15):
            fact = {}
            if kind == "rock":
                fact = {"collision": "solid", "kind": "wall", "shapes": quadrant_shapes(cfg)}
            entry["configs"][cfg] = place(overlay(kind, cfg), cfg, row, f"{kind} edge {cfg}", **fact)
        for v in range(FULL_VARIANTS[kind]):
            fact = {"collision": "solid", "kind": "wall"} if kind == "rock" else {}
            entry["full"].append(place(overlay(kind, 15, 0, v), FULL_COL + v, row, f"{kind} {v + 1}", **fact))
        index[kind] = entry

    row = LAYOUT["water"]
    entry = {"configs": {}, "full": []}
    cells = []
    for frame in range(3):
        for cfg in range(1, 15):
            p = place(overlay("water", cfg, frame), cfg, row + frame,
                      f"water edge {cfg}" + (f" frame {frame + 1}" if frame else ""),
                      collision="solid", shapes=quadrant_shapes(cfg))
            if frame == 0:
                entry["configs"][cfg] = p
                cells.append(f"{cfg}:{row}")
        for v in range(FULL_VARIANTS["water"]):
            p = place(overlay("water", 15, frame, v), FULL_COL + v, row + frame,
                      f"water {v + 1}" + (f" frame {frame + 1}" if frame else ""), collision="solid")
            if frame == 0:
                entry["full"].append(p)
                cells.append(f"{FULL_COL + v}:{row}")
    clips.append({"cells": cells, "shifts": [[0, 0], [0, 1], [0, 2]], "durations": [420, 420, 420]})
    index["water"] = entry

    x0, row, n = LAYOUT["cavefloor"]
    index["cavefloor"] = [place(cave_floor(i), x0 + i, row, f"cave floor {i + 1}") for i in range(n)]
    x0, row, n = LAYOUT["cavedetail"]
    index["cavedetail"] = [place(cave_detail(i), x0 + i, row, f"cave detail {i + 1}") for i in range(n)]
    x0, row, n = LAYOUT["wood"]
    index["wood"] = [place(wood(i), x0 + i, row, f"wood floor {i + 1}") for i in range(n)]
    x0, row, n = LAYOUT["deck"]
    index["deck"] = {DECK_NAMES[i]: place(deck(i), x0 + i, row, DECK_NAMES[i], properties={"deck": True})
                     for i in range(n)}
    x0, row, n = LAYOUT["wallupper"]
    index["wallupper"] = [place(wall_upper(i), x0 + i, row, f"wall upper {i + 1}") for i in range(n)]
    x0, row, n = LAYOUT["walllower"]
    index["walllower"] = [place(wall_lower(i), x0 + i, row, f"wall lower {i + 1}") for i in range(n)]
    x0, row, n = LAYOUT["wallparts"]
    index["wallparts"] = {WALLPART_NAMES[i]: place(wall_part(i), x0 + i, row, "wall " + WALLPART_NAMES[i])
                          for i in range(n)}
    x0, row, n = LAYOUT["wallcap"]
    index["wallcap"] = [place(wall_cap(i), x0 + i, row, f"wall cap {i + 1}") for i in range(n)]
    for key in ("wallupper", "walllower", "wallcap"):
        solid += [f"{c}:{r}" for c, r in index[key]]
    solid += [f"{c}:{r}" for name, (c, r) in index["wallparts"].items() if name != "threshold"]

    sheet = {"file": "rpg-terrain.png", "size": [page.w, page.h], "grid": {"w": T, "h": T},
             "solid": solid, "tiles": facts, "clips": clips, "playback": "always"}
    return page, sheet, index
