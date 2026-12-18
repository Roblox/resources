"""Houses in a top-down three-quarter view: the roof is seen from above and fills most of the
sprite, the front wall shows below it. Doors sit at the bottom centre, on the pivot.
"""
from __future__ import annotations

import math

from canvas import Canvas, rng
from sprite import Obj

RED = ["rf0", "rf1", "rf2", "rf3", "rf4", "rf5"]
SLATE = ["bt0", "bt1", "bt2", "bt3", "bt4", "bt5"]
MOSS = ["mo0", "mo1", "mo2", "mo3", "mo4", "mo5"]
STONE = ["slt0", "slt1", "slt2", "slt3", "slt4", "slt5"]


def inside(points, x, y):
    """Point-in-polygon for pixel centres."""
    px, py = x + 0.5, y + 0.5
    hit = False
    n = len(points)
    for i in range(n):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % n]
        if (y1 > py) != (y2 > py) and px < x1 + (py - y1) * (x2 - x1) / (y2 - y1):
            hit = not hit
    return hit


def shingle(c, x, y, course_pos, along, ramp, shade):
    """One roof pixel. course_pos: pixel row inside a 5 px course; along: position along it."""
    stagger = 3 if (int(course_pos[1]) % 2) else 0
    row = course_pos[0]
    k = 3 + shade
    if row == 0:
        k += 1
    elif row >= 4:
        k -= 2
    elif row == 3:
        k -= 1
    if (int(along) + stagger) % 6 == 0 and 0 < row < 4:
        k -= 1
    c.put(x, y, ramp[max(0, min(len(ramp) - 1, k))])


