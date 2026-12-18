#!/usr/bin/env python3
"""Paints the near band's cards in code: the props and masses that
stand between the walk's front edge and the frame's bottom, at 16 texels a stud, stored x2, three variants each, every texel a world_v2 colour.

    python3 tools/kit/paint_near.py [--only fg_debris near_cart ...] [--preview DIR] [--no-twins]

Writes art/kit/cards/<card>_<a|b|c>.png and records each in art/kit/cards/cards.json (studs = texels / 16, scale 2,
density 16), then makes the twins the plan asks for with tools/kit/soften_cards.py's blur: `_half` (sigma 0.6 texel)
for every card, `_soft` for the `fg_` cards (sigma 2.0 for the masses, 1.2 for the rest). --preview writes a sheet of
every variant at x4 over a mid-grey and over the walk's grass, for review.

How it paints. Each card is drawn from shapes (ellipses, blobs, polygons, cylinders, faceted heaps, blades, fronds,
leaf clumps), each texel holding a ramp of the world palette (art/palette/world_v2.json: timber, iron, straw, earth,
limestone, grass, foliage, water, accents ...) and a level on it, lit as every kit surface is, from the screen's upper
left. Shapes belong to groups; a group's edge facing down or right, or facing a group behind it, steps down its ramp
(a coloured outline, never black), and its edge facing up or left keeps its light. Levels round to the ramp's steps
with no dither, so the art reads as clusters. Nothing comes from a generator or a
reference: the cards are this file's shapes and the palette's colours.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
CARDS = ROOT / "art" / "kit" / "cards"
sys.path.insert(0, str(ROOT / "tools" / "kit"))
from soften_cards import soften  # noqa: E402
from surfaces.common import RAMPS  # noqa: E402

DENSITY = 16
SCALE = 2
# Toward the light: the screen's upper left and a little toward the viewer (x right, y down, z out of the screen).
LIGHT = np.array([-0.5, -0.62, 0.6])
LIGHT = LIGHT / np.linalg.norm(LIGHT)
# Ramps the cards paint on: the palette's own, and two that join two of its ramps end to end, so a mass of leaves runs
# from the foliage ramp's blue-green shade up the grass ramp's olive to its lit tips, and moss runs from earth to grass.
RAMP_LISTS = {
    **RAMPS,
    "leaf": RAMPS["foliage"][:3] + RAMPS["grass"][2:],
    "moss": RAMPS["earth"][:2] + RAMPS["grass"][2:6],
}
NAMES = list(RAMP_LISTS)
# Each card: native texels (16 a stud) and its twins with their sigma in texels.
CARD_SIZES = {
    "fg_debris": (51, 16),
    "fg_bushmass": (154, 102),
    "fg_rockmass": (128, 58),
    "fg_fernbank": (128, 51),
    "fg_reeds": (26, 38),
    "fg_ivy": (51, 32),
    "fg_stump": (64, 26),
    "near_barrels": (51, 38),
    "near_cart": (90, 45),
    "near_sacks": (45, 22),
    "near_fence": (77, 29),
    "near_ore": (58, 26),
    "near_woodpile": (58, 29),
}
# Each family's mean luma over its opaque texels, as the kit's generated cards stand (bush 67, fg_shrub 64, fg_fern 69,
# oak 71, boulder 93, haystack 105): a card is rendered at the exposure that brings it nearest, darker only, at most two
# steps. Without it the painted cards stand up to twice as bright as the walk in Green Hills' sun (a rock
# ledge at luma 212 beside the walk's 106).
TARGET_LUMA = {"fg_bushmass": 68, "fg_fernbank": 68, "fg_reeds": 72, "fg_ivy": 70, "fg_rockmass": 92, "fg_debris": 92,
               "fg_stump": 80, "near": 86}
FIXED_RAMPS = ("accents", "plaster", "water")
HALF_SIGMA = 0.6
SOFT_SIGMA = {"fg_bushmass": 2.0, "fg_rockmass": 2.0}
SOFT_DEFAULT = 1.2
VARIANTS = "abc"


class Canvas:
    """A card's texels: which ramp, what level on it, which group, and the order the group was drawn in."""

    def __init__(self, w: int, h: int, seed: int):
        self.w, self.h = w, h
        self.ramp = np.full((h, w), -1, int)
        self.level = np.zeros((h, w))
        self.group = np.full((h, w), -1, int)
        self.outline = np.ones((h, w))  # how far an edge texel steps down: 0 none
        self.groups = 0
        self.flat = {}  # each group's outline weight: 0 draws none
        self.order = {}  # when each group was last drawn: a group drawn later stands in front
        self.tick = 0
        self.rng = np.random.default_rng(seed)
        self.y, self.x = np.mgrid[0:h, 0:w].astype(float)

    def new_group(self, outline: float = 1.0) -> int:
        self.groups += 1
        self.flat[self.groups] = outline
        return self.groups

    def put(self, mask: np.ndarray, ramp: str, level, group: int) -> None:
        self.tick += 1
        self.order[group] = self.tick
        self.ramp[mask] = NAMES.index(ramp)
        lv = level if np.isscalar(level) else level[mask]
        self.level[mask] = lv
        self.group[mask] = group

    def shade(self, mask: np.ndarray, level: np.ndarray, by: float) -> None:
        """Moves the levels under a mask by `by` steps (negative darkens)."""
        self.level[mask & (self.ramp >= 0)] += by

    def render(self, shift: float = 0.0) -> Image.Image:
        """Rounds each level onto its ramp's steps, steps each group's edges down, and returns RGBA at native size.
        `shift` moves every level but the accents' (flowers, glints, water) by that many steps: the card's exposure."""
        h, w = self.h, self.w
        opaque = self.ramp >= 0
        fixed = np.isin(self.ramp, [NAMES.index(name) for name in FIXED_RAMPS])
        level = self.level + np.where(fixed, 0.0, shift)
        g = self.group
        order_of = np.zeros(self.groups + 2)
        weight_of = np.zeros(self.groups + 2)
        for grp, tick in self.order.items():
            order_of[grp] = tick
            weight_of[grp] = self.flat.get(grp, 1.0)
        rank = np.where(g >= 0, order_of[np.maximum(g, 0)], -1)
        pad_g = np.pad(g, 1, constant_values=-1)
        pad_rank = np.pad(rank, 1, constant_values=-1)
        edge_dark = np.zeros((h, w))
        # An edge against nothing, or against a group drawn before this one (behind it), steps down: fully facing
        # down, most facing right, a little facing left, not at all facing up (the light's side keeps its rim).
        for dy, dx, k in ((1, 0, 1.0), (0, 1, 0.8), (-1, 0, 0.0), (0, -1, 0.25)):
            other = pad_g[1 + dy : 1 + dy + h, 1 + dx : 1 + dx + w]
            other_rank = pad_rank[1 + dy : 1 + dy + h, 1 + dx : 1 + dx + w]
            behind = (other != g) & ((other < 0) | (other_rank < rank))
            edge_dark = np.maximum(edge_dark, behind * k)
        weight = np.where(g >= 0, weight_of[np.maximum(g, 0)], 0.0)
        level = level - edge_dark * weight * 1.6
        steps = np.round(level).astype(int)
        for index, name in enumerate(NAMES):
            sel = self.ramp == index
            steps[sel] = np.clip(steps[sel], 0, len(RAMP_LISTS[name]) - 1)
        steps = self.merge_specks(steps)
        rgba = np.zeros((h, w, 4), np.uint8)
        for index, name in enumerate(NAMES):
            sel = opaque & (self.ramp == index)
            if not sel.any():
                continue
            colours = np.array(RAMP_LISTS[name], np.uint8)
            rgba[sel, :3] = colours[steps[sel]]
            rgba[sel, 3] = 255
        return Image.fromarray(rgba)

    def merge_specks(self, steps: np.ndarray) -> np.ndarray:
        """A texel that matches none of its four neighbours, and sits one step from a neighbour on its own ramp, takes
        that neighbour's step: banding noise merges into clusters, while a deliberate
        accent (a nail, a glint, a blossom) on another ramp or two steps off stays."""
        h, w = steps.shape
        key = np.where(self.ramp >= 0, self.ramp * 100 + steps, -1)
        pad = np.pad(key, 1, constant_values=-2)
        neighbours = [pad[1 + dy : 1 + dy + h, 1 + dx : 1 + dx + w] for dy, dx in ((1, 0), (0, 1), (-1, 0), (0, -1))]
        alone = (key >= 0) & np.all([n != key for n in neighbours], axis=0)
        out = steps.copy()
        for n in neighbours:
            near = alone & (n >= 0) & (n // 100 == self.ramp) & (np.abs(n % 100 - steps) == 1)
            out[near] = (n % 100)[near]
            alone &= ~near
        return out


# ---------------------------------------------------------------- lighting and shapes


def lambert(nx, ny, nz) -> np.ndarray:
    return nx * LIGHT[0] + ny * LIGHT[1] + nz * LIGHT[2]


def levels(lam: np.ndarray, lo: float, hi: float, gamma: float = 1.0) -> np.ndarray:
    """A lit level between lo and hi from a lambert term (about -0.6 to 1)."""
    t = np.clip((lam + 0.25) / 1.2, 0, 1) ** gamma
    return lo + t * (hi - lo)


def ellipse(c: Canvas, cx, cy, rx, ry) -> tuple:
    """The texels inside an ellipse, and its sphere's normal there."""
    dx = (c.x + 0.5 - cx) / rx
    dy = (c.y + 0.5 - cy) / ry
    r2 = dx * dx + dy * dy
    mask = r2 <= 1
    nz = np.sqrt(np.clip(1 - r2, 0, 1))
    return mask, dx, dy, nz


def polygon_mask(c: Canvas, points) -> np.ndarray:
    """The texels whose centres lie inside a polygon (even-odd)."""
    px, py = c.x + 0.5, c.y + 0.5
    inside = np.zeros((c.h, c.w), bool)
    n = len(points)
    for i in range(n):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % n]
        crosses = ((y1 > py) != (y2 > py))
        with np.errstate(divide="ignore", invalid="ignore"):
            at = (x2 - x1) * (py - y1) / (y2 - y1 + 1e-12) + x1
        inside ^= crosses & (px < at)
    return inside


