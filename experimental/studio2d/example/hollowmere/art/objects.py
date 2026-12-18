"""Village, wild, cave and interior objects as slices.

Each entry: name -> Obj(canvas, hit, kind, collision, extra). `hit` is a list of
[x, y, w, h] rectangles in slice pixels; None means no collision.
"""
from __future__ import annotations

import math

import buildings
import nature
from canvas import Canvas, dither, rng
from palette import rgb
from sprite import Obj


def shaded_blobs(c, blobs, ramp, light=(-0.55, -0.85), seed=0, texture=0.12, outline=True):
    """Union of circles, each shaded as a sphere; later blobs draw in front."""
    layer = Canvas(c.w, c.h)
    r = rng("blob", seed)
    lx, ly = light
    n = len(ramp)
    for cx, cy, rad in blobs:
        for y in range(int(cy - rad - 1), int(cy + rad + 2)):
            for x in range(int(cx - rad - 1), int(cx + rad + 2)):
                dx, dy = (x + 0.5 - cx) / rad, (y + 0.5 - cy) / rad
                d2 = dx * dx + dy * dy
                if d2 > 1 or not layer.inside(x, y):
                    continue
                nz = math.sqrt(max(0.0, 1 - d2))
                shade = 0.45 + 0.55 * (-(dx * lx + dy * ly) * 0.8 + nz * 0.35) - d2 * 0.1
                level = shade * (n - 1)
                base = int(max(0, min(n - 1, math.floor(level))))
                frac = level - math.floor(level)
                idx = base + (1 if dither(x, y, frac) and base < n - 1 else 0)
                if r.random() < texture and idx > 0:
                    idx -= 1
                layer.put(x, y, ramp[idx])
    if outline:
        layer = layer.outline(0.55)
    c.blit(layer, 0, 0)


def ground_shadow(c, cx, cy, rx, ry, alpha=70):
    c.ellipse(cx, cy, rx, ry, "ink0", alpha)


# ---------------- trees and plants ----------------

def trunk(c, x, y0, y1, w=6):
    for y in range(y0, y1):
        for xx in range(x, x + w):
            k = xx - x
            col = "w3" if k == 1 else ("w1" if k >= w - 2 else "w2")
            if (y * 3 + xx) % 7 == 0:
                col = "w1"
            c.put(xx, y, col)
    c.put(x - 1, y1 - 1, "w2")
    c.put(x + w, y1 - 1, "w1")
    c.put(x - 1, y1 - 2, "w2")
    c.put(x + w, y1 - 2, "w1")
    for yy in range(y0, y1):
        c.put(x - 1 if yy < y1 - 2 else x - 2, yy, "ink1")
        c.put(x + w if yy < y1 - 2 else x + w + 1, yy, "ink1")
    c.hline(x - 1, x + w, y1, "ink1")


def stump():
    rows = [
        "................",
        "................",
        "................",
        "................",
        "................",
        "....oooooooo....",
        "...oDDdddDDDo...",
        "..oDdDDDDDdDDo..",
        "..oDDdDDDDdDDo..",
        "..ooDDDDDDDDoo..",
        "..oBoBBBbBBoBo..",
        "..oBBBbBBBBbBo..",
        "..oBBBbBBBBbBo..",
        ".oBBoBBBbBBBoBo.",
        ".oooooooooooooo.",
        "................",
    ]
    c = Canvas(16, 16)
    ground_shadow(c, 8, 14.5, 7, 1.5)
    c.blit(Canvas.ascii(rows, {"o": "ink1", "D": "d4", "d": "d3", "B": "w3", "b": "w2"}), 0, 0)
    return Obj(c, [[2, 9, 12, 6]])


def log():
    c = Canvas(32, 16)
    ground_shadow(c, 16, 13.5, 14, 2)
    for y in range(5, 13):
        for x in range(3, 28):
            col = "w3" if y < 7 else ("w2" if y < 11 else "w1")
            if (x * 5 + y) % 11 == 0:
                col = "w1"
            c.put(x, y, col)
    c.ellipse(27.5, 9, 3, 4, "d4")
    c.ellipse(27.5, 9, 2, 2.6, "d3")
    c.put(27, 9, "d2")
    c = c.outline(0.6)
    return Obj(c, [[3, 7, 27, 7]])


def reeds(seed=0):
    c = Canvas(16, 16)
    r = rng("reeds", seed)
    for i in range(6):
        x = 2 + i * 2 + r.randrange(0, 2)
        hgt = r.randrange(7, 13)
        for k in range(hgt):
            c.put(x, 15 - k, "g4" if k < hgt - 2 else "g5")
        if r.random() < 0.5:
            c.rect(x, 15 - hgt - 1, 1, 3, "w2")
    return Obj(c, None, "decor")