def hip_roof(c, x0, x1, ridge_y, back_y, eave_y, ramp, inset):
    """Hip roof: front slope with horizontal courses, lit left hip, shaded right hip."""
    rx0, rx1 = x0 + inset, x1 - inset
    front = [(rx0, ridge_y), (rx1, ridge_y), (x1, eave_y), (x0, eave_y)]
    left = [(rx0, ridge_y), (x0, back_y), (x0, eave_y)]
    right = [(rx1, ridge_y), (x1, back_y), (x1, eave_y)]
    for y in range(int(ridge_y), int(eave_y) + 1):
        for x in range(int(x0), int(x1) + 1):
            depth = y - ridge_y
            course = (depth % 5, depth // 5)
            t = depth / max(1, eave_y - ridge_y)
            if inside(front, x, y):
                shingle(c, x, y, course, x, ramp, 0 if t < 0.55 else -1)
            elif inside(left, x, y):
                shingle(c, x, y, course, x + y, ramp, 1)
            elif inside(right, x, y):
                shingle(c, x, y, course, x - y, ramp, -2)
    c.hline(rx0, rx1, ridge_y, ramp[5])
    c.hline(rx0, rx1, ridge_y + 1, ramp[4])
    for t in range(0, 101):
        f = t / 100
        c.put(rx0 + (x0 - rx0) * f, ridge_y + (eave_y - ridge_y) * f, ramp[5])
        c.put(rx1 + (x1 - rx1) * f, ridge_y + (eave_y - ridge_y) * f, ramp[1])
    c.hline(x0, x1, eave_y, ramp[1])
    c.hline(x0, x1, eave_y + 1, "ink1")


def gable_roof(c, W, apex_y, back_apex_y, eave_y, ramp, trim=("s4", "s3", "w2")):
    """Front-gable roof: ridge runs away from the viewer; both slopes show from above."""
    cx = W / 2
    depth = apex_y - back_apex_y
    slope = (eave_y - apex_y) / cx

    def edge(x):
        return apex_y + abs(x + 0.5 - cx) * slope

    for y in range(0, int(eave_y) + 1):
        for x in range(W):
            e = edge(x)
            if y > e or y < e - depth:
                continue
            course_d = e - y
            course = (int(course_d) % 5, int(course_d) // 5)
            along = y + abs(x - cx) * 0.5
            shingle(c, x, y, (4 - course[0], course[1]), along, ramp, 1 if x < cx else -2)
    for x in range(W):
        e = edge(x)
        top = e - depth
        c.put(x, top, ramp[5] if x < cx else ramp[3])
    c.vline(int(cx), back_apex_y, apex_y, ramp[5])
    c.vline(int(cx) - 1, back_apex_y, apex_y, ramp[4])
    gable = [(cx, apex_y + 3), (W - 6, eave_y), (6, eave_y)]
    for y in range(int(apex_y), int(eave_y) + 1):
        for x in range(W):
            if inside(gable, x, y):
                c.put(x, y, trim[0] if x < cx else trim[1])
    for x in range(W):
        e = edge(x)
        for k in range(3):
            if e + k <= eave_y:
                c.put(x, e + k, trim[2] if k == 2 else ("w4" if x < cx else "w3"))


def timber(c, x0, y0, x1, y1, beams, col="w2"):
    for bx in beams:
        c.rect(bx, y0, 2, y1 - y0, col)
    c.rect(x0, y0, x1 - x0, 2, col)


def plaster(c, x0, y0, w, h, seed=0):
    r = rng("plaster", seed)
    for y in range(y0, y0 + h):
        for x in range(x0, x0 + w):
            col = "s3" if x < x0 + w - 3 else "s2"
            if r.random() < 0.03:
                col = "s2"
            c.put(x, y, col)


def stone_wall(c, x0, y0, w, h, ramp=STONE, seed=0):
    r = rng("stonewall", seed)
    row_h = 4
    for row in range((h + row_h - 1) // row_h):
        y = y0 + row * row_h
        x = x0 - (r.randrange(2, 6) if row % 2 else 0)
        while x < x0 + w:
            bw = r.randrange(5, 9)
            shade = r.choice((2, 3, 3, 4))
            for yy in range(y, min(y + row_h, y0 + h)):
                for xx in range(max(x, x0), min(x + bw, x0 + w)):
                    k = shade
                    if yy == y + row_h - 1 or xx == x + bw - 1:
                        k = 1
                    elif yy == y:
                        k = min(5, shade + 1)
                    if xx >= x0 + w - 3:
                        k = max(1, k - 1)
                    c.put(xx, yy, ramp[k])
            x += bw


def planks(c, x0, y0, w, h):
    for y in range(y0, y0 + h):
        for x in range(x0, x0 + w):
            k = (y - y0) % 4
            col = "w4" if k == 0 else "w1" if k == 3 else "w3"
            if k in (1, 2) and (x + (y - y0) // 4 * 7) % 17 == 0:
                col = "w2"
            if x >= x0 + w - 3 and col != "w1":
                col = "w2"
            c.put(x, y, col)


def window(c, x, y, lit=False, shutters=None, box=True):
    c.rect(x - 1, y - 1, 12, 12, "w1")
    c.rect(x, y, 10, 10, "w4")
    glass = ("au5", "au4", "au3") if lit else ("bt5", "bt4", "bt3")
    c.rect(x + 1, y + 1, 8, 8, glass[1])
    c.rect(x + 1, y + 1, 8, 3, glass[0])
    c.rect(x + 1, y + 7, 8, 2, glass[2])
    c.vline(x + 5, y + 1, y + 8, "w4")
    c.hline(x + 1, x + 8, y + 5, "w4")
    if not lit:
        c.put(x + 2, y + 2, "wh3")
        c.put(x + 3, y + 2, "wh2")
        c.put(x + 2, y + 3, "wh2")
    if shutters:
        for sx in (x - 4, x + 11):
            c.rect(sx, y - 1, 3, 12, shutters[1])
            c.vline(sx, y - 1, y + 10, shutters[0])
            c.hline(sx, sx + 2, y + 2, shutters[0])
            c.hline(sx, sx + 2, y + 7, shutters[0])
    if box:
        c.rect(x - 2, y + 10, 14, 3, "w2")
        c.hline(x - 2, x + 11, y + 10, "w3")
        for k in range(6):
            c.put(x - 1 + k * 2, y + 9, ("re4", "pk2", "au4")[k % 3])
            c.put(x + k * 2, y + 9, "lf4")


def door(c, cx, base, w=14, h=22, arch=True):
    x0 = int(cx - w / 2)
    top = base - h
    for y in range(top - 2, base):
        for x in range(x0 - 2, x0 + w + 2):
            dx = (x + 0.5 - cx) / (w / 2 + 2)
            if arch and y < top + w / 2 and dx * dx + ((top + w / 2 - y) / (w / 2 + 2)) ** 2 > 1:
                continue
            c.put(x, y, "slt2" if x < cx else "slt1")
    for y in range(top, base):
        for x in range(x0, x0 + w):
            dx = (x + 0.5 - cx) / (w / 2)
            if arch and y < top + w / 2 and dx * dx + ((top + w / 2 - y) / (w / 2)) ** 2 > 1:
                continue
            k = (x - x0) % 4
            col = "w1" if k == 3 else "w4" if k == 0 else "w3"
            c.put(x, y, col)
    c.hline(x0, x0 + w - 1, top + h // 3, "w1")
    c.hline(x0, x0 + w - 1, top + 2 * h // 3, "w1")
    c.rect(x0 + w - 4, top + h // 2, 2, 2, "au4")
    c.put(x0 + w - 4, top + h // 2, "au5")


def chimney(c, x, top, bottom, ramp=STONE):
    for y in range(top, bottom):
        for xx in range(x, x + 8):
            k = 3 if xx < x + 3 else 2
            if (y - top) % 4 == 3:
                k = 1
            c.put(xx, y, ramp[k])
    c.rect(x - 1, top - 2, 10, 3, ramp[4])
    c.hline(x - 1, x + 8, top - 2, ramp[5])
    c.rect(x + 2, top - 1, 4, 1, "ink0")


def foundation(c, x0, y0, w, h=4):
    for y in range(y0, y0 + h):
        for x in range(x0, x0 + w):
            k = 4 if (x // 6 + (y - y0) // 2) % 2 else 3
            if (y - y0) % 2 == 1 and (x + 3 * ((y - y0) // 2)) % 6 == 0:
                k = 1
            c.put(x, y, "cbl" + str(k))
    c.hline(x0, x0 + w - 1, y0, "cbl5")


def step(c, cx, base, w=18):
    c.rect(int(cx - w / 2), base - 3, w, 3, "cbl3")
    c.hline(int(cx - w / 2), int(cx + w / 2) - 1, base - 3, "cbl5")
    c.hline(int(cx - w / 2), int(cx + w / 2) - 1, base - 1, "cbl1")


def shade_under_eave(c, x0, x1, y, rows=2):
    for k in range(rows):
        for x in range(int(x0), int(x1) + 1):
            if c.opaque(x, y + k):
                r, g, b, a = c.get(x, y + k)
                c.a[y + k, x, :3] = (int(r * 0.72), int(g * 0.72), int(b * 0.78))


def cottage(kind, seed=0):
    """80 x 96: hip roof over a single-storey front wall."""
    W, H = 80, 96
    c = Canvas(W, H)
    c.ellipse(W / 2 + 2, H - 3, W * 0.5, 3, "ink0", 60)
    eave = 56
    wall_top, base = eave + 1, H - 4
    roof_ramp, wall = {"red": (RED, "plaster"), "moss": (MOSS, "planks"), "blue": (SLATE, "stone")}[kind]
    if wall == "plaster":
        plaster(c, 5, wall_top, W - 10, base - wall_top, seed)
        timber(c, 5, wall_top, W - 5, base, [5, 25, W // 2 - 1, W - 27, W - 7])
    elif wall == "planks":
        planks(c, 5, wall_top, W - 10, base - wall_top)
        timber(c, 5, wall_top, W - 5, base, [5, W - 7], col="w1")
    else:
        stone_wall(c, 5, wall_top, W - 10, base - wall_top, seed=seed)
    foundation(c, 4, base - 4, W - 8)
    window(c, 11, wall_top + 8, shutters=("w1", "rf3") if kind == "red" else ("w1", "mo3"))
    window(c, W - 21, wall_top + 8, shutters=("w1", "rf3") if kind == "red" else ("w1", "mo3"))
    door(c, W / 2, base - 1, 14, 24)
    step(c, W / 2, H - 1)
    hip_roof(c, 0, W - 1, 8, 30, eave, roof_ramp, inset=18)
    chimney(c, int(W * 0.66), 2, 14)
    shade_under_eave(c, 4, W - 5, eave + 2)
    hit = [[2, 10, W - 4, base - 10 - 1]]
    return Obj(c.outline(0.55), hit, tags=["building"])


def elder_house():
    """112 x 112: gable-front hall with a chimney, stone base and lit windows."""
    W, H = 112, 112
    c = Canvas(W, H)
    c.ellipse(W / 2 + 2, H - 3, W * 0.5, 3, "ink0", 60)
    eave = 64
    base = H - 4
    stone_wall(c, 6, eave - 2, W - 12, base - eave + 2, seed=4)
    foundation(c, 5, base - 4, W - 10)
    for wx in (14, 34, W - 46, W - 26):
        window(c, wx, eave + 10, lit=True, box=wx in (14, W - 26))
    door(c, W / 2, base - 1, 18, 30)
    c.rect(int(W / 2) - 14, base - 30, 3, 5, "au4")
    c.put(int(W / 2) - 13, base - 31, "au5")
    step(c, W / 2, H - 1, 26)
    gable_roof(c, W, 36, 4, eave, SLATE)
    for wx in (W // 2 - 12, W // 2 + 3):
        window(c, wx, 46, lit=True, box=False)
    chimney(c, 18, 4, 16)
    shade_under_eave(c, 5, W - 6, eave + 2)
    hit = [[2, 12, W - 4, base - 12 - 1]]
    return Obj(c.outline(0.55), hit, tags=["building"])


def shop():
    """96 x 96: plank-walled shop with a striped awning and a hanging sign."""
    W, H = 96, 96
    c = Canvas(W, H)
    c.ellipse(W / 2 + 2, H - 3, W * 0.5, 3, "ink0", 60)
    eave = 54
    wall_top, base = eave + 1, H - 4
    planks(c, 5, wall_top, W - 10, base - wall_top)
    timber(c, 5, wall_top, W - 5, base, [5, W - 7], col="w1")
    foundation(c, 4, base - 4, W - 8)
    window(c, 12, wall_top + 9, lit=True)
    window(c, W - 22, wall_top + 9, lit=True)
    door(c, W / 2, base - 1, 14, 24)
    step(c, W / 2, H - 1)
    hip_roof(c, 0, W - 1, 8, 28, eave, RED, inset=22)
    chimney(c, 20, 2, 14)
    y = eave + 2
    for x in range(8, W - 8):
        stripe = (x // 5) % 2
        for k in range(6):
            c.put(x, y + k, ("wh2" if stripe else "re3") if k < 5 else ("wh0" if stripe else "re1"))
        if (x + 2) % 5 == 0:
            c.put(x, y + 6, "re1" if stripe else "wh0")
    sx, sy = int(W / 2) + 12, base - 30
    c.hline(sx - 1, sx + 12, sy - 2, "w1")
    c.rect(sx, sy, 12, 10, "w2")
    c.rect(sx + 1, sy + 1, 10, 8, "w4")
    for (px, py), col in [((4, 2), "wh2"), ((5, 2), "wh2"), ((4, 3), "re4"), ((5, 3), "re4"), ((3, 4), "re3"),
                          ((6, 4), "re3"), ((3, 5), "re2"), ((4, 5), "re2"), ((5, 5), "re2"), ((6, 5), "re2")]:
        c.put(sx + 1 + px, sy + 1 + py, col)
    hit = [[2, 10, W - 4, base - 10 - 1]]
    return Obj(c.outline(0.55), hit, tags=["building"])