def line_mask(c: Canvas, x1, y1, x2, y2, width: float = 1.0) -> np.ndarray:
    """The texels within width / 2 of a segment."""
    px, py = c.x + 0.5, c.y + 0.5
    vx, vy = x2 - x1, y2 - y1
    length2 = vx * vx + vy * vy + 1e-9
    t = np.clip(((px - x1) * vx + (py - y1) * vy) / length2, 0, 1)
    d = np.hypot(px - (x1 + t * vx), py - (y1 + t * vy))
    return d <= width / 2


def curve_points(points, steps: int = 24):
    """Points along a quadratic or cubic Bezier."""
    pts = np.array(points, float)
    out = []
    for i in range(steps + 1):
        t = i / steps
        if len(pts) == 3:
            p = (1 - t) ** 2 * pts[0] + 2 * (1 - t) * t * pts[1] + t * t * pts[2]
        else:
            p = (1 - t) ** 3 * pts[0] + 3 * (1 - t) ** 2 * t * pts[1] + 3 * (1 - t) * t * t * pts[2] + t**3 * pts[3]
        out.append(p)
    return out


def stroke(c: Canvas, points, w0: float, w1: float) -> np.ndarray:
    """A tapering stroke along a polyline, from width w0 to w1."""
    mask = np.zeros((c.h, c.w), bool)
    n = len(points) - 1
    for i in range(n):
        wa = w0 + (w1 - w0) * i / n
        # Under 1.5 texels a diagonal stroke breaks into texels that touch only at corners.
        mask |= line_mask(c, points[i][0], points[i][1], points[i + 1][0], points[i + 1][1], max(wa, 1.5))
    return mask


def blocky(c: Canvas, cell: float, seed_shift: int = 0) -> np.ndarray:
    """Smooth noise in -1..1 with features about `cell` texels across."""
    rng = np.random.default_rng(int(c.rng.integers(1 << 30)) + seed_shift)
    gh, gw = int(c.h / cell) + 3, int(c.w / cell) + 3
    field = rng.random((gh, gw))
    img = Image.fromarray((field * 255).astype(np.uint8)).resize((int(gw * cell), int(gh * cell)), Image.BICUBIC)
    arr = np.asarray(img, float)[: c.h, : c.w] / 255 * 2 - 1
    return arr


def dilate(mask: np.ndarray, steps: int) -> np.ndarray:
    """A mask grown by `steps` texels (4-neighbour steps)."""
    out = mask.copy()
    for _ in range(steps):
        grown = out.copy()
        grown[1:] |= out[:-1]
        grown[:-1] |= out[1:]
        grown[:, 1:] |= out[:, :-1]
        grown[:, :-1] |= out[:, 1:]
        out = grown
    return out


def distance_in(mask: np.ndarray) -> np.ndarray:
    """Each texel's distance (in 4-neighbour steps) to the mask's outside: peel the mask one ring at a time."""
    dist = np.zeros(mask.shape)
    inside = mask.copy()
    d = 0
    while inside.any():
        d += 1
        dist[inside] = d
        shrunk = inside.copy()
        shrunk[1:] &= inside[:-1]
        shrunk[:-1] &= inside[1:]
        shrunk[:, 1:] &= inside[:, :-1]
        shrunk[:, :-1] &= inside[:, 1:]
        shrunk[0, :] = shrunk[-1, :] = False
        shrunk[:, 0] = shrunk[:, -1] = False
        inside = shrunk
    return dist


def gaussian(field: np.ndarray, sigma: float) -> np.ndarray:
    """A separable Gaussian blur, edges held."""
    r = int(math.ceil(sigma * 3))
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    k /= k.sum()
    padded = np.pad(field, r, mode="edge")
    rows = np.apply_along_axis(lambda v: np.convolve(v, k, mode="valid"), 1, padded)
    return np.apply_along_axis(lambda v: np.convolve(v, k, mode="valid"), 0, rows)


# ---------------------------------------------------------------- props


def barrel(c: Canvas, cx: float, bottom: float, w: float, h: float, tone: float = 0.0) -> None:
    """A standing barrel: staves on a bulging cylinder, two iron hoops, a lid seen from a little above."""
    g = c.new_group()
    hw0 = w / 2
    ry = max(1.6, hw0 * 0.3)
    top = bottom - h
    t = np.clip((bottom - (c.y + 0.5)) / h, 0, 1)
    hw = hw0 * (0.84 + 0.16 * np.sin(np.pi * t))
    dx = (c.x + 0.5 - cx) / hw
    inside_x = np.abs(dx) <= 1
    lower = bottom - ry + ry * np.sqrt(np.clip(1 - dx * dx, 0, 1))
    body = inside_x & (c.y + 0.5 >= top) & (c.y + 0.5 <= lower)
    nx = np.clip(dx, -1, 1)
    nz = np.sqrt(np.clip(1 - nx * nx, 0, 1))
    lam = lambert(nx, -0.1, nz)
    lv = levels(lam, 0.6, 5.2) + tone
    # Staves: a darker joint every 1/6 of the half-turn.
    angle = np.arcsin(np.clip(nx, -1, 1)) / np.pi + 0.5
    joint = (np.abs(((angle * 7) % 1) - 0.5) > 0.42) & (np.abs(nx) < 0.92)
    lv = lv - joint * 1.0
    c.put(body, "timber", lv, g)
    # Hoops.
    for at in (0.2, 0.78):
        yb = bottom - ry - at * (h - ry)
        hoop = body & (np.abs(c.y + 0.5 - (yb - ry * 0.0 + ry * np.sqrt(np.clip(1 - dx * dx, 0, 1)) - ry)) <= 1.0)
        c.put(hoop, "iron", levels(lam, 0.5, 4.3), g)
    # Lid.
    mask, ex, ey, ez = ellipse(c, cx, top + ry * 0.2, hw0 * 0.84, ry)
    lid = mask
    lidlv = 4.6 + tone - 0.9 * (ex > 0.35) - (np.abs(ex) > 0.78) * 1.2
    planks = (np.abs((((c.x + 0.5 - cx) / 3.1) % 1) - 0.5) > 0.42) & (np.abs(ex) < 0.8)
    c.put(lid, "timber", lidlv - planks * 1.2, g)
    rim = lid & ~ellipse(c, cx, top + ry * 0.2, hw0 * 0.84 - 1.2, ry - 0.8)[0]
    c.put(rim, "iron", 2.5 - (ex > 0) * 1.0, g)


def crate(c: Canvas, x0: float, bottom: float, w: float, h: float, depth: float, tone: float = 0.0, brace: str = "z") -> None:
    """A plank crate seen nearly front on: its front face, a thin lit top, frame boards and a brace."""
    g = c.new_group()
    top_h = max(2.0, depth * 0.28)
    face_top = bottom - h
    px, py = c.x + 0.5, c.y + 0.5
    face = (px >= x0) & (px <= x0 + w) & (py >= face_top) & (py <= bottom)
    lv = np.full((c.h, c.w), 3.2 + tone)
    # Planks: horizontal joints.
    rows = max(2, int(round(h / 6)))
    for i in range(1, rows):
        yj = face_top + h * i / rows
        lv = lv - ((np.abs(py - yj) < 0.5) & face) * 1.4
    # Grain: faint long streaks.
    grain = blocky(c, 4) * 0.5
    lv = lv + np.where(face, grain * (np.abs(np.sin(py * 1.7)) > 0.6), 0)
    c.put(face, "timber", lv - (px - x0) / max(w, 1) * 0.7, g)
    # Frame boards.
    frame = face & ((px - x0 < 2.2) | (x0 + w - px < 2.2) | (py - face_top < 2.2) | (bottom - py < 2.2))
    c.put(frame, "timber", 4.2 + tone - (px - x0 > w - 2.2) * 1.2 - (bottom - py < 2.2) * 0.8, g)
    if brace:
        if brace == "z":
            b = line_mask(c, x0 + 2.5, bottom - 2.5, x0 + w - 2.5, face_top + 2.5, 2.2)
        else:
            b = line_mask(c, x0 + 2.5, face_top + 2.5, x0 + w - 2.5, bottom - 2.5, 2.2)
        c.put(b & face & ~frame, "timber", 4.0 + tone, g)
    # Nails at the frame's corners.
    for nx_, ny_ in ((x0 + 1.2, face_top + 1.2), (x0 + w - 1.2, face_top + 1.2), (x0 + 1.2, bottom - 1.2), (x0 + w - 1.2, bottom - 1.2)):
        nail = (np.abs(px - nx_) < 0.6) & (np.abs(py - ny_) < 0.6)
        c.put(nail & face, "iron", 3.5, g)
    # Top.
    lid = (px >= x0 + top_h * 0.3) & (px <= x0 + w + top_h * 0.3) & (py >= face_top - top_h) & (py < face_top)
    shear = (face_top - py) * 0.3
    lid &= (px >= x0 + shear) & (px <= x0 + w + shear)
    tl = 5.0 + tone - (np.abs((((px - shear - x0) / (w / 3)) % 1) - 0.5) > 0.44) * 1.2
    c.put(lid, "timber", tl, g)
    # Side: a sliver of the right face, in shade.
    side = (px > x0 + w) & (px <= x0 + w + top_h * 0.3 + 0.5) & (py >= face_top - (px - x0 - w) / 0.3) & (py <= bottom - (px - x0 - w) * 0.0)
    c.put(side, "timber", 1.4 + tone, g)


