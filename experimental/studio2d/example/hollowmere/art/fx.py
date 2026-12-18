"""Animated props: name -> (frames, durations, once, pivot or None)."""
from __future__ import annotations

import math

import numpy as np

from canvas import Canvas, rng
import objects


def rot(c, k):
    out = Canvas(c.h if k % 2 else c.w, c.w if k % 2 else c.h)
    out.a = np.rot90(c.a, k).copy()
    return out


def slash_frames():
    """Right-facing arcs; other facings are rotations."""
    frames = []
    for k, (a0, a1, cols) in enumerate(((-70, -10, ("wh2", "b5")), (-75, 75, ("wh3", "b5")), (-20, 75, ("b5", "b4")))):
        c = Canvas(24, 24)
        for a in range(a0, a1 + 1, 2):
            t = math.radians(a)
            for rr, col in ((10, cols[0]), (9, cols[0]), (8, cols[1])):
                c.put(12 + math.cos(t) * rr, 12 + math.sin(t) * rr, col)
        if k == 1:
            for a in range(-60, 61, 30):
                t = math.radians(a)
                c.put(12 + math.cos(t) * 11, 12 + math.sin(t) * 11, "wh3")
        frames.append(c)
    return frames


def spark_frames():
    out = []
    for k, (r1, r2) in enumerate(((2, 0), (5, 2), (7, 4))):
        c = Canvas(16, 16)
        for a in range(0, 360, 45):
            t = math.radians(a + 22 * k)
            for rr in range(r2, r1 + 1):
                c.put(8 + math.cos(t) * rr, 8 + math.sin(t) * rr, "au4" if rr < r1 else "wh3")
        if k < 2:
            c.put(8, 8, "wh3")
        out.append(c)
    return out


def poof_frames():
    out = []
    for k in range(4):
        c = Canvas(16, 16)
        r = rng("poof", k)
        for i in range(5):
            a = i * 72 + k * 10
            d = 2 + k * 1.6
            x, y = 8 + math.cos(math.radians(a)) * d, 9 + math.sin(math.radians(a)) * d * 0.8
            rad = 3.2 - k * 0.7
            if rad > 0.6:
                c.ellipse(x, y, rad, rad, "wh1" if k < 2 else "wh0")
                c.put(int(x - rad / 2), int(y - rad / 2), "wh3")
        out.append(c.outline(0.4) if k < 3 else c)
    return out


def coin_frames():
    out = []
    for w in (4, 3, 1, 3):
        c = Canvas(12, 12)
        c.ellipse(6, 6, max(w, 0.8), 4.5, "au2")
        if w > 1:
            c.ellipse(5.6, 5.6, max(w - 1.2, 0.6), 3.4, "au3")
            c.put(5, 4, "au5")
        out.append(c.outline(0.6))
    return out


def heart_frames():
    rows = [
        ".oo.oo.",
        "oRRoRRo",
        "oRwRRRo",
        "oRRRRRo",
        ".oRRRo.",
        "..oRo..",
        "...o...",
    ]
    base = Canvas.ascii(rows, {"o": "ink1", "R": "re3", "w": "wh3"})
    out = []
    for dy in (0, -1):
        c = Canvas(12, 12)
        c.ellipse(6, 10.5, 3, 1, "ink0", 70)
        c.blit(base, 2, 2 + dy)
        out.append(c)
    return out