def lily(flower=False):
    c = Canvas(16, 16)
    c.ellipse(8, 9, 6, 3.5, "g3")
    c.ellipse(7.5, 8.5, 4.5, 2.4, "g4")
    for k in range(4):
        c.put(8 + k, 9, "g2")
    c.put(5, 8, "g5")
    if flower:
        for dx, dy, col in ((0, -1, "pk3"), (-1, 0, "pk2"), (1, 0, "pk2"), (0, 0, "au4"), (-1, -1, "pk3"),
                            (1, -1, "pk3")):
            c.put(7 + dx, 7 + dy, col)
    return Obj(c.outline(0.5), None, "decor")


def mushrooms():
    rows = [
        "................",
        "................",
        "................",
        "................",
        "................",
        "......ooo.......",
        ".....oRwRo......",
        "....oRRRRRo.....",
        "....ooSSSoo.ooo.",
        "......oSo..oRwRo",
        ".ooo..oSo..oRRRo",
        "oRwRo.oSo..ooSoo",
        "oRRRo.oSo...oSo.",
        "ooSoo.ooo...oSo.",
        ".oSo........ooo.",
        ".ooo............",
    ]
    c = Canvas.ascii(rows, {"o": "ink1", "R": "re3", "w": "wh2", "S": "bn3"})
    return Obj(c, None, "decor")


def herb(glow=False):
    c = Canvas(16, 16)
    if glow:
        c.ellipse(8, 9, 7, 6, "cy4", 60)
        c.ellipse(8, 9, 5, 4, "cy4", 70)
    for x, top in ((6, 6), (8, 4), (10, 7)):
        c.vline(x, top, 13, "g3")
        c.put(x - 1, top + 2, "g4")
        c.put(x + 1, top + 3, "g4")
        c.put(x, top - 1, "cy4" if glow else "g5")
        c.put(x, top - 2, "cy5" if glow else "g5")
    c.hline(5, 11, 14, "g2")
    return Obj(c, None, "decor", tags=["herb"])


def tall_grass():
    c = Canvas(16, 16)
    r = rng("tallgrass")
    for i in range(9):
        x = 1 + i * 1.6
        hgt = r.randrange(6, 11)
        for k in range(hgt):
            c.put(int(x + (k > hgt - 3) * (1 if i % 2 else -1)), 15 - k, "g5" if k > hgt - 4 else "g4")
    c.hline(1, 14, 15, "g2")
    return Obj(c, None, "decor")


# ---------------- buildings ----------------


# ---------------- village props ----------------

