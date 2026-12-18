"""Shared placement helpers for the Hollowmere layouts."""
from __future__ import annotations

import json
from pathlib import Path

from lib import INDEX, T, Mask, cell_px

GRASS = INDEX["grass"]
GRASS_W = [6, 6, 5, 5, 2, 2, 1, 1]
FOREST = INDEX["forest"]
DETAIL = INDEX["detail"]
FLOWERS = [DETAIL[k] for k in ("white flowers", "white flowers 2", "yellow flowers", "yellow flowers 2",
                               "pink flowers", "pink flowers 2")]
TUFTS = [DETAIL[k] for k in ("tuft", "tuft 2", "clover")]
PEBBLES = [DETAIL[k] for k in ("pebbles", "pebbles 2")]
LEAVES = [DETAIL["leaves"]]

TREES = ["rpg oak", "rpg oak 2", "rpg pine", "rpg birch", "rpg oak small", "rpg big oak", "rpg pine 2"]
TREE_W = [4, 3, 3, 2, 2, 2, 2]

MONSTER_STATES = ("idle", "walk", "hurt")


def trees(b, u0, v0, u1, v1, keep=None, spacing=(2.2, 1.6), kinds=TREES, weights=TREE_W, jitter=0.45):
    """Trees on a jittered grid inside cell rect [u0,u1) x [v0,v1); keep(u, v) vetoes a spot."""
    rng = b.rng
    v = v0 + 0.5
    row = 0
    while v < v1:
        u = u0 + 0.5 + (spacing[0] / 2 if row % 2 else 0)
        while u < u1:
            x = (u + rng.uniform(-jitter, jitter)) * T
            y = (v + 1 + rng.uniform(-jitter, jitter) * 0.6) * T
            if keep is None or not keep(x / T, y / T):
                b.obj(rng.choices(kinds, weights)[0], x, y)
            u += spacing[0]
        v += spacing[1]
        row += 1


def _kit_slices():
    kit = json.loads((Path(__file__).resolve().parent.parent / "art/out/hollowmere.kit.json").read_text())
    return {s["name"]: s for sheet in kit["sheets"] for s in sheet.get("slices", [])}


KIT = _kit_slices()


def footprint(o):
    """World-pixel rect an object's art covers, or None for characters and clips."""
    s = KIT.get(o["states"][o["state"]]) if isinstance(o["states"][o["state"]], str) else None
    if not s:
        return None
    _, _, w, h = s["rect"]
    px, py = s["pivot"]
    return o["x"] - px, o["y"] - py, o["x"] - px + w, o["y"] - py + h


def dress(b, kinds, count, allowed, gap=1.8, weights=None, tries=6000):
    """Scatter props where allowed(u, v), `gap` cells from other pivots and off every sprite."""
    rects = [r for r in (footprint(o) for o in b.objects) if r]
    placed = [(o["x"] / T, o["y"] / T) for o in b.objects]
    n = 0
    for _ in range(tries):
        if n >= count:
            break
        u, v = b.rng.uniform(1, b.w - 1), b.rng.uniform(1, b.h - 1)
        x, y = u * T, v * T
        if not allowed(int(u), int(v)):
            continue
        if any((u - pu) ** 2 + (v - pv) ** 2 < gap * gap for pu, pv in placed):
            continue
        if any(x0 - 4 <= x <= x1 + 4 and y0 <= y <= y1 + 6 for x0, y0, x1, y1 in rects):
            continue
        b.obj(b.rng.choices(kinds, weights)[0], x, y)
        placed.append((u, v))
        n += 1
    return n


def fence_row(b, u0, u1, v, skip=()):
    """Horizontal fence whose base sits on the bottom edge of row v."""
    for u in range(u0, u1 + 1):
        if u not in skip:
            b.obj("rpg fence", *cell_px(u, v))


def fence_col(b, u, v0, v1):
    for v in range(v0, v1 + 1):
        b.obj("rpg fence side", *cell_px(u, v))


def monster(b, key, kind, x, y, facing="down"):
    states = {s: ("char", kind, s) for s in MONSTER_STATES}
    return b.obj(None, x, y, key=key, states=states, state="idle", collision={"mode": "off"},
                 facing=facing, tags=["monster"], properties={"monster": kind[4:]})


NPC_FEET = {"mode": "on", "shapes": [{"shape": "rect", "offset": {"x": 0, "y": -3}, "size": {"w": 10, "h": 6}}]}


def npc(b, key, kind, x, y, facing="down"):
    return b.obj(None, x, y, key=key, states={"idle": ("char", kind, "idle")}, state="idle",
                 collision=NPC_FEET, facing=facing, tags=["npc"])


def marker(b, key, x, y, hidden=False):
    """Quest marker floating over an NPC whose pivot is (x, y)."""
    return b.obj("rpg marker quest · animation", x, y - 26, key=key, hidden=hidden, tags=["marker"],
                 states={"quest": "rpg marker quest · animation", "alert": "rpg marker alert · animation"},
                 state="quest")


def pool(b, prefix, art_states, count, x=8, y=8, tags=None):
    """Hidden instances the server shows on demand (the runtime cannot create instances)."""
    keys = []
    first = next(iter(art_states))
    for i in range(1, count + 1):
        keys.append(b.obj(None, x, y, key=f"{prefix}-{i}", states=dict(art_states), state=first, hidden=True,
                          tags=tags or ["fx"]))
    return keys


SLASH = {d: f"rpg slash {d} · animation" for d in ("right", "down", "left", "up")}


def fx_pools(b, slimes=0):
    pool(b, "fx-slash", SLASH, 4)
    pool(b, "fx-hit", {"play": "rpg hit spark · animation"}, 4)
    pool(b, "fx-poof", {"play": "rpg poof · animation"}, 4)
    pool(b, "fx-coin", {"play": "rpg coin · animation"}, 6, tags=["fx", "pickup"])
    pool(b, "fx-heart", {"play": "rpg heart · animation"}, 3, tags=["fx", "pickup"])
    pool(b, "fx-level", {"play": "rpg level up · animation"}, 2)


def ring(b, u0, v0, u1, v1):
    """Mask helper: an outline rectangle of vertices."""
    m = Mask(b.w, b.h)
    m.rect(u0, v0, u1, v1)
    return m