def sack(c: Canvas, cx: float, bottom: float, w: float, h: float, ramp: str = "earth", tone: float = 0.0, lean: float = 0.0) -> None:
    """A tied sack: a soft body slumped at its foot, a pinched neck and a flared top."""
    g = c.new_group()
    body_h = h * 0.78
    mask, ex, ey, ez = ellipse(c, cx + lean * 0.3, bottom - body_h * 0.48, w / 2, body_h / 2 + 0.6)
    # Flatten the foot.
    mask &= c.y + 0.5 <= bottom
    lam = lambert(ex * 0.9, ey * 0.8 - 0.15, ez)
    lv = levels(lam, 0.8, 4.6) + tone
    fold = blocky(c, 3)
    lv = lv + (fold > 0.45) * 0.8 - (fold < -0.5) * 0.8
    c.put(mask, ramp, lv, g)
    # Neck and top.
    neck_y = bottom - body_h - 0.2
    neck = ellipse(c, cx + lean, neck_y, w * 0.13, h * 0.12)[0]
    c.put(neck, ramp, 1.8 + tone, g)
    tuft, tx, ty, tz = ellipse(c, cx + lean * 1.3, neck_y - h * 0.12, w * 0.2, h * 0.11)
    c.put(tuft, ramp, levels(lambert(tx, ty, tz), 1.5, 4.0) + tone, g)
    tie = (np.abs(c.y + 0.5 - neck_y) < 0.6) & (np.abs(c.x + 0.5 - cx - lean) < w * 0.16)
    c.put(tie, "timber", 2.0, g)


def basket(c: Canvas, cx: float, bottom: float, w: float, h: float, produce: str, tone: float = 0.0) -> None:
    """A woven basket heaped with produce (apples, oranges or cabbages)."""
    g = c.new_group()
    px, py = c.x + 0.5, c.y + 0.5
    top = bottom - h
    t = np.clip((bottom - py) / h, 0, 1)
    hw = w / 2 * (0.78 + 0.22 * t)
    dx = (px - cx) / hw
    body = (np.abs(dx) <= 1) & (py >= top) & (py <= bottom - 0.0)
    lam = lambert(np.clip(dx, -1, 1), 0.0, np.sqrt(np.clip(1 - dx * dx, 0, 1)))
    lv = levels(lam, 0.4, 3.8) + tone
    row = np.floor((py - top) / 2.0)
    weave = (np.floor((px - cx) / 2.0 + row * 0.5) % 2 == 0) & (np.abs(((py - top) / 2.0) % 1 - 0.5) < 0.3)
    lv = lv - 0.8 - weave * 0.9
    c.put(body, "straw", lv, g)
    rim = body & (py < top + 2.0)
    c.put(rim, "straw", 3.6 + tone - (dx > 0.3) * 1.0, g)
    # Produce: a heap of balls over the rim.
    pg = c.new_group(0.6)
    ramp, lo, hi, r = {"apples": ("accents", 1, 1, 2.4), "oranges": ("accents", 4, 4, 2.4), "cabbages": ("grass", 2, 6, 2.8)}[produce]
    count = int(w / (r * 1.6))
    for i in range(count):
        fx = cx - w / 2 + r + 0.4 + i * (w - 2 * r - 0.8) / max(count - 1, 1)
        fy = top - r * 0.2 - (1.0 - abs(fx - cx) / (w / 2)) * r * 0.9
        m, ex, ey, ez = ellipse(c, fx, fy, r, r * 0.95)
        if produce == "cabbages":
            c.put(m, "grass", levels(lambert(ex, ey, ez), 2, 6), pg)
        else:
            col = ramp
            c.put(m, col, lo, pg)
            hl = m & (ex < -0.15) & (ey < -0.15) & (ex > -0.75) & (ey > -0.75)
            c.put(hl, "terracotta" if produce == "apples" else "straw", 5 if produce == "apples" else 4, pg)
            dark = m & (ex + ey > 0.9)
            c.put(dark, "terracotta", 1, pg)


def wheel(c: Canvas, cx: float, cy: float, r: float, spokes: int = 8, turn: float = 0.0) -> None:
    g = c.new_group()
    px, py = c.x + 0.5, c.y + 0.5
    d = np.hypot(px - cx, py - cy)
    rim = (d <= r) & (d >= r - 2.4)
    ang = np.arctan2(py - cy, px - cx)
    lam = -np.cos(ang - math.atan2(LIGHT[1], LIGHT[0]))  # the rim's lit arc faces the light
    c.put(rim, "timber", 2.4 + lam * 1.4, g)
    tyre = (d <= r) & (d >= r - 0.9)
    c.put(tyre, "iron", 1.8 + lam * 1.2, g)
    for i in range(spokes):
        a = turn + i * 2 * math.pi / spokes
        sp = line_mask(c, cx, cy, cx + math.cos(a) * (r - 2), cy + math.sin(a) * (r - 2), 1.6)
        c.put(sp & (d < r - 1.8), "timber", 3.6 - 1.2 * (math.sin(a) > 0.3), g)
    hub = d <= max(1.8, r * 0.2)
    c.put(hub, "iron", 3.0, g)
    c.put(hub & (px - cx + py - cy > 0.6), "iron", 1.5, g)


def plank_box(c: Canvas, x0, y0, x1, y1, tone=0.0, rows=2, ramp="timber"):
    g = c.new_group()
    px, py = c.x + 0.5, c.y + 0.5
    box = (px >= x0) & (px <= x1) & (py >= y0) & (py <= y1)
    lv = np.full((c.h, c.w), 3.4 + tone) - (py - y0) / max(y1 - y0, 1) * 1.0
    for i in range(1, rows):
        yj = y0 + (y1 - y0) * i / rows
        lv = lv - (np.abs(py - yj) < 0.5) * 1.3
    c.put(box, ramp, lv, g)
    return g


def hay_heap(c: Canvas, cx, base, w, h, tone=0.0):
    """A heap of hay: a low dome, lit on its upper left, its face combed by strands that run up and over it."""
    g = c.new_group()
    m, ex, ey, ez = ellipse(c, cx, base, w / 2, h)
    m &= c.y + 0.5 <= base
    lam = lambert(ex, ey, ez)
    lv = levels(lam, 0.2, 3.6) + tone
    c.put(m, "straw", lv, g)
    for _ in range(int(w * 1.6)):
        sx = cx + c.rng.uniform(-0.48, 0.48) * w
        rel = (sx - cx) / (w / 2)
        top = base - h * math.sqrt(max(0.0, 1 - rel * rel))
        sy = c.rng.uniform(top + 1, base - 1)
        ln = c.rng.uniform(3, 6)
        dx = rel * ln * 0.8 + c.rng.uniform(-1, 1)
        streak = line_mask(c, sx, sy, sx + dx, sy - ln, 1.0) & m
        c.put(streak, "straw", lv + (1.0 if c.rng.random() < 0.55 else -1.0), g)


def fence_picket(c: Canvas, x: float, bottom: float, w: float, h: float, tone=0.0, snapped=0.0, lean=0.0, g=None):
    """A picket with a pointed top; `snapped` cuts its top off ragged; `lean` shears it right by its height."""
    px, py = c.x + 0.5, c.y + 0.5
    top = bottom - h
    rel = (bottom - py) / max(h, 1)
    sx = px - lean * rel
    body = (sx >= x) & (sx <= x + w) & (py <= bottom) & (py >= top + w * 0.6)
    tip = polygon_mask(c, [(x + lean * (1 - (w * 0.6) / h), top + w * 0.6), (x + w / 2 + lean, top), (x + w + lean * (1 - (w * 0.6) / h), top + w * 0.6)])
    m = body | tip
    if snapped:
        cut = top + snapped + np.sin(px * 2.1) * 1.2
        m &= py >= cut
    lv = 3.6 + tone - (sx > x + w * 0.6) * 1.2 + (sx < x + 1) * 0.6 - rel * 0.0 + (1 - rel) * 0.0
    c.put(m, "timber", lv - (1 - np.clip(rel * 2, 0, 1)) * 0.8, g if g is not None else c.new_group())