def marker_frames(ch):
    glyph = {"!": ["oYo", "oYo", "oYo", "oYo", ".o.", "oYo", ".o."],
             "?": ["oYYYo", "o.oYo", "..oYo", ".oYo.", ".oo..", ".oYo.", "..o.."]}[ch]
    g = Canvas.ascii([r.replace("o", "o") for r in glyph], {"o": "ink1", "Y": "au3"})
    out = []
    for dy in (0, -1, -2, -1):
        c = Canvas(10, 14)
        c.blit(g, (10 - g.w) // 2, 4 + dy)
        out.append(c)
    return out


def campfire_frames():
    out = []
    for k in range(4):
        c = Canvas(16, 20)
        c.ellipse(8, 17, 7, 2.2, "ink0", 70)
        for (x0, y0, x1, y1) in ((2, 17, 13, 14), (3, 14, 14, 17)):
            c.line(x0, y0, x1, y1, "w2")
            c.line(x0, y0 - 1, x1, y1 - 1, "w3")
        c.ellipse(8, 10, 7, 7, "f3", 35)
        h = (8, 9, 7, 9)[k]
        c.ellipse(8, 15 - h / 2, 4, h / 2, "f1")
        c.ellipse(8 + (k % 2) - 0.5, 15 - h / 2 + 1, 3, h / 2.6, "f2")
        c.ellipse(8, 14 - h / 4, 1.6, h / 4, "f3")
        c.put(8 + (1 if k % 2 else -1), 15 - h, "f4")
        out.append(c)
    return out


def sunstone_frames():
    out = []
    for k in range(4):
        c = Canvas(16, 16)
        glow = (6, 7, 6.5, 5.5)[k]
        c.ellipse(8, 8, glow, glow, "au4", 50)
        rows = ["...a...", "..aba..", ".abcba.", "abcccba", ".abcba.", "..aba..", "...a..."]
        for dy, row in enumerate(rows):
            for dx, ch in enumerate(row):
                if ch != ".":
                    c.put(5 + dx, 5 + dy, {"a": "au2", "b": "au3", "c": "au5" if k % 2 else "au4"}[ch])
        out.append(c.outline(0.6) if False else c)
    return out


def shadow_frames():
    out = []
    for k, (rx, a) in enumerate(((10, 60), (14, 80), (18, 100), (22, 120))):
        c = Canvas(48, 16)
        c.ellipse(24, 8, rx, rx * 0.32, "ink0", a)
        out.append(c)
    return out


def levelup_frames():
    out = []
    for k in range(4):
        c = Canvas(24, 24)
        r = rng("lvl", k)
        for i in range(6):
            a = math.radians(i * 60 + k * 15)
            d = 3 + k * 2.4
            x, y = 12 + math.cos(a) * d, 14 + math.sin(a) * d * 0.6 - k * 2
            col = ("au4", "wh3", "cy4")[i % 3]
            c.put(x, y, col)
            if k < 3:
                c.put(x + 1, y, col)
                c.put(x, y - 1, "wh3")
        out.append(c)
    return out


def water_sparkle_frames():
    out = []
    for k in range(4):
        c = Canvas(16, 16)
        size = (0, 1, 2, 1)[k]
        if size:
            for d in range(-size, size + 1):
                c.put(8 + d, 8, "wa7")
                c.put(8, 8 + d, "wa7")
            c.put(8, 8, "wh3")
        else:
            c.put(8, 8, "wa6")
        out.append(c)
    return out


def firefly_frames():
    path = [(4, 6), (6, 4), (9, 5), (11, 8), (8, 11), (5, 10)]
    out = []
    for k in range(4):
        c = Canvas(16, 16)
        for j, offset in enumerate((0, 3)):
            x, y = path[(k + offset) % len(path)]
            on = (k + j) % 4 != 3
            if on:
                c.put(x, y, "au5")
                c.put(x + 1, y, "au4", 140)
                c.put(x - 1, y, "au4", 140)
                c.put(x, y + 1, "au4", 140)
                c.put(x, y - 1, "au4", 140)
        out.append(c)
    return out


def firework_frames(ramp):
    out = []
    for k in range(6):
        c = Canvas(40, 40)
        if k == 0:
            c.vline(20, 26, 34, ramp[1])
            c.put(20, 25, "wh3")
        else:
            d = 3 + k * 3.2
            for i in range(14):
                a = math.radians(i * (360 / 14) + k * 3)
                for tail in range(0, 3 if k < 5 else 1):
                    x = 20 + math.cos(a) * (d - tail * 2)
                    y = 20 + math.sin(a) * (d - tail * 2) + k * 0.6
                    col = ramp[2] if tail == 0 else ramp[1]
                    if k >= 4 and tail == 0:
                        col = ramp[0]
                    c.put(x, y, col)
            if k < 3:
                c.put(20, 20, "wh3")
        out.append(c)
    return out


def table():
    s = slash_frames()
    out = {
        "slash right": (s, [50, 60, 70], True),
        "slash down": ([rot(f, 3) for f in s], [50, 60, 70], True),
        "slash left": ([rot(f, 2) for f in s], [50, 60, 70], True),
        "slash up": ([rot(f, 1) for f in s], [50, 60, 70], True),
        "hit spark": (spark_frames(), [50, 60, 70], True),
        "poof": (poof_frames(), [70, 80, 90, 100], True),
        "coin": (coin_frames(), [110, 110, 110, 110], False),
        "heart": (heart_frames(), [400, 400], False),
        "marker alert": (marker_frames("!"), [220, 160, 220, 160], False),
        "marker quest": (marker_frames("?"), [220, 160, 220, 160], False),
        "campfire": (campfire_frames(), [120, 110, 130, 110], False),
        "sunstone": (sunstone_frames(), [160, 160, 160, 160], False),
        "landing shadow": (shadow_frames(), [150, 150, 150, 300], True),
        "level up": (levelup_frames(), [90, 90, 90, 120], True),
        "water sparkle": (water_sparkle_frames(), [500, 120, 120, 120], False),
        "fireflies": (firefly_frames(), [250, 250, 250, 250], False),
        "firework gold": (firework_frames(("au2", "au3", "au5")), [120, 90, 90, 100, 120, 160], True),
        "firework rose": (firework_frames(("re2", "pk2", "pk3")), [120, 90, 90, 100, 120, 160], True),
        "firework sky": (firework_frames(("cy2", "cy3", "cy5")), [120, 90, 90, 100, 120, 160], True),
        "wall torch": (objects.torch_frames(), [120, 100, 130], False),
        "fireplace": (objects.fireplace_frames(), [140, 120, 150], False),
    }
    return out