def well():
    c = Canvas(32, 36)
    ground_shadow(c, 16, 33, 14, 2.5)
    for y in range(18, 32):
        for x in range(3, 29):
            col = "cb3" if ((x // 4 + (y - 18) // 3) % 2) else "cb4"
            if (y - 18) % 3 == 2:
                col = "cb2"
            c.put(x, y, col)
    c.ellipse(16, 19, 13, 4, "cb4")
    c.ellipse(16, 19, 10, 2.6, "wa1")
    c.ellipse(15, 18.6, 6, 1.4, "wa2")
    c.rect(4, 4, 2, 15, "w2")
    c.rect(26, 4, 2, 15, "w2")
    c.rect(3, 3, 26, 2, "w1")
    c.poly([(1, 4), (16, -2), (31, 4)], "r3")
    c.poly([(3, 4), (16, -1), (29, 4)], "r4")
    c.line(16, 5, 16, 11, "bn2")
    c.rect(14, 11, 5, 4, "w3")
    c.hline(14, 18, 11, "w4")
    c = c.outline(0.6)
    return Obj(c, [[3, 16, 26, 16]])


def lamp_post(lit=False):
    c = Canvas(16, 40)
    ground_shadow(c, 8, 38, 4, 1.4)
    if lit:
        for rad, a in ((8, 40), (6, 55), (4.5, 70)):
            c.ellipse(8, 9, rad, rad, "au4", a)
    c.rect(7, 14, 2, 24, "st2")
    c.vline(7, 14, 37, "st3")
    c.rect(5, 36, 6, 2, "st1")
    c.rect(4, 4, 8, 10, "st1")
    c.rect(5, 5, 6, 8, "au4" if lit else "st3")
    if lit:
        c.rect(6, 6, 4, 5, "au5")
    else:
        c.put(6, 6, "st4")
    c.rect(3, 3, 10, 2, "st2")
    c.rect(5, 1, 6, 2, "st2")
    c.put(8, 0, "st3")
    c.rect(4, 13, 8, 1, "st2")
    return Obj(c.outline(0.6), [[5, 35, 6, 4]], tags=["lamp"])


def fence(kind):
    c = Canvas(16, 20)
    if kind == "h":
        for y in (9, 14):
            c.rect(0, y, 16, 2, "w4")
            c.hline(0, 15, y + 2, "w2")
        c.rect(1, 6, 3, 13, "w3")
        c.vline(1, 6, 18, "w5")
        c.rect(1, 5, 3, 1, "w5")
        hit = [[0, 15, 16, 4]]
    elif kind == "v":
        c.rect(6, 0, 3, 19, "w3")
        c.vline(6, 0, 18, "w5")
        c.rect(7, 0, 1, 19, "w4")
        hit = [[5, 0, 6, 20]]
    else:
        c.rect(6, 6, 4, 13, "w3")
        c.vline(6, 6, 18, "w5")
        c.rect(6, 5, 4, 1, "w5")
        hit = [[5, 14, 6, 5]]
    return Obj(c.outline(0.6), hit)


def gate(open_=False):
    c = Canvas(48, 32)
    for x0 in (0, 42):
        c.rect(x0 + 1, 2, 5, 28, "cb3")
        c.vline(x0 + 1, 2, 29, "cb4")
        c.rect(x0, 0, 7, 3, "cb4")
        for y in range(5, 30, 5):
            c.hline(x0 + 1, x0 + 5, y, "cb2")
    if not open_:
        for x0 in (7, 25):
            c.rect(x0, 6, 16, 22, "w3")
            for x in range(x0, x0 + 16, 4):
                c.vline(x, 6, 27, "w2")
            c.rect(x0, 10, 16, 2, "w1")
            c.rect(x0, 21, 16, 2, "w1")
        c.rect(22, 15, 4, 4, "au2")
        c.put(23, 16, "au4")
        hit = [[0, 22, 48, 9]]
    else:
        for x0 in (7, 37):
            c.rect(x0, 6, 4, 22, "w3")
            c.vline(x0, 6, 27, "w2")
        hit = [[0, 22, 7, 9], [41, 22, 7, 9]]
    return Obj(c.outline(0.6), hit, tags=["gate"])


def signpost():
    c = Canvas(16, 24)
    ground_shadow(c, 8, 22, 4, 1.3)
    c.rect(7, 8, 2, 15, "w2")
    c.rect(2, 3, 12, 7, "w3")
    c.rect(3, 4, 10, 5, "w4")
    for x in (4, 6, 7, 9, 11):
        c.put(x, 6, "w1")
    c.hline(4, 11, 7, "w2")
    return Obj(c.outline(0.6), [[5, 19, 6, 4]])


def barrel():
    c = Canvas(16, 20)
    ground_shadow(c, 8, 18, 6, 1.5)
    for y in range(4, 18):
        bulge = 1 if 7 <= y <= 14 else 0
        for x in range(3 - bulge, 13 + bulge):
            col = "w4" if x < 6 else ("w3" if x < 10 else "w2")
            c.put(x, y, col)
    c.ellipse(8, 4.5, 5, 2, "w3")
    c.ellipse(8, 4.5, 3.6, 1.2, "w2")
    for y in (6, 15):
        c.hline(2, 13, y, "st2")
    c.hline(3, 12, 6, "st3")
    return Obj(c.outline(0.6), [[2, 12, 12, 7]])


def crate():
    c = Canvas(16, 18)
    ground_shadow(c, 8, 16, 7, 1.5)
    c.rect(2, 6, 12, 10, "w3")
    c.rect(2, 2, 12, 4, "w4")
    c.rect(2, 2, 12, 1, "w5")
    c.line(2, 6, 13, 15, "w2")
    c.line(13, 6, 2, 15, "w2")
    c.rect(2, 6, 12, 1, "w2")
    c.vline(2, 2, 15, "w2")
    c.vline(13, 2, 15, "w1")
    return Obj(c.outline(0.6), [[1, 8, 14, 9]])


def hay():
    c = Canvas(24, 18)
    ground_shadow(c, 12, 16, 11, 1.5)
    c.rect(1, 5, 22, 11, "au2")
    c.rect(1, 3, 22, 3, "au3")
    c.rect(1, 3, 22, 1, "au4")
    r = rng("hay")
    for _ in range(30):
        x, y = r.randrange(1, 23), r.randrange(4, 15)
        c.put(x, y, r.choice(["au1", "au3", "au4"]))
    for x in (7, 16):
        c.vline(x, 3, 15, "w2")
    return Obj(c.outline(0.6), [[0, 8, 24, 9]])


def bench():
    c = Canvas(32, 18)
    ground_shadow(c, 16, 16, 14, 1.4)
    c.rect(2, 2, 28, 3, "w3")
    c.hline(2, 29, 2, "w5")
    c.rect(2, 8, 28, 3, "w4")
    c.hline(2, 29, 8, "w5")
    for x in (4, 26):
        c.rect(x, 5, 2, 11, "w2")
    return Obj(c.outline(0.6), [[2, 10, 28, 6]])


def stall():
    c = Canvas(48, 44)
    ground_shadow(c, 24, 41, 22, 2.5)
    c.rect(4, 22, 40, 18, "w3")
    for x in range(4, 44, 6):
        c.vline(x, 22, 39, "w2")
    c.rect(2, 20, 44, 3, "w4")
    for x0, col in ((7, "re3"), (13, "au3"), (19, "g4"), (27, "pk2"), (33, "re3"), (39, "au3")):
        c.ellipse(x0, 18.5, 2.6, 2.2, col)
        c.put(x0 - 1, 17, "wh2")
    c.rect(4, 6, 2, 16, "w2")
    c.rect(42, 6, 2, 16, "w2")
    for x in range(0, 48):
        stripe = (x // 6) % 2
        for y in range(0, 8):
            c.put(x, y + (1 if y > 5 and x % 6 in (2, 3) else 0), ("wh2", "b3")[stripe] if y < 7 else "b1")
    return Obj(c.outline(0.6), [[2, 24, 44, 17]])


def notice_board():
    c = Canvas(32, 32)
    ground_shadow(c, 16, 30, 12, 1.6)
    c.rect(5, 14, 2, 16, "w2")
    c.rect(25, 14, 2, 16, "w2")
    c.rect(2, 3, 28, 16, "w2")
    c.rect(3, 4, 26, 14, "w4")
    for x0, y0, col in ((5, 6, "wh2"), (13, 5, "s3"), (21, 7, "wh1"), (8, 11, "s3"), (17, 11, "wh2")):
        c.rect(x0, y0, 6, 5, col)
        c.put(x0 + 2, y0, "re3")
        c.hline(x0 + 1, x0 + 4, y0 + 2, "st3")
    c.rect(1, 1, 30, 3, "r3")
    c.hline(1, 30, 1, "r4")
    return Obj(c.outline(0.6), [[3, 26, 26, 5]])


def bridge_rail(front=True, length=80):
    c = Canvas(length, 16)
    y_rail = 6 if front else 4
    for x in range(0, length, 16):
        c.rect(x + 1, 2, 3, 14 if front else 12, "w3")
        c.vline(x + 1, 2, 15 if front else 13, "w5")
    c.rect(length - 3, 2, 3, 14 if front else 12, "w3")
    c.rect(0, y_rail, length, 3, "w4")
    c.hline(0, length - 1, y_rail, "w5")
    c.hline(0, length - 1, y_rail + 3, "w2")
    return Obj(c.outline(0.6), None, "decor")


def flower_pot():
    c = Canvas(16, 16)
    c.rect(4, 9, 8, 6, "r3")
    c.rect(3, 8, 10, 2, "r4")
    c.hline(5, 10, 14, "r2")
    shaded_blobs(c, [(6, 6, 3), (10, 6, 3), (8, 4, 3)], ["g2", "g3", "g4", "g5"], seed=5, outline=False)
    for x, y in ((6, 4), (10, 5), (8, 2)):
        c.put(x, y, "pk2")
    return Obj(c.outline(0.6), [[3, 10, 10, 5]])


# ---------------- wild landmarks ----------------

def arch():
    c = Canvas(56, 60)
    for x0 in (2, 42):
        ground_shadow(c, x0 + 6, 57, 8, 2)
    stone = ["st1", "st2", "st3", "st4", "st5"]
    layer = Canvas(56, 60)
    for x0 in (4, 40):
        for y in range(16, 58):
            for x in range(x0, x0 + 12):
                k = x - x0
                col = stone[3] if k < 3 else (stone[1] if k > 8 else stone[2])
                if (y - 16) % 6 == 0 or ((y - 16) // 6 % 2 == 0 and k == 6) or ((y - 16) // 6 % 2 == 1 and k == 3):
                    col = stone[1]
                layer.put(x, y, col)
    for x in range(2, 54):
        t = (x - 28) / 26
        top = int(4 + 9 * t * t)
        for y in range(top, top + 13):
            k = y - top
            col = stone[3] if k < 3 else (stone[1] if k > 9 else stone[2])
            if (x + (k // 4) * 3) % 8 == 0 or k % 4 == 3:
                col = stone[1]
            layer.put(x, y, col)
    r = rng("moss")
    for _ in range(60):
        x, y = r.randrange(2, 54), r.randrange(4, 58)
        if layer.opaque(x, y) and r.random() < 0.7:
            layer.put(x, y, r.choice(["m2", "m3", "g4"]))
    for x, y in ((10, 30), (11, 31), (45, 40), (46, 41), (30, 9), (31, 10)):
        layer.put(x, y, "st0")
    c.blit(layer.outline(0.6), 0, 0)
    return Obj(c, [[4, 50, 12, 8], [40, 50, 12, 8]], tags=["arch"])


def shrine_lantern(lit=False):
    c = Canvas(16, 32)
    ground_shadow(c, 8, 30, 6, 1.6)
    if lit:
        for rad, a in ((8, 45), (6, 60)):
            c.ellipse(8, 12, rad, rad, "au4", a)
    c.rect(4, 26, 8, 4, "st3")
    c.rect(6, 17, 4, 9, "st3")
    c.vline(6, 17, 25, "st4")
    c.rect(3, 15, 10, 2, "st2")
    c.rect(4, 8, 8, 7, "st3")
    c.rect(6, 10, 4, 3, "au4" if lit else "st0")
    if lit:
        c.put(7, 10, "au5")
        c.put(8, 11, "au5")
    c.poly([(1, 8), (8, 2), (15, 8)], "st2")
    c.hline(2, 13, 8, "st1")
    c.put(8, 1, "st4")
    return Obj(c.outline(0.6), [[3, 25, 10, 6]], tags=["lantern"])


def cave_mouth():
    c = Canvas(80, 56)
    stone = ["st0", "st1", "st2", "st3", "st4"]
    blobs = [(14, 34, 14), (26, 22, 15), (40, 16, 16), (54, 22, 15), (66, 34, 14), (8, 46, 10), (72, 46, 10)]
    shaded_blobs(c, blobs, stone, seed=11, texture=0.08)
    hole = Canvas(80, 56)
    for y in range(22, 56):
        for x in range(26, 54):
            dx = (x + 0.5 - 40) / 14
            dy = (y + 0.5 - 56) / 32
            if dx * dx + dy * dy <= 1:
                hole.put(x, y, "ink0" if dx * dx + dy * dy < 0.8 else "st0")
    c.blit(hole, 0, 0)
    for x in range(26, 54, 3):
        c.put(x, 56 - 1, "st1")
    r = rng("cave moss")
    for _ in range(40):
        x, y = r.randrange(0, 80), r.randrange(0, 40)
        if c.opaque(x, y) and not hole.opaque(x, y):
            c.put(x, y, r.choice(["m2", "m3"]))
    return Obj(c, [[0, 30, 27, 26], [53, 30, 27, 26], [20, 8, 40, 16]], tags=["cave"])


def seal(open_=False):
    c = Canvas(32, 44)
    if not open_:
        for rad, a in ((14, 35), (11, 45)):
            c.ellipse(16, 20, rad, rad + 4, "pu4", a)
        c.rect(4, 6, 24, 36, "st2")
        c.rect(5, 7, 22, 34, "st3")
        c.ellipse(16, 7, 12, 5, "st3")
        for (x0, y0, x1, y1) in ((16, 12, 16, 34), (9, 18, 23, 18), (10, 28, 22, 28), (11, 13, 21, 33),
                                 (21, 13, 11, 33)):
            c.line(x0, y0, x1, y1, "pu3")
        c.ellipse(16, 23, 4, 4, "pu4")
        c.ellipse(16, 23, 2, 2, "pu5")
        hit = [[2, 30, 28, 13]]
    else:
        r = rng("rubble")
        for _ in range(9):
            x, y = r.randrange(2, 28), r.randrange(30, 42)
            c.ellipse(x, y, r.uniform(1.5, 3), r.uniform(1.2, 2.2), r.choice(["st2", "st3"]))
        for x, y in ((8, 30), (22, 33), (15, 38)):
            c.put(x, y, "pu3")
        hit = None
    return Obj(c.outline(0.6), hit, tags=["seal"])


# ---------------- cave props ----------------

def crystal(lit=False):
    c = Canvas(16, 24)
    ramp = ["cy1", "cy2", "cy3", "cy4", "cy5"] if lit else ["st1", "st2", "pu2", "pu3", "pu4"]
    if lit:
        for rad, a in ((8, 45), (6, 60)):
            c.ellipse(8, 13, rad, rad + 2, "cy4", a)
    shards = [((8, 2), (11, 12), (8, 21), (5, 12)), ((4, 9), (6, 15), (4, 21), (2, 15)),
              ((12, 8), (14, 15), (12, 21), (10, 15))]
    layer = Canvas(16, 24)
    for pts in shards:
        layer.poly(pts, ramp[2])
        (tx, ty), (rx_, ry_), (bx, by), (lx, ly) = pts
        layer.poly([(tx, ty), (bx, by), (lx, ly)], ramp[3])
        layer.line(tx, ty + 1, tx, by - 2, ramp[4])
    c.blit(layer.outline(0.6), 0, 0)
    c.ellipse(8, 22, 6, 1.5, "st1")
    return Obj(c, [[2, 17, 12, 6]], tags=["crystal"])


def torch_frames():
    frames = []
    for k in range(3):
        c = Canvas(16, 24)
        c.rect(7, 12, 2, 10, "w2")
        c.rect(5, 11, 6, 2, "st2")
        flame = [(8, 10 - k % 2, 3), (8, 7 - (k == 1), 2), (8 + (k - 1), 5, 1)]
        c.ellipse(8, 8, 6, 7, "f3", 40)
        for (fx, fy, rr), col in zip(flame, ("f2", "f3", "f4")):
            c.ellipse(fx, fy, rr, rr + 1, col)
        frames.append(c.outline(0.6))
    return frames


def boss_door(open_=False):
    c = Canvas(48, 52)
    stone = ["st1", "st2", "st3", "st4"]
    c.rect(0, 0, 48, 52, "st2")
    for y in range(0, 52):
        for x in range(0, 48):
            if (y % 8 == 0) or ((y // 8) % 2 == 0 and x % 12 == 0) or ((y // 8) % 2 == 1 and x % 12 == 6):
                c.put(x, y, "st1")
    if not open_:
        c.rect(10, 12, 28, 40, "w1")
        c.rect(11, 13, 12, 39, "w2")
        c.rect(25, 13, 12, 39, "w2")
        for y in (20, 40):
            c.rect(10, y, 28, 3, "st3")
        c.ellipse(24, 30, 4, 4, "pu3")
        c.ellipse(24, 30, 2, 2, "cy4")
        hit = [[0, 36, 48, 16]]
    else:
        c.rect(10, 12, 28, 40, "ink0")
        c.rect(10, 12, 3, 40, "w2")
        c.rect(35, 12, 3, 40, "w2")
        hit = [[0, 36, 10, 16], [38, 36, 10, 16]]
    c.poly([(8, 14), (24, 4), (40, 14)], "st3")
    c.hline(8, 40, 12, "st4")
    return Obj(c.outline(0.6), hit, tags=["door"])


def chest(open_=False):
    c = Canvas(16, 16)
    ground_shadow(c, 8, 14.5, 7, 1.4)
    c.rect(2, 7, 12, 7, "w3")
    c.rect(2, 7, 12, 1, "w4")
    c.rect(2, 12, 12, 2, "w2")
    c.vline(2, 7, 13, "au2")
    c.vline(13, 7, 13, "au2")
    if open_:
        c.rect(2, 2, 12, 4, "w2")
        c.rect(3, 6, 10, 2, "au4")
        c.put(5, 6, "au5")
    else:
        c.rect(2, 3, 12, 5, "w4")
        c.rect(2, 3, 12, 1, "w5")
        c.vline(2, 3, 7, "au2")
        c.vline(13, 3, 7, "au2")
        c.rect(7, 7, 2, 3, "au3")
    return Obj(c.outline(0.6), [[1, 9, 14, 6]], tags=["chest"])


def bones(variant=0):
    c = Canvas(16, 16)
    if variant == 0:
        c.rect(3, 11, 9, 2, "bn3")
        c.put(2, 10, "bn3")
        c.put(2, 13, "bn3")
        c.put(12, 10, "bn3")
        c.put(12, 13, "bn3")
        c.ellipse(10, 7, 3, 2.5, "bn3")
        c.put(9, 7, "ink0")
        c.put(11, 7, "ink0")
    else:
        for (x0, y0, x1, y1) in ((3, 12, 11, 8), (5, 7, 12, 13)):
            c.line(x0, y0, x1, y1, "bn3")
    return Obj(c.outline(0.5), None, "decor")


def pillar():
    c = Canvas(16, 48)
    ground_shadow(c, 8, 46, 7, 1.5)
    c.rect(2, 40, 12, 6, "st3")
    c.rect(4, 6, 8, 34, "st3")
    c.vline(4, 6, 39, "st4")
    c.vline(5, 6, 39, "st4")
    c.vline(10, 6, 39, "st2")
    c.vline(11, 6, 39, "st1")
    c.rect(2, 2, 12, 5, "st4")
    c.hline(2, 13, 2, "st5")
    return Obj(c.outline(0.6), [[2, 40, 12, 7]])


def stalagmite():
    c = Canvas(16, 24)
    c.poly([(3, 23), (8, 3), (13, 23)], "st2")
    c.poly([(3, 23), (8, 3), (7, 23)], "st3")
    c.line(7, 6, 6, 20, "st4")
    return Obj(c.outline(0.6), [[3, 18, 10, 5]])


def glow_mushrooms():
    c = Canvas(16, 16)
    c.ellipse(8, 11, 7, 5, "cy4", 50)
    for x, y in ((5, 9), (10, 11), (8, 7)):
        c.ellipse(x, y, 2.5, 1.6, "cy3")
        c.put(x - 1, y - 1, "cy5")
        c.vline(x, y + 1, y + 3, "bn3")
    return Obj(c.outline(0.5), None, "decor")


# ---------------- interior ----------------

def bed():
    c = Canvas(24, 36)
    c.rect(1, 2, 22, 32, "w2")
    c.rect(2, 3, 20, 4, "w3")
    c.rect(3, 6, 18, 6, "wh2")
    c.rect(3, 6, 18, 1, "wh3")
    c.rect(2, 12, 20, 20, "b3")
    for y in range(12, 32, 4):
        c.hline(2, 21, y, "b2")
    c.rect(2, 12, 20, 2, "b4")
    c.rect(1, 31, 22, 3, "w1")
    return Obj(c.outline(0.6), [[1, 4, 22, 31]])


def table():
    c = Canvas(32, 26)
    ground_shadow(c, 16, 24, 14, 1.5)
    c.rect(1, 4, 30, 12, "w4")
    c.hline(1, 30, 4, "w5")
    c.rect(1, 16, 30, 3, "w2")
    for x in (3, 27):
        c.rect(x, 19, 2, 6, "w2")
    c.ellipse(10, 9, 3, 2, "wh2")
    c.put(10, 8, "re3")
    c.rect(19, 6, 3, 5, "au3")
    c.put(20, 5, "f3")
    return Obj(c.outline(0.6), [[1, 14, 30, 10]])


def bookshelf():
    c = Canvas(32, 40)
    c.rect(1, 1, 30, 38, "w2")
    c.rect(3, 3, 26, 34, "w1")
    for y in (12, 22, 32):
        c.rect(2, y, 28, 2, "w3")
    r = rng("books")
    for y0 in (4, 14, 24):
        x = 3
        while x < 28:
            bw = r.choice([2, 2, 3])
            col = r.choice(["re3", "b3", "g3", "au2", "pu3", "w4"])
            hgt = r.randrange(6, 9)
            c.rect(x, y0 + 8 - hgt, bw, hgt, col)
            c.put(x, y0 + 8 - hgt, "wh1")
            x += bw + (1 if r.random() < 0.3 else 0)
    return Obj(c.outline(0.6), [[1, 26, 30, 13]])


def fireplace_frames():
    frames = []
    for k in range(3):
        c = Canvas(32, 40)
        c.rect(0, 0, 32, 40, "cb3")
        for y in range(0, 40, 5):
            c.hline(0, 31, y, "cb2")
        for y in range(0, 40):
            for x in range(0, 32, 8):
                c.put(x + (4 if (y // 5) % 2 else 0), y, "cb2")
        c.rect(6, 16, 20, 22, "ink0")
        c.rect(4, 12, 24, 4, "w3")
        c.hline(4, 27, 12, "w4")
        c.ellipse(16, 30 - k % 2, 7, 7, "f1")
        c.ellipse(16 + (k - 1), 32, 5, 5, "f2")
        c.ellipse(16, 34, 3, 3, "f3")
        c.put(16 + (1 - k), 27, "f4")
        c.rect(8, 36, 16, 2, "w1")
        frames.append(c.outline(0.6))
    return frames


def rug():
    c = Canvas(48, 32)
    c.rect(0, 0, 48, 32, "re1")
    c.rect(2, 2, 44, 28, "re2")
    c.rect(5, 5, 38, 22, "re3")
    for x in range(5, 43, 4):
        c.put(x, 5, "au3")
        c.put(x, 26, "au3")
    c.ellipse(24, 16, 8, 6, "au2")
    c.ellipse(24, 16, 5, 3.5, "re2")
    c.put(24, 16, "au4")
    return Obj(c, None, "decor")


def chair():
    c = Canvas(16, 20)
    c.rect(4, 2, 8, 9, "w3")
    c.rect(5, 3, 6, 7, "w4")
    c.rect(3, 10, 10, 3, "w4")
    c.vline(4, 13, 18, "w2")
    c.vline(11, 13, 18, "w2")
    return Obj(c.outline(0.6), [[3, 13, 10, 6]])


def cupboard():
    c = Canvas(24, 36)
    c.rect(1, 1, 22, 34, "w3")
    c.rect(3, 4, 8, 28, "w4")
    c.rect(13, 4, 8, 28, "w4")
    c.put(10, 18, "au3")
    c.put(13, 18, "au3")
    c.rect(0, 0, 24, 2, "w2")
    return Obj(c.outline(0.6), [[1, 24, 22, 12]])


def plant():
    c = Canvas(16, 24)
    c.rect(4, 16, 8, 7, "cb3")
    c.rect(3, 15, 10, 2, "cb4")
    shaded_blobs(c, [(6, 10, 4), (10, 9, 4), (8, 6, 4)], ["g2", "g3", "g4", "g5"], seed=9, outline=False)
    return Obj(c.outline(0.6), [[3, 17, 10, 6]])


GRASS_MATCH = {f"g{i}": f"gr{i}" for i in range(7)}


def matched(table):
    """Older props drew their grass with the previous ramp; repaint it in the ground's greens."""
    for obj in table.values():
        obj.canvas = obj.canvas.recolor(GRASS_MATCH)
    return table


def village():
    return {
        "cottage red": buildings.cottage("red"),
        "cottage moss": buildings.cottage("moss"),
        "cottage blue": buildings.cottage("blue"),
        "elder house": buildings.elder_house(),
        "shop": buildings.shop(),
        **matched(village_props()),
    }


def village_props():
    return {
        "well": well(),
        "lamp post": lamp_post(False),
        "lamp post lit": lamp_post(True),
        "fence": fence("h"),
        "fence side": fence("v"),
        "fence post": fence("post"),
        "gate": gate(False),
        "gate open": gate(True),
        "signpost": signpost(),
        "barrel": barrel(),
        "crate": crate(),
        "hay": hay(),
        "bench": bench(),
        "stall": stall(),
        "notice board": notice_board(),
        "bridge rail front": bridge_rail(True),
        "bridge rail back": bridge_rail(False),
        "flower pot": flower_pot(),
    }


def wild():
    return {
        "oak": nature.broadleaf(0, 48, 64),
        "oak 2": nature.broadleaf(3, 48, 64, ramp=nature.DARK),
        "oak small": nature.broadleaf(5, 32, 48),
        "big oak": nature.broadleaf(7, 64, 80),
        "apple tree": nature.broadleaf(4, 48, 64, fruit=("re3", "re5", 12)),
        "pine": nature.pine(0),
        "pine 2": nature.pine(6, 32, 48),
        "birch": nature.birch(0),
        "bush": nature.bush(2, 16, 16),
        "bush 2": nature.bush(0, 32, 32),
        "berry bush": nature.bush(4, 32, 32, berries=("re3", "re5", "re1")),
        "rock": nature.rock(0, 16, 16),
        "rock 2": nature.rock(1, 32, 32),
        "boulder": nature.rock(2, 48, 48),
        "mossy boulder": nature.rock(5, 48, 48, moss=True),
        **matched(wild_props()),
    }


def wild_props():
    return {
        "stump": stump(),
        "log": log(),
        "reeds": reeds(0),
        "lily": lily(False),
        "lily flower": lily(True),
        "mushrooms": mushrooms(),
        "herb": herb(False),
        "herb glow": herb(True),
        "tall grass": tall_grass(),
        "arch": arch(),
        "shrine lantern": shrine_lantern(False),
        "shrine lantern lit": shrine_lantern(True),
        "cave mouth": cave_mouth(),
        "seal": seal(False),
        "seal open": seal(True),
    }


def _cave_rock():
    return nature.rock(7, 32, 32, ramp=("st0", "st1", "st2", "st3", "st4", "st5"), tufts=False)


def cave():
    return {
        "crystal": crystal(False),
        "crystal lit": crystal(True),
        "boss door": boss_door(False),
        "boss door open": boss_door(True),
        "chest": chest(False),
        "chest open": chest(True),
        "bones": bones(0),
        "bones 2": bones(1),
        "pillar": pillar(),
        "stalagmite": stalagmite(),
        "glow mushrooms": glow_mushrooms(),
        "cave rock": _cave_rock(),
        "bed": bed(),
        "table": table(),
        "bookshelf": bookshelf(),
        "rug": rug(),
        "chair": chair(),
        "cupboard": cupboard(),
        "plant": plant(),
    }