def facet_heap(c: Canvas, mask: np.ndarray, cell: float, ramp: str, lo: float, hi: float, tilt: float = 0.0, extra=None):
    """Fills a mask with flat-shaded chunks (cells around jittered seeds, each with its own facet normal), so a heap of
    stones, ore or coal reads as chunks rather than a smooth mound."""
    g = c.new_group(0.6)
    ys, xs = np.nonzero(mask)
    if not len(ys):
        return g
    seeds = []
    y0, y1, x0, x1 = ys.min(), ys.max(), xs.min(), xs.max()
    yy = y0
    while yy <= y1 + cell:
        xx = x0 + (c.rng.random() * cell * 0.5)
        while xx <= x1 + cell:
            seeds.append((xx + c.rng.uniform(-cell * 0.35, cell * 0.35), yy + c.rng.uniform(-cell * 0.3, cell * 0.3)))
            xx += cell
        yy += cell * 0.8
    seeds = np.array(seeds)
    d = np.full((c.h, c.w), np.inf)
    owner = np.zeros((c.h, c.w), int)
    for i, (sx, sy) in enumerate(seeds):
        di = np.hypot((c.x + 0.5 - sx), (c.y + 0.5 - sy) * 1.2)
        closer = di < d
        d[closer] = di[closer]
        owner[closer] = i
    # Second-nearest distance marks the cracks between chunks.
    d2 = np.full((c.h, c.w), np.inf)
    for i, (sx, sy) in enumerate(seeds):
        di = np.hypot((c.x + 0.5 - sx), (c.y + 0.5 - sy) * 1.2)
        other = (owner != i) & (di < d2)
        d2[other] = di[other]
    crack = (d2 - d) < 0.9
    normals = c.rng.normal(0, 0.55, (len(seeds), 2))
    # The heap's own slope: chunks on its left face the light, on its right turn away; the top faces up.
    cx_mask = xs.mean()
    span = max(x1 - x0, 1) / 2
    nx = normals[owner, 0] + (c.x + 0.5 - cx_mask) / span * 0.6 + tilt
    ny = normals[owner, 1] - 0.5 + (c.y + 0.5 - y0) / max(y1 - y0, 1) * 0.6
    nz = np.ones((c.h, c.w))
    norm = np.sqrt(nx * nx + ny * ny + nz * nz)
    lam = lambert(nx / norm, ny / norm, nz / norm)
    lv = levels(lam, lo, hi)
    lv = lv - crack * 1.3
    c.put(mask, ramp, lv, g)
    if extra is not None:
        extra(owner, mask, lam)
    return g


def log_end(c: Canvas, cx, cy, r, tone=0.0, g=None):
    """A log seen end on: bark, the sapwood ring and the heart's rings."""
    g = g if g is not None else c.new_group(0.7)
    px, py = c.x + 0.5, c.y + 0.5
    d = np.hypot(px - cx, (py - cy) * 1.05)
    m = d <= r
    bark = m & (d > r - 1.2)
    ring = (np.abs(((d / 1.7) % 1) - 0.5) > 0.36) & (d < r - 1.6)
    lv = 4.6 + tone - (px - cx + py - cy) / (2 * r) * 1.2
    c.put(m, "straw", np.full((c.h, c.w), 1.6 + tone), g)
    c.put(m & (d <= r - 1.2), "timber", lv - ring * 1.1, g)
    c.put(bark, "timber", 1.6 + tone - (px - cx + py - cy > 0) * 0.8, g)
    return g


def log_side(c: Canvas, x0, x1, cy, r, tone=0.0, end_left=True):
    """A log lying across the card: bark along it, its end face on one side."""
    g = c.new_group()
    px, py = c.x + 0.5, c.y + 0.5
    body = (px >= x0) & (px <= x1) & (np.abs(py - cy) <= r)
    ny = (py - cy) / r
    lam = lambert(0, ny, np.sqrt(np.clip(1 - ny * ny, 0, 1)))
    lv = levels(lam, 0.6, 4.4) + tone
    furrow = blocky(c, 2.5)
    lv = lv - ((np.abs(np.sin((py * 1.1) + furrow * 2.5)) > 0.9) & (np.abs(ny) < 0.85)) * 1.1
    c.put(body, "timber", lv, g)
    end_x = x0 if end_left else x1
    endm, ex, ey, ez = ellipse(c, end_x, cy, r * 0.42, r)
    d = np.hypot(ex, ey)
    rings = (np.abs(((d * r / 1.6) % 1) - 0.5) > 0.36) & (d < 0.82)
    c.put(endm, "straw", 2.4 + tone - rings * 1.0 - (d > 0.82) * 1.6, g)


def blade(c: Canvas, x, base, length, bend, width, ramp, lit, g, lean=0.0):
    """A grass blade or reed leaf: a tapering curve from its base."""
    pts = curve_points([(x, base), (x + lean * 0.4, base - length * 0.55), (x + lean + bend, base - length)], 14)
    m = stroke(c, pts, width, 0.9)
    lv = np.full((c.h, c.w), lit) + (c.y + 0.5 < base - length * 0.6) * 0.8
    c.put(m, ramp, lv, g)


def frond(c: Canvas, x, base, length, angle, ramp, lit, g, leaflet=4.0, droop=0.35):
    """A fern frond: a rib that rises from its base and arches out and down (`angle` from upright, `droop` how far its
    tip falls), with leaflets on both sides, longest a third of the way up and swept toward the tip; the leaflets on
    its upper side catch the light."""
    a = math.radians(angle)
    rise = length * math.cos(a) * 0.95
    tipx = x + math.sin(a) * length
    tipy = base - rise * (1 - droop * min(1.0, abs(math.sin(a)) * 1.6))
    ctrlx = x + math.sin(a) * length * 0.3
    ctrly = base - rise * 1.15 - 2
    pts = curve_points([(x, base), (ctrlx, ctrly), (tipx, tipy)], 20)
    rib = stroke(c, pts, 1.3, 0.9)
    leaf = np.zeros((c.h, c.w), bool)
    leaf_lit = np.zeros((c.h, c.w), bool)
    for i in range(3, len(pts) - 1, 2):
        (x1, y1), (x2, y2) = pts[i - 1], pts[i + 1]
        dx, dy = x2 - x1, y2 - y1
        n = math.hypot(dx, dy) + 1e-9
        ux, uy = dx / n, dy / n
        t = i / len(pts)
        k = leaflet * (math.sin(math.pi * min(1.0, t * 1.4)) * 0.85 + 0.25)
        for side in (-1, 1):
            ox, oy = -uy * side, ux * side
            ex = pts[i][0] + (ox * 0.75 + ux * 0.55) * k
            ey = pts[i][1] + (oy * 0.75 + uy * 0.55) * k + k * 0.25
            seg = line_mask(c, pts[i][0], pts[i][1], ex, ey, 1.5)
            leaf |= seg
            if oy < 0:
                leaf_lit |= seg
    m = rib | leaf
    lv = np.full((c.h, c.w), lit) + leaf_lit * 1.0 - rib * 0.7
    c.put(m, ramp, lv, g)


def leaf_mass(c: Canvas, shape: np.ndarray, lobe: float, lo: float = 0.0, hi: float = 6.8, blossoms: list | None = None,
              leaf: float = 2.3, light: float = -0.22):
    """Fills a shape with leafy lobes, as a crown is painted: lobes in rows from the top, each lower one in front of the
    one above it, each lit on its upper left and dark along its foot, all under the whole mass's form (lit top left,
    dark core and foot), with a leaf grain of small clusters inside and leaves that poke past the outline."""
    g = c.new_group(0.8)
    ys, xs = np.nonzero(shape)
    if not len(ys):
        return g
    y0, y1, x0, x1 = ys.min(), ys.max(), xs.min(), xs.max()
    dist = distance_in(shape)
    height = np.sqrt(np.clip(dist / max(dist.max(), 1), 0, 1))
    gy, gx = np.gradient(gaussian(height, 2.5))
    nx, ny = -gx * 7, -gy * 7
    norm = np.sqrt(nx * nx + ny * ny + 1)
    lam_mass = lambert(nx / norm, ny / norm, 1 / norm)
    vert = np.clip((c.y + 0.5 - y0) / max(y1 - y0, 1), 0, 1)
    grain = blocky(c, leaf)
    texture = (grain > 0.3) * 1.0 - (grain < -0.35) * 1.0
    reach = dilate(shape, max(1, int(lobe * 0.22)))
    centres = []
    yy = y0 + lobe * 0.35
    while yy <= y1 - lobe * 0.2:
        xx = x0 + c.rng.uniform(0, lobe * 0.5)
        while xx <= x1:
            sx, sy = xx + c.rng.uniform(-0.25, 0.25) * lobe, yy + c.rng.uniform(-0.2, 0.2) * lobe
            if shape[int(min(max(sy, 0), c.h - 1)), int(min(max(sx, 0), c.w - 1))]:
                centres.append((sx, sy, lobe * c.rng.uniform(0.7, 1.1)))
            xx += lobe * c.rng.uniform(0.8, 1.1)
        yy += lobe * 0.62
    for sx, sy, r in sorted(centres, key=lambda t: t[1]):
        m, ex, ey, ez = ellipse(c, sx, sy, r, r * 0.82)
        m &= reach
        lam = 0.5 * lambert(ex, ey, ez) + 0.65 * lam_mass - 0.35 * vert**1.5 + light
        lv = levels(lam, lo, hi) + texture * 0.85
        lv = lv - (ey > 0.62) * 1.3
        c.put(m, "leaf", lv, g)
    # Leaves past the outline: small clusters on its upper edge.
    edge = reach & ~shape & (c.ramp < 0)
    ey_, ex_ = np.nonzero(edge)
    for _ in range(int(len(ey_) / 14)):
        i = int(c.rng.integers(len(ey_)))
        lx, ly = ex_[i] + 0.5, ey_[i] + 0.5
        if ly > y0 + (y1 - y0) * 0.75:
            continue
        m = ellipse(c, lx, ly, 1.6, 1.1)[0]
        c.put(m, "leaf", 4.5 if lx < (x0 + x1) / 2 else 3.0, g)
    if blossoms:
        bg = c.new_group(0.4)
        count = int(shape.sum() / 80)
        for _ in range(count):
            for _try in range(8):
                bx, by = c.rng.uniform(x0 + 2, x1 - 2), c.rng.uniform(y0 + 2, y0 + (y1 - y0) * 0.85)
                if shape[int(by), int(bx)] and lam_mass[int(by), int(bx)] > 0.1:
                    break
            ramp_b, level_b = blossoms[int(c.rng.integers(len(blossoms)))]
            m = (np.abs(c.x + 0.5 - bx) < 1.0) & (np.abs(c.y + 0.5 - by) < 1.0)
            c.put(m, ramp_b, level_b, bg)
            dot = (np.abs(c.x + 0.5 - bx - 0.5) < 0.5) & (np.abs(c.y + 0.5 - by - 0.5) < 0.5)
            c.put(dot, ramp_b, max(level_b - 1, 0), bg)
    return g


def voronoi(c: Canvas, cell: float, squash: float = 1.2):
    """Cells around jittered seeds over the card: each texel's owner, and whether it lies on a crack between two."""
    seeds = []
    yy = -cell / 2
    while yy <= c.h + cell:
        xx = -cell / 2 + c.rng.random() * cell * 0.5
        while xx <= c.w + cell:
            seeds.append((xx + c.rng.uniform(-cell * 0.35, cell * 0.35), yy + c.rng.uniform(-cell * 0.3, cell * 0.3)))
            xx += cell
        yy += cell * 0.8
    d = np.full((c.h, c.w), np.inf)
    d2 = np.full((c.h, c.w), np.inf)
    owner = np.zeros((c.h, c.w), int)
    for i, (sx, sy) in enumerate(seeds):
        di = np.hypot(c.x + 0.5 - sx, (c.y + 0.5 - sy) * squash)
        nearer = di < d
        d2 = np.where(nearer, d, np.minimum(d2, di))
        owner = np.where(nearer, i, owner)
        d = np.where(nearer, di, d)
    return owner, (d2 - d) < 0.9, len(seeds)


def boulders(c: Canvas, specs, lo: float = 0.2, hi: float = 3.6, moss: float = 0.5, cell: float = 9.0, cracks: float = 0.5):
    """Boulders, back to front: (cx, bottom, rx, ry) each, a rounded form sitting on its foot, broken into a few flat
    facets with cracks between some of them, and moss on the tops that face the light (`moss` its share)."""
    owner, crack, n = voronoi(c, cell)
    tilt = c.rng.normal(0, 0.32, (n, 2))
    keep_crack = c.rng.random(n) < cracks
    grain = blocky(c, 2.2)
    mossy = blocky(c, 5.0)
    for sx, bottom, rx, ry in specs:
        g = c.new_group(0.9)
        m, ex, ey, ez = ellipse(c, sx, bottom - ry * 0.92, rx, ry)
        m &= c.y + 0.5 <= bottom
        fx = ex + tilt[owner, 0]
        fy = ey + tilt[owner, 1] - 0.15
        fz = np.maximum(ez, 0.25)
        norm = np.sqrt(fx * fx + fy * fy + fz * fz)
        lam = lambert(fx / norm, fy / norm, fz / norm)
        lv = levels(lam, lo, hi) + (grain > 0.5) * 0.6 - (grain < -0.55) * 0.6
        lv = lv - (crack & keep_crack[owner] & (np.abs(ex) < 0.85)) * 1.6
        lv = lv - np.clip(ey - 0.55, 0, 1) * 2.2
        c.put(m, "limestone", lv, g)
        if moss > 0:
            top = m & (ey < -0.3 + mossy * 0.25) & (lam > 0.2) & (mossy > 0.6 - 1.6 * moss)
            c.put(top, "moss", np.clip(levels(lam, 1.5, 5.6), 0, 5) + (grain > 0.4) * 0.7, g)
    return owner


def stones(c: Canvas, specs, ramp="limestone", lo=0.4, hi=3.9, moss=False):
    """Rounded stones: (cx, bottom, rx, ry) each, sitting on their foot, faceted a little."""
    g = c.new_group(0.8)
    for (sx, bottom, rx, ry) in specs:
        m, ex, ey, ez = ellipse(c, sx, bottom - ry, rx, ry)
        m &= c.y + 0.5 <= bottom
        jitter = blocky(c, max(2.0, rx * 0.7)) * 0.35
        lam = lambert(ex + jitter, ey - 0.2 + jitter, ez)
        lv = levels(lam, lo, hi)
        c.put(m, ramp, lv, g)
        if moss:
            top = m & (ey < -0.35) & (ex < 0.5)
            c.put(top, "grass", 3 + (ex < -0.2) * 1.5, g)
    return g


# ---------------------------------------------------------------- the cards


def card_near_barrels(c: Canvas, v: str) -> None:
    H = c.h
    if v == "a":
        barrel(c, 13.5, H - 0.5, 21, 31, tone=0.0)
        barrel(c, 35.5, H - 1.0, 21, 29, tone=-0.3)
    elif v == "b":
        crate(c, 25.5, H - 0.5, 22, 19, 16, tone=-0.2)
        barrel(c, 14.5, H - 0.2, 21, 32, tone=0.1)
    else:
        crate(c, 2.5, H - 0.5, 21, 16, 14, tone=-0.1, brace="z")
        crate(c, 25.0, H - 0.5, 21, 15, 14, tone=-0.4, brace="n")
        crate(c, 13.0, H - 16.8, 20, 14, 13, tone=0.2, brace="n")


def card_near_cart(c: Canvas, v: str) -> None:
    H = c.h
    bed_top, bed_bottom = H - 26, H - 17
    # Handles to the right, down to the ground.
    hg = c.new_group()
    for off, tone in ((0, 0.0), (1.8, -1.2)):
        m = line_mask(c, 58, bed_top + 3 + off, 88, H - 3 + off * 0.3, 2.0)
        c.put(m, "timber", 3.6 + tone, hg)
    if v == "b":
        hay_heap(c, 33, bed_top + 1.5, 52, 16)
    elif v == "c":
        sack(c, 18, bed_top + 3, 15, 13, tone=0.2, lean=-1)
        sack(c, 31, bed_top + 3, 15, 14, tone=-0.1)
        sack(c, 44, bed_top + 3, 14, 12, tone=0.1, lean=1)
    plank_box(c, 6, bed_top, 61, bed_bottom, rows=3)
    # Side rails and the bed's frame.
    fg = c.new_group()
    c.put(line_mask(c, 6, bed_top + 0.6, 61, bed_top + 0.6, 1.6), "timber", 4.6, fg)
    for x in (8, 33, 58):
        c.put((np.abs(c.x + 0.5 - x) < 1.2) & (c.y + 0.5 >= bed_top - 3) & (c.y + 0.5 <= bed_bottom), "timber", 2.4, fg)
        c.put((np.abs(c.x + 0.5 - x) < 0.6) & (np.abs(c.y + 0.5 - (bed_top + 1)) < 0.6), "iron", 3, fg)
    # Prop leg under the front.
    c.put(line_mask(c, 54, bed_bottom, 56, H - 1, 2.0), "timber", 2.2, c.new_group())
    wheel(c, 27, H - 13.5, 13, spokes=8, turn=0.2 if v != "c" else 0.6)


def card_near_sacks(c: Canvas, v: str) -> None:
    H = c.h
    if v == "a":
        sack(c, 11, H - 0.3, 17, 19, tone=0.0, lean=-1)
        sack(c, 26, H - 0.3, 16, 17, tone=-0.3, lean=1)
        sack(c, 38, H - 0.3, 13, 14, tone=0.2)
    elif v == "b":
        basket(c, 11, H - 0.5, 18, 11, "apples")
        basket(c, 32, H - 0.5, 20, 10, "cabbages", tone=-0.2)
    else:
        sack(c, 13, H - 0.3, 19, 20, tone=0.1, lean=-1)
        basket(c, 33, H - 0.5, 19, 10, "oranges")


def card_near_fence(c: Canvas, v: str) -> None:
    H = c.h
    W = c.w
    lean = 6.0 if v == "c" else 0.0
    # Rails behind the pickets.
    rg = c.new_group()
    for yr in (H - 20, H - 8):
        if v == "b":
            c.put(line_mask(c, 2, yr, 36, yr + 1, 2.4), "timber", 2.6, rg)
            c.put(line_mask(c, 44, yr + 2, W - 2, yr, 2.4), "timber", 2.6, rg)
        else:
            shift = lean * (H - yr) / H
            c.put(line_mask(c, 2 + shift, yr, W - 2 + shift, yr, 2.4), "timber", 2.6, rg)
    pg = c.new_group()
    x = 2.0
    i = 0
    while x < W - 5:
        snapped = 0.0
        skip = False
        h = 26.0 + (i % 3 == 1) * -1.0
        if v == "b":
            if i in (6, 7):
                skip = True
            elif i in (5, 8):
                snapped = 7.0 + (i == 8) * 4
        if not skip:
            fence_picket(c, x, H - 0.5, 4.4, h, tone=-0.2 * (i % 2), snapped=snapped, lean=lean, g=pg)
        x += 6.6
        i += 1
    if v == "b":
        # The fallen picket in the grass.
        fp = c.new_group()
        c.put(line_mask(c, 37, H - 2.2, 52, H - 4.5, 3.4), "timber", 3.2, fp)
    # Posts at the ends.
    post = c.new_group()
    for xp in (0.5, W - 4.5):
        fence_picket(c, xp, H - 0.2, 4.6, 28, tone=-0.8, lean=lean, g=post)
    # Grass at the foot.
    gg = c.new_group(0.0)
    for k in range(int(W / 2.2)):
        bx = 1 + k * 2.2 + c.rng.uniform(-0.6, 0.6)
        blade(c, bx, H, c.rng.uniform(3, 7), c.rng.uniform(-2, 2), 1.4, "grass", c.rng.uniform(2.5, 4.4), gg)


def card_near_ore(c: Canvas, v: str) -> None:
    H = c.h
    if v == "a":
        mound = polygon_mask(c, [(1, H), (8, H - 12), (20, H - 21), (32, H - 23), (44, H - 16), (54, H - 7), (57, H)])

        def rust(owner, mask, lam):
            pick = (owner % 5 == 0) & mask
            c.put(pick, "terracotta", np.clip(levels(lam, 1, 4), 0, 5), 0)
            glint = (owner % 7 == 3) & mask & (lam > 0.55)
            c.put(glint, "iron", 4, 0)

        facet_heap(c, mound, 5.5, "iron", 0.2, 4.6, extra=rust)
    elif v == "b":
        mound = polygon_mask(c, [(3, H), (12, H - 13), (26, H - 18), (40, H - 13), (52, H - 5), (55, H)])

        def slag(owner, mask, lam):
            c.put((owner % 4 == 1) & mask, "earth", np.clip(levels(lam, 0, 3), 0, 5), 0)

        facet_heap(c, mound, 4.5, "iron", 0.0, 3.4, extra=slag)
        pg = c.new_group()
        c.put(line_mask(c, 18, H - 15, 50, H - 1.5, 2.0), "timber", 3.8, pg)
        head = polygon_mask(c, [(12, H - 21), (19, H - 17.5), (26, H - 16), (19, H - 15.2), (13, H - 18.5)])
        c.put(head, "iron", 3.4, pg)
        c.put(head & (c.y + 0.5 > H - 17), "iron", 2.0, pg)
    else:
        mound = polygon_mask(c, [(2, H), (9, H - 10), (22, H - 17), (36, H - 18), (48, H - 11), (56, H)])

        def coal(owner, mask, lam):
            shine = (owner % 6 == 2) & mask & (lam > 0.45)
            c.put(shine, "water", 2, 0)

        facet_heap(c, mound, 4.0, "iron", -0.4, 2.4, extra=coal)
        # A shovel's blade stuck in the heap.
        sg = c.new_group()
        c.put(line_mask(c, 40, H - 26, 44, H - 13, 1.8), "timber", 3.6, sg)
        c.put(polygon_mask(c, [(41.5, H - 14), (47, H - 13), (46, H - 6), (42, H - 7)]), "iron", 3.4, sg)


def card_near_woodpile(c: Canvas, v: str) -> None:
    H, W = c.h, c.w
    if v == "a":
        r = 4.6
        rows = [(5, 0.0), (4, 0.5), (3, 1.0)]
        for j, (n, off) in enumerate(rows):
            g = c.new_group(0.7)
            for i in range(n):
                cx = 8 + (i + off) * 9.8 + c.rng.uniform(-0.5, 0.5)
                cy = H - r - 0.4 - j * (2 * r - 1.0)
                log_end(c, cx, cy, r + c.rng.uniform(-0.4, 0.4), tone=c.rng.uniform(-0.4, 0.2) - j * 0.0, g=g)
        # Posts that hold the stack.
        pg = c.new_group()
        for xp in (1.5, W - 4):
            c.put((c.x + 0.5 >= xp) & (c.x + 0.5 <= xp + 2.6) & (c.y + 0.5 >= H - 26), "timber", 2.0 + (xp < 5) * 1.6, pg)
    elif v == "b":
        log_side(c, 2, 34, H - 4.6, 4.4, tone=-0.2, end_left=True)
        log_side(c, 6, 30, H - 12.4, 4.0, tone=0.2, end_left=True)
        # The chopping block with an axe.
        bg = c.new_group()
        bx0, bx1, top = 37, 55, H - 13
        body = (c.x + 0.5 >= bx0) & (c.x + 0.5 <= bx1) & (c.y + 0.5 >= top) & (c.y + 0.5 <= H - 0.5)
        nx = ((c.x + 0.5) - (bx0 + bx1) / 2) / ((bx1 - bx0) / 2)
        lv = levels(lambert(np.clip(nx, -1, 1), 0, np.sqrt(np.clip(1 - nx * nx, 0, 1))), 0.6, 4.2)
        c.put(body, "timber", lv - (np.abs(np.sin((c.x + 0.5) * 1.3)) > 0.9) * 1.0, bg)
        lid, ex, ey, ez = ellipse(c, (bx0 + bx1) / 2, top, (bx1 - bx0) / 2, 2.6)
        rings = np.abs(((np.hypot(ex, ey) * 4) % 1) - 0.5) > 0.36
        c.put(lid, "straw", 3.4 - rings * 1.0, bg)
        ag = c.new_group()
        c.put(line_mask(c, 46, top - 1, 52, top - 14, 1.8), "timber", 4.0, ag)
        c.put(polygon_mask(c, [(43, top - 0.5), (47, top - 2.5), (48, top + 2.5), (44, top + 1.6)]), "iron", 3.6, ag)
    else:
        # Kindling: a tied bundle on its side and loose sticks.
        g = c.new_group(0.5)
        for k in range(16):
            y = H - 3 - k * 0.9 - c.rng.uniform(0, 1.0)
            x1 = 4 + c.rng.uniform(0, 3)
            x2 = 38 + c.rng.uniform(-3, 3)
            m = line_mask(c, x1, y + c.rng.uniform(-1, 1), x2, y - c.rng.uniform(-1, 1) - 2, 1.6)
            c.put(m, "timber", 2.2 + (k % 3) * 0.9 + (y < H - 12) * 0.6, g)
        rope = c.new_group(0.0)
        for xr in (12, 30):
            c.put((np.abs(c.x + 0.5 - xr) < 0.8) & (c.y + 0.5 > H - 19) & (c.y + 0.5 < H - 1), "straw", 1.4, rope)
        loose = c.new_group(0.5)
        for k in range(5):
            x0 = 40 + k * 3.3
            c.put(line_mask(c, x0, H - 1.5, x0 + c.rng.uniform(-3, 3), H - c.rng.uniform(5, 10), 1.6), "timber", 3.0 + (k % 2), loose)
        stones(c, [(46, H, 4, 2.4), (54, H, 3.2, 2.0)])


def card_fg_debris(c: Canvas, v: str) -> None:
    H, W = c.h, c.w
    gg = c.new_group(0.0)
    if v == "a":
        stones(c, [(8, H, 6, 4), (18, H, 4, 3), (31, H, 7, 5), (41, H, 3.4, 2.4), (47, H, 2.4, 1.8)])
        # Gravel: chips of two texels.
        g = c.new_group(0.0)
        for k in range(14):
            gx, gy = c.rng.uniform(2, W - 3), H - c.rng.uniform(0.6, 2.4)
            c.put((np.abs(c.x + 0.5 - gx) < 1.0) & (np.abs(c.y + 0.5 - gy) < 0.5), "limestone", int(c.rng.integers(1, 5)), g)
    elif v == "b":
        stones(c, [(10, H, 7, 4.6), (22, H, 5, 3.4), (40, H, 6, 4.2)], moss=True)
        for k in range(9):
            blade(c, 26 + k * 1.6, H - 0.5, c.rng.uniform(6, 12), c.rng.uniform(-3, 3), 1.6, "grass", c.rng.uniform(2.8, 4.8), gg)
    else:
        # A puddle, then a broken block.
        pm, ex, ey, ez = ellipse(c, 34, H - 2.0, 15, 2.2)
        pg = c.new_group(0.0)
        c.put(pm, "water", 1.4 + (ey < -0.2) * 1.0 + ((np.abs(ey + 0.1) < 0.3) & (ex < -0.2) & (ex > -0.7)) * 1.6, pg)
        bg = c.new_group()
        block = polygon_mask(c, [(3, H), (3, H - 9), (8, H - 12), (17, H - 12), (19, H - 8), (17, H - 6), (18, H)])
        face = block & (c.y + 0.5 > H - 9.5)
        c.put(block, "limestone", 4.6, bg)
        c.put(face, "limestone", 3.2 - (c.x + 0.5 > 15) * 1.0, bg)
        c.put(block & (np.abs(c.x + 0.5 - 10.5) < 0.5) & (c.y + 0.5 > H - 8), "limestone", 1.6, bg)
        stones(c, [(22, H, 2.6, 2.0), (48, H, 2.6, 1.8)])
        for k in range(4):
            blade(c, 20 + k * 1.5, H - 0.5, c.rng.uniform(4, 7), c.rng.uniform(-2, 2), 1.4, "grass", 3.5, gg)


def card_fg_bushmass(c: Canvas, v: str) -> None:
    H, W = c.h, c.w
    if v == "a":
        shape = ellipse(c, W * 0.5, H * 0.55, W * 0.4, H * 0.44)[0] | ellipse(c, W * 0.3, H * 0.68, W * 0.28, H * 0.32)[0] \
            | ellipse(c, W * 0.7, H * 0.64, W * 0.27, H * 0.36)[0]
        shape &= c.y + 0.5 <= H - 1
        leaf_mass(c, shape, 16.0)
    elif v == "b":
        shape = ellipse(c, W * 0.5, H * 0.8, W * 0.47, H * 0.28)[0] | ellipse(c, W * 0.36, H * 0.66, W * 0.25, H * 0.3)[0] \
            | ellipse(c, W * 0.67, H * 0.71, W * 0.23, H * 0.25)[0]
        shape &= c.y + 0.5 <= H - 1
        leaf_mass(c, shape, 13.0)
    else:
        shape = ellipse(c, W * 0.47, H * 0.56, W * 0.37, H * 0.43)[0] | ellipse(c, W * 0.71, H * 0.68, W * 0.25, H * 0.32)[0] \
            | ellipse(c, W * 0.24, H * 0.72, W * 0.2, H * 0.27)[0]
        shape &= c.y + 0.5 <= H - 1
        leaf_mass(c, shape, 14.0, blossoms=[("accents", 3), ("plaster", 4), ("accents", 3)])


def card_fg_rockmass(c: Canvas, v: str) -> None:
    H, W = c.h, c.w
    gg = c.new_group(0.0)
    if v == "a":
        # A mossy heap: big boulders behind, smaller ones in front.
        boulders(c, [(40, H - 6, 30, 24), (84, H - 4, 32, 22), (112, H - 1, 15, 13)], moss=0.75, cell=11)
        boulders(c, [(20, H, 16, 12), (62, H, 14, 10), (98, H, 10, 7)], moss=0.5, cell=8)
        for k in range(14):
            blade(c, c.rng.uniform(4, W - 4), H, c.rng.uniform(4, 9), c.rng.uniform(-3, 3), 1.6, "grass", c.rng.uniform(3, 5), gg)
    elif v == "b":
        # A ledge: a long block, its top a lit band of turf, its face split into strata, ferns on it.
        g = c.new_group(0.9)
        face = polygon_mask(c, [(3, H), (5, H - 28), (18, H - 33), (62, H - 35), (100, H - 32), (120, H - 26), (125, H)])
        owner, crack, n = voronoi(c, 12, squash=2.4)
        tilt = c.rng.normal(0, 0.25, n)
        nx = np.clip((c.x + 0.5 - W / 2) / (W / 2), -1, 1) * 0.5 + tilt[owner]
        lam = lambert(nx, 0.05, 0.9)
        strata = np.abs(((c.y + 0.5) / 7.0 + np.sin((c.x + 0.5) / 13) * 0.4) % 1 - 0.5) > 0.44
        lv = levels(lam, 0.4, 3.8) - (strata | (crack & (owner % 2 == 0))) * 1.4 - np.clip((c.y + 0.5 - (H - 8)) / 8, 0, 1) * 1.2
        c.put(face, "limestone", lv, g)
        top = face & ~np.roll(face, 6, axis=0)
        turf = top & (blocky(c, 4) > -0.6)
        c.put(turf, "moss", 4.0 + (c.x + 0.5 < W * 0.55) * 1.0 + (blocky(c, 2.2) > 0.4) * 0.8, g)
        fg = c.new_group(0.6)
        for base, n_, size in ((40, 7, 18), (92, 5, 12)):
            for k in range(n_):
                ang = -70 + k * 140 / (n_ - 1) + c.rng.uniform(-8, 8)
                frond(c, base + c.rng.uniform(-2, 2), H - 31, size * c.rng.uniform(0.8, 1.15) * (1 - abs(ang) / 200), ang, "leaf",
                      c.rng.uniform(3.0, 5.0), fg)
        boulders(c, [(14, H, 9, 6), (112, H, 8, 5)], moss=0.3, cell=6)
    else:
        # A split rock: two halves leaning apart over a dark cleft, grass in the cleft.
        boulders(c, [(38, H - 1, 32, 26)], moss=0.35, cell=12)
        boulders(c, [(90, H - 1, 32, 24)], moss=0.35, cell=12, lo=0.1, hi=3.3)
        cleft = c.new_group(0.0)
        pts = [(64 + math.sin(t * 0.7) * 1.5, H - 2 - t * 2.1) for t in range(0, 23)]
        c.put(stroke(c, pts, 2.6, 1.0), "limestone", 0, cleft)
        for k in range(9):
            blade(c, 61 + k * 0.9, H, c.rng.uniform(6, 14), c.rng.uniform(-3, 3), 1.5, "grass", c.rng.uniform(3, 5), gg)
        boulders(c, [(14, H, 7, 4.6), (114, H, 6, 4)], moss=0.2, cell=5)


def fern(c: Canvas, x, base, size, lit, g, fronds: int = 7):
    """One fern: fronds fanned from one root, every one arching out and over, the outer ones lowest."""
    for k in range(fronds):
        t = k / max(fronds - 1, 1) * 2 - 1
        side = -1 if t < 0 or (t == 0 and c.rng.random() < 0.5) else 1
        ang = side * (28 + abs(t) * 52) + c.rng.uniform(-6, 6)
        length = size * (1.0 - 0.2 * abs(t)) * c.rng.uniform(0.85, 1.1)
        frond(c, x + t * 1.5, base, length, ang, "leaf", lit + (side < 0) * 0.6 - abs(t) * 0.4, g, leaflet=size * 0.16,
              droop=0.75)


def card_fg_fernbank(c: Canvas, v: str) -> None:
    H, W = c.h, c.w
    back = c.new_group(0.5)
    mid = c.new_group(0.6)
    front = c.new_group(0.7)
    if v in ("a", "c"):
        # A dark bed of leaves behind, then two rows of ferns.
        bed = (c.y + 0.5 > H - 14 + blocky(c, 6) * 5) & (c.y + 0.5 <= H)
        c.put(bed, "leaf", 1.4 + (blocky(c, 2.4) > 0.3) * 0.9, back)
        for i, bx in enumerate(np.linspace(6, W - 6, 7)):
            if c.rng.random() < 0.18:
                continue
            fern(c, bx + c.rng.uniform(-5, 5), H - 2, c.rng.uniform(30, 56) * (1.15 if i % 3 == 1 else 0.85), 2.6, mid, fronds=7)
        for bx in np.linspace(14, W - 14, 5):
            fern(c, bx + c.rng.uniform(-6, 6), H, c.rng.uniform(20, 38), 4.0, front, fronds=6)
        if v == "c":
            fl = c.new_group(0.4)
            for k in range(13):
                fx, fy = c.rng.uniform(6, W - 6), c.rng.uniform(H * 0.4, H * 0.8)
                for dx_, dy_ in ((0, -1), (-1, 0), (1, 0), (0, 1)):
                    c.put((np.abs(c.x + 0.5 - fx - dx_) < 0.5) & (np.abs(c.y + 0.5 - fy - dy_) < 0.5), "plaster", 4, fl)
                c.put((np.abs(c.x + 0.5 - fx) < 0.5) & (np.abs(c.y + 0.5 - fy) < 0.5), "accents", 5, fl)
    else:
        for k in range(70):
            bx = c.rng.uniform(2, W - 2)
            blade(c, bx, H, c.rng.uniform(18, 46), c.rng.uniform(-7, 7), 2.0, "leaf", c.rng.uniform(1.6, 3.8), back,
                  lean=c.rng.uniform(-5, 5))
        for bx in np.linspace(12, W - 12, 5):
            fern(c, bx + c.rng.uniform(-5, 5), H - 1, c.rng.uniform(32, 40), 3.2, mid, fronds=6)
        for k in range(36):
            bx = c.rng.uniform(2, W - 2)
            blade(c, bx, H, c.rng.uniform(8, 20), c.rng.uniform(-5, 5), 1.8, "leaf", c.rng.uniform(4.0, 5.8), front)


def card_fg_reeds(c: Canvas, v: str) -> None:
    H, W = c.h, c.w
    back = c.new_group(0.4)
    front = c.new_group(0.6)
    n = 11
    for k in range(n):
        bx = W / 2 + (k - n / 2) * 1.6 + c.rng.uniform(-1, 1)
        bend = c.rng.uniform(-4, 4) + (k - n / 2) * 0.8
        if v == "c":
            bend = 10 + c.rng.uniform(-2, 4)
        length = c.rng.uniform(22, 36) if v != "c" else c.rng.uniform(18, 28)
        blade(c, bx, H, length, bend, 1.8, "grass" if k % 2 else "foliage", c.rng.uniform(2.4, 4.0), back if k % 2 else front)
    if v == "b":
        cg = c.new_group(0.6)
        for k in range(4):
            sx = 7 + k * 4.0 + c.rng.uniform(-1, 1)
            top = c.rng.uniform(3, 9)
            c.put(line_mask(c, sx, H, sx + 0.5, top, 1.0), "grass", 2, cg)
            m, ex, ey, ez = ellipse(c, sx + 0.5, top + 4, 1.5, 3.4)
            c.put(m, "earth", 1 + (ex < 0) * 1.0, cg)


def card_fg_ivy(c: Canvas, v: str) -> None:
    """Hangs from its top edge (over an eave, a coping or a lip): turf along the top, then roots, grass or ivy below."""
    H, W = c.h, c.w
    lip = c.new_group(0.7)
    edge = 5 + blocky(c, 4) * 2.0
    turf = c.y + 0.5 <= edge
    c.put(turf, "moss", np.where(c.y + 0.5 < 2.5, 5.0, 3.6) + (blocky(c, 2.4) > 0.35) * 0.8, lip)
    soil = (c.y + 0.5 > edge - 1.2) & (c.y + 0.5 <= edge + 1.0)
    c.put(soil, "moss", 0.6, lip)
    fringe = c.new_group(0.3)
    for k in range(int(W / 2.2)):
        rx = 1 + k * 2.2 + c.rng.uniform(-0.8, 0.8)
        ln = c.rng.uniform(3, 10 if v == "a" else 6)
        blade(c, rx, edge[0, min(int(rx), W - 1)] - 1, -ln, c.rng.uniform(-1.5, 1.5), 1.6, "leaf", c.rng.uniform(2.0, 4.2), fringe)
    if v in ("b", "c"):
        reach = H * (0.4 if v == "b" else 0.97)
        vg = c.new_group(0.6)
        strands = 5 if v == "b" else 7
        for s_ in range(strands):
            sx = 4 + s_ * (W - 8) / max(strands - 1, 1) + c.rng.uniform(-2, 2)
            length = reach * c.rng.uniform(0.55, 1.0)
            path = [(sx + math.sin(t * 0.3 + s_) * 2.2, 4 + t) for t in np.linspace(0, max(length - 4, 2), 12)]
            c.put(stroke(c, path, 1.2, 1.0), "leaf", 0.6, vg)
            t = 2.0
            while t < length - 3:
                lx = sx + math.sin(t * 0.3 + s_) * 2.2 + (2.4 if int(t / 3) % 2 else -2.4)
                ly = 4 + t
                m, ex, ey, ez = ellipse(c, lx, ly, 2.0, 1.6)
                base = 2.0 + (c.rng.random() < 0.4) * 1.0 + (t < length * 0.5) * 0.6
                c.put(m, "leaf", base + (ex + ey < 0.1) * 2.0, vg)
                t += c.rng.uniform(3.0, 4.2)


def card_fg_stump(c: Canvas, v: str) -> None:
    H = c.h
    gg = c.new_group(0.0)
    if v == "a":
        g = c.new_group()
        cx, w, top = 30, 22, H - 18
        px, py = c.x + 0.5, c.y + 0.5
        flare = np.clip((py - (H - 6)) / 6, 0, 1) * 5
        nx = (px - cx) / (w / 2 + flare)
        body = (np.abs(nx) <= 1) & (py >= top) & (py <= H - 0.5)
        lv = levels(lambert(np.clip(nx, -1, 1), 0, np.sqrt(np.clip(1 - nx * nx, 0, 1))), 0.6, 4.4)
        lv = lv - (np.abs(np.sin(px * 1.1 + blocky(c, 3) * 2)) > 0.88) * 1.1
        c.put(body, "timber", lv, g)
        lid, ex, ey, ez = ellipse(c, cx, top, w / 2, 3.2)
        rings = np.abs(((np.hypot(ex, ey) * 3.5) % 1) - 0.5) > 0.36
        c.put(lid, "timber", 5.0 - rings * 1.2 - (np.hypot(ex, ey) > 0.82) * 2.6 - (ex > 0.3) * 0.8, g)
        for side in (-1, 1):
            c.put(stroke(c, curve_points([(cx + side * 8, H - 5), (cx + side * 14, H - 3), (cx + side * 19, H - 0.5)], 10), 3.0, 1.2),
                  "timber", 2.4 + (side < 0) * 1.0, g)
        moss = body & (py < top + 5) & (nx < 0.1) & (blocky(c, 3) > 0)
        c.put(moss, "grass", 4, g)
    elif v == "b":
        log_side(c, 6, 58, H - 7.5, 7.0, end_left=True)
        mg = c.new_group(0.0)
        moss = (c.y + 0.5 < H - 12.5) & (c.y + 0.5 > H - 15.5) & (c.x + 0.5 > 12) & (c.x + 0.5 < 52) & (blocky(c, 4) > -0.1)
        c.put(moss, "grass", 4.2, mg)
        for k in range(10):
            blade(c, 8 + k * 5.0 + c.rng.uniform(-1, 1), H, c.rng.uniform(3, 7), c.rng.uniform(-2, 2), 1.5, "grass", c.rng.uniform(2.8, 4.6), gg)
    else:
        rg = c.new_group()
        root = curve_points([(4, H - 1), (16, H - 16), (34, H - 18), (50, H - 6), (60, H - 0.5)], 24)
        c.put(stroke(c, root, 4.2, 2.2), "timber", 2.8, rg)
        c.put(stroke(c, [(p[0], p[1] - 1.3) for p in root[3:18]], 1.4, 1.0), "timber", 4.2, rg)
        stones(c, [(26, H, 6, 4.2), (38, H, 4.4, 3.2), (12, H, 3.6, 2.6)], moss=True)
        for k in range(8):
            blade(c, 30 + k * 2.2, H, c.rng.uniform(3, 8), c.rng.uniform(-2, 2), 1.5, "grass", c.rng.uniform(2.8, 4.6), gg)


PAINTERS = {
    "fg_debris": card_fg_debris,
    "fg_bushmass": card_fg_bushmass,
    "fg_rockmass": card_fg_rockmass,
    "fg_fernbank": card_fg_fernbank,
    "fg_reeds": card_fg_reeds,
    "fg_ivy": card_fg_ivy,
    "fg_stump": card_fg_stump,
    "near_barrels": card_near_barrels,
    "near_cart": card_near_cart,
    "near_sacks": card_near_sacks,
    "near_fence": card_near_fence,
    "near_ore": card_near_ore,
    "near_woodpile": card_near_woodpile,
}


def luma(image: Image.Image) -> float:
    a = np.asarray(image, float)
    opaque = a[..., 3] >= 128
    return float((a[..., :3][opaque] * [0.299, 0.587, 0.114]).sum(axis=1).mean()) if opaque.any() else 0.0


def paint(card: str, variant: str) -> Image.Image:
    w, h = CARD_SIZES[card]
    seed = int.from_bytes(f"{card}/{variant}".encode(), "little") % (1 << 31)
    c = Canvas(w, h, seed)
    PAINTERS[card](c, variant)
    target = TARGET_LUMA.get(card, TARGET_LUMA["near"] if card.startswith("near_") else None)
    best, best_gap = c.render(), None
    if target is None:
        return best
    for tenth in range(0, -21, -1):
        image = c.render(tenth / 10)
        gap = abs(luma(image) - target)
        if best_gap is None or gap < best_gap:
            best, best_gap = image, gap
    return best


def preview(images: dict, folder: Path) -> Path:
    folder.mkdir(parents=True, exist_ok=True)
    k = 4
    rows = []
    for card in CARD_SIZES:
        row = [images[f"{card}_{v}"] for v in VARIANTS if f"{card}_{v}" in images]
        if row:
            rows.append(row)
    width = max(sum(im.width * k + 12 for im in row) * 2 for row in rows) + 12
    height = sum(max(im.height for im in row) * k + 12 for row in rows) + 12
    sheet = Image.new("RGB", (width, height), (118, 116, 112))
    grass = Image.new("RGB", (width // 2, height), (107, 104, 49))
    sheet.paste(grass, (width // 2, 0))
    y = 6
    for row in rows:
        x = 6
        for half in (0, 1):
            x = 6 + half * width // 2
            for im in row:
                big = im.resize((im.width * k, im.height * k), Image.NEAREST)
                sheet.paste(big, (x, y), big)
                x += big.width + 12
        y += max(im.height for im in row) * k + 12
    out = folder / "near_cards.png"
    sheet.save(out)
    return out


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--only", nargs="*", help="cards to paint (default: all of B5)")
    parser.add_argument("--preview", type=Path, help="write a review sheet into this folder")
    parser.add_argument("--no-twins", action="store_true", help="skip the _half and _soft twins")
    parser.add_argument("--dry", action="store_true", help="paint the preview only; write no card")
    args = parser.parse_args()
    cards = args.only or list(CARD_SIZES)
    unknown = set(cards) - set(CARD_SIZES)
    if unknown:
        parser.error(f"not a B5 card: {', '.join(sorted(unknown))}")
    record_path = CARDS / "cards.json"
    record = json.loads(record_path.read_text())
    images = {}
    for card in cards:
        w, h = CARD_SIZES[card]
        for v in VARIANTS:
            name = f"{card}_{v}"
            native = paint(card, v)
            images[name] = native
            if args.dry:
                continue
            stored = native.resize((w * SCALE, h * SCALE), Image.NEAREST)
            stored.save(CARDS / f"{name}.png")
            record[name] = {"studs": [round(w / DENSITY, 4), round(h / DENSITY, 4)], "texels": [w, h], "scale": SCALE,
                            "density": float(DENSITY), "opaque": False, "source": "tools/kit/paint_near.py"}
            if args.no_twins:
                continue
            twins = [("_half", HALF_SIGMA)] + ([("_soft", SOFT_SIGMA.get(card, SOFT_DEFAULT))] if card.startswith("fg_") else [])
            for suffix, sigma in twins:
                soft = soften(stored, sigma * SCALE)
                grow_w, grow_h = soft.width / stored.width, soft.height / stored.height
                soft.save(CARDS / f"{name}{suffix}.png")
                record[f"{name}{suffix}"] = {
                    "studs": [round(w / DENSITY * grow_w, 3), round(h / DENSITY * grow_h, 3)],
                    "texels": [round(w * grow_w), round(h * grow_h)], "scale": SCALE, "opaque": False,
                    "source": f"{name}.png", "soft_sigma": sigma, "base_offset": round(h / DENSITY * (grow_h - 1) / 2, 3)}
            print(f"{name}: {w} x {h} texels, {w / DENSITY:.2f} x {h / DENSITY:.2f} studs")
    if not args.dry:
        record_path.write_text(json.dumps(record, indent=1, sort_keys=True) + "\n")
    if args.preview:
        print(f"preview: {preview(images, args.preview)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
